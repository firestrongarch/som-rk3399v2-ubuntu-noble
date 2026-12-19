# SOM-RK3399v2 (RK3399) Ubuntu 24.04 镜像构建与刷写（Linux 4.19 / 6.6）

本仓库记录在 FriendlyELEC SOM-RK3399v2 核心板上安装 **Ubuntu 24.04 Core** 的完整流程：
官方镜像源、rootfs 修改脚本、分区镜像生成、USB 线刷脚本与实机验证结论。

**Linux 4.19（FriendlyELEC 厂商内核）** 与 **Linux 6.6.134+（mainline）** 两套镜像均已实机验证可启动：Ubuntu 24.04.4 LTS、默认账户 `root/root`、WiFi 自动连接、看门狗与 USTC apt 源。

> 大体积产物（`downloads/`、`build/`、`out/ubuntu-noble-*/`，约 19 GB）不入库，
> 但可通过本仓库脚本按固定 URL + SHA256 完整重建（见下文「复现」）。

## 目录

| 路径 | 说明 |
|---|---|
| `scripts/build-noble-4.19-wifi.sh` | 从零重建 **4.19 可用版**：Ubuntu 24.04 Core + Linux 4.19 + 可选 WiFi 预置 + root 自动登录/密码 root |
| `scripts/build-noble-6.6.sh` | 从零重建 **6.6 可用版**：Ubuntu 24.04 Core + Linux 6.6.134+（官方 Noble 升级方式）+ WiFi + root/root + 看门狗 |
| `out/flash-noble-4.19-wifi.sh` | 4.19 版 USB 线刷脚本 |
| `out/flash-noble-6.6.sh` | 6.6 版 USB 线刷脚本 |
| `out/flash-test-66kernel-uboot419.sh` | 6.6 交叉测试脚本（与 `out/ubuntu-noble-6.6-arm64` 同一组合，保留作调试记录） |
| `files/` | WiFi 自愈看门狗脚本/service/timer、关闭省电配置，构建脚本自动安装 |
| `out/README.md` | 镜像组成、rootfs 适配细节、实机验证记录与踩坑 |

## 当前状态（2026-12-18 实机验证）

| 套件 | 内核 | 结果 |
|---|---|---|
| `ubuntu-noble-4.19-wifi-arm64` | 4.19.232（FriendlyELEC 官方） | ✅ **可启动可用**：绿灯心跳闪烁，`wlan0` 自动连上 WiFi 获得 192.168.5.9，`ssh root@192.168.5.9`（密码 `root`）成功，root 在 tty1/串口自动登录 |
| `ubuntu-noble-6.6-arm64` | 6.6.134+（mainline，`#1 SMP Fri Apr 17 13:57:04 CST 2026`） | ✅ **可启动可用**：绿灯心跳、Ubuntu 24.04.4 LTS、`brcmfmac` 自动连上 WiFi 获得 192.168.5.9、`ssh root@192.168.5.9`（密码 `root`）成功、Panfrost GPU 初始化成功、看门狗 timer 启用、0 个失败服务 |

### 6.6 成功的关键（此前失败原因）

- 此前刷 6.6 时使用了 **Debian Trixie 镜像套件的整套引导文件**（Trixie 的 `uboot.img`/`trust.img`/`boot.img`/`dtbo.img`），结果绿灯不亮、HDMI 无输出。
- 对照 FriendlyELEC 官方 `sd-fuse_rk3399` 的 `kernel-6.6.y` 分支：
  - `test/test-update-kernel-for-ubuntu-noble-core.sh` 给出的官方 Noble Core 升级 6.6 方式是：
    1. `kernel.img` / `resource.img` 用 `nanopi-r2-v6.6.y` 分支内核（我们直接取 Debian 13 Trixie 官方 6.6.134+ 套件内的 `kernel.img`/`resource.img`）；
    2. **`dtbo.img` 必须用 sd-fuse `kernel-6.6.y` 的 `prebuilt/dtbo.img`**（bootargs 带 `console=ttyS2,1500000 earlycon=uart8250,mmio32,0xff1a0000`，而 Trixie 镜像套件的 dtbo 没有 console/earlycon）；
    3. **`uboot.img`/`trust.img`/`boot.img` 沿用 Ubuntu Noble Core 4.19 套件**，不替换成 Trixie 的；
    4. rootfs 使用带 6.6 模块/firmware 的 Ubuntu 24.04 rootfs；分区表用 6.6 布局（rootfs 3.75 GiB）。
  - 按上述官方组合实机一次启动成功，绿灯心跳、WiFi、SSH root/root 全部正常。

## 复现（大文件不入库）

### 1. 获取上游源镜像（脚本自动下载并校验 SHA256）

