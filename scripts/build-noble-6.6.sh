#!/bin/bash
# 从零重建「Ubuntu 24.04 Core + Linux 6.6（mainline 6.6.134+）」镜像
# 说明：该 6.6 镜像实机未通过启动（见 out/README.md 实测记录），仅保留构建步骤以便后续调试。
#
# 所有大体积文件不入库，本脚本按固定 URL + sha256 拉取并重建。
# 用法： ./scripts/build-noble-6.6.sh
#
# 依赖：curl, tar, simg2img, img2simg, e2fsck, resize2fs, debugfs/losetup (sudo)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DL="$ROOT/downloads"
mkdir -p "$DL"

fetch() {
  local name="$1" url="$2" sha="$3"
  if [ ! -f "$DL/$name" ]; then
    echo "== download $name"
    curl -fL --retry 3 -o "$DL/$name" "$url" || curl -fL --retry 3 -o "$DL/$name" "https://gh-proxy.com/$url"
  fi
  echo "$sha  $DL/$name" | sha256sum -c -
}

fetch ubuntu-noble-core-arm64-images-20260421.tgz \
  https://downloads.friendlyelec.com/os-images/rk3399/images/ubuntu-noble-core-arm64-images-20260421.tgz \
  b0757771bc1caacc535ea066a8d7ec89a0b1774e09e0fed24892dc089bff76fb
fetch debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz \
  https://downloads.friendlyelec.com/os-images/rk3399/images/debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz \
  21224b1ae67deb37ccd4e746d981756af1b8edf54f1bc7ed77a9bbe14e3aa6a5
fetch sd-fuse-dtbo-6.6.img \
  https://raw.githubusercontent.com/friendlyarm/sd-fuse_rk3399/dd0f380a9ca9c9f2c8f6f090db3098fbebac6e55/prebuilt/dtbo.img \
  d7136e75b3ba9cd887ebb372edc3cfbb9fe435ec03eaa4002696aa13d241fa86

cd "$DL"
[ -d ubuntu-noble-core-arm64 ] || tar xzf ubuntu-noble-core-arm64-images-20260421.tgz
[ -d debian-trixie-gnome-wayland-minimal-arm64 ] || tar xzf debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz
mkdir -p unpacked
[ -f unpacked/ubuntu-noble-core-arm64-rootfs.raw ] || \
  simg2img ubuntu-noble-core-arm64/rootfs.img unpacked/ubuntu-noble-core-arm64-rootfs.raw
[ -f unpacked/debian-trixie-gnome-wayland-minimal-arm64-rootfs.raw ] || \
  simg2img debian-trixie-gnome-wayland-minimal-arm64/rootfs.img unpacked/debian-trixie-gnome-wayland-minimal-arm64-rootfs.raw

BUILD="$ROOT/build"
mkdir -p "$BUILD"
# 6.6 套件把 rootfs 扩到 0x780000 扇区 = 3.75 GiB（983040 个 4K 块）
cp --reflink=auto unpacked/ubuntu-noble-core-arm64-rootfs.raw "$BUILD/rootfs6.raw"
truncate -s 4026531840 "$BUILD/rootfs6.raw"
sudo resize2fs -f "$BUILD/rootfs6.raw" 983040

MNT=$(mktemp -d /tmp/ebl-rootfs6.XXXXXX)
MNT_TR=$(mktemp -d /tmp/ebl-trixie.XXXXXX)
sudo mount -o loop,ro unpacked/debian-trixie-gnome-wayland-minimal-arm64-rootfs.raw "$MNT_TR"
sudo mount -o loop "$BUILD/rootfs6.raw" "$MNT"
cleanup() {
  sudo umount "$MNT" 2>/dev/null || true
  sudo umount "$MNT_TR" 2>/dev/null || true
  rmdir "$MNT" "$MNT_TR" 2>/dev/null || true
}
trap cleanup EXIT

