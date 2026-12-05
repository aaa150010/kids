#!/usr/bin/env python3
"""Expand the project's original bath layouts into the native fluid catalog."""

import json
import math
from pathlib import Path


OUTPUT = Path(__file__).resolve().parents[2] / "content-src/data/water_bath.json"
WIDTH, HEIGHT, CELL = 32, 21, 0.25
COLUMNS, ROWS = int(WIDTH / CELL), int(HEIGHT / CELL)
CHAPTERS = [
    ("spring", "岩层泉眼"),
    ("sluice", "旧闸渠"),
    ("foundry", "沉积矿站"),
    ("confluence", "汇水枢纽"),
]


def rectangle(x, y, width, height, **properties):
    return dict(x=x, y=y, width=width, height=height, **properties)


def distance_sq(x, y, start, end):
    dx, dy = end[0] - start[0], end[1] - start[1]
    fraction = ((x - start[0]) * dx + (y - start[1]) * dy) / (dx * dx + dy * dy)
    fraction = min(1, max(0, fraction))
    return (x - start[0] - dx * fraction) ** 2 + (y - start[1] - dy * fraction) ** 2


def paint_box(grid, box, material):
    for row in range(int(box["y"] / CELL), math.ceil((box["y"] + box["height"]) / CELL)):
        for column in range(int(box["x"] / CELL), math.ceil((box["x"] + box["width"]) / CELL)):
            grid[row][column] = material


def paint_tunnel(grid, path, radius):
    for start, end in zip(path, path[1:]):
        min_x, max_x = sorted((start[0], end[0]))
        min_y, max_y = sorted((start[1], end[1]))
        for row in range(max(0, int((min_y - radius) / CELL)), min(ROWS, math.ceil((max_y + radius) / CELL))):
            for column in range(max(0, int((min_x - radius) / CELL)), min(COLUMNS, math.ceil((max_x + radius) / CELL))):
                if distance_sq((column + 0.5) * CELL, (row + 0.5) * CELL, start, end) <= radius * radius:
                    grid[row][column] = "air"


def rectangles_from_grid(grid):
    active = {}
    rectangles = []
    for y, row in enumerate([*grid, []]):
        spans = set()
        x = 0
        while x < len(row):
            end = x + 1
            while end < len(row) and row[end] == row[x]:
                end += 1
            if row[x] != "rock":
                spans.add((x, end - x, row[x]))
            x = end
        for span in sorted(active.keys() - spans):
            x, width, material = span
            start = active.pop(span)
            rectangles.append(rectangle(x * CELL, start * CELL, width * CELL, (y - start) * CELL, material=material))
        for span in sorted(spans):
            active.setdefault(span, y)
    return rectangles