| 文件 | URL | SHA256 |
|---|---|---|
| `ubuntu-noble-core-arm64-images-20260421.tgz` | https://downloads.friendlyelec.com/os-images/rk3399/images/ubuntu-noble-core-arm64-images-20260421.tgz | `b0757771bc1caacc535ea066a8d7ec89a0b1774e09e0fed24892dc089bff76fb` |
| `debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz` | https://downloads.friendlyelec.com/os-images/rk3399/images/debian-trixie-gnome-wayland-minimal-arm64-images-20260715.tgz | `21224b1ae67deb37ccd4e746d981756af1b8edf54f1bc7ed77a9bbe14e3aa6a5` |
| `sd-fuse-dtbo-6.6.img` | https://raw.githubusercontent.com/friendlyarm/sd-fuse_rk3399/dd0f380a9ca9c9f2c8f6f090db3098fbebac6e55/prebuilt/dtbo.img | `d7136e75b3ba9cd887ebb372edc3cfbb9fe435ec03eaa4002696aa13d241fa86` |

上游参考源码：sd-fuse（`kernel-6.6.y` @ `dd0f380a9ca9c9f2c8f6f090db3098fbebac6e55`）、kernel-rockchip（`nanopi-r2-v6.6.y`）、uboot-rockchip（`nanopi4-v2017.09`）。

### 2. 重新生成镜像

主机依赖（Ubuntu 24.04）：`curl tar simg2img img2simg e2fsck resize2fs`、`sudo` loop mount。

```bash
# 4.19 可用版（rootfs 含 root/root、root 自动登录、可选 WiFi）
WIFI_SSID=你的WiFi名 WIFI_PSK=你的WiFi密码 ./scripts/build-noble-4.19-wifi.sh

# 6.6 可用版（官方 Noble Core 升级 6.6 方式：4.19 U-Boot/trust/boot + 6.6 kernel/resource + sd-fuse prebuilt dtbo + 6.6 参数/rootfs）
WIFI_SSID=你的WiFi名 WIFI_PSK=你的WiFi密码 ./scripts/build-noble-6.6.sh

# 不传 WIFI_* 则只含 root/root + root 自动登录，不预置 WiFi
```

两个脚本都会：
1. 下载并用 SHA256 校验官方镜像包，解包得到 Ubuntu Noble Core 与 Debian Trixie 素材；
2. 修改 rootfs：`root` 密码设为 `root`；`getty@tty1` 与串口 `serial-getty@ttyFIQ0`/`ttyS0` 自动登录 `root`；可选写入 NetworkManager WiFi keyfile（含 `autoconnect-retries=0`）；安装关闭省电配置（`wifi.powersave = 2`）与 WiFi 自愈看门狗（`files/`，每 30s 检测，失败依次 `nmcli connection up` → 重启 NetworkManager → 重载 `bcmdhd`/`brcmfmac` 驱动）；
3. 6.6 版本额外把 rootfs 扩到 3.75 GiB，用 Debian 13 Trixie 的 6.6.134+ 模块和固件替换 4.19 模块，禁用 `bcmdhd.conf` 改用 `brcmfmac` + `bt-attach`，移除 `/opt/.friendlyelec_firstuse`，并给 `/etc/rc.local` 加守卫；
4. `e2fsck` + `img2simg` 生成 sparse `rootfs.img`，按各自组合组装到 `out/ubuntu-noble-4.19-wifi-arm64/` 或 `out/ubuntu-noble-6.6-arm64/`，生成 `SHA256SUMS`。

### 3. 刷写

`out/flash-noble-*.sh` 默认使用本机 `/home/fy/ws/rk3399-flash-tools/upgrade_tool/upgrade_tool_v2.17_for_linux/upgrade_tool`
（FriendlyELEC `upgrade_tool_v2.17_for_linux.zip`，sha256 `9813733faa06233602fcb4cb96ad66cbcdb5de54ac2a27806eedaa8abf51d314`），
也可通过参数或 `UPGRADE_TOOL` 环境变量指定路径。

```bash
# 1) 断电，按住板子 MASK/RECOVERY 键，接 USB-C，约 4 秒后松开 → Mask ROM 模式
sudo ./out/flash-noble-6.6.sh      # 刷 6.6
# 或
sudo ./out/flash-noble-4.19-wifi.sh  # 刷 4.19
```

刷写要点（脚本已包含）：
- Maskrom 模式下先 `db MiniLoaderAll.bin` 下载 loader（若已在 Loader 模式报不支持则忽略）；
- `idbloader.img` 必须写 **两份**：sector `0x40` 与 sector `0x440`；
- `di -p parameter.txt` 写 GPT 分区表；
- sparse 镜像用 `wl <addr> <size> <img>` 时必须显式给 size（4.19: rootfs `0x40000 0x3c0000`、userdata `0x400000 0x64000`；6.6: rootfs `0x40000 0x780000`、userdata `0x7c0000 0x155efc0`）；
- 刷完 `rd` 复位。

