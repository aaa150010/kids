#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source_root="$project_root/apps/android/native/water_bath"
dependency_root="$project_root/build/water-bath/dependencies"
target_platform=macos
target_arch="$(uname -m)"
[[ "$target_arch" != "aarch64" ]] || target_arch=arm64
configuration=Release
bootstrap=0
check_toolchain=0
check_artifacts=0
jobs="${WATER_BATH_BUILD_JOBS:-4}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bootstrap) bootstrap=1; shift ;;
    --check-toolchain) check_toolchain=1; shift ;;
    --check-only) check_toolchain=1; check_artifacts=1; shift ;;
    --platform) target_platform="$2"; shift 2 ;;
    --arch) target_arch="$2"; shift 2 ;;
    --debug) configuration=Debug; shift ;;
    macos|android) target_platform="$1"; shift ;;
    *) echo "未知选项：$1" >&2; exit 1 ;;
  esac
done

fetch_dependency() {
  local name="$1" repository="$2" revision="$3"
  local destination="$dependency_root/$name"
  if [[ -f "$destination/.source-commit" ]]; then
    if [[ "$(<"$destination/.source-commit")" != "$revision" ]]; then
      echo "依赖提交不匹配，请移走 $destination 后重新 bootstrap。" >&2
      exit 1
    fi
    return
  fi
  if [[ -e "$destination" ]]; then
    echo "依赖目录不完整，请移走 $destination 后重新 bootstrap。" >&2
    exit 1
  fi
  local temporary
  temporary="$(mktemp -d "${TMPDIR:-/tmp}/water-bath-dependency.XXXXXX")"
  trap 'rm -rf "$temporary"' RETURN
  curl -fsSL --retry 3 --connect-timeout 20 \
    "https://codeload.github.com/$repository/tar.gz/$revision" |
    tar -xzf - -C "$temporary"
  local extracted
  extracted="$(find "$temporary" -mindepth 1 -maxdepth 1 -type d | head -1)"
  [[ -n "$extracted" && -d "$extracted" ]] || {
    echo "依赖归档为空：$name" >&2
    exit 1
  }
  mkdir -p "$dependency_root"
  mv "$extracted" "$destination"
  printf '%s\n' "$revision" > "$destination/.source-commit"
  rm -rf "$temporary"
  trap - RETURN
}

if [[ "$bootstrap" == 1 ]]; then
  mkdir -p "$dependency_root"
  fetch_dependency liquidfun google/liquidfun f38db7c627c3dc5ec879d726e16fa5a12ad6e478
  fetch_dependency godot-cpp godotengine/godot-cpp 714c9e2c165db2dcb7e6ea57e62a04204d3cfbfa
  echo "流体扩展源码依赖已准备；未执行编译。"
  exit 0
fi

cmake_bin="${CMAKE_BIN:-$(command -v cmake 2>/dev/null || true)}"
[[ -n "$cmake_bin" && -x "$cmake_bin" ]] || { echo "需要 CMake 3.22+。" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "godot-cpp 绑定生成需要 Python 3。" >&2; exit 1; }
cmake_version="$("$cmake_bin" --version | awk 'NR == 1 {print $3}')"
cmake_major="${cmake_version%%.*}"
cmake_minor="${cmake_version#*.}"
cmake_minor="${cmake_minor%%.*}"
if (( cmake_major < 3 || (cmake_major == 3 && cmake_minor < 22) )); then
  echo "需要 CMake 3.22+，当前为 $cmake_version。" >&2
  exit 1
fi
[[ -f "$dependency_root/godot-cpp/CMakeLists.txt" && -f "$dependency_root/liquidfun/Readme.md" ]] || {
  echo "缺少固定依赖，请先显式运行 bash scripts/native/build-water-bath.sh --bootstrap。" >&2
  exit 1
}

[[ "$(<"$dependency_root/liquidfun/.source-commit")" == f38db7c627c3dc5ec879d726e16fa5a12ad6e478 ]] || { echo "LiquidFun 依赖提交不匹配。" >&2; exit 1; }
[[ "$(<"$dependency_root/godot-cpp/.source-commit")" == 714c9e2c165db2dcb7e6ea57e62a04204d3cfbfa ]] || { echo "godot-cpp 依赖提交不匹配。" >&2; exit 1; }
platform_args=()

if [[ "$target_platform" == android ]]; then
  target_arch=arm64
  android_sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Caches/KidsPlayground/android-sdk}}"
  android_ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-$android_sdk/ndk/28.1.13356709}}"
  [[ -f "$android_ndk/build/cmake/android.toolchain.cmake" ]] || {
    echo "缺少 Android NDK；设置 ANDROID_NDK_HOME，默认 NDK 28.1.13356709（r28b）。" >&2
    exit 1
  }
  ndk_compiler="$android_ndk/toolchains/llvm/prebuilt/darwin-x86_64/bin/clang++"
  [[ -x "$ndk_compiler" ]] || { echo "找不到 NDK macOS Clang：$ndk_compiler" >&2; exit 1; }
  platform_args+=(
    -DCMAKE_TOOLCHAIN_FILE="$android_ndk/build/cmake/android.toolchain.cmake"
    -DANDROID_ABI=arm64-v8a
    -DANDROID_PLATFORM=android-26
    -DANDROID_STL=c++_static
  )
  artifact="$source_root/bin/libwater_bath.android.arm64.so"
elif [[ "$target_platform" == macos ]]; then
  [[ "$target_arch" == arm64 || "$target_arch" == x86_64 ]] || { echo "macOS 架构只支持 arm64/x86_64。" >&2; exit 1; }
  command -v xcrun >/dev/null 2>&1 || { echo "需要 Xcode Command Line Tools。" >&2; exit 1; }
  xcrun --find clang++ >/dev/null
  platform_args+=(-DCMAKE_OSX_ARCHITECTURES="$target_arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0)
  artifact="$source_root/bin/libwater_bath.macos.$target_arch.dylib"
else
  echo "平台只支持 macos/android。" >&2
  exit 1
fi

if [[ "$check_toolchain" == 1 ]]; then
  if [[ "$check_artifacts" == 1 ]]; then
    [[ -s "$artifact" && -s "$source_root/water_bath.gdextension" ]] || {
      echo "缺少已编译流体扩展：$artifact 或 water_bath.gdextension。" >&2
      exit 1
    }
  fi
  echo "流体扩展工具链与固定依赖检查通过：$target_platform/$target_arch。"
  exit 0
fi

build_directory="$project_root/build/water-bath/$target_platform-$target_arch-$configuration"
cmake_args=(
  -S "$source_root"
  -B "$build_directory"
  -DCMAKE_BUILD_TYPE="$configuration"
  -DGODOT_CPP_SOURCE="$dependency_root/godot-cpp"
  -DLIQUIDFUN_SOURCE="$dependency_root/liquidfun"
  -DBATH_PLATFORM="$target_platform"
  -DBATH_ARCH="$target_arch"
  "${platform_args[@]}"
)
"$cmake_bin" "${cmake_args[@]}"
"$cmake_bin" --build "$build_directory" --parallel "$jobs"
[[ -s "$artifact" ]] || { echo "构建未产生预期扩展：$artifact" >&2; exit 1; }
cp "$source_root/water_bath.gdextension.in" "$source_root/water_bath.gdextension"
echo "流体扩展已生成：$source_root/bin；请在下次 Godot 启动时加载。"
