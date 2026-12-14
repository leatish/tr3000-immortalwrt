#!/usr/bin/env bash
#
# 第二步：把 files/ 覆盖进源码根目录（默认配置、banner 等）
#
set -euo pipefail

WORK="${GITHUB_WORKSPACE:-$(cd "$(dirname "$0")/.." && pwd)}"

echo "==> [diy-part2] 覆盖自定义文件"
if [ -d "$WORK/files" ]; then
    cp -rf "$WORK/files/." ./
    chmod -R 0755 files/etc/uci-defaults 2>/dev/null || true
    find files -type f | sed 's/^/    + /'
else
    echo "    (没有 files/ 目录，跳过)"
fi

echo "==> [diy-part2] 完成"
