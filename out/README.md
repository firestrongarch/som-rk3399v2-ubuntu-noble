# Ubuntu 24.04 Core + Linux 4.19 / 6.6 — SOM-RK3399v2 (RK3399) 刷写包

生成时间：2026-12-18
目录：`/home/fy/ws/rk3399-noble-6.6/out/`

两个镜像都已实机验证可启动；大文件不入库，可用 `scripts/build-noble-*.sh` 重建。

## 镜像目录

### `ubuntu-noble-4.19-wifi-arm64/`（4.19 可用版）

| 文件 | 来源 |
|---|---|
| rootfs.img | Ubuntu 24.04.4 Core（FriendlyELEC 20260421 rootfs）+ root/root + WiFi 自动连接 + root 自动登录 + 省电关闭/看门狗 |
| parameter.txt / MiniLoaderAll.bin / idbloader.img / uboot.img / trust.img / misc.img / dtbo.img / resource.img / kernel.img / boot.img / userdata.img | Debian/Ubuntu 官方 Ubuntu Noble Core 4.19 套件 |

- 内核：`4.19.232 #48 SMP Tue Nov 7 13:33:55 CST 2023 aarch64`
- 刷写：`sudo ./flash-noble-4.19-wifi.sh`

### `ubuntu-noble-6.6-arm64/`（6.6 可用版，官方 Noble Core 升级方式）

| 文件 | 来源 | 说明 |
|---|---|---|
| parameter.txt / userdata.img | Debian 13 Trixie 6.6 套件 | 6.6 分区布局：rootfs `0x780000`@`0x40000` (3.75 GiB)、userdata `-`@`0x7c0000` |
| kernel.img / resource.img | Debian 13 Trixie 6.6.134+ 套件 | mainline 6.6.134+，resource 含 SOM-RK3399 rev06(rev=nanopi-som)/rev07(nanopi-som-v2) DTB |
| uboot.img / trust.img / misc.img / idbloader.img / MiniLoaderAll.bin / boot.img | Ubuntu Noble Core 4.19 套件 | **官方 Noble Core 升级 6.6 时保留 Noble 的原引导/boot**（不替换成 Trixie 的） |
| dtbo.img | **sd-fuse `kernel-6.6.y` 的 `prebuilt/dtbo.img`** | 官方 6.6 用 dtbo：bootargs 含 `console=ttyS2,1500000 earlycon=uart8250,mmio32,0xff1a0000 root=/dev/mmcblk2p8 rw rootfstype=ext4 data=/dev/mmcblk2p9 ...` |
| rootfs.img | 重建的 Ubuntu 24.04.4 rootfs（3.75 GiB） | 6.6.134+ 模块/固件、`brcmfmac`、`bt-attach`、移除 `/opt/.friendlyelec_firstuse`、`rc.local` 守卫、root/root、WiFi、看门狗 |

- 内核：`6.6.134+ #1 SMP Fri Apr 17 13:57:04 CST 2026 aarch64`
- 刷写：`sudo ./flash-noble-6.6.sh`

> 关键修复：早期用 Trixie 套件整套 `uboot/trust/boot/dtbo` 启动失败（不亮绿灯/HDMI 无输出）；按 FriendlyELEC 官方 `sd-fuse_rk3399` 的 `test/test-update-kernel-for-ubuntu-noble-core.sh` 改为 **Noble 4.19 uboot/trust/boot + 6.6 kernel/resource + sd-fuse prebuilt dtbo + 6.6 参数/rootfs** 后一次启动成功。

## 对 rootfs 的修改

### 6.6 适配（相对官方 Ubuntu Noble Core 20260421）

1. 替换 `/usr/lib/modules/4.19.232` → `/usr/lib/modules/6.6.134+`（来自 Debian 13 Trixie 官方 rootfs，vermagic 一致）；
2. 补齐 6.6 固件：`brcm/brcmfmac4356-sdio*`（SOM-RK3399 AP6356 WiFi）、`BCM4356A2.hcd`、`arm/mali/arch10.8/mali_csffw.bin`、`rk903.hcd` 等；
3. 移除 4.19 `bcmdhd.conf`（改名 `.disabled`），改用 mainline `brcmfmac` + `bcm-bt.conf` / `bt-attach.sh` / `bt-attach.service`；补充 r8169/r8125/rtw88 黑名单；
4. 删除 `/opt/.friendlyelec_firstuse`（4.19 libmali/rknpu 厂商 payload，避免首启强装旧驱动；GPU 走主线 Panfrost）；
5. `/etc/rc.local` 中 GPU devfreq/cpufreq-set 加路径存在守卫；
6. 保留 Noble 的 NetworkManager/SSH/账户，rootfs 扩到 3.75 GiB。

