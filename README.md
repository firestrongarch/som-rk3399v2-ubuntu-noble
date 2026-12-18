# SOM-RK3399v2 (RK3399) Ubuntu 24.04 镜像构建与刷写

本仓库记录在 FriendlyELEC SOM-RK3399v2 核心板上安装 **Ubuntu 24.04 Core** 的完整流程：
官方镜像源、rootfs 修改脚本、分区镜像生成、USB 线刷脚本与实机验证结论。

> 大体积产物（`downloads/`、`build/`、`out/ubuntu-noble-*/`，约 19 GB）不入库，
> 但可通过本仓库脚本按固定 URL + SHA256 完整重建（见下文「复现」）。

## 目录

| 路径 | 说明 |
|---|---|
| `scripts/build-noble-4.19-wifi.sh` | 从零重建 **可用版**：Ubuntu 24.04 Core + Linux 4.19 + 可选 WiFi 预置 + root 自动登录 |
| `scripts/build-noble-6.6.sh` | 从零重建 6.6 mainline 实验版（当前实机未通过启动，留存调试） |
| `out/flash-noble-4.19-wifi.sh` | 4.19 可用版 USB 线刷脚本 |
| `out/flash-noble-6.6.sh` | 6.6 实验版 USB 线刷脚本 |
| `out/README.md` | 镜像组成、6.6 rootfs 适配细节、实机验证记录与踩坑 |

## 当前状态（2026-12-18 实机验证）

| 套件 | 内核 | 结果 |
|---|---|---|
| `ubuntu-noble-4.19-wifi-arm64` | 4.19.232（FriendlyELEC 官方） | ✅ **可启动可用**：绿灯心跳闪烁，`wlan0` 自动连上 WiFi 获得 192.168.5.9，`ssh root@192.168.5.9`（密码 `root`）成功，root 在 tty1/串口自动登录 |
| `ubuntu-noble-6.6-arm64` | 6.6.134+（Debian 13 Trixie 主线内核） | ❌ 未通过：刷入后不亮绿灯、HDMI 无输出；根因待查（U-Boot/DTB/kernel/initrd 待交叉定位） |

## 复现（大文件不入库）

### 1. 获取上游源镜像（脚本自动下载并校验 SHA256）

| 文件 | URL | SHA256 |
|---|---|---|
| `ubuntu-noble-core-arm64-images-20260421.tgz` | https://downloads.friendlyelec.com/os-images/rk3399/images/ubuntu-noble-core-arm64-images-20260421.tgz | `b0757771bc1caacc535ea066a8d7ec89a0b1774e09e0fed24892dc089bff76fb` |
| `debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz` | https://downloads.friendlyelec.com/os-images/rk3399/images/debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz | `21224b1ae67deb37ccd4e746d981756af1b8edf54f1bc7ed77a9bbe14e3aa6a5` |

上游参考源码（仅调试用，不参与构建）：
- sd-fuse（6.6.y）：`dd0f380a9ca9c9f2c8f6f090db3098fbebac6e55`（friendlyarm/sd-fuse_rk3399）
- uboot-rockchip（nanopi4-v2017.09）：`43e6e44e2416b83fd8bd56d071948c980a2a8449`

### 2. 重新生成可用版镜像

主机依赖（Ubuntu 24.04）：`curl tar simg2img img2simg e2fsck`、`sudo` loop mount。

```bash
# 生成 out/ubuntu-noble-4.19-wifi-arm64/（rootfs 含 root 自动登录 + 指定 WiFi 凭据）
WIFI_SSID=你的WiFi名 WIFI_PSK=你的WiFi密码 ./scripts/build-noble-4.19-wifi.sh

# 不传 WIFI_* 则只含 root 自动登录
./scripts/build-noble-4.19-wifi.sh
```

脚本会：
1. 下载/校验并用 `simg2img` 展开官方 Ubuntu 24.04 Core rootfs（1.875 GiB）；
2. loop 挂载 rootfs，写入 root 自动登录（`getty@tty1` 与 `serial-getty@ttyFIQ0`/`ttyS0`）；
3. 可选写入 NetworkManager WiFi keyfile（`/etc/NetworkManager/system-connections/<SSID>.nmconnection`，权限 600）；
4. `e2fsck` + `img2simg` 生成 sparse `rootfs.img`；
5. 与官方 4.19 引导套件（`parameter.txt`、`idbloader.img`、`uboot.img`、`trust.img`、`misc.img`、`dtbo.img`、`resource.img`、`kernel.img`、`boot.img`、`userdata.img`、`MiniLoaderAll.bin`）组装到 `out/ubuntu-noble-4.19-wifi-arm64/`，并生成 `SHA256SUMS`。