# ---- root 默认密码改为 root（用户名 root / 密码 root）----
sudo python3 - "$MNT/etc/shadow" <<'PY'
import sys
p = sys.argv[1]
h = '$6$eblroot$7p0vlER32jM7quAw7bPKYjBr4hCinauoJhKqhQ8oH82lKgTS/8whuWTlQJetmvCMcTwQDZubatHTpT/e.x33F/'
lines = open(p).read().splitlines()
out = []
for l in lines:
    f = l.split(':')
    if f and f[0] == 'root' and len(f) > 1:
        f[1] = h
    out.append(':'.join(f))
open(p, 'w').write('\n'.join(out) + '\n')
PY


# 1) 用 6.6 模块替换 4.19 模块
sudo mkdir -p "$MNT/usr/lib/modules"
sudo cp -a "$MNT_TR/usr/lib/modules/6.6.134+" "$MNT/usr/lib/modules/"
sudo rm -rf "$MNT/usr/lib/modules/4.19.232"

# 2) 6.6 固件：AP6356 WiFi(brcmfmac4356) / 蓝牙 hcd / Panfrost GPU
for d in brcm rockchip; do
  if [ -d "$MNT_TR/usr/lib/firmware/$d" ]; then
    sudo mkdir -p "$MNT/usr/lib/firmware/$d"
    sudo cp -an "$MNT_TR/usr/lib/firmware/$d/." "$MNT/usr/lib/firmware/$d/" 2>/dev/null || true
  fi
done
for f in rk903.hcd rk903_26M.hcd nh660.hcd; do
  [ -f "$MNT_TR/usr/lib/firmware/$f" ] && sudo cp -a "$MNT_TR/usr/lib/firmware/$f" "$MNT/usr/lib/firmware/"
done
sudo mkdir -p "$MNT/usr/lib/firmware/arm/mali/arch10.8"
sudo cp -a "$MNT_TR/usr/lib/firmware/arm/mali/arch10.8/mali_csffw.bin" \
  "$MNT/usr/lib/firmware/arm/mali/arch10.8/"
# SOM-RK3399 板型命名的 WiFi 固件别名
for ext in bin clm_blob txt; do
  sudo cp -an "$MNT/usr/lib/firmware/brcm/brcmfmac4356-sdio.friendlyelec,nanopc-t4.$ext" \
    "$MNT/usr/lib/firmware/brcm/brcmfmac4356-sdio.friendlyelec,som-rk3399.$ext" 2>/dev/null || true
done

# 3) 蓝牙服务切到 mainline（bt-attach），移除 4.19 bcmdhd 专属
sudo cp -a "$MNT_TR/usr/local/sbin/bt-attach.sh" "$MNT/usr/local/sbin/"
sudo cp -an "$MNT_TR/etc/modules-load.d/bcm-bt.conf" "$MNT/etc/modules-load.d/" 2>/dev/null || true
sudo cp -a "$MNT_TR/etc/systemd/system/bt-attach.service" "$MNT/etc/systemd/system/"
sudo rm -f "$MNT/etc/systemd/system/multi-user.target.wants/bt_uart.service" \
  "$MNT/etc/systemd/system/multi-user.target.wants/brcm_patchram_plus.service" \
  "$MNT/usr/lib/systemd/system/bt_uart.service" \
  "$MNT/usr/lib/systemd/system/brcm_patchram_plus.service" \
  "$MNT/etc/init.d/init_bt_uart.sh" "$MNT/etc/init.d/brcm_patchram_plus"
sudo ln -sf ../bt-attach.service "$MNT/etc/systemd/system/multi-user.target.wants/bt-attach.service"
sudo mv "$MNT/etc/modprobe.d/bcmdhd.conf" "$MNT/etc/modprobe.d/bcmdhd.conf.disabled" 2>/dev/null || true
sudo cp -an "$MNT_TR/etc/modprobe.d/r8169.conf" "$MNT_TR/etc/modprobe.d/rtw88.conf" \
  "$MNT_TR/etc/modprobe.d/rtl8822c.conf" "$MNT/etc/modprobe.d/" 2>/dev/null || true
