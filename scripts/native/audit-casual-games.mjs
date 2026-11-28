import { access, readFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const dataRoot = resolve(root, 'content-src/data')
const assetRoot = resolve(root, 'content-src/assets/spot')
const issues = []

async function readJson(name) {
  return JSON.parse(await readFile(resolve(dataRoot, name), 'utf8'))
}

function check(condition, message) {
  if (!condition) issues.push(message)
}

const garbage = await readJson('garbage_sort.json')
check(garbage.schemaVersion === 2 && garbage.experience === 'conveyor-workbench', '垃圾分类缺少 schema 2 的传送带体验标记')
check(garbage.items?.length === 80, '垃圾分类应保留 80 件原创物品')
check(garbage.levels?.filter(level => level.mode === 'adventure').length === 24, '垃圾分类应有 24 个单人关')
check(garbage.levels?.filter(level => level.mode === 'classic').length === 6, '垃圾分类应有 6 个合作关')

const kitchen = await readJson('kitchen.json')
check(kitchen.schemaVersion === 2 && kitchen.experience === 'spatial-workbench', '小小厨房缺少 schema 2 的空间工作台标记')
check(kitchen.ingredients?.length >= 18, '小小厨房食材不足')
check(kitchen.levels?.filter(level => level.mode === 'adventure').length === 18, '小小厨房应有 18 张单人订单')
check(kitchen.levels?.filter(level => level.mode === 'classic').length === 6, '小小厨房应有 6 张合作订单')

const shop = await readJson('shop.json')
check(shop.schemaVersion === 2 && shop.experience === 'shelf-scan-change-bag', '小小商店缺少 schema 2 的收银流程标记')
check(shop.items?.length === 16, '小小商店应有 16 件商品')
check(shop.orders?.length === 24, '小小商店应有 24 张订单')
for (const order of shop.orders || []) {
  for (const requirement of order.items || []) {
    check(shop.items.some(item => item.id === requirement.item), `订单 ${order.id} 引用了不存在的商品 ${requirement.item}`)
    check(Number.isInteger(requirement.qty) && requirement.qty > 0, `订单 ${order.id} 的数量无效`)
  }
}

const tangram = await readJson('tangram.json')
check(tangram.schemaVersion === 2 && tangram.experience === 'freeform-geometry', '七巧板缺少 schema 2 的自由几何标记')
check(tangram.levels?.length === 24, '七巧板应有 24 个轮廓')
check(Object.keys(tangram.templates || {}).length >= 8, '七巧板模板不足 8 个')

const spot = await readJson('spot.json')
check(spot.schemaVersion === 2 && spot.experience === 'illustrated-scenes', '找不同缺少 schema 2 的成图标记')
check(spot.scenes?.length === 24, '找不同应有 24 个场景')
for (const scene of spot.scenes || []) {
  check(scene.differences?.length === 5, `${scene.id} 应正好有 5 处不同`)
  const objectIds = new Set((scene.objects || []).map(object => object.id))
  for (const difference of scene.differences || []) {
    check(objectIds.has(difference.objectId), `${scene.id} 的差异 ${difference.id} 找不到对象`)
    const object = (scene.objects || []).find(item => item.id === difference.objectId)
    check(object?.right && Object.keys(object.right).length > 0, `${scene.id} 的差异 ${difference.id} 缺少右侧变化`)
  }
  for (const side of ['left', 'right']) {
    try {
      await access(resolve(assetRoot, `${scene.id}-${side}.svg`))
    } catch {
      issues.push(`${scene.id} 缺少 ${side} 场景 SVG`)
    }
  }
}

if (issues.length) {
  console.error(`近期儿童游戏内容审计失败：${issues.length} 项`)
  for (const issue of issues) console.error(`- ${issue}`)
  process.exitCode = 1
} else {
  console.log('近期儿童游戏内容审计通过：分类/厨房/商店/七巧板/找不同。')
}
