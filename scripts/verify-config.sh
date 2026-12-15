#!/usr/bin/env bash
#
# 校验 make defconfig 之后的 .config：
#   - CORE 列表缺失 → 直接失败（否则编出来的固件不是你想要的）
#   - EXTRA 列表缺失 → 只警告（上游包名变动，不影响主功能）
#
set -uo pipefail

CONFIG="${1:-.config}"
VARIANT="${2:-standard}"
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
EOF

if [ ${#missing[@]} -gt 0 ]; then
    echo "::error::核心配置缺失："
    printf '   - %s\n' "${missing[@]}"
    exit 1
fi
echo "==> 核心配置全部就位"

# ---- 版本相关检查 ----
# passwall 与 passwall-full 都需要：应用 + Xray 开关 + xray-core
if [ "$VARIANT" = "passwall" ] || [ "$VARIANT" = "passwall-full" ]; then
    for sym in CONFIG_PACKAGE_luci-app-passwall CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray CONFIG_PACKAGE_xray-core; do
        grep -qx "$sym=y" "$CONFIG" || { echo "::error::$VARIANT 版本缺少 $sym"; exit 1; }
    done
fi

# passwall（仅 Xray）：其它内核/插件不能出现
if [ "$VARIANT" = "passwall" ]; then
    for sym in CONFIG_PACKAGE_v2ray-core CONFIG_PACKAGE_sing-box CONFIG_PACKAGE_xray-plugin \
               CONFIG_PACKAGE_v2ray-plugin CONFIG_PACKAGE_hysteria CONFIG_PACKAGE_naiveproxy \
               CONFIG_PACKAGE_tuic-client CONFIG_PACKAGE_shadowsocks-rust-sslocal \
               CONFIG_PACKAGE_shadowsocks-rust-ssserver CONFIG_PACKAGE_simple-obfs-client \
               CONFIG_PACKAGE_shadow-tls CONFIG_PACKAGE_geoview CONFIG_PACKAGE_brook \
               CONFIG_PACKAGE_haproxy; do
        if grep -qx "$sym=y" "$CONFIG"; then
            echo "::error::passwall 版本只允许 Xray 内核，却出现了 $sym"
            exit 1
        fi
    done
    echo "==> PassWall 版本检查通过（仅 Xray 内核）"
fi

# passwall-full（完整版）：所有可选内核/插件必须真的被 defconfig 选上
if [ "$VARIANT" = "passwall-full" ]; then
    for sym in CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray_Plugin \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Geodata \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Geoview \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Plugin \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Server \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Simple_Obfs \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadow_TLS \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Hysteria \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_NaiveProxy \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_tuic_client \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Brook \
               CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Haproxy \
               CONFIG_PACKAGE_sing-box CONFIG_PACKAGE_haproxy; do
        grep -qx "$sym=y" "$CONFIG" || { echo "::error::passwall-full 版本缺少 $sym"; exit 1; }
    done
    echo "==> PassWall 完整版检查通过（全部可选内核/插件已开启）"
fi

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
CONFIG_PACKAGE_luci-app-sqm
CONFIG_PACKAGE_sqm-scripts
CONFIG_PACKAGE_luci-app-ddns
CONFIG_PACKAGE_ddns-scripts
CONFIG_PACKAGE_luci-app-upnp
CONFIG_PACKAGE_miniupnpd-nftables
CONFIG_PACKAGE_luci-app-ttyd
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