> 6.6 实验版用 `./scripts/build-noble-6.6.sh` 重建（流程：noble rootfs 扩到 3.75 GiB、替换 6.6.134+ 模块/固件、禁用 `bcmdhd.conf` 切 `brcmfmac`+`bt-attach`、移除 `/opt/.friendlyelec_firstuse`、`rc.local` 守卫、root 自动登录/可选 WiFi，引导取自 Trixie 6.6 套件）。

### 3. 刷写

`out/flash-noble-*.sh` 默认使用本机 `/home/fy/ws/rk3399-flash-tools/upgrade_tool/upgrade_tool_v2.17_for_linux/upgrade_tool`
（FriendlyELEC `upgrade_tool_v2.17_for_linux.zip`，sha256 `9813733faa06233602fcb4cb96ad66cbcdb5de54ac2a27806eedaa8abf51d314`），
也可通过参数或 `UPGRADE_TOOL` 环境变量指定路径。

```bash
# 1) 断电，按住板子 MASK/RECOVERY 键，接 USB-C，约 4 秒后松开 → Mask ROM 模式
sudo ./out/flash-noble-4.19-wifi.sh
```

刷写要点（脚本已包含）：
- Maskrom 模式下先 `db MiniLoaderAll.bin` 下载 loader；
- `idbloader.img` 必须写 **两份**：sector `0x40` 与 sector `0x440`；
- `di -p parameter.txt` 写 GPT 分区表；
- sparse 镜像用 `wl <addr> <size> <img>` 时必须显式给 size（4.19: rootfs `0x40000 0x3c0000`、userdata `0x400000 0x64000`；6.6: rootfs `0x40000 0x780000`、userdata `0x7c0000 0x155efc0`）；
- 刷完 `rd` 复位。

## 默认账户与网络

- 4.19 可用版 rootfs 来源是 FriendlyELEC 官方 noble-core：`root / root`、`pi / pi`；已配置 **root 自动登录**（tty1 + 串口 `ttyFIQ0`/`ttyS0`），SSH `PermitRootLogin yes`。
- WiFi 凭据由构建时的 `WIFI_SSID`/`WIFI_PSK` 决定；本次实机预置连接为实验室 WiFi（凭据未入库）。
- 验证结果：`SOM-RK3399v2`、Ubuntu 24.04.4 LTS、`Linux 4.19.232 aarch64`、`wlan0` 192.168.5.9、`bcmdhd` 驱动正常。

## 已知问题 / TODO

- 6.6 主线内核实机启动失败：4.19 引导套件可用、6.6 套件不可用；待交叉替换 U-Boot/trust/resource(资源含 DTB)/kernel/boot/dtbo 定位。

## WiFi 掉线自愈修复（2026-12-18 实机验证）

- **现象**：运行一段时间后 SSH 失联；重启板子后恢复。
- **根因日志**（journalctl -b -1 -u NetworkManager）：AP 发送 deauth(reason 3) → NetworkManager 自动重连时 4-way handshake 失败(reason 15, WRONG_KEY) → `no secrets: No agents were available for this request` → activation failed，之后不再重试；同时 rootfs 默认开启 WiFi 省电（default-wifi-powersave-on.conf 中 `wifi.powersave = 3`）。
- **修复内容**（files/ + 两个构建脚本自动安装）：
  1. `/etc/NetworkManager/conf.d/99-wifi-powersave-off.conf`: `wifi.powersave = 2`，关闭 WiFi 省电；
  2. WiFi keyfile 增加 `autoconnect-retries=0`（无限重试）；
  3. `/usr/local/sbin/wifi-watchdog.sh` + `wifi-watchdog.timer`（每 30s）：ping -I wlan0 <网关> 失败时依次 nmcli connection up → systemctl restart NetworkManager → 停止 NM、modprobe -r/modprobe bcmdhd/brcmfmac、启动 NM，日志写入 syslog（journalctl -t wifi-watchdog）；
  4. `timers.target.wants/wifi-watchdog.timer` 已启用。
- **实机验证**：重启 NetworkManager 后 WiFi 自动重连；手动 systemctl stop NetworkManager 模拟掉线后，看门狗在 30s 内检测到并重启 NM 恢复 SSH（日志：recovered via NetworkManager restart）。
- **备注**：4.19 bcmdhd 在板端的 RSSI 约 -83 dBm，信号偏弱；如仍频繁掉线可检查天线/位置，或增加 2.4G 备选连接。
