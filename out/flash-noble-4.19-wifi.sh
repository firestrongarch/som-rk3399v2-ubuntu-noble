#!/bin/bash
# Flash Ubuntu 24.04 Core + Linux 4.19 (WiFi auto-connect + root autologin) to SOM-RK3399v2
# Usage: ./flash-noble-4.19-wifi.sh [upgrade_tool path]
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
DIR="$ROOT/ubuntu-noble-4.19-wifi-arm64"
UT="${1:-${UPGRADE_TOOL:-/home/fy/ws/rk3399-flash-tools/upgrade_tool/upgrade_tool_v2.17_for_linux/upgrade_tool}}"
[ -x "$UT" ] || UT="/usr/local/sbin/upgrade_tool"
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

$SUDO "$UT" ld
# Maskrom 下先下载 loader（若已在 Loader 模式可能报不支持，忽略）
$SUDO "$UT" db "$DIR/MiniLoaderAll.bin" || true
sleep 1
$SUDO "$UT" di -p "$DIR/parameter.txt"
$SUDO "$UT" wl 0x40 "$DIR/idbloader.img"
$SUDO "$UT" wl 0x440 "$DIR/idbloader.img"
$SUDO "$UT" di -u "$DIR/uboot.img" -t "$DIR/trust.img" -m "$DIR/misc.img" -re "$DIR/resource.img" -k "$DIR/kernel.img" -b "$DIR/boot.img"
$SUDO "$UT" wl 0xa000 "$DIR/dtbo.img"
$SUDO "$UT" wl 0x40000 0x3c0000 "$DIR/rootfs.img"
$SUDO "$UT" wl 0x400000 0x64000 "$DIR/userdata.img"
$SUDO "$UT" rd
echo "Done. WiFi auto-connect configured (SSID stored in image); root autologin on console+serial; ssh root/root (default) or pi/pi"
