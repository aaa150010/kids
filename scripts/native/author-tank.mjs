import { writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const output = resolve(root, 'content-src/data/tank.json')
const width = 13
const height = 13
const base = { x: 6, y: 11 }

const bandInfo = {
  easy: { minAge: 6, waves: 3, perWave: 5, moveEvery: 0.64, fireEvery: 2.8 },
  normal: { minAge: 8, waves: 4, perWave: 6, moveEvery: 0.54, fireEvery: 2.25 },
  challenge: { minAge: 10, waves: 5, perWave: 7, moveEvery: 0.44, fireEvery: 1.8 },
}

const paths = [
  ['down', 'down', 'left', 'down', 'down', 'right', 'down', 'down', 'left', 'down', 'right', 'up', 'left', 'down', 'right', 'down'],
  ['down', 'right', 'down', 'down', 'left', 'down', 'right', 'down', 'left', 'down', 'up', 'right', 'down', 'left', 'down', 'right'],
  ['down', 'left', 'down', 'down', 'right', 'down', 'left', 'down', 'right', 'down', 'up', 'left', 'down', 'right', 'down', 'left'],
]

function blankLayout() {
  return Array.from({ length: height }, (_, y) =>
    Array.from({ length: width }, (_, x) =>
      x === 0 || y === 0 || x === width - 1 || y === height - 1 ? '#' : '.',
    ),
  )
}

function setTile(layout, x, y, tile) {
  if (x <= 0 || y <= 0 || x >= width - 1 || y >= height - 1) return
  if (x === base.x && y === base.y) return
  layout[y][x] = tile
}

function addBrickCluster(layout, x, y, variant) {
  const cells = [
    [0, 0], [1, 0], [0, 1],
    [1, 1], [2, 1], [1, 2],
    [0, 0], [1, 0], [2, 0], [0, 1], [2, 1],
  ]
  for (const [dx, dy] of cells) {
    if ((dx + dy + variant) % 4 === 0 && variant % 3 === 0) continue
    setTile(layout, x + dx, y + dy, 'B')
  }
}

function makeLayout(index) {
  const layout = blankLayout()
  addBrickCluster(layout, 2, 3 + (index % 2), index)
  addBrickCluster(layout, 9, 3 + ((index + 1) % 2), index + 1)
  addBrickCluster(layout, 2, 7, index + 2)
  addBrickCluster(layout, 9, 7, index + 3)
  setTile(layout, 5, 11, 'B')
  setTile(layout, 7, 11, 'B')
  setTile(layout, 5, 10, 'B')
  setTile(layout, 7, 10, 'B')
  setTile(layout, 6, 10, index % 3 === 0 ? 'G' : '.')

  for (let y = 2; y < height - 2; y += 1) {
    setTile(layout, 6, y, y % 4 === 0 ? 'W' : '.')
  }
  setTile(layout, 4, 5, 'S')
  setTile(layout, 8, 5, 'S')
  setTile(layout, 4, 8, index % 2 === 0 ? 'S' : 'W')
  setTile(layout, 8, 8, index % 2 === 0 ? 'W' : 'S')
  for (const x of [3, 9]) {
    setTile(layout, x, 2, 'G')
    setTile(layout, x, 3, 'G')
  }
  return layout.map((row) => row.join(''))
}

function makeWaves(band, index, mode) {
  const info = bandInfo[band]
  const waveCount = info.waves + (mode === 'classic' ? 1 : 0)
  const spawnXs = [2, 4, 8, 10]
  const waves = []
  for (let wave = 0; wave < waveCount; wave += 1) {
    const enemies = []
    const count = info.perWave + (mode === 'classic' ? 1 : 0)
    for (let enemy = 0; enemy < count; enemy += 1) {
      const x = spawnXs[(wave + enemy + index) % spawnXs.length]
      enemies.push({
        x,
        y: 1,
        dir: 'down',
        path: paths[(wave + enemy + index) % paths.length],
        delay: Number((wave * 2.4 + enemy * 0.9).toFixed(1)),
        moveEvery: Number((info.moveEvery + ((enemy + index) % 3) * 0.05).toFixed(2)),
        fireEvery: Number((info.fireEvery + ((wave + enemy) % 4) * 0.2).toFixed(2)),
        firePhase: Number((1.0 + enemy * 0.28).toFixed(2)),
        hp: band === 'challenge' && enemy % 4 === 3 ? 3 : band === 'normal' && enemy % 5 === 4 ? 2 : 1,
        kind: enemy % 7 === 6 ? 'armored' : enemy % 5 === 4 ? 'guard' : enemy % 4 === 2 ? 'runner' : 'scout',
      })
    }
    waves.push({ enemies })
  }
  return waves
}

const titles = [
  '守住小基地', '砖墙练习', '河岸巡逻', '交叉火力', '中心花园', '双路来车',
  '钢墙回廊', '第一场夜战', '绕开小河', '补给星徽', '左右夹击', '砖阵缺口',
  '中央长街', '两座岗亭', '连续波次', '护住老家', '钢墙迷宫', '水渠防线',
  '快速敌车', '最后三道门', '星徽突击', '四面回声', '基地保卫战', '最后一辆敌车',
]
const classicTitles = [
  '并排出发', '两路守家', '河与钢墙', '左右补给', '双重夹击', '一起回家',
]

const levels = []
for (let index = 0; index < 24; index += 1) {
  const band = index < 8 ? 'easy' : index < 16 ? 'normal' : 'challenge'
  const info = bandInfo[band]
  const layout = makeLayout(index)
  levels.push({
    id: `tank-a${String(index + 1).padStart(2, '0')}`,
    schemaVersion: 2,
    mode: 'adventure',
    band,
    minAge: info.minAge,
    title: titles[index],
    width,
    height,
    layout,
    base,
    starts: [{ x: 3, y: 10, dir: 'right' }],
    waves: makeWaves(band, index, 'adventure'),
    goals: [],
    targets: [],
    gates: [],
    movers: [],
    emitters: [],
    pickups: [
      { id: `a${String(index + 1).padStart(2, '0')}-s1`, x: 1, y: 9, kind: 'star' },
      { id: `a${String(index + 1).padStart(2, '0')}-s2`, x: 2, y: 9, kind: index % 3 === 0 ? 'shield' : 'star' },
    ],
    checkpoints: [],
    parShots: 0,
    hint: '先打掉挡路的砖墙，守住下方基地，再逐个击退固定路线的敌车。',
    explanation: '敌车会按作者写好的路线和开火节拍前进，不会读取玩家的位置；护住基地并清空全部波次就过关。',
  })
}

for (let index = 0; index < 6; index += 1) {
  const band = index < 2 ? 'easy' : index < 4 ? 'normal' : 'challenge'
  const info = bandInfo[band]
  const layout = makeLayout(index + 24)
  levels.push({
    id: `tank-c${String(index + 1).padStart(2, '0')}`,
    schemaVersion: 2,
    mode: 'classic',
    band,
    minAge: info.minAge,
    title: classicTitles[index],
    width,
    height,
    layout,
    base,
    starts: [
      { x: 3, y: 10, dir: 'right' },
      { x: 9, y: 10, dir: 'left' },
    ],
    waves: makeWaves(band, index + 24, 'classic'),
    goals: [],
    targets: [],
    gates: [],
    movers: [],
    emitters: [],
    pickups: [
      { id: `c${String(index + 1).padStart(2, '0')}-s1`, x: 1, y: 9, kind: 'star' },
      { id: `c${String(index + 1).padStart(2, '0')}-s2`, x: 2, y: 9, kind: 'star' },
      { id: `c${String(index + 1).padStart(2, '0')}-s3`, x: 6, y: 9, kind: 'shield' },
    ],
    checkpoints: [],
    parShots: 0,
    hint: '两位小卫士共享基地和波次，可分头守住左右通道，也可以一起清掉中央敌车。',
    explanation: '合作关使用同一基地和固定敌车波次，没有隐藏 AI；打光所有波次且基地仍在就一起过关。',
  })
}

for (const [index, level] of levels.entries()) {
  level.levelNumber = index + 1
}

const payload = { schemaVersion: 2, levels }
await writeFile(output, `${JSON.stringify(payload, null, 2)}\n`)
console.log(`已生成 ${levels.length} 个坦克基地防守关：${output}`)
