# AGENTS.md — SOM-RK3399v2 Ubuntu 24.04 镜像构建与刷写

本文件给在本仓库工作的 AI/自动化代理阅读。开始修改前先读 `README.md` 与 `out/README.md`。

## 项目目标

在 **FriendlyELEC SOM-RK3399v2（RK3399）** 核心板上运行 **Ubuntu 24.04 Core**，提供：
1. 可复现的 rootfs/分区镜像构建脚本（4.19 厂商内核与 6.6 mainline 内核两套，均已实机验证可用）；
2. USB Maskrom 线刷脚本（官方 `upgrade_tool`）；
3. WiFi 自动连接、`root/root` 默认登录、WiFi 稳定性修复、中科大 USTC apt 源。

远端仓库：<https://github.com/firestrongarch/som-rk3399v2-ubuntu-noble>（分支 `main`）。

## 硬约束（不要破坏）

1. **大文件与凭据不入库**：`downloads/`、`build/`、`out/ubuntu-noble-*/`、`out/test-*/`、`sdfuse/`、`uboot-src/`、`logs/` 以及 `*.img`/`*.raw`/`*.tgz` 均被 `.gitignore` 忽略（约 19 GB）。不要把镜像二进制或 WiFi 密码/私钥、账号凭据提交到仓库；WiFi 配置只能通过构建时环境变量 `WIFI_SSID`/`WIFI_PSK` 注入 rootfs。`out/flash-*.sh`、README 中也不要硬编码明文密码。
2. **默认账户**：`root / root`，SSH `PermitRootLogin yes`；`root` 在 `tty1`、`ttyFIQ0`、`ttyS0` 自动登录；保留 `pi/pi`。修改构建脚本时必须保留这些设置（root shadow 哈希在 `scripts/build-noble-*.sh` 中更新）。
3. **6.6 引导组合不能改回“整套 Trixie 引导”**：这是之前启动失败（绿灯不亮、HDMI 无输出）的根因。当前可用的官方 Noble Core 6.6 升级组合（参考 FriendlyELEC `sd-fuse_rk3399` 的 `kernel-6.6.y` 分支 `test/test-update-kernel-for-ubuntu-noble-core.sh`）：
   - 引导 boot set（`MiniLoaderAll.bin`、`idbloader.img`、`uboot.img`、`trust.img`、`misc.img`、`boot.img`）：来自 Ubuntu Noble Core 4.19 官方套件；
   - `kernel.img`、`resource.img`：来自 Debian 13 Trixie 6.6.134+ 套件（`nanopi-r2-v6.6.y` 分支内核）；
   - `dtbo.img`：必须用 sd-fuse `kernel-6.6.y` 的 `prebuilt/dtbo.img`（固定为下载缓存 `downloads/sd-fuse-dtbo-6.6.img`，sha256 `d7136e75b3ba9cd887ebb372edc3cfbb9fe435ec03eaa4002696aa13d241fa86`，URL 固定在 commit `dd0f380a9ca9c9f2c8f6f090db3098fbebac6e55`）；
   - `parameter.txt` / `userdata.img`：6.6 分区布局（rootfs `0x780000@0x40000` 即 3.75 GiB，userdata `-@0x7c0000`）；4.19 布局为 rootfs `0x3c0000@0x40000`、userdata `-@0x400000`。
4. **WiFi 稳定性文件命名不要改回 `99-*`**：NetworkManager 按文件名字典序读取 `conf.d`，`default-wifi-powersave-on.conf`（`wifi.powersave=3`）会覆盖 `99-wifi-powersave-off.conf`。必须使用 `files/zz-wifi-powersave-off.conf`（`wifi.powersave=2`）并删除/覆盖 `default-wifi-powersave-on.conf`，否则 6.6 `brcmfmac` 会出现 `brcmf_sdio_bus_sleep: error while changing bus sleep state -110` 与 SSH 断流。看门狗 `files/wifi-watchdog.sh` 也要保持：
   - 兼容 `nmcli` 在 6.6 的类型 `802-11-wireless`（4.19 为 `wifi`）；
   - 若板上有 `iw` 则每次运行 `iw dev wlan0 set power_save off`；
   - 恢复阶梯：`nmcli connection up` → 重启 NetworkManager → 停 NM、`modprobe -r/modprobe bcmdhd brcmfmac`、启动 NM；每 30s 运行。
   - 连接 profile 需要 `autoconnect-retries=0`。
5. **APT 源**：两个构建脚本都写入 `/etc/apt/sources.list.d/ubuntu.sources` 指向中科大 USTC：
   ```
   URIs: https://mirrors.ustc.edu.cn/ubuntu-ports/
   Suites: noble noble-updates noble-backports noble-security
   Components: main restricted universe multiverse
   ```
   Ubuntu 24.04 是 deb822 格式，不要写回旧式 `sources.list` 作为主配置。
6. **实机刷写是破坏性操作**：会覆盖板子 eMMC 的所有分区（含 `/data` overlay 及板子上未入库的 WiFi 配置）。仅在用户明确要求/确认已进入 Maskrom 后执行；刷写前 `upgrade_tool ld` 确认 `2207:330c`/`2207:350b`。
7. **Git 操作**：默认分支 `main`；提交信息用 `type(rk3399): 中文说明` 风格（如 `fix(rk3399): ...`）。不要强推/改写已推送历史。若 `git push` 因网络超时（本机常见），可用已登录的 `gh` CLI 经 GitHub Git Data API（`git/blobs` → `git/trees` → `git/commits` → `PATCH git/refs/heads/main`）推送并同步本地引用，或稍后重试。

## 目录结构