### 两个版本共用

- root 密码设为 `root`；`root` 在 tty1、`ttyFIQ0`、`ttyS0` 自动登录；SSH `PermitRootLogin yes`；保留 `pi/pi`；
- WiFi：NetworkManager keyfile（构建时由 `WIFI_SSID`/`WIFI_PSK` 注入，权限 600），`autoconnect-retries=0`；
- 稳定性：`/etc/NetworkManager/conf.d/zz-wifi-powersave-off.conf`（`wifi.powersave = 2`，并删除 `default-wifi-powersave-on.conf`，避免其按字典序覆盖导致省电仍开启）+ `wifi-watchdog.timer`/`wifi-watchdog.sh`（每 30s ping 网关，失败依次 `nmcli connection up` → 重启 NetworkManager → 重载 `bcmdhd`/`brcmfmac`）。
- APT 源：`/etc/apt/sources.list.d/ubuntu.sources` 指向中科大 `https://mirrors.ustc.edu.cn/ubuntu-ports/`（noble / updates / backports / security，main restricted universe multiverse）。

## 实机验证结果（2026-12-18）

- **4.19 版**：绿灯心跳闪烁；`SOM-RK3399v2`，Ubuntu 24.04.4 LTS，`Linux 4.19.232 aarch64`，`wlan0` 自动连上 WiFi 得 192.168.5.9，SSH `root/root` 成功，`bcmdhd` 正常，无失败服务。
- **6.6 版**：绿灯心跳；`SOM-RK3399v2`，Ubuntu 24.04.4 LTS，`Linux 6.6.134+ #1 SMP Fri Apr 17 13:57:04 CST 2026 aarch64`，`wlan0` 通过 `brcmfmac` 自动连上 WiFi 得 192.168.5.9，SSH `root/root` 成功；`panfrost ff9a0000.gpu` 初始化成功；`NetworkManager` 与 `wifi-watchdog.timer` active/enabled；0 个 failed units。

## 刷写要点 / 踩坑记录

- Maskrom 下先 `db MiniLoaderAll.bin` 下载 loader（已在 Loader 模式报不支持则忽略）；
- `idbloader.img` 必须写 **两份**：sector `0x40` 与 `0x440`（否则复位回到 2207:330c）；
- `di -p parameter.txt` 写 GPT；sparse 镜像 `wl` 必须显式 size（4.19 rootfs `0x3c0000`/userdata `0x64000`；6.6 rootfs `0x780000`/userdata `0x155efc0`）；
- 刷完 `rd` 复位，USB 设备消失即开始从 eMMC 启动；
- **WiFi/SSH 不稳定根因与修复**：
  - 4.19 `bcmdhd`：AP deauth(reason 3) → NM 重连 4-way handshake 失败(reason 15, WRONG_KEY) → `no secrets: No agents were available` → activation failed 不再重试；已通过 `autoconnect-retries=0`、30s 自愈看门狗修复。
  - 6.6 `brcmfmac`：原先 `99-wifi-powersave-off.conf` 被字典序在后的 `default-wifi-powersave-on.conf` 覆盖，WiFi 省电实际仍开启，内核每隔几分钟出现 `brcmf_sdio_bus_sleep: error while changing bus sleep state -110` / `failed backplane access over SDIO`，导致 SSH KEX 卡住/断流；改名 `zz-wifi-powersave-off.conf` 并移除 default 文件后 `iw dev wlan0 get power_save` = `off`，连续 10 次 SSH 全部成功、30 包 ping 0 丢包、无新增 SDIO 错误。
  - 手动 `systemctl stop NetworkManager` 模拟掉线后，看门狗在 30s 内自动恢复 SSH（`journalctl -t wifi-watchdog`）。
- 6.6 套件中 `dtbo.img` 必须用 sd-fuse `kernel-6.6.y` 的 prebuilt 版本（含 `console=ttyS2` + `earlycon`）；直接拿 Trixie 镜像套件的整套 `uboot/trust/boot/dtbo` 会启动失败。
