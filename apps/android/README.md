# 童心游乐场 · 原生安卓版

Godot 4.7.2 Compatibility 渲染器的原生 APK。界面只使用 Godot Control/Theme、原生 2D 和 Godot 3D，不使用 WebView、DOM、CSS 或浏览器路由。

## 结构与内容

- `content/` 与 `assets/` 由 `content-src/` 生成，不手工维护。
- `src/core/`：存档、内容读取、音频、朗读、更新服务。
- `src/games/`：57 个大厅游戏/学习入口（含中外故事馆、蟠桃园小卫士及 10 款 4399 热门玩法方向的原创重制）的会话、书架、阅读器与音频互动状态。
- `src/ui/`：共享组件、大厅卡片、棋盘、答题场景、翻牌和成长雷达。
- `tests/test_runner.gd`：原生内容、规则和存档夹具；`water_bath_fixture.gd` 与 `water_bath_native_fixture.gd` 覆盖新增流体游戏。
- `tools/pack_content.gd`：只把数据和素材写入热更新包，拒绝脚本和场景。

## 生成与构建

```bash
pnpm native:content
GODOT_BIN=/path/to/godot bash scripts/native/build-android.sh
```

构建机需要 Android SDK、NDK 28.1、CMake 3.22+、JDK 17、Gradle 8.9+ 和 Godot 4.7.2 Android 导出模板。首次构建会下载 Gradle 依赖、编译 `UpdateInstaller.aar` 和流体扩展。签名材料在 `$HOME/Library/Application Support/KidsPlayground/keys/`，必须单独备份。

Docker 构建并发布：

```bash
pnpm native:release:docker
```

发布不会让用户打开网页版游戏。固定入口 `https://lynote.xyz/play-app/` 是 APK 下载页，`https://lynote.xyz/play-app/latest.apk` 是当前最新安装包；旧 `/play/` 地址会自动跳到下载页。

## 测试

按项目约定，测试须用户明确允许：

```bash
KIDS_PLAYGROUND_SAVE_PATH=user://test-save-v4.json \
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
- 不生成、下载或缓存 MP3；不调用云端语音服务。阅读段落和段内偏移只保留在当前阅读局中。
- 每篇 2–3 张原创情节插画独立托管在 `https://lynote.xyz/play-app/story-images/`，打开故事时按需下载、校验并缓存；正文与拼音始终随 App 内置。
- 故事图片不进入 APK 或内容包；本机缓存上限 64 MB，按最近使用时间清理。正文质量检查使用 `pnpm native:stories:audit`，图片部署使用 `pnpm native:stories:images:deploy`。
- 正式 APK 只包含 OPPO Pad 3 Pro 使用的 `arm64-v8a` 运行库。构建脚本会拒绝带 ARM32 库、故事插画、音频文件或体积超过 100 MiB 的发布包。

## 品牌图标

- 唯一 SVG 源文件：`content-src/assets/branding/app-icon.svg`。
- 自适应前景和背景：同目录的 foreground / background SVG。
- 修改图标后运行 `pnpm native:icons:brand`，会重新生成 Android 启动图标、启动页和下载页需要的 PNG。

## 更新

- APK 签名与版本：`version.json`，当前为 `4.2.0 (29)`。
- 内容版本：`content/version.json`，当前为 33，最低兼容 App 版本为 28。
- 更新清单：`latest.json` + Base64 `latest.sig`，App 校验 RSA-SHA256、大小和 SHA-256。
- 内容包以 `.pck.gz` 下载，App 同时校验压缩文件和解压后 PCK 的 SHA-256 与大小；内容包只含 JSON 数据，封面、字体和运行资源随 APK 打包。下载后下次启动切换，校验失败自动回退。
- 人工下载页和 App 更新共用 `https://lynote.xyz/play-app/`；构建脚本会自动更新下载页上的版本、大小、日期和 APK 链接。

## 小鳄鱼爱洗澡流体扩展

- 原生扩展源码位于 `apps/android/native/water_bath/`，固定使用 LiquidFun `1.1.0` 与 godot-cpp `714c9e2`。
- 免费版关卡从本地正版 APK 结构生成：`python3 scripts/native/author-water-bath.py --apk <path>`；脚本只输出项目自有 JSON，不复制图片或音频。
- 首次准备依赖运行 `bash scripts/native/build-water-bath.sh --bootstrap`；CMake 3.22+ 可通过 `CMAKE_BIN` 指定，Android 编译需要 NDK `28.1.13356709`。
- `bash scripts/native/build-water-bath.sh macos` 生成桌面验证库，`bash scripts/native/build-water-bath.sh android` 生成 APK 使用的 arm64 库。产物位于 `native/water_bath/bin/`，不提交到仓库。
- 正式 Android 构建会先编译流体扩展，并校验 APK 包含 `lib/arm64-v8a/libwater_bath.android.arm64.so`。
- 当前内容为从 `WMWLite 1.11.1` 结构重建的 20 个免费版关卡；原版图片、音频和角色未打包，逐关可玩性与手感仍待运行时校准。目录记录在 `content-src/research/water-bath-reference.json`。