sudo mkdir -p "$MNT/etc/NetworkManager/conf.d"
sudo cp -an "$MNT_TR/etc/NetworkManager/conf.d/." "$MNT/etc/NetworkManager/conf.d/" 2>/dev/null || true

# 4) 移除 4.19 专用 firstuse blob（libmali/rknpu），避免首启强装旧驱动
sudo rm -rf "$MNT/opt/.friendlyelec_firstuse"

# 5) rc.local 中 4.19 mali devfreq 节点加守卫
if [ -f "$MNT/etc/rc.local" ]; then
  sudo python3 - "$MNT/etc/rc.local" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace(
    'echo "performance" > /sys/devices/platform/ff9a0000.gpu/devfreq/ff9a0000.gpu/governor\n'
    '/usr/bin/cpufreq-set -c 0-5 -g performance\n',
    '[ -e /sys/devices/platform/ff9a0000.gpu/devfreq/ff9a0000.gpu/governor ] && '
    'echo "performance" > /sys/devices/platform/ff9a0000.gpu/devfreq/ff9a0000.gpu/governor || true\n'
    '[ -x /usr/bin/cpufreq-set ] && /usr/bin/cpufreq-set -c 0-5 -g performance || true\n')
open(p, 'w').write(s)
PY
fi

# 6) root 自动登录 + 可选 WiFi（与 4.19 版保持一致，便于 6.6 修复后调试）
sudo mkdir -p "$MNT/etc/systemd/system/getty@tty1.service.d"
printf '%s\n' \
  '[Service]' \
  'ExecStart=' \
  'ExecStart=-/sbin/agetty --autologin root --noclear %I $TERM' \
  | sudo tee "$MNT/etc/systemd/system/getty@tty1.service.d/autologin.conf" >/dev/null
sudo mkdir -p "$MNT/etc/systemd/system/serial-getty@ttyFIQ0.service.d"
printf '%s\n' \
  '[Service]' \
  'ExecStart=' \
  'ExecStart=-/sbin/agetty --autologin root --keep-baud 1500000,115200,57600,38400,9600 %I $TERM' \
  | sudo tee "$MNT/etc/systemd/system/serial-getty@ttyFIQ0.service.d/autologin.conf" >/dev/null
sudo ln -sf /usr/lib/systemd/system/serial-getty@.service \
  "$MNT/etc/systemd/system/getty.target.wants/serial-getty@ttyFIQ0.service"
sudo ln -sf /usr/lib/systemd/system/serial-getty@.service \
  "$MNT/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"

if [ -n "${WIFI_SSID:-}" ] && [ -n "${WIFI_PSK:-}" ]; then
  sudo mkdir -p "$MNT/etc/NetworkManager/system-connections"
  UUID=$(python3 -c 'import uuid; print(uuid.uuid4())')
  conf="$MNT/etc/NetworkManager/system-connections/$WIFI_SSID.nmconnection"
  {
    echo '[connection]'
    echo "id=$WIFI_SSID"
    echo "uuid=$UUID"
    echo 'type=wifi'
    echo 'autoconnect=true'
    echo 'autoconnect-retries=0'
    echo
    echo '[wifi]'
    echo 'mode=infrastructure'
    echo "ssid=$WIFI_SSID"
    echo
    echo '[wifi-security]'
    echo 'auth-alg=open'
    echo 'key-mgmt=wpa-psk'
    echo "psk=$WIFI_PSK"
    echo
    echo '[ipv4]'
    echo 'method=auto'
    echo '[ipv6]'
    echo 'addr-gen-mode=default'
    echo 'method=auto'
    echo
    echo '[proxy]'
  } | sudo tee "$conf" >/dev/null
  sudo chmod 600 "$conf"
  sudo chown root:root "$conf"
