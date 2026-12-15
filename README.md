# ImmortalWrt 24.10 · Cudy TR3000 · 112M 大分区 · GitHub Actions 云编译

在 GitHub 上全自动编译 **ImmortalWrt 24.10（openwrt-24.10）** 的 Cudy TR3000 固件：

| 项目 | 取值 |
|---|---|
| 设备 | `cudy_tr3000-v1`（MT7981B / 256MB RAM / 128MiB SPI-NAND） |
| 分区 | ubi 起点 `0x5c0000`，长度 `0x7000000`（**112 MiB**，uboot 112/114 双支持，本仓库按 112 出） |
| 镜像大小 | `IMAGE_SIZE := 112M` |
| WiFi | **mt76 开源驱动**（`kmod-mt7915e` + `kmod-mt7981-firmware` + `mt7981-wo-firmware`），未使用闭源 mtwifi |
| VPN | WireGuard（`kmod-wireguard` / `wireguard-tools` / LuCI 协议与状态页） |
| 蓝牙 | `kmod-bluetooth` + `kmod-btusb` + `kmod-bnep` + `bluez-daemon`/`bluez-utils`（可做 BT-PAN 组网） |
| kmod | USB3、UAS、ext4/vfat/exfat/ntfs3/f2fs、cp936 中文名、USB 网卡（rtl8152/aqc111/cdc-ether/rndis/ipheth）、USB 串口（ch341/cp210x/ftdi/pl2303/option）、tun、cake+ifb |
| 应用 | LuCI 中文 + Argon 主题、SQM、DDNS、UPnP、ttyd、文件传输、block-mount 自动挂载、htop/nano/bash/iperf3 |
| 默认 | LAN `192.168.10.1`，主机名 `TR3000`，root 密码为空 |
| 默认主题 | **Argon**（由 `99-tr3000-112m` 写入 `luci.themes.Argon` 与 `luci.main.mediaurlbase`；不覆盖 `/etc/config/luci`，避免丢 themes 段导致主题下拉为空） |
| 版本 | `standard`（默认，不含 PassWall）/ `passwall`（仅 `luci-app-passwall` + `xray-core` + geoip/geosite 数据）/ `passwall-full`（PassWall 全部可选内核与插件） |

## 仓库结构

```
.github/workflows/build.yml     GitHub Actions 流水线（workflow_dispatch 可选 variant）
configs/tr3000_112m.config      编译用 .config（种子配置，defconfig 自动补全依赖）
configs/passwall.config         PassWall 版本附加片段（仅 Xray 内核）
configs/passwall-full.config    PassWall 完整版附加片段（全部内核/插件）
scripts/diy-part1.sh            feeds + 112M 分区补丁（DTS / filogic.mk）
scripts/diy-part2.sh            把 files/ 覆盖进源码
scripts/verify-config.sh        defconfig 后校验核心选项与版本选项
files/etc/uci-defaults/…        首启动默认值（LAN IP / 主机名 / 主题注册）
```

## 用法

### 1. 建仓库并推送

```bash
git init
git add .
git commit -m "TR3000 112M build"
git branch -M main
git remote add origin https://github.com/<你的用户名>/<仓库名>.git
git push -u origin main
```

推送后 Actions 自动开跑（默认 `standard` 版本）；也可以在仓库 **Actions → Build TR3000 112M → Run workflow** 手动触发，**variant** 选 `passwall`（仅 Xray 内核，产物名带 `-passwall`）或 `passwall-full`（完整版，产物名带 `-passwall-full`）。
编译约 2～3.5 小时（首次），之后有 `dl` 和 `ccache` 缓存会快很多。

### 1.5 PassWall 版本说明（`passwall` / `passwall-full`）

`passwall` 版本在基础配置上追加 `configs/passwall.config`：

- 启用：`luci-app-passwall`、`luci-app-passwall_INCLUDE_Xray`、`xray-core`、`v2ray-geoip` / `v2ray-geosite`（只是数据，不是内核）
- 关闭：`sing-box`、`v2ray-core`、`xray-plugin`、`v2ray-plugin`、`hysteria`、`naiveproxy`、`tuic-client`、`shadowsocks-rust`、`simple-obfs`、`shadow-tls`、`geoview`、`brook`、`haproxy` 等全部 PassWall 可选内核/插件
- 自动依赖：`chinadns-ng`、`dns2socks`、`microsocks`、`tcping`、`ipt2socks`、`kmod-nft-socket/tproxy/nat` 等由 passwall 依赖带入
- `passwall-full` 追加 `configs/passwall-full.config`，开启全部 INCLUDE 选项（Xray/SingBox/Shadowsocks-Rust/Shadow-TLS/Simple-Obfs/Hysteria/NaiveProxy/tuic/Haproxy/geoview/v2ray-plugin/xray-plugin（上游 Kconfig 没有定义 Brook 选项目前无法开启）），校验会确认这些包真的被选上
- 校验：`verify-config.sh` 在 `passwall` 模式下会检查 `xray-core` 必须存在、其它内核不能出现

