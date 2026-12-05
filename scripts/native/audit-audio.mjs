import { readFile, stat } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const manifest = JSON.parse(await readFile(resolve(root, 'content-src/data/audio.json'), 'utf8'))
const issues = []
let totalBytes = 0

for (const item of manifest.items) {
  const path = resolve(root, 'content-src/assets/audio', `${item.id}.wav`)
  try {
    const info = await stat(path)
    const bytes = await readFile(path)
    totalBytes += info.size
    if (bytes.subarray(0, 4).toString('ascii') !== 'RIFF' || bytes.subarray(8, 12).toString('ascii') !== 'WAVE') {
      issues.push(`${item.id}: 不是 WAV`)
      continue
    }
    const channels = bytes.readUInt16LE(22)
    const rate = bytes.readUInt32LE(24)
    const bits = bytes.readUInt16LE(34)
    if (channels !== manifest.output.channels || rate !== manifest.output.sampleRate || bits !== 16) {
      issues.push(`${item.id}: 格式 ${rate}Hz/${channels}声道/${bits}bit`)
    }
  } catch {
    issues.push(`${item.id}: 缺少文件`)
  }
}

if (issues.length) {
  console.error(`音频审计未通过（${issues.length} 项）：`)
  for (const issue of issues.slice(0, 20)) console.error(`- ${issue}`)
  process.exit(1)
}

console.log(`音频审计通过：${manifest.items.length} 条 WAV，未压缩源文件 ${(totalBytes / 1024 / 1024).toFixed(2)} MiB。`)
