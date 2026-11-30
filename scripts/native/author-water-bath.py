#!/usr/bin/env python3
"""Convert the user-provided WMWLite level references into project-owned data.

The source APK is never copied into the app. Pixel materials are read only to
reconstruct collision/water placement; character art, audio and level images
remain outside this repository.
"""

from __future__ import annotations

import argparse
import io
import json
import re
import sqlite3
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from collections import Counter
from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "content-src/data/water_bath.json"
WORLD_UNIT_PER_PIXEL = 0.2

TITLES = [
    "初次挖土",
    "岩石难挖",
    "黄色砖路",
    "跳上去",
    "别磨蹭",
    "深深挖",
    "先排干",
    "脏水与藻类",
    "再脏一点",
    "分流决定",
    "改变方向",
    "第一个开关",
    "开关落下",
    "绕一圈",
    "马达测试",
    "甩马蹄",
    "脱轨",
    "关掉草地",
    "跷跷板",
    "焦油羽毛",
]

# RGB values observed in the free pack palette. White is empty space.
DIRT_COLORS = {(112, 91, 49)}
ROCK_COLORS = {(71, 71, 71), (41, 41, 41), (166, 166, 166)}
WATER_COLORS = {(43, 33, 254)}
GOAL_COLORS = {(255, 234, 0)}


def material_for(color: tuple[int, int, int]) -> str:
    if color in DIRT_COLORS:
        return "dirt"
    if color in ROCK_COLORS:
        return "rock"
    return "air"


def pixel_material(color: tuple[int, int, int]) -> str:
    if color in WATER_COLORS or color in GOAL_COLORS:
        return "air"
    return material_for(color)


def merge_runs(grid: list[list[str]]) -> list[dict]:
    """Turn a pixel material grid into vertically merged rectangles."""
    rows = len(grid)
    columns = len(grid[0]) if rows else 0
    active: dict[tuple[int, int, str], int] = {}
    rectangles: list[dict] = []
    for row in range(rows + 1):
        next_active: dict[tuple[int, int, str], int] = {}
        if row < rows:
            column = 0
            while column < columns:
                material = grid[row][column]
                start = column
                column += 1
                while column < columns and grid[row][column] == material:
                    column += 1
                if material != "air":
                    next_active[(start, column - start, material)] = row
        for key in set(active) | set(next_active):
            if key in active and key not in next_active:
                start, length, material = key
                first = active[key]
                rectangles.append({
                    "x": round(start * WORLD_UNIT_PER_PIXEL, 4),
                    "y": round(first * WORLD_UNIT_PER_PIXEL, 4),
                    "width": round(length * WORLD_UNIT_PER_PIXEL, 4),
                    "height": round((row - first) * WORLD_UNIT_PER_PIXEL, 4),
                    "material": material,
                })
        active = next_active
    return rectangles


def blue_runs(grid: list[list[str]], colors: list[list[tuple[int, int, int]]]) -> list[dict]:
    sources: list[dict] = []
    for row, row_colors in enumerate(colors):
        column = 0
        while column < len(row_colors):
            if row_colors[column] not in WATER_COLORS:
                column += 1
                continue
            start = column
            column += 1
            while column < len(row_colors) and row_colors[column] in WATER_COLORS:
                column += 1
            length = column - start
            sources.append({
                "id": f"water-{row}-{start}",
                "x": round(start * WORLD_UNIT_PER_PIXEL, 4),
                "y": round(row * WORLD_UNIT_PER_PIXEL, 4),
                "width": round(length * WORLD_UNIT_PER_PIXEL, 4),
                "height": WORLD_UNIT_PER_PIXEL,
                "material": 0,
                "count": length,
            })
    return sources


def fallback_source(grid: list[list[str]]) -> dict:
    height = len(grid)
    width = len(grid[0]) if height else 0
    for span in [(4, 4, 32), (4, 2, 16), (2, 2, 8)]:
        run_width, run_height, count = span
        for row in range(0, max(0, height - run_height + 1)):
            for column in range(0, max(0, width - run_width + 1)):
                if all(
                    grid[row + row_offset][column + column_offset] == "air"
                    for row_offset in range(run_height)
                    for column_offset in range(run_width)
                ):
                    return {
                        "id": "fallback-source",
                        "x": round(column * WORLD_UNIT_PER_PIXEL, 4),
                        "y": round(row * WORLD_UNIT_PER_PIXEL, 4),
                        "width": round(run_width * WORLD_UNIT_PER_PIXEL, 4),
                        "height": round(run_height * WORLD_UNIT_PER_PIXEL, 4),
                        "material": 0,
                        "count": count,
                    }
    return {
        "id": "fallback-source", "x": 0.4, "y": 0.4,
        "width": 0.8, "height": 0.4, "material": 0, "count": 4,
    }


