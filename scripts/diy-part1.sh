#!/usr/bin/env bash
#
# 第一步：feeds + 把 Cudy TR3000 改成 112M 大分区
# 由 .github/workflows/build.yml 在 openwrt/ 源码根目录内调用。
#
set -euo pipefail

# ---------------------------------------------------------------------------
# 大分区参数：按用户要求取 112 MiB
#   uboot 同时支持 112M / 114M 两种镜像尺寸，此处固定用 112M：
#   ubi = 0x5c0000 + 0x7000000 = 0x75c0000（仍落在 128MiB 内）
# 若换机器/换 bootloader，只改这三行。
# ---------------------------------------------------------------------------
UBI_OFFSET=0x5c0000
UBI_SIZE=0x7000000
IMAGE_SIZE=112M

echo "==> [diy-part1] 更新 feeds"
./scripts/feeds update -a
./scripts/feeds install -a

echo "==> [diy-part1] 修改 DTS 与镜像定义（${UBI_OFFSET}/${UBI_SIZE}, ${IMAGE_SIZE}）"

# ---------------------------------------------------------------------------
# gn 是 NaiveProxy 的构建依赖（host 包）。
# gn 的 build/gen.py 在 Linux 上默认用 clang++，而 GitHub ubuntu-22.04 镜像里
# 的 clang 13/14/15 都不认 -std=c++23；g++ 11 认。这里强制 gn 用 g++。
# ---------------------------------------------------------------------------
echo "==> [diy-part1] 打补丁：gn 用 g++ 而不是 clang++"
python3 - feeds/packages/devel/gn/Makefile <<'GNPATCH'
import pathlib
import sys

p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("    (没有 gn Makefile，跳过)")
    raise SystemExit(0)

s = p.read_text(encoding="utf-8")
old = "$(PYTHON) $(HOST_BUILD_DIR)/build/gen.py"
new = "CXX=g++ $(PYTHON) $(HOST_BUILD_DIR)/build/gen.py"
if "CXX=g++ $(PYTHON)" in s:
    print("    已经打过补丁")
elif old in s:
    p.write_text(s.replace(old, new), encoding="utf-8")
    print("    已改：CXX=g++ $(PYTHON) ...")
else:
    raise SystemExit("gn Makefile 里找不到 gen.py 调用，上游可能变了")
GNPATCH

python3 - "$UBI_OFFSET" "$UBI_SIZE" "$IMAGE_SIZE" <<'PYEOF'
import pathlib
import re
import sys

off, size, imgsize = sys.argv[1], sys.argv[2], sys.argv[3]
off_i, size_i = int(off, 16), int(size, 16)
FLASH = 0x8000000  # 128MiB SPI-NAND

if off_i + size_i > FLASH:
    sys.exit(f"分区越界: {off}+{size} > 128MiB")

changed = []

# --- 1) dtsi: 给 ubi 分区补上 / 改正 reg ------------------------------------
dtsi = pathlib.Path("target/linux/mediatek/dts/mt7981b-cudy-tr3000-v1.dtsi")
text = dtsi.read_text(encoding="utf-8")
m = re.search(r"ubi: partition@5c0000 \{.*?\};", text, re.S)
if not m:
    sys.exit("找不到 ubi: partition@5c0000 节点，上游结构可能变了")

block = m.group(0)
label_line = '\t\t\t\tlabel = "ubi";'
if label_line not in block:
    sys.exit("ubi 节点内找不到 label = \"ubi\"; 行")

if re.search(r"\breg\s*=\s*<0x[0-9a-fA-F]+\s+0x[0-9a-fA-F]+>;", block):
    new_block = re.sub(r"\breg\s*=\s*<0x[0-9a-fA-F]+\s+0x[0-9a-fA-F]+>;",
                       f"reg = <{off} {size}>;", block)
else:
    new_block = block.replace(label_line, f"{label_line}\n\t\t\t\treg = <{off} {size}>;")

if new_block != block:
    text = text.replace(block, new_block)
    dtsi.write_text(text, encoding="utf-8")
    changed.append(f"dtsi ubi -> <{off} {size}>")

# --- 2) 任何 tr3000 的 .dts 里已有的 &ubi { reg = ... } 也同步 ---------------
dts_dir = pathlib.Path("target/linux/mediatek/dts")
for dts in dts_dir.glob("mt7981b-cudy-tr3000*.dts"):
    t = dts.read_text(encoding="utf-8")
    if "&ubi" not in t:
        continue
    new_t = re.sub(r"(&ubi\s*\{[^}]*?reg\s*=\s*<0x[0-9a-fA-F]+\s+)0x[0-9a-fA-F]+(>;)",
                   rf"\g<1>{size}\g<2>", t, count=1)
    if new_t != t:
        dts.write_text(new_t, encoding="utf-8")
        changed.append(f"{dts.name} &ubi -> {size}")

# --- 3) filogic.mk: 扩大 IMAGE_SIZE ----------------------------------------
mk = pathlib.Path("target/linux/mediatek/image/filogic.mk")
s = mk.read_text(encoding="utf-8")
start = s.index("define Device/cudy_tr3000-v1\n")
end = s.index("endef", start)
block = s[start:end]
if "IMAGE_SIZE := 65536k" not in block:
    sys.exit("filogic.mk 里 cudy_tr3000-v1 的 IMAGE_SIZE 不是 65536k，上游已改动，请检查")
s = s[:start] + block.replace("IMAGE_SIZE := 65536k", f"IMAGE_SIZE := {imgsize}") + s[end:]
mk.write_text(s, encoding="utf-8")
changed.append(f"filogic.mk IMAGE_SIZE -> {imgsize}")

print("\n".join(f"    * {c}" for c in changed))
if not changed:
    sys.exit("没有产生任何改动，补丁失效")

# 复核
dtsi_text = dtsi.read_text(encoding="utf-8")
assert f"reg = <{off} {size}>;" in dtsi_text, "dtsi 复核失败"
assert f"IMAGE_SIZE := {imgsize}" in mk.read_text(encoding="utf-8"), "filogic.mk 复核失败"
print("    * 复核通过")
PYEOF

echo "==> [diy-part1] 完成"
