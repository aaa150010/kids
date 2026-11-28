import { readFile, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const contentPath = resolve(root, 'content-src/data/sokoban.json')
const VERSION = 2
const DIRECTIONS = {
  up: [0, -1],
  right: [1, 0],
  down: [0, 1],
  left: [-1, 0],
}
const COOP_SOURCES = [
  'sokoban-13',
  'sokoban-14',
  'sokoban-15',
  'sokoban-16',
  'sokoban-21',
  'sokoban-22',
  'sokoban-23',
  'sokoban-24',
  'sokoban-25',
  'sokoban-26',
  'sokoban-27',
  'sokoban-28',
]

const content = JSON.parse(await readFile(contentPath, 'utf8'))
if (!Array.isArray(content.levels) || content.levels.length !== 48) {
  throw new Error('sokoban.json 必须包含 48 关')
}

const byId = new Map(content.levels.map((level) => [level.id, level]))
const coopLevels = content.levels.filter((level) => level.coop === true)
if (coopLevels.length !== COOP_SOURCES.length) {
  throw new Error(`协作关卡数量应为 ${COOP_SOURCES.length}，实际 ${coopLevels.length}`)
}

function key(x, y) {
  return `${x},${y}`
}

function sortedBoxes(boxes) {
  return boxes
    .map(([x, y]) => [x, y])
    .sort((first, second) => first[1] - second[1] || first[0] - second[0])
}

function solveTwoWorkers(level, firstWorker, secondWorker) {
  const width = level.width
  const height = level.height
  const walls = new Set(level.walls.map((wall) => key(wall.x, wall.y)))
  const goals = new Set(level.goals.map((goal) => key(goal.x, goal.y)))
  const initialBoxes = sortedBoxes(level.boxes.map((box) => [box.x, box.y]))
  const complete = (boxes) => boxes.every(([x, y]) => goals.has(key(x, y)))
  const stateKey = (state) =>
    `${state.workers[0].join(',')}|${state.workers[1].join(',')}|` +
    `${state.boxes.map((box) => box.join(',')).sort().join(';')}|${state.turn}`
  const start = {
    workers: [firstWorker, secondWorker],
    boxes: initialBoxes,
    turn: 0,
    pushes: new Set(),
    previous: null,
    direction: '',
    seat: 0,
  }
  const queue = [start]
  const seen = new Set([stateKey(start)])
  let cursor = 0
  while (cursor < queue.length && queue.length <= 500_000) {
    const state = queue[cursor]
    cursor += 1
    for (const [direction, [dx, dy]] of Object.entries(DIRECTIONS)) {
      const seat = state.turn
      const worker = state.workers[seat]
      const nextWorker = [worker[0] + dx, worker[1] + dy]
      const nextKey = key(nextWorker[0], nextWorker[1])
      if (
        nextWorker[0] < 0 ||
        nextWorker[1] < 0 ||
        nextWorker[0] >= width ||
        nextWorker[1] >= height ||
        walls.has(nextKey)
      ) {
        continue
      }
      if (state.workers.some((workerValue, index) => index !== seat && workerValue[0] === nextWorker[0] && workerValue[1] === nextWorker[1])) {
        continue
      }
      const boxIndex = state.boxes.findIndex(([x, y]) => x === nextWorker[0] && y === nextWorker[1])
      let boxes = state.boxes
      let pushes = state.pushes
      if (boxIndex >= 0) {
        const box = state.boxes[boxIndex]
        const nextBox = [box[0] + dx, box[1] + dy]
        const nextBoxKey = key(nextBox[0], nextBox[1])
        if (
          nextBox[0] < 0 ||
          nextBox[1] < 0 ||
          nextBox[0] >= width ||
          nextBox[1] >= height ||
          walls.has(nextBoxKey) ||
          state.boxes.some(([x, y]) => x === nextBox[0] && y === nextBox[1])
        ) {
          continue
        }
        if (state.workers.some((workerValue, index) => index !== seat && workerValue[0] === nextBox[0] && workerValue[1] === nextBox[1])) {
          continue
        }
        boxes = sortedBoxes(state.boxes.map((entry, index) => (index === boxIndex ? nextBox : entry)))
        pushes = new Set([...state.pushes, seat])
      }
      const workers = state.workers.map((entry, index) => (index === seat ? nextWorker : entry))
      const next = {
        workers,
        boxes,
        turn: 1 - seat,
        pushes,
        previous: state,
        direction,
        seat,
      }
      const signature = stateKey(next)
      if (seen.has(signature)) {
        continue
      }
      seen.add(signature)
      queue.push(next)
      if (complete(boxes) && pushes.size === 2) {
        const solution = []
        let current = next
        while (current.previous != null) {
          solution.push({ seat: current.seat, direction: current.direction })
          current = current.previous
        }
        return solution.reverse()
      }
    }
  }
  return null
}

function solveLevel(level) {
  const initialBoxes = level.boxes.map((box) => [box.x, box.y])
  const free = []
  for (let y = 0; y < level.height; y += 1) {
    for (let x = 0; x < level.width; x += 1) {
      if (
        !level.walls.some((wall) => wall.x === x && wall.y === y) &&
        !initialBoxes.some((box) => box[0] === x && box[1] === y)
      ) {
        free.push([x, y])
      }
    }
  }
  let best = null
  const first = [Number(level.player.x), Number(level.player.y)]
  for (const second of free) {
    if (first[0] === second[0] && first[1] === second[1]) {
      continue
    }
    const solution = solveTwoWorkers(level, first, second)
    if (solution != null && (best == null || solution.length < best.solution.length)) {
      best = { first, second, solution }
    }
  }
  return best
}

function pointTuple(point) {
  return [Number(point.x), Number(point.y)]
}

function pointObject([x, y]) {
  return { x, y }
}

function simulate(level) {
  const width = level.width
  const height = level.height
  const walls = new Set(level.walls.map((wall) => key(wall.x, wall.y)))
  const goals = new Set(level.goals.map((goal) => key(goal.x, goal.y)))
  const workers = level.workers
    ? level.workers.map(pointTuple)
    : [pointTuple(level.player)]
  const boxes = sortedBoxes(level.boxes.map(pointTuple))
  const coop = level.coop === true
  let turn = Array.isArray(level.turnOrder) && level.turnOrder.length > 0 ? Number(level.turnOrder[0]) : 0
  for (const rawStep of level.solution) {
    const step =
      typeof rawStep === 'string'
        ? { seat: turn, direction: rawStep }
        : { seat: Number(rawStep.seat), direction: String(rawStep.direction) }
    if (!Object.hasOwn(DIRECTIONS, step.direction)) {
      throw new Error(`${level.id} 的作者解方向非法`)
    }
    if (!Number.isInteger(step.seat) || step.seat < 0 || step.seat >= workers.length) {
      throw new Error(`${level.id} 的作者解座位非法`)
    }
    if (coop && step.seat !== turn) {
      throw new Error(`${level.id} 的作者解没有按顺序换手`)
    }
    const [dx, dy] = DIRECTIONS[step.direction]
    const worker = workers[step.seat]
    const nextWorker = [worker[0] + dx, worker[1] + dy]
    const nextKey = key(nextWorker[0], nextWorker[1])
    if (
      nextWorker[0] < 0 ||
      nextWorker[1] < 0 ||
      nextWorker[0] >= width ||
      nextWorker[1] >= height ||
      walls.has(nextKey)
    ) {
      throw new Error(`${level.id} 的作者解撞墙`)
    }
    if (workers.some((workerValue, index) => index !== step.seat && workerValue[0] === nextWorker[0] && workerValue[1] === nextWorker[1])) {
      throw new Error(`${level.id} 的作者解让两位工人重叠`)
    }
    const boxIndex = boxes.findIndex(([x, y]) => x === nextWorker[0] && y === nextWorker[1])
    if (boxIndex >= 0) {
      const box = boxes[boxIndex]
      const nextBox = [box[0] + dx, box[1] + dy]
      const nextBoxKey = key(nextBox[0], nextBox[1])
      if (
        nextBox[0] < 0 ||
        nextBox[1] < 0 ||
        nextBox[0] >= width ||
        nextBox[1] >= height ||
        walls.has(nextBoxKey) ||
        boxes.some(([x, y]) => x === nextBox[0] && y === nextBox[1])
      ) {
        throw new Error(`${level.id} 的作者解无法推动木箱`)
      }
      if (workers.some((workerValue, index) => index !== step.seat && workerValue[0] === nextBox[0] && workerValue[1] === nextBox[1])) {
        throw new Error(`${level.id} 的作者解让木箱撞到另一位工人`)
      }
      boxes[boxIndex] = nextBox
    }
    workers[step.seat] = nextWorker
    turn = coop ? 1 - step.seat : 0
  }
  if (!boxes.every(([x, y]) => goals.has(key(x, y)))) {
    throw new Error(`${level.id} 的作者解没有把全部木箱送回目标`)
  }
}

function buildCoopLevel(target, sourceId, index) {
  if (!sourceId) {
    throw new Error(`${target.id} 没有指定协作来源关卡`)
  }
  const source = byId.get(sourceId)
  if (!source) {
    throw new Error(`找不到协作来源关卡 ${sourceId}`)
  }
  const solved = solveLevel(source)
  if (solved == null) {
    throw new Error(`${target.id} 找不到两位整理员都参与推箱的作者解`)
  }
  const solutionText = solved.solution
    .slice(0, 4)
    .map((step) => `第 ${step.seat + 1} 位向${step.direction}`)
    .join('，')
  return {
    ...target,
    width: source.width,
    height: source.height,
    walls: structuredClone(source.walls),
    goals: structuredClone(source.goals),
    boxes: structuredClone(source.boxes),
    player: pointObject(solved.first),
    workers: [pointObject(solved.first), pointObject(solved.second)],
    parMoves: solved.solution.length,
    solution: solved.solution,
    coop: true,
    turnOrder: [0, 1],
    hint: `两位整理员各有自己的位置。先看 ${solutionText}；每次换手只移动当前这一位。`,
    narration: `协作第 ${index + 1} 间仓库。两位整理员各有站位，共同把 ${source.boxes.length} 只木箱送回圆点。`,
    explanation: `这里不是轮流操作同一辆小车：两位整理员的位置分别保存。先让一位绕到箱子背后，再让另一位补位；走错时撤销会把两边位置一起退回。`,
  }
}

const coopByIndex = content.levels
  .map((level, index) => ({ level, index }))
  .filter(({ level }) => level.coop === true)
for (let index = 0; index < coopByIndex.length; index += 1) {
  const { level, index: contentIndex } = coopByIndex[index]
  content.levels[contentIndex] = buildCoopLevel(level, COOP_SOURCES[index], index)
}

content.version = VERSION
const ids = new Set()
let soloCount = 0
let coopCount = 0
const bands = { easy: 0, normal: 0, challenge: 0 }
for (const level of content.levels) {
  if (ids.has(level.id)) {
    throw new Error(`关卡 ID 重复：${level.id}`)
  }
  ids.add(level.id)
  if (level.coop === true) {
    coopCount += 1
  } else {
    soloCount += 1
    bands[level.band] = (bands[level.band] || 0) + 1
  }
  if (Number(level.parMoves) !== level.solution.length) {
    throw new Error(`${level.id} 的 parMoves 与作者解长度不一致`)
  }
  simulate(level)
}
if (soloCount !== 36 || coopCount !== 12) {
  throw new Error(`关卡分布错误：单人 ${soloCount}，协作 ${coopCount}`)
}
for (const band of ['easy', 'normal', 'challenge']) {
  if (bands[band] !== 12) {
    throw new Error(`${band} 单人关卡应为 12，实际 ${bands[band]}`)
  }
}

if (process.argv.includes('--check')) {
  console.log(`已校验 ${content.levels.length} 关推箱内容；协作关均有两位工人和双人作者解。`)
} else {
  await writeFile(contentPath, `${JSON.stringify(content, null, 2)}\n`, 'utf8')
  console.log(`已写入 ${contentPath}，共 ${content.levels.length} 关。`)
}