def bounds_for(color: tuple[int, int, int], colors: list[list[tuple[int, int, int]]]) -> tuple[int, int, int, int] | None:
    points = [(x, y) for y, row in enumerate(colors) for x, value in enumerate(row) if value == color]
    if not points:
        return None
    xs = [point[0] for point in points]
    ys = [point[1] for point in points]
    return min(xs), min(ys), max(xs) - min(xs) + 1, max(ys) - min(ys) + 1


def property_map(object_node: ET.Element) -> dict[str, str]:
    result: dict[str, str] = {}
    properties = object_node.find("Properties")
    if properties is None:
        return result
    for item in properties.findall("Property"):
        name = item.attrib.get("name")
        value = item.attrib.get("value")
        if name and value is not None:
            result[name] = value
    return result


def location_of(object_node: ET.Element) -> tuple[float, float] | None:
    location = object_node.find("AbsoluteLocation")
    if location is None:
        return None
    values = location.attrib.get("value", "").split()
    if len(values) < 2:
        return None
    try:
        return float(values[0]), float(values[1])
    except ValueError:
        return None


def world_point(xml_x: float, xml_y: float, width: float, height: float) -> tuple[float, float]:
    return (
        round(width / 2 + xml_x * WORLD_UNIT_PER_PIXEL, 4),
        round(height / 2 - xml_y * WORLD_UNIT_PER_PIXEL, 4),
    )


def parse_objects(xml_bytes: bytes, width: float, height: float) -> tuple[list[dict], list[dict], list[dict], list[dict]]:
    root = ET.fromstring(xml_bytes)
    ducks: list[dict] = []
    devices: list[dict] = []
    walls: list[dict] = []
    pipes: list[dict] = []
    used_duck_ids: set[str] = set()
    for node in root.findall("Object"):
        props = property_map(node)
        point = location_of(node)
        if point is None:
            continue
        filename = props.get("Filename", "")
        x, y = world_point(point[0], point[1], width, height)
        if props.get("Type") == "star" or "/star" in filename:
            index = len(ducks) + 1
            capacity = 5 if "mega" in filename else 2 if "baby" in filename else 3
            duck_id = f"duck-{node.attrib.get('name', index)}"
            if duck_id in used_duck_ids:
                suffix = 2
                while f"{duck_id}-{suffix}" in used_duck_ids:
                    suffix += 1
                duck_id = f"{duck_id}-{suffix}"
            used_duck_ids.add(duck_id)
            ducks.append({
                "id": duck_id,
                "x": max(0.1, min(width - 0.1, x)),
                "y": max(0.1, min(height - 0.1, y)),
                "radius": 0.52,
                "material": 0,
                "capacity": capacity,
                "order": index,
            })
        filename_base = filename.rsplit("/", 1)[-1]
        if filename_base.startswith("switch"):
            devices.append({
                "id": f"switch-{node.attrib.get('name', len(devices))}",
                "type": "gate",
                "x": max(0.0, min(width - 0.8, x - 0.4)),
                "y": max(0.0, min(height - 0.35, y - 0.175)),
                "width": 0.8,
                "height": 0.35,
                "open": False,
            })
        elif filename_base.startswith("wall"):
            match = re.search(r"wall_(\d+)x(\d+)", filename_base)
            wall_width = (int(match.group(1)) * WORLD_UNIT_PER_PIXEL) if match else 0.8
            wall_height = (int(match.group(2)) * WORLD_UNIT_PER_PIXEL) if match else 0.4
            walls.append({
                "x": max(0.0, x - wall_width / 2),
                "y": max(0.0, y - wall_height / 2),
                "width": wall_width,
                "height": wall_height,
                "material": "rock",
            })
        elif filename_base.startswith("path_locking"):
            walls.append({
                "x": max(0.0, x - 0.2),
                "y": max(0.0, y - 0.2),
                "width": 0.4,
                "height": 0.4,
                "material": "rock",
            })
        if filename_base.startswith("pipe_"):
            angle = float(props.get("Angle", "0") or 0)
            pipes.append({
                "id": f"pipe-art-{node.attrib.get('name', len(pipes))}",
                "x": max(0.0, min(width, x)),
                "y": max(0.0, min(height, y)),
                "angle": angle,
                "straight": "straight" in filename_base,
            })
    if len(pipes) >= 2:
        left = min(pipes, key=lambda item: item["x"])
        right = max(pipes, key=lambda item: item["x"])
        if abs(right["x"] - left["x"]) > 0.8 or abs(right["y"] - left["y"]) > 0.8:
            devices.append({
                "id": "pipe-network",
                "type": "pipe",
                "x": max(0.0, min(width - 0.6, left["x"] - 0.3)),
                "y": max(0.0, min(height - 0.6, left["y"] - 0.3)),
                "width": 0.6,
                "height": 0.6,
                "toX": right["x"],
                "toY": right["y"],
            })
    return ducks, devices, walls, pipes