def make_level(number, title, description, paths, ducks, *, plugs=(), gate=(), pipe=(), diversion=(), hazard=(), hint=None):
    """Paths run downhill. Split paths join at the authored pipe, never implicitly."""
    radius = 1.05
    grid = [["rock"] * COLUMNS for _ in range(ROWS)]
    for path in paths:
        paint_tunnel(grid, path, radius)
    for path in diversion:
        paint_tunnel(grid, path, 0.85)

    source_x = paths[0][0][0]
    source = rectangle(source_x - 1.65, 1.85, 3.3, 2.55, id="spring", material=0, count=300)
    paint_box(grid, rectangle(source_x - 2.0, 1.5, 4.0, 3.25), "air")
    paint_box(grid, rectangle(source_x - 2.0, 4.75, 4.0, 0.75), "dirt")
    for x, y in plugs:
        paint_box(grid, rectangle(x - 1.25, y - 0.375, 2.5, 0.75), "dirt")

    goal_x, goal_y = paths[-1][-1]
    goal = rectangle(goal_x - 1.4, goal_y - 0.65, 2.8, 1.5, material=0, capacity=65 + 4 * ((number - 1) // 5))
    paint_box(grid, rectangle(goal_x - 1.5, goal_y - 0.25, 3.0, 1.25), "air")
    devices = []
    for index, (x, y) in enumerate(gate, 1):
        devices.append(rectangle(x - 1.125, y - 0.14, 2.25, 0.28, id=f"sluice-{index}", type="gate", open=False))
    for index, (x, y, target_x, target_y) in enumerate(pipe, 1):
        devices.append(rectangle(x - 1.0, y - 0.30, 2.0, 0.85, id=f"pipe-{index}", type="pipe", toX=target_x, toY=target_y))
    sources = [source]
    for index, (x, y, junction_x, junction_y) in enumerate(hazard, 1):
        paint_tunnel(grid, [(x, y + 1.5), (x, y + 2.7), (junction_x, junction_y)], 0.82)
        paint_box(grid, rectangle(x - 1.75, y - 0.2, 3.5, 2.1), "air")
        paint_box(grid, rectangle(x - 1.25, y + 1.90, 2.5, 0.75), "dirt")
        sources.append(rectangle(x - 1.5, y, 3.0, 1.5, id=f"silt-{index}", material=1, count=130))

    first_plug = (source_x, 5.1)
    hint_target = gate[0] if gate else pipe[0][:2] if pipe else plugs[0] if plugs else paths[0][1]
    first_hint = "从泉池底部的松土开一条小口。"
    second_hint = hint or "沿岩壁留下的下坡引水，灰色岩石需要绕开。"
    return {
        "id": f"bath-{number:02}",
        "title": title,
        "chapter": CHAPTERS[(number - 1) // 5][0],
        "description": description,
        "band": "easy" if number <= 5 else "normal" if number <= 15 else "challenge",
        "world": {"width": WIDTH, "height": HEIGHT, "gridWidth": COLUMNS, "gridHeight": ROWS},
        "terrain": {"fill": "rock", "rectangles": rectangles_from_grid(grid)},
        "sources": sources,
        "goal": goal,
        "ducks": [dict(id=f"duck-{index}", x=x, y=y, radius=0.7, material=0, capacity=3, order=index)
                  for index, (x, y) in enumerate(ducks, 1)],
        "devices": devices,
        "variants": ["normal"],
        "hintSteps": [
            {"text": first_hint, "points": [first_plug]},
            {"text": second_hint, "points": [hint_target]},
        ],
        "provenance": {"kind": "original"},
    }


LEVELS = [
    make_level(1, "泉眼开槽", "从岩层里的泉池引出第一股水。", [[(7, 4), (7, 8), (15, 14), (17, 19)]], [(7, 7), (11, 11), (16, 16.5)]),
    make_level(2, "斜坡接力", "两段斜坡之间还有一层松土。", [[(23, 4), (23, 7), (23, 9), (15, 13.5), (9, 19)]], [(22.5, 8), (17.5, 12), (12.5, 16)], plugs=[(23, 8.5)], hint="水停在第二层土时，从坡口继续向下挖。"),
    make_level(3, "石牙绕行", "绕过突出的石壁，从另一侧引水。", [[(14, 4), (14, 6.5), (21.5, 11.5), (21.5, 14), (15, 19)]], [(17, 8.5), (21.5, 12.5), (18, 16.5)], plugs=[(21.5, 13)]),
    make_level(4, "左右泉槽", "泉槽分向两边，先找通往浴室的那一侧。", [[(16, 4), (16, 7), (21, 11), (25, 19)]], [(16, 7), (20, 10), (24, 17)], diversion=[[(16, 7), (11, 10.5), (7.5, 14)]], hint="右侧坡道直通浴室。开口稍稍偏右，少让水流入左侧泥潭。"),
    make_level(5, "双回旋", "跨过连续的岩肩和最后一道土台。", [[(9, 4), (9, 6), (20, 11), (20, 13), (13, 19)]], [(12, 7.5), (20, 12), (15.5, 17)], plugs=[(20, 12.25)], hint="水绕过岩肩后，挖开转弯处的第二道松土。"),
    make_level(6, "青铜第一闸", "打开横跨水渠的青铜闸。", [[(10, 4), (10, 9), (10, 11), (20, 16), (22, 19)]], [(10, 7), (13, 12.5), (20, 16)], gate=[(10, 9.5)], hint="点亮窄渠中的阀轮，闸板升起后水才能通过。"),
    make_level(7, "三段落差", "闸门后还有一处隔水土坡。", [[(21, 4), (21, 8), (21, 10), (13, 14), (13, 16.5), (9, 19)]], [(21, 7), (17, 12), (11.5, 17.5)], gate=[(21, 8.5)], plugs=[(13, 15.25)], hint="先打开高处的闸门，再挖通下方土坡。"),
    make_level(8, "折角闸室", "给折角中的两道闸门依次让路。", [[(6, 4), (6, 8), (6, 9), (22, 14), (22, 16), (19, 19)]], [(6, 6.5), (14, 11.5), (21, 17)], gate=[(6, 7.5), (22, 15)], hint="第一道闸在左上，第二道闸在右下。两道都要打开。"),
    make_level(9, "山背暗渠", "岩壁中间的断路，要用一对暗渠接通。", [[(8, 4), (8, 7), (8, 10.5)], [(22, 10), (22, 12), (25, 16), (26, 19)]], [(8, 7.5), (22, 12), (24, 15)], pipe=[(8, 10, 22, 10)], hint="水掉进左侧进水口后，会从右侧同色管口流出来。"),
    make_level(10, "井下转车", "第一段坡道把水送入暗渠，第二段闸门控制出水。", [[(24, 4), (24, 6.5), (17, 10), (17, 11)], [(7, 10), (7, 12), (7, 14), (14, 19)]], [(21.5, 8), (7, 11.5), (11, 17)], pipe=[(17, 10.6, 7, 10)], gate=[(7, 13)], hint="看暗渠另一头。先打开出水口下方的闸，再放出清水。"),
    make_level(11, "封泥池", "紫色浊水封在旁边的蓄水池，给清水单独开路。", [[(8, 4), (8, 8), (16, 14), (18, 19)]], [(8, 7.5), (13.5, 12), (17.5, 17.5)], hazard=[(25, 5.75, 16, 14)], hint="让紫水留在右侧池里，只挖左上方的清水出口。"),
    make_level(12, "夹层沉井", "两座蓄水池相邻，打开与清水相接的窄槽。", [[(14, 4), (14, 8), (8, 13), (8, 15), (11, 19)]], [(14, 7), (9.5, 11.5), (9.5, 17)], plugs=[(8, 14)], hazard=[(24, 4.5, 8, 13)], hint="沿清水槽向左，挖开左下方的松土。右池仍要保持封闭。"),
    make_level(13, "石梁暗管", "一条暗管跨过封闭的沉泥池。", [[(11, 4), (11, 6), (16, 9.5), (16, 11)], [(25, 12), (25, 14), (21, 19)]], [(13.5, 8), (25, 13.5), (23, 16.5)], pipe=[(16, 10.75, 25, 12)], hazard=[(6, 8.5, 21, 19)], hint="保留左下紫水的封土。清水走右侧暗管。"),
    make_level(14, "浅潭分清", "清水在深槽行进，途中的闸口可以先打开。", [[(22, 4), (22, 6), (22, 8), (15, 12), (15, 14.5), (7, 19)]], [(22, 7), (16, 11.5), (10.5, 17)], gate=[(15, 13)], hazard=[(7, 4.75, 15, 13.5)], hint="打开中间深槽的闸板，把左侧蓄着的紫水留在原处。"),
    make_level(15, "窄脊穿行", "先疏通隔水土台，让清水绕过两座泥池。", [[(17, 4), (17, 7), (23, 10.5), (23, 13), (15, 19)]], [(17, 6.75), (23, 11), (19, 16)], plugs=[(23, 12.25)], hazard=[(7, 4.25, 17, 17.5), (28, 5, 23, 13)], hint="只有右侧槽底的松土需要挖。两座隔开的紫水池都保持封闭。"),
    make_level(16, "双闸回水", "转接后的水流要通过上下两道闸板。", [[(8, 4), (8, 7), (8, 9), (12, 11)], [(24, 10), (24, 12.5), (24, 15), (19, 19)]], [(8, 7), (24, 12), (21.5, 17)], gate=[(8, 8.25), (24, 14)], pipe=[(12, 10.75, 24, 10)], hint="在开泉前找出两道闸，分别在进水口上方和出水口下方。"),
    make_level(17, "雨燕折返", "水在岩层背面连续换向。", [[(26, 4), (26, 7), (18, 11), (18, 13), (25, 16), (27, 19)]], [(23, 8.5), (18, 12), (24, 15.5)], plugs=[(18, 12.25)], diversion=[[(18, 13), (12, 15.5), (9, 18)]], hint="折返点的松土要挖通，注意浴室在右边。"),
    make_level(18, "匣门沉降", "掘出第一段水路，用闸板控制错层水位。", [[(13, 4), (13, 7), (7, 11), (7, 13.5), (16, 19)]], [(12, 7.5), (7, 12), (11, 15.75)], gate=[(7, 12.6)], hazard=[(24, 6, 14, 17.75)], hint="在左侧竖井打开闸板。右侧紫水会直接污染浴室，不要挖那层土。"),
    make_level(19, "双管接驳", "让清水穿过两段暗管，再进入末端闸室。", [[(8, 4), (8, 7), (12, 9.5)], [(24, 7), (24, 10), (24, 13)], [(7, 13), (7, 15), (7, 17), (12, 19)]], [(8, 7.25), (24, 11), (9, 17.75)], pipe=[(12, 9.25, 24, 7), (24, 12.75, 7, 13)], gate=[(7, 16)], hint="左上管口连到右侧竖井，右侧再接回左下。最后打开出口闸。"),
    make_level(20, "岩心引水站", "把闸、暗管与隔水土台接成一条完整水路。", [[(24, 4), (24, 7), (24, 9), (18, 12)], [(8, 11), (8, 14), (8, 16), (15, 19)]], [(24, 7.5), (8, 12.75), (12, 17.75)], gate=[(24, 8.5)], pipe=[(18, 11.75, 8, 11)], plugs=[(8, 15.25)], hazard=[(26, 10, 15, 19)], hint="开右上铜闸，过中间暗管，再挖开左下方的隔水土台。"),
]


if __name__ == "__main__":
    catalog = {
        "version": 1,
        "catalogStatus": "original",
        "chapters": [{"id": identifier, "title": title} for identifier, title in CHAPTERS],
        "levels": LEVELS,
    }
    OUTPUT.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
