#!/bin/bash
# 一行安装：终端下载的文件不带 com.apple.quarantine，装完不需要任何放行操作。
#
#   curl -fsSL https://raw.githubusercontent.com/29dev-code/Spacedown/master/scripts/install.sh | bash
#
# 装指定版本：... | bash -s -- 1.0.24
set -euo pipefail

REPO="29dev-code/Spacedown"
APP="Spacedown"
BUNDLE_ID="cn.29dev.Spacedown"

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
    # 跟 releases/latest 的跳转拿 tag，比解析 API 的 JSON 少一层依赖。
    # 这条链路会偶发 502，重试几次；全失败时提示用户手动指定版本。
    TAG=$(curl -fsSLI --retry 6 --retry-delay 2 --retry-all-errors --connect-timeout 15 \
        -o /dev/null -w '%{url_effective}' \
        "https://github.com/$REPO/releases/latest" 2>/dev/null || true)
    VERSION="${TAG##*/tag/v}"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || { echo "拿不到版本号（得到：${VERSION:-空}）。可手动指定：bash install.sh 1.0.24"; exit 1; }

URL="https://github.com/$REPO/releases/download/v$VERSION/$APP-$VERSION.dmg"
# 国内直连 GitHub 的 release 资产偶发 502，给一个自建镜像的出口
if [[ -n "${SPACEDOWN_MIRROR:-}" ]]; then
    URL="${SPACEDOWN_MIRROR%/}/$APP-$VERSION.dmg"
fi

TMP=$(mktemp -d)
MNT="$TMP/mnt"
mkdir -p "$MNT"

cleanup() {
    hdiutil detach "$MNT" -quiet 2>/dev/null || true
    rm -rf "$TMP"
}
trap cleanup EXIT

echo "==> Spacedown $VERSION"
if [[ -n "${SPACEDOWN_DMG:-}" ]]; then
    # 已经用 AirDrop / U 盘拿到 dmg 时，跳过下载
    echo "    使用本地安装包 $SPACEDOWN_DMG"
    cp "$SPACEDOWN_DMG" "$TMP/$APP.dmg"
else
    echo "    $URL"
    # 重试而不是让用户重跑：502 是这条链路上的常态，不是脚本的问题
    curl -fL --retry 6 --retry-delay 2 --retry-all-errors --connect-timeout 15 \
        --progress-bar -o "$TMP/$APP.dmg" "$URL"
fi

echo "==> 挂载"
hdiutil attach "$TMP/$APP.dmg" -nobrowse -quiet -mountpoint "$MNT"

if [[ -d "/Applications/$APP.app" ]]; then
    # 只删确认是自己家的 bundle，路径写错时不至于误伤同名应用
    CURRENT=$(/usr/bin/plutil -extract CFBundleIdentifier raw \
        "/Applications/$APP.app/Contents/Info.plist" 2>/dev/null || echo "")
    [[ "$CURRENT" == "$BUNDLE_ID" ]] \
        || { echo "「/Applications/$APP.app」不是 Spacedown（$CURRENT），停止"; exit 1; }
    echo "==> 替换已安装的旧版本"
    rm -rf "/Applications/$APP.app"
fi

echo "==> 复制到「应用程序」"
ditto "$MNT/$APP.app" "/Applications/$APP.app"
# 终端下载本来就没有这个标记；存在时清一遍，不存在时 xattr 报错可忽略
xattr -dr com.apple.quarantine "/Applications/$APP.app" 2>/dev/null || true

echo "==> 完成。启动一次，让 LaunchServices 登记 Quick Look 扩展"
open -a "/Applications/$APP.app"