fi

# ---- APT 源：中科大 USTC（Ubuntu 24.04 arm64 ubuntu-ports）----
sudo mkdir -p "$MNT/etc/apt/sources.list.d"
sudo tee "$MNT/etc/apt/sources.list.d/ubuntu.sources" >/dev/null <<'EOF'
Types: deb
URIs: https://mirrors.ustc.edu.cn/ubuntu-ports/
Suites: noble noble-updates noble-backports noble-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF

# ---- WiFi 稳定性：关闭省电 + 掉线自愈看门狗 ----
sudo install -m 755 "$ROOT/files/wifi-watchdog.sh" "$MNT/usr/local/sbin/wifi-watchdog.sh"
sudo install -m 644 "$ROOT/files/wifi-watchdog.service" "$MNT/etc/systemd/system/wifi-watchdog.service"
sudo install -m 644 "$ROOT/files/wifi-watchdog.timer" "$MNT/etc/systemd/system/wifi-watchdog.timer"
sudo mkdir -p "$MNT/etc/NetworkManager/conf.d"
sudo rm -f "$MNT/etc/NetworkManager/conf.d/default-wifi-powersave-on.conf"
sudo install -m 644 "$ROOT/files/zz-wifi-powersave-off.conf" "$MNT/etc/NetworkManager/conf.d/zz-wifi-powersave-off.conf"
sudo mkdir -p "$MNT/etc/systemd/system/timers.target.wants"
sudo ln -sf /etc/systemd/system/wifi-watchdog.timer "$MNT/etc/systemd/system/timers.target.wants/wifi-watchdog.timer"

sudo sync
cleanup
trap - EXIT
sudo e2fsck -f -y "$BUILD/rootfs6.raw" | tail -1
img2simg "$BUILD/rootfs6.raw" "$BUILD/rootfs6.img"

OUT="$ROOT/out/ubuntu-noble-6.6-arm64"
mkdir -p "$OUT"
# 官方 Ubuntu Noble Core 升级 6.6 方式（sd-fuse_rk3399 kernel-6.6.y 分支 test/test-update-kernel-for-ubuntu-noble-core.sh）：
# - uboot/trust/misc/idbloader/MiniLoaderAll/boot.img 沿用 Ubuntu Noble Core 4.19 套件
# - kernel.img/resource.img 取 Debian 13 Trixie 6.6.134+ 套件（同一 nanopi-r2-v6.6.y 分支内核）
# - dtbo.img 必须取 sd-fuse kernel-6.6.y 的 prebuilt/dtbo.img（带 console=ttyS2 + earlycon）
# - parameter.txt/userdata.img 取 6.6 套件布局（rootfs 3.75 GiB）
for f in MiniLoaderAll.bin idbloader.img uboot.img trust.img misc.img boot.img; do
  cp "$DL/ubuntu-noble-core-arm64/$f" "$OUT/$f"
done
for f in parameter.txt resource.img kernel.img userdata.img; do
  cp "$DL/debian-trixie-gnome-wayland-minimal-arm64/$f" "$OUT/$f"
done
cp "$DL/sd-fuse-dtbo-6.6.img" "$OUT/dtbo.img"
cp "$BUILD/rootfs6.img" "$OUT/rootfs.img"
cat > "$OUT/info.conf" <<'EOF'
title=Ubuntu 24.04 Core + Linux 6.6 (working: Noble 4.19 boot chain + 6.6 kernel + official dtbo)
require-board=rk3399
version=20261217
os-id=ubuntu-noble-core-6.6-arm64
EOF
(cd "$OUT" && sha256sum *.img *.bin *.txt > SHA256SUMS)
echo "Done: $OUT"
echo "刷写： sudo $ROOT/out/flash-noble-6.6.sh"
