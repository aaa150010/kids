import { createHash } from 'node:crypto'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const manifestPath = resolve(root, 'content-src/data/audio.json')
const lockPath = resolve(root, 'content-src/data/audio-lock.json')
const outputPath = resolve(root, 'content-src/assets/audio')
const localConfigPath = resolve(root, 'config/mimo.local.json')

async function readJson(path) {
  return JSON.parse(await readFile(path, 'utf8'))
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
    body: JSON.stringify({
      model: manifest.model,
      messages: [
        { role: 'user', content: manifest.voicePrompt },
        { role: 'assistant', content: item.text },
      ],
      audio: {
        voice: manifest.voicePrompt,
        format: manifest.output.format,
      },
      modalities: ['text', 'audio'],
    }),
  })
  if (!response.ok) {
    throw new Error(`MiMo 请求失败 ${response.status}: ${await response.text()}`)
  }
  const payload = await response.json()
  const audio = payload?.choices?.[0]?.message?.audio?.data
  if (!audio) throw new Error(`MiMo 未返回音频：${item.id}`)
  return Buffer.from(audio, 'base64')
}

const manifest = await readJson(manifestPath)
let lock = {}
try { lock = await readJson(lockPath) } catch {}
await mkdir(outputPath, { recursive: true })
const key = await apiKey()
let generated = 0

for (const item of manifest.items) {
  const hash = sourceHash(item, manifest)
  const file = resolve(outputPath, `${item.id}.wav`)
  if (lock[item.id] === hash) {
    try { await readFile(file); continue } catch {}
  }
  const buffer = await generate(item, manifest, key)
  await writeFile(file, buffer)
  lock[item.id] = hash
  generated += 1
  console.log(`生成 ${item.id}.wav`)
}

await writeFile(lockPath, `${JSON.stringify(lock, null, 2)}\n`)
console.log(`完成：新生成 ${generated} 条，共 ${manifest.items.length} 条。`)