def level_from_apk(zip_file: zipfile.ZipFile, row: sqlite3.Row) -> dict:
    filename = str(row["Filename"]).lstrip("/")
    image_bytes = zip_file.read(f"assets/{filename}.png")
    xml_bytes = zip_file.read(f"assets/{filename}.xml")
    image = Image.open(io.BytesIO(image_bytes)).convert("RGBA")
    width_pixels, height_pixels = image.size
    colors = [[image.getpixel((x, y))[:3] for x in range(width_pixels)] for y in range(height_pixels)]
    grid = [[pixel_material(color) for color in row_colors] for row_colors in colors]
    width = width_pixels * WORLD_UNIT_PER_PIXEL
    height = height_pixels * WORLD_UNIT_PER_PIXEL
    rectangles = merge_runs(grid)
    ducks, devices, walls, pipes = parse_objects(xml_bytes, width, height)
    rectangles.extend(walls)
    sources = blue_runs(grid, colors)
    if not sources:
        sources = [fallback_source(grid)]
    yellow = bounds_for((255, 234, 0), colors)
    if yellow is None:
        goal = {
            "x": width * 0.35, "y": height - 2.0,
            "width": width * 0.30, "height": 0.9,
            "material": 0, "capacity": max(20, int(sum(item["count"] for item in sources) * 0.45)),
        }
    else:
        goal = {
            "x": round(yellow[0] * WORLD_UNIT_PER_PIXEL, 4),
            "y": round(yellow[1] * WORLD_UNIT_PER_PIXEL, 4),
            "width": round(yellow[2] * WORLD_UNIT_PER_PIXEL, 4),
            "height": round(yellow[3] * WORLD_UNIT_PER_PIXEL, 4),
            "material": 0,
            "capacity": max(20, int(sum(item["count"] for item in sources) * 0.45)),
        }
    level_id = f"free-{int(row['ID']):02d}"
    title = TITLES[int(row["ID"])] if 0 <= int(row["ID"]) < len(TITLES) else str(row["Name"])
    return {
        "id": level_id,
        "chapter": "lp_one",
        "title": title,
        "character": "swampy",
        "world": {
            "width": round(width, 4),
            "height": round(height, 4),
            "gridWidth": width_pixels,
            "gridHeight": height_pixels,
        },
        "terrain": {"fill": "air", "rectangles": rectangles},
        "sources": sources,
        "devices": devices,
        "pipes": pipes,
        "ducks": ducks[:32],
        "goal": goal,
        "variants": ["normal"],
        "hintSteps": [
            "先看蓝色水池和黄色浴室的位置，再决定从哪边挖。",
            "挖一条平缓的斜坡，让水慢慢流，不要一次把水池挖穿。",
            "岩石要绕开，遇到管道口可以把它当作新的水路入口。",
            "先给小鸭分一点水，再把足够的清水送进浴室。",
        ],
        "hintPath": [
            {"x": round((source["x"] + source["width"] / 2), 3), "y": round((source["y"] + source["height"] / 2), 3)}
            for source in sources[:1]
        ] + [
            {"x": round((goal["x"] + goal["width"] / 2), 3), "y": round((goal["y"] + goal["height"] / 2), 3)}
        ],
        "provenance": {
            "kind": "reconstructed-free-level",
            "sourceLevelId": int(row["ID"]),
            "sourceName": str(row["Name"]),
            "sourceFilename": str(row["Filename"]),
            "notice": "地形、初始水和收集点位置由用户提供的正版免费版结构重建；原版图片、音频和角色未打包。",
        },
        "unlocked": int(row["ID"]) == 0,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    with zipfile.ZipFile(args.apk) as archive:
        with tempfile.NamedTemporaryFile(suffix=".db") as database_file:
            database_file.write(archive.read("assets/Data/water.db"))
            database_file.flush()
            connection = sqlite3.connect(database_file.name)
            connection.row_factory = sqlite3.Row
            rows = connection.execute(
                "SELECT ID, Name, Filename, ParTime FROM LevelInfo "
                "WHERE PackName = 'LP_ONE' ORDER BY ID"
            ).fetchall()
            levels = [level_from_apk(archive, row) for row in rows]
            connection.close()
    payload = {
        "version": 1,
        "catalogStatus": "free-catalog-imported",
        "reference": {
            "product": "Where's My Water? Lite (com.disney.WMWLite)",
            "versionName": "1.11.1",
            "versionCode": 108,
            "apkSha256": "5927563499bc3776d2e73c26b656d0cfe0ae354b6c1260c5e604244c19b38eeb",
            "source": "用户提供的本地正版 APK",
            "freePack": "LP_ONE",
            "freeLevelCount": len(levels),
            "status": "从用户提供的正版免费版 APK 结构重建 20 关；原版媒体资源未打包。",
        },
        "notice": "免费版第一包 20 关已按结构重建，地形、角色和水面使用本项目原创表现；原版横向比例保持不变。",
        "chapters": [{"id": "lp_one", "title": "小鳄鱼的第一包", "accent": "#087fca", "soft": "#def6ff"}],
        "levels": levels,
        "collections": [],
    }
    args.output.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"已生成 {len(levels)} 个免费版关卡：{args.output}")


if __name__ == "__main__":
    main()
