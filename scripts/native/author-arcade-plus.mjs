import { readFile, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const dataRoot = resolve(root, 'content-src/data')

const read = async name => JSON.parse(await readFile(resolve(dataRoot, name), 'utf8'))
const write = async (name, value) => {
  await writeFile(resolve(dataRoot, name), `${JSON.stringify(value, null, 2)}\n`)
}

const rotate = (items, amount) => {
  if (!items.length) return items
  const offset = ((amount % items.length) + items.length) % items.length
  return [...items.slice(offset), ...items.slice(0, offset)]
}

const unique = items => [...new Set(items)]
const appendOnce = (text, addition) => String(text || '').includes(addition) ? String(text || '') : `${String(text || '')} ${addition}`.trim()
const cleanCopy = text => {
  const parts = String(text || '')
    .split(/(?<=[。！？])/u)
    .map(part => part.trim())
    .filter(Boolean)
  return unique(parts).join('')
}

function cleanRepeatedCopy(value) {
  if (Array.isArray(value)) {
    value.forEach(cleanRepeatedCopy)
    return
  }
  if (!value || typeof value !== 'object') return
  for (const [key, child] of Object.entries(value)) {
    if ((key === 'hint' || key === 'explanation') && typeof child === 'string') {
      value[key] = cleanCopy(child)
    } else {
      cleanRepeatedCopy(child)
    }
  }
}

function expandRhythmNotes(chart, chartIndex) {
  chart.schemaVersion = 2
  const bpm = Math.max(45, Number(chart.bpm) || 90)
  const barsPerPattern = 4
  const beatsPerBar = Math.max(1, Number(chart.beatsPerBar) || 4)
  const targetSeconds = chart.band === 'easy' ? 60 : chart.band === 'normal' ? 68 : 76
  const targetBeats = Math.ceil((targetSeconds * bpm / 60) / beatsPerBar) * beatsPerBar
  const totalBeats = Math.max(Number(chart.totalBeats) || 0, targetBeats)
  const notes = Array.isArray(chart.notes)
    ? chart.notes.filter(item => Array.isArray(item) && item.length === 3).map(item => [Number(item[0]), Number(item[1]), Number(item[2])])
    : []
  const laneEnd = [0, 0, 0, 0]
  for (const [beat, lane, hold] of notes) {
    laneEnd[lane] = Math.max(laneEnd[lane], beat + hold)
  }
  const keyed = new Set(notes.map(([beat, lane]) => `${beat}:${lane}`))
  const patterns = [
    [[0, 0, 0], [1, 1, 0], [2, 2, 0], [3, 3, 0]],
    [[0, 0, 0], [0.5, 1, 0], [1, 2, 0], [1.5, 3, 0], [2, 2, 0], [2.5, 1, 0], [3, 0, 0], [3.5, 2, 0]],
    [[0, 1, 0], [1, 3, 0], [2, 0, 0], [3, 2, 0], [3.5, 3, 0]],
    [[0, 0, 0], [0, 3, 0], [1, 1, 0], [2, 2, 0], [3, 1, 0], [3, 2, 0]],
    [[0, 2, 0], [0.5, 0, 0], [1, 3, 0], [1.5, 1, 0], [2, 0, 0], [2.5, 2, 0], [3, 3, 0], [3.5, 1, 0]],
  ]
  let barStart = Math.max(8, Math.ceil((Math.max(0, ...notes.map(([beat, , hold]) => beat + hold)) + 1) / beatsPerBar) * beatsPerBar)
  let generatedBar = 0
  while (barStart < totalBeats - 2) {
    const pattern = patterns[(chartIndex + generatedBar) % patterns.length]
    const laneShift = (chartIndex + generatedBar) % 4
    for (const [offsetBeat, rawLane, hold] of pattern) {
      const beat = barStart + offsetBeat
      const lane = (rawLane + laneShift) % 4
      if (beat >= totalBeats - 1 || beat < laneEnd[lane] + 0.22) continue
      const key = `${beat}:${lane}`
      if (keyed.has(key)) continue
      keyed.add(key)
      notes.push([beat, lane, hold])
      laneEnd[lane] = beat + hold
    }
    barStart += beatsPerBar
    generatedBar += 1
  }
  notes.sort((first, second) => first[0] - second[0] || first[1] - second[1])
  const lastRegularBeat = notes.length ? notes[notes.length - 1][0] : 0
  const holdNotes = notes.filter(note => note[2] > 0)
  const alreadyFinalized = holdNotes.length === 1 && notes[notes.length - 1][2] > 0
  if (!alreadyFinalized) {
    for (const note of notes) {
      if (note[2] > 0 && note[0] + note[2] < lastRegularBeat - 0.01) note[2] = 0
    }
    const finalBeat = Math.max(lastRegularBeat + 1, totalBeats - 2)
    let finalLane = (chartIndex + 2) % 4
    for (let attempt = 0; attempt < 4; attempt += 1) {
      const lane = (finalLane + attempt) % 4
      const conflict = notes.some(([beat, noteLane, hold]) => noteLane === lane && (beat >= finalBeat - 0.25 || beat + hold >= finalBeat))
      if (!conflict) {
        finalLane = lane
        break
      }
    }
    notes.push([finalBeat, finalLane, 1])
    notes.sort((first, second) => first[0] - second[0] || first[1] - second[1])
  }
  chart.notes = notes
  chart.solution = notes.map((_, index) => index)
  chart.totalBeats = Math.max(totalBeats, notes[notes.length - 1][0] + 4)
  chart.inputOffset = Number(chart.inputOffset) || 0
  chart.songSeed = chartIndex * 31 + (Number(chart.levelNumber) || 1) * 17 + Math.round(bpm)
  chart.arrangement = {
    introBars: 2,
    grooveBars: 8,
    breakBars: 2,
    finaleBars: 4,
  }
  chart.hint = appendOnce(chart.hint, '长谱分成四段，先把每段的重复节拍听清楚。')
  chart.explanation = appendOnce(chart.explanation, '后半段会加入长按和半拍变化，音频时间与纸条位置使用同一个时钟。')
}

function expandBreakoutRows(level, levelIndex) {
  const columns = Number(level.columns) || 9
  const targetRows = level.band === 'easy' ? 5 : level.band === 'normal' ? 6 : 7
  const original = Array.isArray(level.rows) ? level.rows.map(String) : []
  const paletteKeys = Object.keys(level.palette || {})
  if (!paletteKeys.length) return
  const sourceRows = original.length ? original : ['.'.repeat(columns)]
  while (level.rows.length < targetRows) {
    const source = sourceRows[(level.rows.length + levelIndex) % sourceRows.length]
    const shift = ((level.rows.length * 2 + levelIndex) % columns)
    const rotated = source.slice(shift) + source.slice(0, shift)
    const spacer = level.rows.length % 2 === 0 ? '.' : paletteKeys[(levelIndex + level.rows.length) % paletteKeys.length]
    level.rows.push(rotated.replace(/.$/, spacer))
  }
  level.rows = level.rows.slice(0, targetRows)
  const minBricks = level.band === 'easy' ? 28 : level.band === 'normal' ? 34 : 40
  const countBricks = () => level.rows.reduce((sum, row) => sum + row.replaceAll('.', '').length, 0)
  let fillCursor = 0
  while (countBricks() < minBricks) {
    const rowIndex = (fillCursor + 1) % level.rows.length
    const column = (fillCursor + levelIndex * 2 + rowIndex * 3) % columns
    const row = level.rows[rowIndex]
    if (row[column] === '.') {
      const replacement = paletteKeys[(fillCursor + rowIndex) % paletteKeys.length]
      level.rows[rowIndex] = `${row.slice(0, column)}${replacement}${row.slice(column + 1)}`
    }
    fillCursor += 1
    if (fillCursor > columns * level.rows.length * 2) break
  }
  level.movingRows = level.band === 'easy'
    ? []
    : [
        { row: 2, amplitude: level.band === 'challenge' ? 0.022 : 0.014, period: 4.2 + levelIndex * 0.08, phase: levelIndex * 0.37 },
        ...(level.band === 'challenge' ? [{ row: 4, amplitude: 0.018, period: 3.6, phase: 1.1 }] : []),
      ]
  level.powerups = unique([...(level.powerups || []), 'multiball', 'laser'])
  level.powerupChance = Math.max(0.18, Math.min(0.3, Number(level.powerupChance) || 0.16))
  if (level.band !== 'easy' && !(level.armor || []).length) {
    level.armor = [paletteKeys[paletteKeys.length - 1]]
  }
  level.hint = appendOnce(level.hint, '道具里有多球和激光，先守住挡板再扩大战果。')
  level.explanation = appendOnce(level.explanation, '中后段会出现横向移动砖组，反弹角度要跟着砖墙一起调整。')
}

function expandBubbleLevel(level, levelIndex) {
  const columns = Number(level.columns) || 8
  const targetRows = level.band === 'easy' ? 5 : level.band === 'normal' ? 6 : 7
  const letters = ['C', 'S', 'M', 'K', 'P']
  const assignNeighbors = (row, column) => {
    const result = [[column - 1, row], [column + 1, row]]
    if (row % 2 === 0) {
      result.push([column - 1, row - 1], [column, row - 1], [column - 1, row + 1], [column, row + 1])
    } else {
      result.push([column, row - 1], [column + 1, row - 1], [column, row + 1], [column + 1, row + 1])
    }
    return result.filter(([col, rowIndex]) => {
      if (rowIndex < 0 || rowIndex >= targetRows) return false
      const count = rowIndex % 2 === 0 ? columns : columns - 1
      return col >= 0 && col < count
    })
  }
  const board = new Map()
  const key = (row, column) => `${row}:${column}`
  const componentSize = (startKey, color) => {
    const queue = [startKey]
    const seen = new Set()
    while (queue.length) {
      const current = queue.pop()
      if (seen.has(current)) continue
      if (board.get(current) !== color) continue
      seen.add(current)
      const [row, column] = current.split(':').map(Number)
      for (const [col, rowIndex] of assignNeighbors(row, column)) {
        const candidate = key(rowIndex, col)
        if (board.get(candidate) === color) queue.push(candidate)
      }
    }
    return seen.size
  }
  for (let row = 0; row < targetRows; row += 1) {
    const count = row % 2 === 0 ? columns : columns - 1
    for (let column = 0; column < count; column += 1) {
      const currentKey = key(row, column)
      let chosen = letters[(column * 2 + row + levelIndex) % letters.length]
      let bestSize = Number.MAX_SAFE_INTEGER
      for (let step = 0; step < letters.length; step += 1) {
        const color = letters[(column + row + levelIndex + step) % letters.length]
        board.set(currentKey, color)
        const size = componentSize(currentKey, color)
        if (size < bestSize) {
          bestSize = size
          chosen = color
        }
        if (size < 3) break
      }
      board.set(currentKey, chosen)
    }
  }
  const rows = []
  for (let row = 0; row < targetRows; row += 1) {
    const count = row % 2 === 0 ? columns : columns - 1
    let text = ''
    for (let column = 0; column < count; column += 1) text += board.get(key(row, column))
    rows.push(text)
  }
  level.rows = rows
  level.maxRows = Math.min(12, Math.max(10, rows.length + 5))
  level.pressureEvery = level.band === 'easy' ? 8 : level.band === 'normal' ? 7 : 6
  level.pressureColors = rotate(letters, levelIndex % letters.length).slice(0, 4)
  const oldMoves = Math.max(3, Number(level.moves) || 3)
  level.moves = Math.max(oldMoves, level.band === 'easy' ? 10 : level.band === 'normal' ? 14 : 18)
  const queue = Array.isArray(level.queue) ? level.queue.map(String) : []
  const cycle = ['coral', 'sun', 'mint', 'sky', 'plum']
  while (queue.length < level.moves + 1) {
    queue.push(cycle[(queue.length + levelIndex) % cycle.length])
  }
  level.queue = queue
  level.hint = String(level.hint || '')
    .replaceAll('顶棚会按发射次数下压，先清掉靠近发射台的一层。', '')
    .replaceAll('顶棚每隔几发就会下降一排。', '')
  level.explanation = String(level.explanation || '')
    .replaceAll('顶棚每隔几发就会下降一排。', '')
    .replaceAll('新关卡的泡泡更多，新关卡的泡泡更多，', '新关卡的泡泡更多，')
  level.hint = appendOnce(level.hint, '顶棚会按发射次数成对下压，先清掉靠近发射台的一层。')
  level.explanation = appendOnce(level.explanation, '新关卡的泡泡更多，顶棚每隔几发就会下降两排。')
}

function expandPinballTable(table, tableIndex) {
  table.slingshots = [
    { x: 0.34, y: 0.675, radius: 0.031, points: 60 + tableIndex * 2 },
    { x: 0.66, y: 0.675, radius: 0.031, points: 60 + tableIndex * 2 },
  ]
  table.spinners = table.band === 'easy'
    ? [{ x: 0.50, y: 0.315, radius: 0.018, points: 35 }]
    : [
        { x: 0.43, y: 0.320, radius: 0.018, points: 45 },
        { x: 0.57, y: 0.285, radius: 0.018, points: 45 },
      ]
  table.saucers = [{
    x: 0.50,
    y: 0.230,
    radius: table.band === 'easy' ? 0.026 : 0.028,
    points: table.band === 'easy' ? 120 : 150,
    hitsRequired: table.band === 'challenge' ? 1 : 2,
  }]
  table.kickback = { charges: table.band === 'challenge' ? 2 : 1 }
  table.parScore = Math.max(Number(table.parScore) || 600, table.band === 'easy' ? 900 : 1200)
  table.hint = appendOnce(table.hint, '绿色弹弓和蓝色转盘都会补分，星盘还会补一颗保护球。')
  table.explanation = appendOnce(table.explanation, '新台面加入弹弓、转盘、落球回弹和星盘，点亮目标灯前先熟悉它们的位置。')
}

function expandAirHockeyArena(arena, arenaIndex, practiceIndex, classicIndex) {
  if (arena.mode === 'practice') {
    const drills = ['angles', 'targets', 'goalkeeper', 'rebound']
    arena.drill = drills[practiceIndex % drills.length]
    arena.servePatterns = [
      { x: 0.50, y: 0.50, dirX: -1.0, dirY: 0.18, speed: Number(arena.puckSpeed) || 0.6 },
      { x: 0.58, y: 0.42, dirX: -0.92, dirY: 0.38, speed: (Number(arena.puckSpeed) || 0.6) * 0.92 },
      { x: 0.46, y: 0.60, dirX: -0.96, dirY: -0.28, speed: (Number(arena.puckSpeed) || 0.6) * 1.04 },
    ]
    if (arena.drill === 'rebound' || arena.drill === 'goalkeeper') {
      arena.targets = arena.targets.map((target, index) => ({
        ...target,
        requiresBounce: index % 2 === 0 ? 1 : 2,
        label: `${String(target.label || '星门').replace(/·(二次反弹|反弹)$/, '')}${index % 2 === 0 ? '·反弹' : '·二次反弹'}`,
      }))
    }
    arena.hint = appendOnce(arena.hint, '发球机会按固定顺序变化，先判断来球方向再做动作。')
  } else {
    arena.matchRule = classicIndex < 2 ? 'first' : classicIndex < 4 ? 'timed' : 'golden'
    arena.hint = appendOnce(arena.hint, arena.matchRule === 'golden' ? '平局会进入金球加时。' : arena.matchRule === 'timed' ? '时间结束按比分判定。' : '先到目标分获胜。')
  }
}

const rhythm = await read('rhythm.json')
rhythm.schemaVersion = 2
rhythm.charts.forEach(expandRhythmNotes)
rhythm.inputCalibration = { defaultMs: 0, rangeMs: 120, stepMs: 5 }
cleanRepeatedCopy(rhythm)
await write('rhythm.json', rhythm)

const breakout = await read('breakout.json')
breakout.schemaVersion = 2
breakout.levels.forEach(expandBreakoutRows)
cleanRepeatedCopy(breakout)
await write('breakout.json', breakout)

const bubble = await read('bubble.json')
bubble.schemaVersion = 2
bubble.levels.forEach(expandBubbleLevel)
cleanRepeatedCopy(bubble)
await write('bubble.json', bubble)

const pinball = await read('pinball.json')
pinball.schemaVersion = 2
pinball.tables.forEach(expandPinballTable)
cleanRepeatedCopy(pinball)
await write('pinball.json', pinball)

const airHockey = await read('air_hockey.json')
airHockey.schemaVersion = 2
let practiceIndex = 0
let classicIndex = 0
airHockey.arenas.forEach(arena => {
  const currentPractice = arena.mode === 'practice' ? practiceIndex++ : -1
  const currentClassic = arena.mode === 'classic' ? classicIndex++ : -1
  expandAirHockeyArena(arena, 0, currentPractice, currentClassic)
})
cleanRepeatedCopy(airHockey)
await write('air_hockey.json', airHockey)

console.log('Arcade content expanded: rhythm, breakout, bubble, pinball, air hockey.')
