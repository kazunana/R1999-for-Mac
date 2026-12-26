#!/bin/bash
#
# build.sh —— 一键编译自定义启动壳 v2.0，部署进 PlayCover 的 app 目录并重签
#
#   用法:
#     ./build.sh                 # 编译 + 部署 + 重签 + 自检（默认动作）
#     ./build.sh --build-only    # 只编译到 build/，不动 PlayCover 里的东西
#     ./build.sh --deploy-only   # 跳过编译，把 build/1999 部署过去
#     ./build.sh --verify        # 只做自检（结构 / 动态特征码 / 签名）
#
#   前置:
#     - Xcode Command Line Tools（clang / codesign / otool）
#     - PlayCover 3.x 已安装（PlayTools.framework 自动从常见路径探测）
#
#   原件只读：本脚本永远不修改 Mac App Store 原版游戏包。
#

set -euo pipefail

# ============================== 可调变量 ==============================

BUNDLE_ID="${BUNDLE_ID:-com.bluepoch.m.reverse1999}"

# PlayCover 3.x 安装后的 app 落地目录（PlayCover 会把 iOS 壳结构拍平到这里）
PLAYCOVER_HOME="${PLAYCOVER_HOME:-${HOME}/Library/Containers/io.playcover.PlayCover}"
PC_APP="${PC_APP:-${PLAYCOVER_HOME}/Applications/${BUNDLE_ID}.app}"

# macCatalyst 编译目标：必须带 -macabi，否则出来的是 iOS 二进制，macOS 上跑不了
TARGET_TRIPLE="${TARGET_TRIPLE:-arm64-apple-ios18.0-macabi}"

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
ENTRY_S="${SRC_DIR}/shell/entry.s"
SHELL_M="${SRC_DIR}/shell/shell.m"

# 产物
BUILD_DIR="${BUILD_DIR:-${SRC_DIR}/build}"
OUT_EXEC="${OUT_EXEC:-${BUILD_DIR}/1999}"

# ============================== 小工具 ==============================

c_red=$'\033[31m'; c_grn=$'\033[32m'; c_ylw=$'\033[33m'; c_rst=$'\033[0m'
say()  { printf "%s==>%s %s\n" "$c_grn" "$c_rst" "$*"; }
warn() { printf "%s[!]%s %s\n" "$c_ylw" "$c_rst" "$*"; }
die()  { printf "%s[x]%s %s\n" "$c_red" "$c_rst" "$*" >&2; exit 1; }

need_file() { [ -e "$1" ] || die "缺少: $1"; }

find_playtools_dir() {
    local candidates=()
    if [ -n "${PLAYTOOLS_FW_DIR:-}" ]; then
        candidates+=("${PLAYTOOLS_FW_DIR}")
    fi
    candidates+=(
        "${HOME}/Library/Frameworks"
        "/Applications/PlayCover.app/Contents/Frameworks"
        "${HOME}/Applications/PlayCover.app/Contents/Frameworks"
    )
    local dir
    for dir in "${candidates[@]}"; do
        if [ -d "${dir}/PlayTools.framework" ]; then
            printf '%s\n' "$dir"
            return 0
        fi
    done
    return 1
}

