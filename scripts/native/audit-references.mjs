import { readFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const matrixPath = resolve(root, 'content-src/research/reference-matrix.json')
const gamesPath = resolve(root, 'content-src/data/games.json')
const targetIds = [
  'tank', 'sokoban', 'circuit', 'pinball', 'breakout', 'air_hockey', 'rhythm',
  'bubble', 'garbage_sort', 'kitchen', 'shop', 'tangram', 'spot', 'maze',
  'slide_puzzle', 'pixel_art', 'pipes', 'robot', 'sentence_train', 'fruit_slice', 'trivia',
  'gold_hook', 'match3', 'tetris', 'snake', 'mole', 'merge2048', 'shooter', 'runner', 'link', 'jump', 'rope_candy', 'water_bath', 'garden_guard',
  'elemental_grotto', 'bumper_bay', 'reef_grow', 'spin_dojo', 'orbit_race', 'one_door', 'brawl_box', 'cloud_slalom', 'turkey_sprint', 'egg_escape',
]

const matrix = JSON.parse(await readFile(matrixPath, 'utf8'))
const games = JSON.parse(await readFile(gamesPath, 'utf8'))
const gameIds = new Set(games.map((game) => String(game.id)))
const errors = []

if (Number(matrix.schemaVersion) !== 1) errors.push('reference-matrix schemaVersion 必须是 1')
for (const id of targetIds) {
  if (!gameIds.has(id)) errors.push(`games.json 缺少近期新增游戏：${id}`)
  const entry = matrix.games?.[id]
  if (!entry) {
    errors.push(`${id}: 缺少开源参考记录`)
    continue
  }
  if (!Array.isArray(entry.references) || entry.references.length === 0) {
    errors.push(`${id}: 至少需要一个开源参考`)
    continue
  }
  for (const [index, reference] of entry.references.entries()) {
    if (!/^https:\/\//.test(String(reference.repo ?? ''))) {
      errors.push(`${id}: 第 ${index + 1} 个参考不是 https 仓库/资料`)
    }
    if (/wikipedia\.org/i.test(String(reference.repo ?? ''))) {
      errors.push(`${id}: 不能只引用 Wikipedia 概念页`)
    }
    if (String(reference.license ?? '').trim().length === 0) {
      errors.push(`${id}: 第 ${index + 1} 个参考缺少许可证`)
    }
    if (!Array.isArray(reference.systems) || reference.systems.length === 0) {
      errors.push(`${id}: 第 ${index + 1} 个参考没有说明采用的系统`)
    }
  }
  if (!Array.isArray(entry.localFiles) || entry.localFiles.length === 0) {
    errors.push(`${id}: 缺少本地实现文件映射`)
  }
  if (String(entry.copyPolicy ?? '').trim().length === 0) {
    errors.push(`${id}: 缺少代码与素材复用边界`)
  }
}

if (errors.length > 0) {
  console.error(`开源参考审计失败：${errors.length} 项`)
  for (const error of errors) console.error(`- ${error}`)
  process.exit(1)
}
console.log(`开源参考审计通过：${targetIds.length} 款近期新增游戏均有仓库、许可证、采用系统与本地映射。`)