| 路径 | 说明 |
|---|---|
| `README.md` | 总览、当前实机状态、复现步骤、WiFi/apt 修复记录 |
| `out/README.md` | 镜像组成、两个版本 rootfs 适配细节、刷写要点 |
| `scripts/build-noble-4.19-wifi.sh` | 从零构建 4.19 可用镜像（rootfs + Noble 4.19 boot set） |
| `scripts/build-noble-6.6.sh` | 从零构建 6.6 可用镜像（Noble 4.19 boot set + Trixie 6.6 kernel/resource + sd-fuse prebuilt dtbo） |
| `files/zz-wifi-powersave-off.conf` | NM 关闭 WiFi 省电（必须排最后） |
| `files/wifi-watchdog.sh` / `.service` / `.timer` | 30s WiFi 自愈看门狗 |
| `out/flash-noble-4.19-wifi.sh` / `out/flash-noble-6.6.sh` | 两版 USB 线刷脚本（含 Maskrom `db`、idbloader 双写、sparse size） |
| `out/flash-test-66kernel-uboot419.sh` | 6.6 交叉测试脚本（与最终 6.6 镜像组合一致，保留作记录） |
| `out/ubuntu-noble-*/`（gitignored） | 生成的镜像目录（需按脚本重建） |

## 构建与验证

依赖：Linux x86_64/arm64、`curl tar simg2img img2simg e2fsck resize2fs`、`openssl`、`python3`、可 `sudo` loop mount。首次需下载两个官方镜像 tar（URL+SHA256 在脚本内校验；GitHub raw 失败时脚本自动走 `gh-proxy.com` 回退），本地已有缓存位于 `downloads/`。

```bash
WIFI_SSID=你的SSID WIFI_PSK=你的密码 ./scripts/build-noble-4.19-wifi.sh
WIFI_SSID=你的SSID WIFI_PSK=你的密码 ./scripts/build-noble-6.6.sh
# 不传 WIFI_* 则仅 root/root + 自动登录，不预置 WiFi
```

构建后最低检查（在 `build/rootfs419.raw` / `build/rootfs6.raw` 上用 `debugfs` 或 loop 挂载）：

```bash
debugfs -R 'cat /etc/shadow' build/rootfs6.raw 2>/dev/null | grep '^root:'   # 哈希对应密码 root
debugfs -R 'ls /etc/NetworkManager/conf.d' build/rootfs6.raw                # 有 zz-wifi-powersave-off.conf，无 default-wifi-powersave-on.conf
debugfs -R 'cat /etc/apt/sources.list.d/ubuntu.sources' build/rootfs6.raw   # mirrors.ustc.edu.cn/ubuntu-ports
debugfs -R 'cat /usr/local/sbin/wifi-watchdog.sh' build/rootfs6.raw | grep 802-11-wireless
```

预期 6.6 镜像文件哈希（固定输入时应匹配）：
- `boot.img` `0364dc5b66a036eb9284320e9c39e8327a47fed4489efaafc2aa4535ca5ccc55`
- `dtbo.img` `d7136e75b3ba9cd887ebb372edc3cfbb9fe435ec03eaa4002696aa13d241fa86`
- `uboot.img` `c1839aff94e85298851233107df9012db7d4cb2ee57da9044298dd0cf996bbeb`
- `trust.img` `cb83ea56a5068dff0f81e3d6b9adbffd40da428ca9581f1c4fe0553221acaec5`
- `kernel.img` `6ac0ae78ac181d8877ed8df381216e3d80e3a284134fb0ea2de0d8f1aab4bbac`
- `resource.img` `e61becdcce10405300cc49485c54d15bf56ee70a433e6d9b0038f042aa257a4e`

实机验证命令（板子 WiFi DHCP 到 `192.168.5.9`，`root/root`）：

```bash
ssh root@192.168.5.9 'uname -a; iw dev wlan0 link; iw dev wlan0 get power_save;
  systemctl is-active NetworkManager wifi-watchdog.timer;
  dmesg | grep -c "brcmf_sdio.*error\|bus_sleep";
  grep URIs /etc/apt/sources.list.d/ubuntu.sources'
```

预期：6.6 为 `6.6.134+`（6.6.134+ #1 SMP Fri Apr 17 13:57:04 CST 2026），`Power save: off`，两个服务 active，SDIO 错误 0，URIs 为 USTC；4.19 为 `4.19.232`。**注意**：板端当前 5G 信号仅约 -84 dBm（笔记本端 -59 dBm），会有 6~17% ping 丢包/延迟抖动导致 SSH 打字卡；这属于物理信号/天线/距离问题，不是省电配置回归。2.4G `ChinaNet-dRWH` 在板端扫不到；若用户反馈 SSH 卡，先确认 `Power save: off` 和无 SDIO 错误，再检查天线/位置/改用有线。

## 刷写要点（脚本已处理，改脚本时必须保留）

- Maskrom 下先 `upgrade_tool db MiniLoaderAll.bin`（已在 Loader 模式报不支持则忽略），再 `di -p parameter.txt`；
- `idbloader.img` 写两份：`wl 0x40` 与 `wl 0x440`（少了 0x440 会复位回 2207:330c）；
- `di -u uboot.img -t trust.img -m misc.img -re resource.img -k kernel.img -b boot.img`；
- `wl 0xa000 dtbo.img`；sparse `rootfs.img`/`userdata.img` 必须显式给 size：
  - 4.19: `wl 0x40000 0x3c0000 rootfs.img`、`wl 0x400000 0x64000 userdata.img`
  - 6.6: `wl 0x40000 0x780000 rootfs.img`、`wl 0x7c0000 0x155efc0 userdata.img`
- 最后 `upgrade_tool rd` 复位，等待 USB 2207 消失即从 eMMC 启动。
