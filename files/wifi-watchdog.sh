#!/bin/bash
# SOM-RK3399v2 WiFi 自愈看门狗（bcmdhd / brcmfmac + NetworkManager）
set -u
IFACE=wlan0
TAG=wifi-watchdog
GW="${WIFI_GW:-$(ip route show default dev "$IFACE" 2>/dev/null | awk '{print $3; exit}')}"
if [ -z "${GW:-}" ]; then
  ip4=$(ip -4 -o addr show dev "$IFACE" 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')
  [ -n "$ip4" ] && GW="${ip4%.*}.1"
fi
GW="${GW:-192.168.5.1}"
CONN="${WIFI_CONN:-$(nmcli -t -f NAME,TYPE connection show 2>/dev/null | awk -F: '$2=="wifi" || $2=="802-11-wireless"{print $1; exit}')}"
log() { logger -t "$TAG" "$*"; }

if command -v iw >/dev/null 2>&1; then iw dev "$IFACE" set power_save off 2>/dev/null || true; fi
if ping -c 3 -W 2 -I "$IFACE" "$GW" >/dev/null 2>&1; then
  exit 0
fi
state=$(nmcli -t -f DEVICE,STATE device status 2>/dev/null | awk -F: -v d="$IFACE" '$1==d{print $2; exit}')
log "connectivity check failed (iface=$IFACE state=${state:-unknown} gw=$GW conn=${CONN:-none}); attempting recovery"

# 1) 重新激活配置（处理掉线后未自动重连 / DHCP 丢失）
if [ "$state" != "connected" ]; then
  if [ -n "$CONN" ]; then
    nmcli connection up id "$CONN" >/dev/null 2>&1 || true
  else
    nmcli device connect "$IFACE" >/dev/null 2>&1 || true
  fi
  sleep 5
  if ping -c 2 -W 2 -I "$IFACE" "$GW" >/dev/null 2>&1; then
    log "recovered via nmcli"; exit 0
  fi
fi

# 2) 重启 NetworkManager（清除 no-secrets/need-auth 失败状态）
log "restarting NetworkManager"
systemctl restart NetworkManager
sleep 10
if ping -c 2 -W 2 -I "$IFACE" "$GW" >/dev/null 2>&1; then
  log "recovered via NetworkManager restart"; exit 0
fi

# 3) 重载 WiFi 驱动（清除固件/四次握手卡死状态）
log "reloading wifi driver"
systemctl stop NetworkManager
for mod in bcmdhd brcmfmac; do modprobe -r "$mod" 2>/dev/null || true; done
sleep 1
for mod in bcmdhd brcmfmac; do modprobe "$mod" 2>/dev/null || true; done
sleep 2
systemctl start NetworkManager
sleep 10
if ping -c 2 -W 2 -I "$IFACE" "$GW" >/dev/null 2>&1; then
  log "recovered via driver reload"; exit 0
fi
log "recovery attempt finished, still unreachable"
