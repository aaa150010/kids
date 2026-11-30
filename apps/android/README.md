# 童心游乐场 · 原生安卓版

Godot 4.7.2 Compatibility 渲染器的原生 APK。界面只使用 Godot Control/Theme、原生 2D 和 Godot 3D，不使用 WebView、DOM、CSS 或浏览器路由。

## 结构与内容

- `content/` 与 `assets/` 由 `content-src/` 生成，不手工维护。
- `src/core/`：存档、内容读取、音频、朗读、更新服务。
- `src/games/`：45 款深度街机/益智游戏和中外故事馆的会话、书架、阅读器与音频互动状态。
- `src/ui/`：共享组件、大厅卡片、棋盘、答题场景、翻牌和成长雷达。
- `tests/test_runner.gd`：原生内容、规则和存档夹具。
- `tools/pack_content.gd`：只把数据和素材写入热更新包，拒绝脚本和场景。

## 生成与构建

```bash
pnpm native:content
GODOT_BIN=/path/to/godot bash scripts/native/build-android.sh
```

构建机需要 Android SDK、JDK 17、Gradle 8.9+ 和 Godot 4.7.2 Android 导出模板。首次构建会下载 Gradle 依赖并编译 `UpdateInstaller.aar`。签名材料在 `$HOME/Library/Application Support/KidsPlayground/keys/`，必须单独备份。

Docker 构建并发布：

```bash
pnpm native:release:docker
```

发布不会让用户打开网页版游戏。固定入口 `https://lynote.xyz/play-app/` 是 APK 下载页，`https://lynote.xyz/play-app/latest.apk` 是当前最新安装包；旧 `/play/` 地址会自动跳到下载页。

## 测试

按项目约定，测试须用户明确允许：

```bash
godot --headless --path apps/android res://tests/test_runner.tscn
```

本机 UI 截图与 120 FPS 审计：

```bash
pnpm native:audit
```

默认使用 `$HOME/Library/Caches/KidsPlayground/tools/Godot.app/Contents/MacOS/Godot`，输出到 `build/ui-audit/`。默认只生成 3000×2120 的 OPPO Pad 3 Pro 主基线，以及布局和帧耗时报告；其他尺寸仅在明确要求时生成。

## 中外故事馆

- 600 篇正文和逐字拼音由 `pnpm native:stories` 从 `content-src/stories/` 生成。
- 朗读使用安卓平板自带的中文系统 TTS，通过 Godot `DisplayServer.tts_*` 调用。
- 不生成、下载或缓存 MP3；不调用云端语音服务，阅读进度按故事段落和段内偏移自动保存。
- 每篇 2–3 张原创情节插画独立托管在 `https://lynote.xyz/play-app/story-images/`，打开故事时按需下载、校验并缓存；正文与拼音始终随 App 内置。
- 故事图片不进入 APK 或内容包；本机缓存上限 64 MB，按最近使用时间清理。正文质量检查使用 `pnpm native:stories:audit`，图片部署使用 `pnpm native:stories:images:deploy`。
- 正式 APK 只包含 OPPO Pad 3 Pro 使用的 `arm64-v8a` 运行库。构建脚本会拒绝带 ARM32 库、故事插画、音频文件或体积超过 100 MiB 的发布包。

## 品牌图标

- 唯一 SVG 源文件：`content-src/assets/branding/app-icon.svg`。
- 自适应前景和背景：同目录的 foreground / background SVG。
- 修改图标后运行 `pnpm native:icons:brand`，会重新生成 Android 启动图标、启动页和下载页需要的 PNG。

## 更新

- APK 签名与版本：`version.json`，当前为 `3.3.0 (25)`。
- 内容版本：`content/version.json`，当前为 28，最低兼容 App 版本为 25。
- 更新清单：`latest.json` + Base64 `latest.sig`，App 校验 RSA-SHA256、大小和 SHA-256。
- 内容包下载后下次启动切换，校验失败自动回退。
- 人工下载页和 App 更新共用 `https://lynote.xyz/play-app/`；构建脚本会自动更新下载页上的版本、大小、日期和 APK 链接。
