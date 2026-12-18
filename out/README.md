# Ubuntu 24.04 Core + Linux 6.6 — SOM-RK3399v2 (RK3399) 刷写包

生成时间：2026-12-17
目录：`/home/fy/ws/rk3399-noble-6.6/out/`

## 组成

`ubuntu-noble-6.6-arm64/` 是可直接 USB 线刷的一整套分区镜像：

| 文件 | 来源 | 说明 |
|---|---|---|
| rootfs.img | Ubuntu 24.04.4 Core (FriendlyELEC 20260421) + 6.6.134+ 模块/固件 | 1.8 GB sparse，已扩到 0x780000 扇区 (3.75 GiB) |
| kernel.img | Debian 13 Trixie 官方 6.6.134+ | 主内核镜像 |
| boot.img | Debian 13 Trixie 官方 6.6.134+ | 含 initrd（initramfs-tools，负责挂载 rootfs 与首次扩容） |
| resource.img | Debian 13 Trixie 官方 6.6.134+ | 含 6.6 版 DTB（含 SOM-RK3399 rev06/07）、logo |
| dtbo.img | Debian 13 Trixie 官方 | 6.6 对应的 bootargs 覆盖层（root=/dev/mmcblk2p8 data=/dev/mmcblk2p9） |
| uboot.img / trust.img / MiniLoaderAll.bin / idbloader.img / misc.img | Debian 13 Trixie 官方 | U-Boot 2017.09 |
| parameter.txt | Debian 13 Trixie 官方 | GPT 分区表（8 个分区：uboot/trust/misc/dtbo/resource/kernel/boot/rootfs/userdata） |
| userdata.img | Debian 13 Trixie 官方 | 空 ext4（首次启动会格式化扩容） |

`flash-noble-6.6.sh` 是 USB 线刷脚本（官方 upgrade_tool）。

## 对 Ubuntu 24.04 rootfs 做的 6.6 适配（相对官方 noble-core 20260421）

1. 替换 `/usr/lib/modules/4.19.232` → `/usr/lib/modules/6.6.134+`（来自 Debian 13 Trixie 官方 rootfs 的 vermagic 一致的模块，1471 个 ko）
2. 补齐 6.6 内核固件：`brcm/brcmfmac4356-sdio*`（SOM-RK3399 的 AP6356 WiFi）、`BCM4356A2.hcd`、`arm/mali/arch10.8/mali_csffw.bin`（Panfrost GPU 固件）、`rk903.hcd` 等
3. 移除了 4.19 专属的 `bcmdhd.conf`（改名 disabled），改用 mainline `brcmfmac` + `bcm-bt.conf` 模块加载 + `/usr/local/sbin/bt-attach.sh` + `bt-attach.service`
4. 删除 `/opt/.friendlyelec_firstuse`（里面是 4.19 的 libmali 厂商驱动和 rknpu，避免首次启动脚本在 6.6 上强装旧 blob；6.6 用主线 Panfrost + Mesa）
5. `/etc/rc.local` 中 GPU devfreq/cpufreq-set 两行加了路径存在性守卫（6.6 mainline 没有 4.19 的 mali devfreq 节点）
6. 保留 noble 的 NetworkManager / ssh / 账户（pi/pi，root/fa）与 6.6 兼容的网络配置；补充 r8169/r8125 与 rtw88 黑名单

> 注意：6.6 是主线内核，GPU 走 Panfrost（Mesa 25.2 提供 GLES/EGL/DRM），不是 4.19 的 Mali-T864 厂商 blob；VPU/摄像头等 Rockchip 厂商加速库在 noble core 里也存在，但未做 6.6 适配验证。

## 接线后怎么刷

1. 把板子进入 Maskrom：
   - 先断电，**按住 MASK/RECOVERY 键**，接 USB-C（全功能口）到本机，状态灯亮约 4 秒后松开；
   - 或已经在 Loader 模式（系统能跑时 `reboot loader`）。
2. 检查设备：
   `/home/fy/ws/rk3399-flash-tools/upgrade_tool/upgrade_tool_v2.17_for_linux/upgrade_tool ld`
   期望看到 `DevNo=1 Vid=0x2207,Pid=0x350b,... Mode=Maskrom`（Loader 模式 Pid 不同也可）