find_orig_app() {
    if [ -n "${ORIG_APP:-}" ] && [ -d "${ORIG_APP}" ]; then
        printf '%s\n' "${ORIG_APP}"
        return 0
    fi
    local discovered
    discovered=$(python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
from locate_offset import discover_game_app
p = discover_game_app(bundle_id=sys.argv[2], include_playcover=False)
if p:
    print(p)
' "$SRC_DIR" "$BUNDLE_ID" 2>/dev/null || true)
    if [ -n "$discovered" ] && [ -d "$discovered" ]; then
        printf '%s\n' "$discovered"
        return 0
    fi
    return 1
}

# ============================== 编译 ==============================

do_build() {
    need_file "$ENTRY_S"
    need_file "$SHELL_M"
    command -v clang >/dev/null || die "没有 clang，请先装 Command Line Tools: xcode-select --install"

    mkdir -p "$BUILD_DIR"
    say "编译目标: ${TARGET_TRIPLE}"

    # 1) 汇编入口（含 0x1200 padding，避免 PlayCover 注入路径覆写代码）
    clang -c "$ENTRY_S" -o "${BUILD_DIR}/entry.o" -target "$TARGET_TRIPLE"
    say "entry.o  ✅"

    # 2) 壳本体 (v2.0: 动态特征码扫描 + 运行时配置驱动)
    clang -c "$SHELL_M" -o "${BUILD_DIR}/shell.o" \
        -target "$TARGET_TRIPLE" \
        -fobjc-arc -fblocks -O2 -Wall -Wno-unused-parameter
    say "shell.o  ✅"

    # 3) 链接（自动在常见目录查找 PlayTools.framework）
    local pt_dir
    if ! pt_dir="$(find_playtools_dir)"; then
        die "没找到 PlayTools.framework（已检查 ~/Library/Frameworks、/Applications/PlayCover.app/Contents/Frameworks、~/Applications/PlayCover.app/Contents/Frameworks）—— 请先安装并打开一次 PlayCover"
    fi
    export PLAYTOOLS_FW_DIR="$pt_dir"
    say "PlayTools: ${pt_dir}/PlayTools.framework"

    local pt_args=(
        -F "${pt_dir}"
        -Wl,-weak_framework,PlayTools
        -Wl,-rpath,"${HOME}/Library/Frameworks"
    )
    if [ "${pt_dir}" != "${HOME}/Library/Frameworks" ]; then
        pt_args+=(-Wl,-rpath,"${pt_dir}")
    fi

    clang "${BUILD_DIR}/entry.o" "${BUILD_DIR}/shell.o" -o "$OUT_EXEC" \
        -target "$TARGET_TRIPLE" \
        -framework Foundation \
        "${pt_args[@]}"
    say "产物: ${OUT_EXEC}"

    [ -f "$OUT_EXEC" ] || die "链接失败，产物不存在"
    chmod +x "$OUT_EXEC"

    # 4) 结构自检
    say "自检:"
    otool -L "$OUT_EXEC" | sed 's/^/    /'
    local entryoff
    entryoff=$(otool -l "$OUT_EXEC" | awk '/LC_MAIN/{f=1} f&&/entryoff/{print $2; f=0}')
    printf "    LC_MAIN entryoff = %s (0x%x)\n" "$entryoff" "$((entryoff))"
    if [ "$((entryoff))" -lt $((0x1200)) ]; then
        die "entryoff 小于 0x1200，可能被 PlayCover 注入字符串覆写"
    fi
    printf "    _main 反汇编: "; otool -tvV "$OUT_EXEC" | awk '/^_main:/{getline; print}'
    printf "    体积: "; ls -l "$OUT_EXEC" | awk '{print $5" 字节"}'

    local plat
    plat=$(otool -l "$OUT_EXEC" | awk '/LC_BUILD_VERSION/{f=1} f&&/platform/{print $2; f=0}')
    [ "$plat" = "6" ] && say "platform=6 (MACCATALYST) ✅" \
                      || warn "platform=${plat}，期望 6 (MACCATALYST)；PlayCover 导入时会自己改，但直接跑需确认"
}

# ============================== 部署 ==============================

do_deploy() {
    [ -d "$PC_APP" ] || die "PlayCover app 目录不存在: ${PC_APP}（先用 PlayCover 导入 IPA）"
    need_file "$OUT_EXEC"

    local pt_dir
    if pt_dir="$(find_playtools_dir)"; then
        export PLAYTOOLS_FW_DIR="$pt_dir"
    fi
    python3 "${SRC_DIR}/deploy.py" "$PC_APP" "$OUT_EXEC" "$BUNDLE_ID"
}

# ============================== 自检 ==============================

do_verify() {
    say "原件（只读参照）"
    local orig_app
    if orig_app="$(find_orig_app)"; then
        local orig_bundle="${orig_app}/Wrapper/1999.app"
        local orig_exec="${orig_bundle}/1999"
        if [ -f "$orig_exec" ]; then
            local ver bld
            ver=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${orig_bundle}/Info.plist" 2>/dev/null || echo "?")
            bld=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "${orig_bundle}/Info.plist" 2>/dev/null || echo "?")
            printf "    路径 %s  版本 %s (build %s)  引导壳 %s 字节\n" \
                "$orig_app" "$ver" "$bld" "$(stat -f%z "$orig_exec")"
        else
            printf "    路径 %s\n" "$orig_app"
        fi
    else
        warn "本机未找到 App Store 原版参照（跳过只读对比）"
    fi

    need_file "$PC_APP/Info.plist"
    local uf="${PC_APP}/Frameworks/UnityFramework.framework/UnityFramework"
    if [ -f "$uf" ]; then
        say "PlayCover 包里的 UnityFramework（动态特征码扫描）"
        printf "    flags  : "; otool -hv "$uf" | awk 'NR==4{for(i=7;i<=NF;i++) printf "%s ", $i; print ""}'
        python3 "${SRC_DIR}/locate_offset.py" "$uf" | sed 's/^/    /'
    else
        die "找不到 ${uf}"
    fi

    local pt_dir
    if pt_dir="$(find_playtools_dir)"; then
        say "PlayTools: ${pt_dir}/PlayTools.framework/PlayTools ✅"
    else
        die "找不到 PlayTools.framework"
    fi

    need_file "${PC_APP}/PlugIns/AKInterface.bundle/Contents/MacOS/AKInterface"
    say "已部署的壳"
    local exec_name
    exec_name=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "${PC_APP}/Info.plist" 2>/dev/null || echo "1999")
    need_file "${PC_APP}/${exec_name}"
    if [ -f "${PC_APP}/${exec_name}" ]; then
        otool -L "${PC_APP}/${exec_name}" | sed 's/^/    /'
        codesign -dv "${PC_APP}/${exec_name}" 2>&1 | sed 's/^/    /'
    fi

    codesign --verify --strict "$PC_APP" || die "游戏包签名校验失败"
    say "Info.plist 关键键"
    for k in CADisableMinimumFrameDurationOnPhone CADisableMinimumFrameDuration UIRequiresFullScreen; do
        printf "    %-38s = %s\n" "$k" \
            "$(/usr/libexec/PlistBuddy -c "Print :$k" "${PC_APP}/Info.plist" 2>/dev/null || echo '(缺失)')"
    done

    local cfg="${HOME}/Library/Application Support/R1999Mac/config.plist"
    if [ -f "$cfg" ]; then
        say "运行时配置 (${cfg})"
        plutil -p "$cfg" | sed 's/^/    /'
    else
        say "运行时配置: 使用默认策略（未创建 ${cfg}，可在 R1999 Mac 助手中可视化调整）"
    fi
}

# ============================== 入口 ==============================

MODE="all"
case "${1:-}" in
    --build-only)  MODE="build" ;;
    --deploy-only) MODE="deploy" ;;
    --verify)      MODE="verify" ;;
    ""|--all)      MODE="all" ;;
    -h|--help)     sed -n '2,24p' "$0"; exit 0 ;;
    *)             die "未知参数: $1（用 --help）" ;;
esac

case "$MODE" in
    build)  do_build ;;
    deploy) do_deploy ;;
    verify) do_verify ;;
    all)    do_build; do_deploy; do_verify ;;
esac