### 2. 取产物

跑完后在 **Release**（tag 形如 `tr3000-112m-build-7`）或 **Actions → 本次 run → Artifacts** 下载：

- `immortalwrt-24.10-tr3000-112m-squashfs-sysupgrade.bin` ← **要刷的就是这个**
- `kmods-aarch64_cortex-a53.tar.gz`、`packages-aarch64_cortex-a53.tar.gz` ← 以后 `opkg install` 用的同源 ipk
- `config.buildinfo`、`manifest.txt`、`sha256sums.txt`

## 刷机

前提：机器已经是 **112M 分区表的 uboot**（你说的 `mod-112M`）。

1. 电脑网线接 TR3000 的 LAN，进 bootloader 的 Web 恢复页（通常是开机按住 reset，或 192.168.1.1）。
2. 选 **112M / mod-112M** 布局（本仓库镜像按 `0x5c0000` + `0x7000000` 出），上传 `…-squashfs-sysupgrade.bin`。
3. **不要**勾选保留配置（原厂/NAND 布局不同，保留会起不来）。
4. 刷完自动重启，进 `http://192.168.10.1`，root 密码为空，第一件事去「系统 → 管理权」设密码。

### 刷前务必核对分区数值

这台机器的 `/proc/mtd` 实测：

```
mtd0 BL2        0x00100000 @ 0x00000000
mtd1 u-boot-env 0x00080000 @ 0x00100000
mtd2 Factory    0x00200000 @ 0x00180000
mtd3 bdinfo     0x00040000 @ 0x00380000
mtd4 FIP        0x00200000 @ 0x003c0000
mtd5 ubi        0x07200000 @ 0x005c0000   ← 114 MiB
```

bootloader **112M / 114M 两种镜像都接受**，本仓库固定按 **112M** 出（`0x7000000`，即 `0x5c0000 + 0x7000000 = 0x75c0000`，落在 128MiB 内），尾部剩下的约 10MiB 不划进固件，属于正常。要改回 114M 或换机器，只改 `scripts/diy-part1.sh` 顶部三行：

```sh
UBI_OFFSET=0x5c0000
UBI_SIZE=0x7000000      # 112MiB；改 114M 就写 0x7200000
IMAGE_SIZE=112M
```

脚本里有越界检查（offset+size ≤ 128MiB）和改动复核，写错会直接编译失败，不会悄悄出一个错固件。

## 刷完自检

```bash
df -h | grep overlay        # 可用空间应该 ~100MB 级别
ubus call system board      # model 应为 Cudy TR3000 v1
iwinfo | head -20           # 无线用的是 mt76（driver: mt7915e / mt7981）
wg --version                # WireGuard 工具
lsmod | grep -E 'bnep|btusb|bluetooth'
```

## 起不来怎么办

112M uboot 一般自带 Web 恢复页（TFTP 或直接上传），断电重进 bootloader 页面重刷即可，不需要拆机。真砖了再用 CH341A/SNAND 编程器。

## 想改配置

- 加减软件包：改 `configs/tr3000_112m.config`，push 即重编。
- 换源码版本：改 `.github/workflows/build.yml` 里的 `REPO_COMMIT`（置空则跟 `openwrt-24.10` 分支最新）。
- 换分区：改 `scripts/diy-part1.sh` 顶部三行。

## 说明

- 本仓库**不产出 uboot**。你已有 112M uboot，再刷官方 ubootmod 的 BL2/FIP 会与现有分区表冲突。
- `mt76` 是开源驱动，802.11k/v/r、WPA3 依赖 `wpad-openssl`（已替换掉默认的 `wpad-basic-mbedtls`）。
- 蓝牙 PAN 需要插 USB 蓝牙适配器；部分适配器要额外固件，刷完可 `opkg install` 对应 `*-firmware` 包。