3. 执行刷写：
   `sudo /home/fy/ws/rk3399-noble-6.6/out/flash-noble-6.6.sh`
   （脚本会先 `db MiniLoaderAll.bin`，再写 parameter 与所有分区，最后 `rd` 复位）
4. 首次启动会由 initrd 自动把 rootfs 扩到 3.75 GiB、格式化并扩容 userdata，然后进入 Ubuntu 24.04 Core 命令行登录。
   默认账户：`pi / pi`，`root / fa`（SSH 已启用，可 `ssh pi@<ip>`）。
   首次启动后 `uname -r` 应为 `6.6.134+`。

## 已知未实机验证的点

- 本机无板卡，所有镜像通过离线解析校验（内核字符串、模块 vermagic、DTB model、rootfs 内容、sha256）。
- DTB: resource.img 中 rk3399-nanopi4-rev06/rev07 = FriendlyElec SOM-RK3399；SOM-RK3399v2 若在 U-Boot 侧上报 rev0c/rev0d 而 6.6 resource 里没有对应条目，需要确认实际板卡 revision。
- 6.6 mainline 上 Rockchip VPU/摄像头/RGA/NPU 加速未验证；GPU 走 Panfrost 需 Mesa。

## 实测刷写记录（2026-12-18）

- 首次直接 `di` 分区后板子复位仍回到 2207:330c（Loader/Maskrom），无法从 eMMC 启动。
- 原因：官方 `sd_update` 生成的镜像中，`idbloader.img` 除写在 sector 0x40 外还在 sector 0x440 有一份副本；只写 0x40 时 BootROM/SPL 启动失败回落到 USB 下载模式。
- 修复：补写 `wl 0x440 idbloader.img`（或直接写入官方 `sd_update` 生成镜像的前 40MB）。
- 稀疏镜像写入时 `upgrade_tool wl` 需要显式 size 参数：rootfs `0x780000`、userdata `0x155efc0`。
- 写入完成 `rd` 复位后设备于 12:02:38 从 USB 断开且不再枚举 2207 —— 已进入 eMMC 启动；待 HDMI/网络验证登录。

## 最终实机验证结果（2026-12-18）

- **6.6 套件实机未通过**：刷入 6.6 boot kit + rootfs 后，复位离开 USB 下载模式，但绿灯不亮、HDMI 无输出（未进 kernel 或卡在 U-Boot/DTB/initrd）。
- **4.19 官方套件实机通过**：改用官方 4.19 noble-core 引导套件立即正常启动（绿灯心跳闪烁，经 SSH 192.168.5.9 验证）。
- **最终可用镜像**：`ubuntu-noble-4.19-wifi-arm64/`（官方 4.19.232 内核 + 修改后的 4.19 rootfs）
  - WiFi 预设：SSID/PSK 在构建时由 `WIFI_SSID`/`WIFI_PSK` 注入 rootfs 的 NetworkManager keyfile（凭据未入库）
  - root 默认自动登录：tty1 / 串口 ttyFIQ0 / ttyS0
  - 实机验证：`SOM-RK3399v2`，Ubuntu 24.04.4，`uname -r` = 4.19.232，`wlan0` = 192.168.5.9，SSH root/fa 成功
- 6.6 rootfs 也写入了同样的 WiFi + root 自动登录配置，待 6.6 引导问题修复后可用。
- 刷写关键坑：idbloader 需同时写 sector 0x40 与 0x440；sparse 镜像 `wl` 需显式 size；Maskrom 下先 `db MiniLoaderAll.bin`。

## WiFi 掉线自愈修复（2026-12-18）

- 掉线日志：AP deauth(reason 3) → 重连 4-way handshake 失败(reason 15, WRONG_KEY) → NM `no secrets: No agents were available` → activation failed（不再重试）。
- 修复：NetworkManager 关闭 WiFi 省电（conf.d/99-wifi-powersave-off.conf，`wifi.powersave = 2`）；连接参数 `autoconnect-retries=0`；新增 `wifi-watchdog.timer` 每 30s ping 网关，失败自动依次 nmcli connection up → 重启 NetworkManager → 重载 bcmdhd/brcmfmac 驱动。相关文件见仓库 files/，构建脚本自动安装。
- 实机模拟停止 NetworkManager 后，看门狗自动重启 NM 并恢复 SSH（journalctl -t wifi-watchdog 可见）。
