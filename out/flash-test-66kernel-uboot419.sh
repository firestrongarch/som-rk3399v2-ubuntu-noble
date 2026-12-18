#!/bin/bash
# 交叉测试：4.19 U-Boot/trust/idbloader + 6.6 kernel/resource/boot/dtbo/rootfs
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
DIR="$ROOT/test-66kernel-uboot419"
UT="${1:-${UPGRADE_TOOL:-/home/fy/ws/rk3399-flash-tools/upgrade_tool/upgrade_tool_v2.17_for_linux/upgrade_tool}}"
[ -x "$UT" ] || UT="/usr/local/sbin/upgrade_tool"
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

$SUDO "$UT" ld
$SUDO "$UT" db "$DIR/MiniLoaderAll.bin" || true
sleep 1
$SUDO "$UT" di -p "$DIR/parameter.txt"
$SUDO "$UT" wl 0x40 "$DIR/idbloader.img"
$SUDO "$UT" wl 0x440 "$DIR/idbloader.img"
$SUDO "$UT" di -u "$DIR/uboot.img" -t "$DIR/trust.img" -m "$DIR/misc.img" -re "$DIR/resource.img" -k "$DIR/kernel.img" -b "$DIR/boot.img"
$SUDO "$UT" wl 0xa000 "$DIR/dtbo.img"
$SUDO "$UT" wl 0x40000 0x780000 "$DIR/rootfs.img"
$SUDO "$UT" wl 0x7c0000 0x155efc0 "$DIR/userdata.img"
$SUDO "$UT" rd
echo "Done test image (4.19 uboot + 6.6 kernel). root password: root"
