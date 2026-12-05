import { createHash } from 'node:crypto'
import { mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const root = resolve(import.meta.dirname, '../..')
const manifestPath = 'content-src/data/audio.json'
const lockPath = 'content-src/data/audio-lock.json'
const outputPath = 'content-src/assets/audio'
const localConfigPath = 'config/mimo.local.json'
const synthesisRevision = 2

async function readJson(path) {
  return JSON.parse(await readFile(resolve(root, path), 'utf8'))
}

async function apiKey() {
  try {
    const config = await readJson(localConfigPath)
    if (config.apiKey) return config.apiKey
  } catch {}
  if (process.env.MIMO_API_KEY) return process.env.MIMO_API_KEY
  throw new Error('缺少 MiMo API Key：请创建 config/mimo.local.json 或设置 MIMO_API_KEY')
}

function sourceHash(item, manifest) {
  return createHash('sha256')
    .update(JSON.stringify({
      synthesisRevision,
      schemaVersion: manifest.schemaVersion,
      model: manifest.model,
      voicePrompt: manifest.voicePrompt,
      output: manifest.output,
      id: item.id,
      text: item.text,
      kind: item.kind,
    }))
    .digest('hex')
}

async function generate(item, manifest, key) {
  const response = await fetch('https://api.xiaomimimo.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      'api-key': key,
      'Content-Type': 'application/json',
    },
    signal: AbortSignal.timeout(45_000),
    body: JSON.stringify({
      model: manifest.model,
      messages: [
        { role: 'user', content: manifest.voicePrompt },
        { role: 'assistant', content: item.text },
      ],
      audio: {
        format: manifest.output.format,
      },
    }),
  })
  if (!response.ok) throw new Error(`MiMo 请求失败 ${response.status}：${item.id}`)
  const payload = await response.json()
  const audio = payload?.choices?.[0]?.message?.audio?.data
  if (!audio) throw new Error(`MiMo 未返回音频：${item.id}`)
  const wav = Buffer.from(audio, 'base64')
  if (wav.length < 44 || wav.toString('ascii', 0, 4) !== 'RIFF' || wav.toString('ascii', 8, 12) !== 'WAVE') {
    throw new Error(`MiMo 未返回有效 WAV：${item.id}`)
  }
  return wav
}

export async function generateAudio({ dryRun = false, request = generate } = {}) {
  const manifest = await readJson(manifestPath)
  let lock = {}
  try { lock = await readJson(lockPath) } catch {}
  let key
  let generated = 0
  let reused = 0

  for (const item of manifest.items) {
    const hash = sourceHash(item, manifest)
    const file = resolve(root, outputPath, `${item.id}.wav`)
    if (lock[item.id] === hash) {
      try {
        await readFile(file)
        reused += 1
        continue
      } catch {}
    }
    if (dryRun) {
      console.log(`待生成 ${item.id}.wav`)
      continue
    }
    key ??= await apiKey()
    const buffer = await request(item, manifest, key)
    await mkdir(resolve(root, outputPath), { recursive: true })
    await writeFile(`${file}.tmp`, buffer)
    await rename(`${file}.tmp`, file)
    lock[item.id] = hash
    await writeFile(resolve(root, `${lockPath}.tmp`), `${JSON.stringify(lock, null, 2)}\n`)
    await rename(resolve(root, `${lockPath}.tmp`), resolve(root, lockPath))
    generated += 1
  }
  if (!dryRun) {
    console.log(`完成：新生成 ${generated} 条，沿用 ${reused} 条，共 ${manifest.items.length} 条。`)
  }
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  await generateAudio({ dryRun: process.argv.includes('--dry-run') })
}
