#!/bin/bash
# Flash Ubuntu 24.04 Core + Linux 6.6 (SOM-RK3399v2 / RK3399) via USB using official upgrade_tool
# Usage: ./flash-noble-6.6.sh [upgrade_tool path]
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
DIR="$ROOT/ubuntu-noble-6.6-arm64"
UT="${1:-${UPGRADE_TOOL:-/home/fy/ws/rk3399-flash-tools/upgrade_tool/upgrade_tool_v2.17_for_linux/upgrade_tool}}"
[ -x "$UT" ] || UT="/usr/local/sbin/upgrade_tool"
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

echo "== device list"
$SUDO "$UT" ld
# Maskrom 下先下载 loader（若已在 Loader 模式可能报不支持，忽略）
$SUDO "$UT" db "$DIR/MiniLoaderAll.bin" || true
sleep 1
echo "== write GPT partition table (parameter.txt)"
$SUDO "$UT" di -p "$DIR/parameter.txt"
echo "== write loaders: idbloader at sector 0x40 AND 0x440 (BootROM compatible copy)"
$SUDO "$UT" wl 0x40 "$DIR/idbloader.img"
$SUDO "$UT" wl 0x440 "$DIR/idbloader.img"
echo "== write uboot/trust/misc/resource/kernel/boot"
$SUDO "$UT" di -u "$DIR/uboot.img" -t "$DIR/trust.img" -m "$DIR/misc.img" -re "$DIR/resource.img" -k "$DIR/kernel.img" -b "$DIR/boot.img"
echo "== write dtbo (sector 0xa000)"
$SUDO "$UT" wl 0xa000 "$DIR/dtbo.img"
echo "== write rootfs (sector 0x40000, size 0x780000 sectors, sparse supported)"
$SUDO "$UT" wl 0x40000 0x780000 "$DIR/rootfs.img"
echo "== write userdata (sector 0x7c0000, sparse supported)"
$SUDO "$UT" wl 0x7c0000 0x155efc0 "$DIR/userdata.img"
echo "== reset device"
$SUDO "$UT" rd
echo "Done. 6.6 system: WiFi auto-connect, root autologin, ssh root/root (default). Board should boot from eMMC."
