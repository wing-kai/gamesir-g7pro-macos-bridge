#!/bin/bash
# 准备 build.sh 需要的 PlayTools.framework，放到仓库的 Frameworks/（已 gitignore）。
#
#   ./playtools/build-frameworks.sh            编全部改版 + 取原版
#   ./playtools/build-frameworks.sh 3.1.0      只编指定版本的改版 + 取原版
#   ./playtools/build-frameworks.sh clean      删掉源码缓存和 Frameworks/
#
# 产物：
#   Frameworks/patched/<版本>/PlayTools.framework   改版，每个支持的 PlayCover 版本一份
#   Frameworks/PlayTools.framework.original         原版
#
# 增加一个版本：在 VERSIONS 里加上（对应上游 tag v<版本>），放一份
# playtools-v<版本>-changes.patch，并在 PlayToolsManager.swift 的 PatchVariant.all 里登记。
#
# 环境变量：
#   PLAYTOOLS_GIT   上游地址，默认 GitHub（指到本地 clone 可离线/加速）
#   DEVELOPER_DIR   Xcode 路径，默认 /Applications/Xcode.app/Contents/Developer
#
# 为什么这些框架不进 git：它们是编译产物（各 6MB+ 二进制）。改版由本目录的补丁
# 从上游源码编出；原版属于你的 PlayCover 安装，本来就在你机器上。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
SRC_ROOT="$REPO/.playtools-src"            # 上游源码缓存，每个版本一个子目录，已 gitignore
OUT="$REPO/Frameworks"
VERSIONS=(4.0.0-prerelease 3.1.0)
GIT_URL="${PLAYTOOLS_GIT:-https://github.com/PlayCover/PlayTools.git}"

if [ "${1:-}" = "clean" ]; then
    rm -rf "$SRC_ROOT" "$OUT"
    echo "✅ 已删除 $SRC_ROOT 与 $OUT"
    exit 0
fi
if [ -n "${1:-}" ]; then
    [[ " ${VERSIONS[*]} " == *" $1 "* ]] || { echo "!! 不支持的版本 $1（可选：${VERSIONS[*]}）"; exit 1; }
    VERSIONS=("$1")
fi

# 判断一个 framework 是不是改版：二进制里含 G7 Pro 桥接留下的字符串。
#
# 刻意用 `grep -a` 直接检索文件，不写成 `strings … | grep -q`。后者在 `set -o pipefail`
# 下会出现间歇性误判：grep -q 命中后立即退出并关闭管道，strings 收到 SIGPIPE 以 141
# 退出，pipefail 于是把「命中」报告为失败。文件位于页缓存时 strings 能读完则不触发，
# 刚编译完、缓存尚冷时才会出现——典型的间歇性问题。
is_patched() {
    local fw="$1" bin="$1/PlayTools"
    [ -f "$fw/Versions/A/PlayTools" ] && bin="$fw/Versions/A/PlayTools"
    [ -f "$bin" ] || return 1
    grep -qa "GameSir-G7 Pro" "$bin"
}

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[ -d "$DEVELOPER_DIR" ] || { echo "!! 找不到 Xcode：$DEVELOPER_DIR（用 DEVELOPER_DIR 指定）"; exit 1; }

mkdir -p "$OUT"

# ---------------------------------------------------------------- 改版框架

build_patched() {
    local version="$1" TAG="v$1"
    local SRC="$SRC_ROOT/$version" PATCH="$HERE/playtools-v$1-changes.patch"
    [ -f "$PATCH" ] || { echo "!! 找不到补丁 $PATCH"; exit 1; }

    echo "==> 取上游 PlayTools $TAG"
    if [ -d "$SRC/.git" ]; then
        echo "   复用 $SRC"
        git -C "$SRC" checkout -q --force "$TAG"
        git -C "$SRC" clean -qfd
    else
        rm -rf "$SRC"; mkdir -p "$SRC_ROOT"
        git clone -q --branch "$TAG" --depth 1 "$GIT_URL" "$SRC"
    fi
    git -C "$SRC" describe --tags --always | sed 's/^/   HEAD: /'

    echo "==> 打补丁"
    # 先 --check 预演：无法套用时立即中止，避免编出不完整的框架
    git -C "$SRC" apply --check "$PATCH" || {
        echo "!! 补丁无法套用。上游 $TAG 的内容可能与补丁不匹配。"
        exit 1
    }
    git -C "$SRC" apply "$PATCH"
    git -C "$SRC" diff --stat | sed 's/^/   /'

    # 补丁的核心是 PlayLoader.m 末尾追加的 G7 Pro 桥接，其余是源码在新 SDK 下编不过的兼容修复。
    echo "==> 编译（Mac Catalyst）"
    # 必须是 Mac Catalyst（platform 6）而不是纯 iOS——游戏进程是 macCatalyst，
    # iOS 平台的 dylib 会被 dyld 因平台不符拒载而直接崩。
    # FASTLANE=1 跳过 SwiftLint 脚本阶段（未装 swiftlint 会 fail）。
    xcodebuild -project "$SRC/PlayTools.xcodeproj" -scheme PlayTools -configuration Release \
        -destination 'platform=macOS,variant=Mac Catalyst' \
        -derivedDataPath "$SRC/build_cat" \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO FASTLANE=1 \
        build 2>&1 | tail -5 | sed 's/^/   /'

    local PRODUCT="$SRC/build_cat/Build/Products/Release-maccatalyst/PlayTools.framework"
    [ -d "$PRODUCT" ] || { echo "!! 编译没产出 $PRODUCT"; exit 1; }
    is_patched "$PRODUCT" || { echo "!! 产物里没有 G7 Pro 标记，补丁可能没生效"; exit 1; }

    local dest="$OUT/patched/$version"
    rm -rf "$dest"; mkdir -p "$dest"
    cp -Rp "$PRODUCT" "$dest/PlayTools.framework"
    echo "✅ 改版框架 → $dest/PlayTools.framework"
}

for version in "${VERSIONS[@]}"; do build_patched "$version"; done

# ---------------------------------------------------------------- 原版框架

echo "==> 取原版框架"
# 首选 PlayCover.app 自带的那份，它总是与已安装的版本一致；其次是 App 留下的备份；
# 最后才是现装的那份，且必须先确认它没被换成改版。
BUNDLED="/Applications/PlayCover.app/Contents/Frameworks/PlayTools.framework"
LIVE="$HOME/Library/Frameworks/PlayTools.framework"
BAK="$HOME/Library/Frameworks/PlayTools.framework.g7bak"
pick_original() {
    for candidate in "$BUNDLED" "$BAK" "$LIVE"; do
        [ -d "$candidate" ] || continue
        if ! is_patched "$candidate"; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}
if ORIGINAL="$(pick_original)"; then
    rm -rf "$OUT/PlayTools.framework.original"
    cp -Rp "$ORIGINAL" "$OUT/PlayTools.framework.original"
    echo "✅ 原版框架 → $OUT/PlayTools.framework.original（来自 $ORIGINAL）"
else
    echo "!! 找不到原版 PlayTools.framework。"
    echo "   在 PlayCover.app、$BAK 和 $LIVE 里都没找到「不含 G7 Pro 标记」的框架。"
    echo "   请先安装 PlayCover 并至少运行一次，让它把原版 PlayTools 装到 ~/Library/Frameworks。"
    exit 1
fi

echo ""
echo "框架就绪，接着跑：./build.sh"
