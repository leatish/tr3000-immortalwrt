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

# 复核 1：默认主题靠 99-tr3000-112m 写 luci.themes / mediaurlbase，必须有这个文件
UCI_DEFAULT=files/etc/uci-defaults/99-tr3000-112m
[ -f "$UCI_DEFAULT" ] || { echo "::error::缺少 $UCI_DEFAULT"; exit 1; }
grep -q "luci.themes.Argon" "$UCI_DEFAULT" \
    || { echo "::error::$UCI_DEFAULT 没有注册 luci.themes.Argon（主题下拉会空）"; exit 1; }
grep -q "luci.main.mediaurlbase='/luci-static/argon'" "$UCI_DEFAULT" \
    || { echo "::error::$UCI_DEFAULT 没有设置 mediaurlbase=argon"; exit 1; }

# 复核 2：禁止整体覆盖 /etc/config/luci 而丢掉 themes 段
#   themes 段由 luci-base 的默认配置提供、主题包的 30_luci-theme-* 脚本往里注册；
#   覆盖后主题下拉会变成空列表（历史教训）。
if [ -f files/etc/config/luci ]; then
    grep -q "config internal themes" files/etc/config/luci \
        || { echo "::error::files/etc/config/luci 覆盖了默认配置但缺 config internal themes 段"; exit 1; }
fi

echo "==> [diy-part2] 完成"