## 默认账户与网络

- 默认账户：**`root / root`**（SSH root 登录已启用），root 在 tty1 与串口 `ttyFIQ0`/`ttyS0` 自动登录；`pi / pi` 账户仍保留。
- WiFi 凭据由构建时的 `WIFI_SSID`/`WIFI_PSK` 决定；本次实机预置连接为实验室 WiFi（凭据未入库）。
- 实机验证（4.19 与 6.6 均通过）：`SOM-RK3399v2`、Ubuntu 24.04.4 LTS、`wlan0` 192.168.5.9、SSH `root` 登录成功。

## WiFi 掉线自愈修复（2026-12-18 实机验证）

- **现象**：运行一段时间后 SSH 失联；重启板子后恢复。
- **根因日志**（4.19 `journalctl -b -1 -u NetworkManager`）：AP 发送 deauth(reason 3) → NetworkManager 自动重连时 4-way handshake 失败(reason 15, WRONG_KEY) → `no secrets: No agents were available for this request` → activation failed，之后不再重试；同时 rootfs 默认开启 WiFi 省电（`default-wifi-powersave-on.conf` 中 `wifi.powersave = 3`）。
- **修复内容**（`files/` + 两个构建脚本自动安装）：
  1. `/etc/NetworkManager/conf.d/zz-wifi-powersave-off.conf`: `wifi.powersave = 2`，并删除 `default-wifi-powersave-on.conf`（NetworkManager 按文件名字典序读取 conf.d，`default-*` 排在 `99-*` 之后会覆盖，最初用 `99-...` 实际未生效；改为 `zz-...` 后 `iw dev wlan0 get power_save` 为 `off`）；
  2. WiFi keyfile 增加 `autoconnect-retries=0`（无限重试）；
  3. `/usr/local/sbin/wifi-watchdog.sh` + `wifi-watchdog.timer`（每 30s）：`ping -I wlan0 <网关>` 失败时依次 `nmcli connection up` → `systemctl restart NetworkManager` → 停止 NM、`modprobe -r/modprobe bcmdhd/brcmfmac`、启动 NM，日志写入 syslog（`journalctl -t wifi-watchdog`）；
  4. `timers.target.wants/wifi-watchdog.timer` 已启用。
- **6.6 补充（SSH 经常断流的根因）**：6.6 使用 `brcmfmac`，因上述 `99-...` 配置被 `default-...` 覆盖导致 WiFi 省电仍开启（`iw dev wlan0 get power_save` = on），内核每隔几分钟报 `brcmf_sdio_bus_sleep: error while changing bus sleep state -110` / `brcmf_sdio_dpc: failed backplane access over SDIO, halting operation`，表现为 SSH KEX 卡住、连接断流；改用 `zz-wifi-powersave-off.conf` 后 `Power save: off`，连续 10 次 SSH 全部成功、30 包 ping 0 丢包、dmesg 无新增 SDIO 错误。看门狗脚本也同步修正了 6.6 `nmcli` 连接类型识别（`802-11-wireless`）并在存在 `iw` 时主动执行 `iw dev wlan0 set power_save off`。
- **实机验证**：重启 NetworkManager 后 WiFi 自动重连；手动 `systemctl stop NetworkManager` 模拟掉线后，看门狗在 30s 内检测到并重启 NM 恢复 SSH（日志：`recovered via NetworkManager restart`）。
- **备注**：4.19 `bcmdhd` 板端 RSSI 约 -83 dBm，信号偏弱；如仍频繁掉线可检查天线/位置，或增加 2.4G 备选连接。6.6 使用 `brcmfmac`，已验证 WiFi 自动连接正常。

## APT 源（中科大 USTC）

两个构建脚本均写入 `/etc/apt/sources.list.d/ubuntu.sources`（Ubuntu 24.04 arm64 使用 ubuntu-ports）：

```
Types: deb
URIs: https://mirrors.ustc.edu.cn/ubuntu-ports/
Suites: noble noble-updates noble-backports noble-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
```

实机 `apt-get update` 与 `apt-get install iw` 已验证成功。

## 已知问题 / TODO

- 当前 6.6 内核取自 Debian 13 Trixie 官方镜像套件（6.6.134+），尚未从 `nanopi-r2-v6.6.y` 源码分支自行编译验证；如需最新提交可按官方 `build-kernel.sh` 流程编译替换 `kernel.img`/`resource.img`。
- 6.6 上 4.19 专属的 Mali 厂商 blob/RKNPU 未启用（GPU 走 Panfrost 主线，实机 `panfrost` 初始化成功）；VPU/摄像头等厂商加速未验证。
