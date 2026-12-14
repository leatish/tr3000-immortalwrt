#!/usr/bin/env bash
#
# 第二步：把本仓库 files/ 放进 OpenWrt 的 files/ 目录
#   OpenWrt 的镜像构建只会把 $(TOPDIR)/files 合并进 rootfs（见 include/rootfs.mk），
#   所以必须复制到 openwrt/files/，不能铺到源码根目录。
#
set -euo pipefail

WORK="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"

echo "==> [diy-part2] 合并自定义文件到 openwrt/files/"
if [ -d "$WORK/files" ]; then
    mkdir -p files
    cp -a "$WORK/files/." ./files/
    chmod -R 0755 files/etc/uci-defaults 2>/dev/null || true
    find files -type f | sort | sed 's/^/    + /'
else
    echo "    (没有 files/ 目录，跳过)"
fi

# 复核：两个关键文件必须到位，否则 Argon 默认主题不会生效
for f in files/etc/config/luci files/etc/uci-defaults/99-tr3000-112m; do
    [ -f "$f" ] || { echo "::error::缺少 $f"; exit 1; }
done
grep -q "mediaurlbase '/luci-static/argon'" files/etc/config/luci \
    || { echo "::error::files/etc/config/luci 里没有 argon mediaurlbase"; exit 1; }

echo "==> [diy-part2] 完成"
