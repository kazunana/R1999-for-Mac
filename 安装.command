#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

bundle_id="${BUNDLE_ID:-com.bluepoch.m.reverse1999}"
playcover_home="${PLAYCOVER_HOME:-$HOME/Library/Containers/io.playcover.PlayCover}"
app="${PC_APP:-${playcover_home}/Applications/${bundle_id}.app}"
gui_app="$PWD/dist/R1999 Mac 助手.app"

# 优先引导到原生图形应用「R1999 Mac 助手」（传 --cli 可跳过）
if [[ "${1:-}" != "--cli" ]]; then
    if [[ -d "$gui_app" ]]; then
        echo "检测到已构建的原生图形应用「R1999 Mac 助手」。"
        read -r -p "按回车直接打开图形界面，输入 c 继续使用终端向导: " choice
        if [[ "${choice:-}" != "c" && "${choice:-}" != "C" ]]; then
            open "$gui_app"
            exit 0
        fi
    elif [[ -f "$PWD/scripts/package-app.sh" ]] && command -v swift >/dev/null 2>&1; then
        echo "本仓库内置原生 macOS 图形应用「R1999 Mac 助手」（推荐，可视化向导 + 画面/输入配置）。"
        read -r -p "按回车构建并打开图形界面，输入 c 跳过并直接使用终端向导: " choice
        if [[ "${choice:-}" != "c" && "${choice:-}" != "C" ]]; then
            bash "$PWD/scripts/package-app.sh"
            open "$gui_app"
            exit 0
        fi
    fi
fi

if [[ ! -f "$app/Info.plist" ]]; then
    orig_app="${ORIG_APP:-}"
    if [[ -z "$orig_app" ]]; then
        orig_app=$(python3 -c '
import sys
sys.path.insert(0, ".")
from locate_offset import discover_game_app
p = discover_game_app(bundle_id=sys.argv[1], include_playcover=False)
if p:
    print(p)
' "$bundle_id" || true)
    fi

    if [[ -z "$orig_app" || ! -d "$orig_app" ]]; then
        echo "请先在 Mac App Store 安装 iPad 版《重返未来：1999》，或把自己的兼容 IPA 导入 PlayCover，再重新打开本程序。"
        exit 1
    fi

    original=$(python3 -c '
import sys
from pathlib import Path
sys.path.insert(0, ".")
from locate_offset import resolve_bundle
b = resolve_bundle(Path(sys.argv[1]))
if b:
    print(b)
' "$orig_app" || true)

    if [[ -z "$original" || ! -f "$original/Info.plist" ]]; then
        echo "找到 ${orig_app}，但无法识别内部应用包结构。"
        exit 1
    fi

    short_ver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$original/Info.plist" 2>/dev/null || echo "?")
    build_ver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$original/Info.plist" 2>/dev/null || echo "?")
    echo "检测到 App Store 游戏：${orig_app}（v${short_ver} build ${build_ver}）"
    echo "正在通过动态特征码验证兼容性..."
    if ! python3 extract.py --app "$orig_app"; then
        echo "动态特征码验证未通过，当前游戏版本的适配逻辑可能已重构，请查看仓库更新。"
        exit 1
    fi

    echo ""
    echo "动态特征码验证通过！将从你的 App Store 游戏副本准备本机导入包，请预留两份游戏安装包的空间。"
    read -r -p "按回车开始，按 Ctrl+C 取消。"

    ./build.sh --build-only

    mkdir -p build
    work=$(mktemp -d "$PWD/build/.prepare.XXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    mkdir "$work/Payload"
    /usr/bin/ditto "$original" "$work/Payload/1999.app"
    python3 patch_ipa.py "$work/Payload/1999.app" --shell "${OUT_EXEC:-${BUILD_DIR:-build}/1999}"
    # The iOS push notification extension is not used by the Mac game.
    # Keep the original App Store bundle intact and omit it from the import copy.
    plugin="$work/Payload/1999.app/PlugIns/Unity-TPNSExtension.appex"
    if [[ -d "$plugin" ]]; then
        mv "$plugin" "$work/"
    fi
    /usr/bin/ditto -c -k --norsrc --keepParent "$work/Payload" "$work/国服-本机导入.ipa"
    mv -f "$work/国服-本机导入.ipa" build/
    echo "已生成 build/国服-本机导入.ipa。将它拖入 PlayCover，等游戏图标出现后，再双击一次「安装.command」。"
    open -R "$PWD/build/国服-本机导入.ipa"
    exit 0
fi

echo "已经找到 PlayCover 中的游戏。请完全退出游戏。"
read -r -p "准备好后按回车部署，按 Ctrl+C 取消。"
./r1999 deploy
./r1999 install
./r1999 controls native
echo "安装完成。在 Finder 的「应用程序」中打开「重返未来：1999（PlayCover）」。"
