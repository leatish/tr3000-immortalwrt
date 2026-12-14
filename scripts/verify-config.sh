#!/usr/bin/env bash
#
# 校验 make defconfig 之后的 .config：
#   - CORE 列表缺失 → 直接失败（否则编出来的固件不是你想要的）
#   - EXTRA 列表缺失 → 只警告（上游包名变动，不影响主功能）
#
set -uo pipefail

CONFIG="${1:-.config}"
[ -f "$CONFIG" ] || { echo "找不到 $CONFIG"; exit 1; }

missing=()
while IFS= read -r sym; do
    [ -z "$sym" ] && continue
    grep -qx "$sym=y" "$CONFIG" || missing+=("$sym")
done <<'EOF'
CONFIG_TARGET_mediatek
CONFIG_TARGET_mediatek_filogic
CONFIG_TARGET_mediatek_filogic_DEVICE_cudy_tr3000-v1
CONFIG_PACKAGE_kmod-mt7915e
CONFIG_PACKAGE_kmod-mt7981-firmware
CONFIG_PACKAGE_wpad-openssl
CONFIG_PACKAGE_luci
CONFIG_PACKAGE_wireguard-tools
CONFIG_PACKAGE_luci-proto-wireguard
CONFIG_PACKAGE_kmod-usb3
CONFIG_PACKAGE_kmod-tun
CONFIG_PACKAGE_luci-theme-argon
CONFIG_PACKAGE_luci-ssl-openssl
CONFIG_PACKAGE_libustream-openssl
CONFIG_PACKAGE_kmod-bluetooth
CONFIG_PACKAGE_kmod-btusb
EOF

if [ ${#missing[@]} -gt 0 ]; then
    echo "::error::核心配置缺失："
    printf '   - %s\n' "${missing[@]}"
    exit 1
fi
echo "==> 核心配置全部就位"

# 分区补丁复核
grep -q 'IMAGE_SIZE := 112M' target/linux/mediatek/image/filogic.mk \
    && echo "==> 112M 镜像大小补丁已生效" \
    || { echo "::error::filogic.mk 没有 112M 补丁"; exit 1; }
grep -q 'reg = <0x5c0000 0x7000000>;' target/linux/mediatek/dts/mt7981b-cudy-tr3000-v1.dtsi \
    && echo "==> 112M ubi 分区补丁已生效" \
    || { echo "::error::DTS 没有 112M 分区"; exit 1; }

extra=()
while IFS= read -r sym; do
    [ -z "$sym" ] && continue
    grep -qx "$sym=y" "$CONFIG" || extra+=("$sym")
done <<'EOF'
CONFIG_PACKAGE_luci-app-argon-config
CONFIG_PACKAGE_luci-app-wireguard
CONFIG_PACKAGE_luci-app-sqm
CONFIG_PACKAGE_sqm-scripts
CONFIG_PACKAGE_luci-app-ddns
CONFIG_PACKAGE_ddns-scripts
CONFIG_PACKAGE_luci-app-upnp
CONFIG_PACKAGE_miniupnpd-nftables
CONFIG_PACKAGE_luci-app-ttyd
CONFIG_PACKAGE_luci-app-filetransfer
CONFIG_PACKAGE_kmod-bluetooth
CONFIG_PACKAGE_kmod-btusb
CONFIG_PACKAGE_kmod-bnep
CONFIG_PACKAGE_bluez-daemon
CONFIG_PACKAGE_bluez-utils
CONFIG_PACKAGE_kmod-fs-exfat
CONFIG_PACKAGE_kmod-fs-ntfs3
CONFIG_PACKAGE_kmod-usb-net-rtl8152
CONFIG_PACKAGE_kmod-usb-serial-ch341
CONFIG_PACKAGE_block-mount
CONFIG_PACKAGE_automount
CONFIG_PACKAGE_ttyd
CONFIG_PACKAGE_htop
CONFIG_PACKAGE_iperf3
EOF

if [ ${#extra[@]} -gt 0 ]; then
    echo "::warning::以下可选项没有进配置（包名可能变了，不影响主功能）："
    printf '   ? %s\n' "${extra[@]}"
fi

# ---- 互斥检查：这些包同时被选中会在 package/install 阶段抢同一个文件 ----
conflicts=0
check_one() {  # $1=组名  $2..=互斥符号
    local name="$1"; shift
    local hit=()
    for sym in "$@"; do
        grep -qx "$sym=y" "$CONFIG" && hit+=("$sym")
    done
    if [ ${#hit[@]} -gt 1 ]; then
        echo "::error::互斥包同时被选中（$name）: ${hit[*]}"
        conflicts=1
    fi
}
check_one "libustream" CONFIG_PACKAGE_libustream-openssl CONFIG_PACKAGE_libustream-mbedtls CONFIG_PACKAGE_libustream-wolfssl
check_one "px5g"       CONFIG_PACKAGE_px5g-openssl CONFIG_PACKAGE_px5g-mbedtls CONFIG_PACKAGE_px5g-wolfssl
check_one "wpad"       CONFIG_PACKAGE_wpad-openssl CONFIG_PACKAGE_wpad-basic-mbedtls CONFIG_PACKAGE_wpad-basic-wolfssl CONFIG_PACKAGE_wpad-mbedtls CONFIG_PACKAGE_wpad-wolfssl
if [ "$conflicts" -ne 0 ]; then
    exit 1
fi
echo "==> 互斥包检查通过"

echo "==> 已启用软件包数量: $(grep -c '^CONFIG_PACKAGE_.*=y' "$CONFIG")"
