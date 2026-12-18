#!/bin/bash
# 从零重建「Ubuntu 24.04 Core + Linux 4.19 + 默认 WiFi + root 自动登录」镜像
# 所有大体积文件（约 19GB）不入库，本脚本按固定 URL + sha256 拉取并重建。
#
# 用法：
#   WIFI_SSID=你的WiFi WIFI_PSK=密码 ./scripts/build-noble-4.19-wifi.sh
#   （不传 WIFI_* 则只生成 root 自动登录版，不预置 WiFi）
#
# 依赖（Ubuntu 24.04 主机）：curl, tar, simg2img (android-sdk-libsparse-utils),
#   img2simg, e2fsck, loop mount (sudo)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DL="$ROOT/downloads"
mkdir -p "$DL"

fetch() {
  local name="$1" url="$2" sha="$3"
  if [ ! -f "$DL/$name" ]; then
    echo "== download $name"
    curl -fL --retry 3 -o "$DL/$name" "$url"
  fi
  echo "$sha  $DL/$name" | sha256sum -c -
}

fetch ubuntu-noble-core-arm64-images-20260421.tgz \
  https://downloads.friendlyelec.com/os-images/rk3399/images/ubuntu-noble-core-arm64-images-20260421.tgz \
  b0757771bc1caacc535ea066a8d7ec89a0b1774e09e0fed24892dc089bff76fb
fetch debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz \
  https://downloads.friendlyelec.com/os-images/rk3399/images/debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz \
  21224b1ae67deb37ccd4e746d981756af1b8edf54f1bc7ed77a9bbe14e3aa6a5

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
cp --reflink=auto unpacked/ubuntu-noble-core-arm64-rootfs.raw "$BUILD/rootfs419.raw"

MNT=$(mktemp -d /tmp/ebl-rootfs419.XXXXXX)
sudo mount -o loop "$BUILD/rootfs419.raw" "$MNT"
cleanup() { sudo umount "$MNT" 2>/dev/null || true; rmdir "$MNT" 2>/dev/null || true; }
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


# ---- root 自动登录：tty1 与调试串口 ttyFIQ0 / ttyS0 ----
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

# ---- 可选：默认 WiFi 自动连接（NetworkManager keyfile）----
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
sudo e2fsck -f -y "$BUILD/rootfs419.raw" | tail -1
img2simg "$BUILD/rootfs419.raw" "$BUILD/rootfs419.img"

OUT="$ROOT/out/ubuntu-noble-4.19-wifi-arm64"
mkdir -p "$OUT"
for f in parameter.txt MiniLoaderAll.bin idbloader.img uboot.img trust.img misc.img \
         dtbo.img resource.img kernel.img boot.img userdata.img info.conf; do
  cp "ubuntu-noble-core-arm64/$f" "$OUT/$f"
done
cp "$BUILD/rootfs419.img" "$OUT/rootfs.img"
cat > "$OUT/info.conf" <<'EOF'
title=Ubuntu 24.04 Core + Linux 4.19 (WiFi auto + root autologin)
require-board=rk3399
version=20261218
os-id=ubuntu-noble-4.19-wifi-arm64
EOF
(cd "$OUT" && sha256sum *.img *.bin *.txt > SHA256SUMS)
echo "Done: $OUT"
echo "刷写： sudo $ROOT/out/flash-noble-4.19-wifi.sh"
