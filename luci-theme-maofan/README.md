# MaoFan（猫点饭 OpenWrt 主题与家庭网络仪表盘）

专为 **OpenWrt / ImmortalWrt / iStoreOS（23.05 / 24.10 / 25.12+ ucode LuCI）** 打造的现代极简主题与家庭网络仪表盘。  
设计目标：**克制、清晰、数据诚实、低闪存写入、全端自适应**，在不修改原有网络、防火墙、无线与加速配置的前提下，为 OpenWrt 带来接近商业旗舰路由器的日常管理体验。

---

## 界面预览

### 极简随机壁纸登录页（全屏必应 4K 超清风景 + 居中毛玻璃卡片）
![MaoFan 登录页](docs/images/login.jpg)

### 家庭网络仪表盘（浅色模式）
![MaoFan 仪表盘浅色模式](docs/images/dashboard-light.jpg)

### 家庭网络仪表盘（深色模式 + 桌面 68px 折叠图标栏）
![MaoFan 仪表盘深色模式与折叠侧边栏](docs/images/dashboard-dark.jpg)

### 零依赖 SVG 实时连接流向关系图（内嵌方向流光、点击节点聚焦钻取）
![MaoFan SVG 实时连接流向关系图](docs/images/connections-graph.jpg)

### 实时连接数明细弹窗（按终端聚合、协议与状态筛选）
![MaoFan 实时连接监控](docs/images/connections-modal.jpg)

### 终端详情抽屉 & 原地静态 IP 分配 / 手机端适配
| 终端详情 & 静态 IP 原地分配（自动联动指定网关） | 手机端自适应布局 |
| :---: | :---: |
| <img src="docs/images/drawer-static-ip.jpg" alt="终端详情与静态IP分配" width="580"> | <img src="docs/images/mobile.jpg" alt="手机端适配" width="240"> |

---

## 一键安装 / 升级（推荐）

在路由器 SSH 中直接执行**一行命令**即可自动检测最新版、校验 SHA256、补齐缺失依赖、安装三件套并启用 MaoFan 主题（已安装旧版时自动无痛升级，**保留原有配置**）：

### 方式一：国内官方 CDN 一行安装（推荐，腾讯云 EdgeOne 加速）

```sh
sh -c "$(curl -fsSL https://mao.fan/openwrt/theme/install.sh || wget -qO- https://mao.fan/openwrt/theme/install.sh)"
```

### 方式二：GitHub 官方直连一行安装

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh || wget -qO- https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh)"
```

### 常用参数

```sh
# 仅安装/升级，不自动切换当前主题
curl -fsSL https://mao.fan/openwrt/theme/install.sh | sh -s -- --no-enable

# 安装指定版本
curl -fsSL https://mao.fan/openwrt/theme/install.sh | sh -s -- --version 1.3.1

# 指定自定义 GitHub 镜像前缀（可选，默认优先走 mao.fan 官方 CDN，失败自动回退 GitHub 直连）
MIRROR="https://your-mirror.example.com/" sh -c "$(curl -fsSL https://mao.fan/openwrt/theme/install.sh)"

# 一键安全卸载（自动切回 Argon / Bootstrap，不改动任何网络配置）
curl -fsSL https://mao.fan/openwrt/theme/install.sh | sh -s -- --uninstall
```

---

## 系统兼容性

| 固件 / 版本 | 包管理器 | 兼容状态 | 说明 |
| --- | :---: | :---: | --- |
| **OpenWrt 24.10** | `opkg` | 完全支持 | 推荐版本，原生 `opkg` 安装 |
| **ImmortalWrt 24.10 / SNAPSHOT** | `opkg` | 完全支持 | 实机主力验证环境 |
| **OpenWrt / ImmortalWrt 23.05** | `opkg` | 支持 | 需 ucode LuCI（23.05 默认已包含） |
| **OpenWrt 25.12+ / Main** | `apk` | 兼容支持 | 一键脚本自动启用 `apk` 兼容安装与清单管理 |
| **iStoreOS（基于 23.05 / 24.10）** | `opkg` | 支持 | 保留 iStore 侧栏入口与原生菜单 |
| OpenWrt 21.02 / 22.03 / 旧版 Lua LEDE | `opkg` | 不支持 | 仅支持 ucode 模板引擎的现代 LuCI |

> **零额外依赖开箱即用**：整套安装体积不足 0.5 MB。内置约 60 KB 纯 C 静态 `maofan-stun` 工具（全架构零库依赖，摆脱 `ucode-mod-socket` 冲突）；未安装 `nlbwmon` 时自动启用内核 `nf_conntrack_acct` 统计单设备实时速率与今日/近 7 天流量（已安装 `nlbwmon` 时自动优先使用并支持月度统计）。

---

## 手动安装与源码编译

### 手动下载 `.ipk` 安装

从 [Releases](https://github.com/huladabang/luci-theme-maofan/releases) 下载最新版本的三个架构无关安装包并上传至路由器 `/tmp/`：

```sh
opkg install /tmp/maofan-data_*.ipk /tmp/luci-app-maofan_*.ipk /tmp/luci-theme-maofan_*.ipk
uci set luci.main.mediaurlbase='/luci-static/maofan'
uci commit luci
```

> **升级提醒**：请直接执行 `opkg install` 升级，**不要**对 `luci-theme-maofan` 使用 `--force-reinstall`（会触发卸装脚本将默认主题重置回 Bootstrap）。

### 集成到固件源码编译

将本仓库 `packages/` 下的目录复制到 OpenWrt 源码树的 `package/maofan/`，在 `make menuconfig` 中勾选：

```text
CONFIG_PACKAGE_maofan-data=y
CONFIG_PACKAGE_maofan-stun=y
CONFIG_PACKAGE_luci-app-maofan=y
CONFIG_PACKAGE_luci-theme-maofan=y
CONFIG_PACKAGE_nlbwmon=y
```

### 本地打包与测试

```sh
python3 scripts/build-ipk.py
python3 scripts/check-js.py
node --test tests/core.test.mjs
python3 tests/check_packages.py
```

---

## 核心特性一览

- **极简主题外壳（`luci-theme-maofan`）**
  - **默认跟随系统深浅色** + 极简双按钮手动切换（切回与系统同侧自动恢复跟随系统）；支持**桌面 68px 极简图标栏折叠**，全面统一 LuCI 原生二级页面（胶囊标签页、圆角卡片、无竖线表格、iOS 风格滑动开关与移动端响应式堆叠）。
  - 全屏随机壁纸 + 居中毛玻璃登录页：本地自定义目录 → 内存缓存官方必应每日 4K 超清风景池（1080P 自动回退）→ 4 套内置零体积流体渐变兜底，断网秒开不白屏。
  - 纯矢量字标与猫咪角标，自动读取系统发行版名称，也支持 UCI 自定义 `brand_title`。

- **家庭网络仪表盘（`luci-app-maofan`）**
  - **实时 KPI**：下载（暖橙）/ 上传（青蓝）实时速率、连接数进度条（点击打开**实时连接监控弹窗**，支持**零依赖 SVG 实时连接流向关系图**与**连接列表**双模式切换、内嵌方向流光、点击聚焦钻取、按终端聚合及协议/状态筛选）、**RFC 5780 双 Socket 精准 STUN NAT 探测**（内置极简纯 C 静态 `maofan-stun`，支持穿透 Fake-IP、公网直连 / NAT1~NAT4 彩色分级与一键跳转 `mao.fan/mynat`）。
  - **流量趋势与上网信息**：支持 **15 分钟实时曲线 / 今日 24 小时 / 近 7 天平滑曲线** 原地切换；上网信息展示 PPPoE/DHCP 分色状态、WAN/公网 IPv4、默认网关、ICMP 网关延迟胶囊、独立 DNS 胶囊与 **WAN 公网 IPv6 地址/PD 前缀（点击一键复制）**，自动隐藏未插入硬件的热插拔备份 USB WAN。
  - **旁路由自动适配**：设备没有 WAN 连接（单臂/旁路由）时自动回退到 `lan` 上联，实时速率、连接数、上网信息、网关延迟与 NAT 检测全部按 LAN 口展示，不再误报「WAN 未连接」。
  - **客户端与终端详情抽屉**：精准区分 **在线 / 离线** 客户端（支持 3 秒级单设备实时速率、排序下拉防抖与 Wi-Fi 频段筛选；有 `nlbwmon` 用 `nlbwmon`，无 `nlbwmon` 自动切换内核 `conntrack` 零依赖统计）；点击任意设备打开右侧抽屉，查看实时速率与近 7 天柱状图、Wi-Fi 4/5/6/7 协商速率与信号评分、自定义设备名/图标/接入方式，并支持**抽屉内原地分配/解绑静态 IP**（已安装 [luci-app-device-gateway](https://github.com/huladabang/luci-app-device-gateway) 时自动联动网关预设与自定义 DNS，未安装时自动读写原生 `dhcp`）。
  - **路由器硬件与物理接口**：CPU / 内存 / 存储 / CPU+Wi-Fi 双温度渐变健康条（兼容 ARM / Intel / AMD `k10temp`）、流量加速（兼容软件/硬件流卸载、MediaTek HNAT、SFE、TurboACC）/ 拥塞控制 / FullCone 状态格、无线网络概览与底部全宽 RJ45 / SFP+ / USB 物理接口面板（支持 DSA、swconfig、`br-lan` 自定义改口与多网口软路由）。
  - **配置备份恢复 & Web 在线升级**：设置弹窗支持**一键导出/恢复 JSON 备份**（含主题设置与自定义设备记录）；浏览器端每 24 小时静默检查新版本（默认读取 `https://mao.fan/openwrt/theme/latest.json`，也兼容 GitHub Releases API），支持**一键在线升级**（强制校验 `SHA256SUMS.txt`、实时进度日志、兼容 `opkg` / `apk`），同时保留 SSH 一键命令兜底。

- **低开销后台采集（`maofan-data`）**
  - 纯 `ucode` 编写的 `procd` 守护进程 `maofan-collector`，实时曲线与壁纸缓存全驻留 `/tmp` 内存盘，每日统计按低频（6 小时 / 跨天 / 退出）原子落盘，保护路由器 Flash 寿命。

---

## 可选配置（`/etc/config/maofan`）

```uci
config main 'main'
	option brand_title ''                                       # 留空自动读取固件名，可自定义如 'MaoWrt'
	option nav_layout 'side'                                    # 导航栏位置：side（左侧边栏） / top（顶部导航栏）
	option temp_layout 'grid'                                   # 温度显示方式：grid（双列并排） / stack（纵向对齐）
	option stun_host 'stun6.gou.fan'                            # STUN 检测服务器
	option stun_port '3478'
	option wan 'auto'                                           # 上联接口：auto（自动识别单/多 WAN，旁路由无 WAN 时自动回退到 lan）、单接口名或逗号列表如 'wan1,wan2'
	option rate_device ''                                       # 汇总速率和流量的网口名，留空自动选择
	option wifi_query 'auto'                                    # 无线信息查询方式：auto（遇到 Wi-Fi 7 mld-* 自动切 CLI） / ubus / cli
	option collector '1'                                        # 启用后台内存采集器
	option auto_nat '1'                                         # 启动/断线重连/换 IP/每 12 小时自动测 NAT
	option interval '3'                                         # 采样间隔（秒）
	option history_minutes '15'                                 # 实时曲线缓存时长（分钟）
	option wallpaper_mode 'bing'                                # 登录页壁纸：bing / local / gradient / custom
	option wallpaper_url ''                                     # wallpaper_mode='custom' 时的图片 API 地址
	option update_check '1'                                     # 浏览器端 24h 更新检查（设为 0 关闭）
	option update_url 'https://mao.fan/openwrt/theme/latest.json'
```

- **本地自定义登录页壁纸**：直接将 `.jpg` / `.jpeg` / `.png` / `.webp` 图片放入路由器 `/www/luci-static/maofan/background/`，登录页会自动优先随机轮播。

---

## 常见问题（FAQ）

- **开启硬件流卸载（`flow_offloading_hw`）或 SFE / TurboACC 加速后，WAN 速率偏低或单设备流量异常？**
  - 硬件加速可能绕过 `pppoe-wan` 计数。若多条拨号共用同一物理网口且该网口字节计数可靠，可运行 `uci set maofan.main.rate_device='eth1' && uci commit maofan && /etc/init.d/maofan-collector restart`（将 `eth1` 替换为实际网口名；清空该项并重启采集器即恢复自动选择）。
  - 指定 `rate_device` 后，首页总速率、实时曲线及后续小时/日流量仅统计该网口一次（含共用此口的 VLAN/IPTV 流量），各线路详情与单设备仍沿用各自计数；单设备统计建议结合 `nlbwmon`。
- **GL.iNet 等 Wi-Fi 7 MLO 设备上出现 LuCI 频繁掉线？**
  - 部分旧版 `rpcd-mod-iwinfo` 查询 `mld-*` 接口会触发段错误。`v1.2.0` 起 `wifi_query='auto'` 会自动检测并切换为独立的 `/usr/bin/iwinfo` CLI 模式；若固件接口命名特殊，也可手动执行 `uci set maofan.main.wifi_query='cli' && uci commit maofan && /etc/init.d/maofan-collector restart`。
- **旁路由使用 eBPF / tproxy 代理内核（如 dae / honk-core）时，客户端下载速率为 0？**
  - 部分 eBPF 数据面代理的回程流量直接交回客户端，不经过内核 `conntrack` 与 `netfilter` 计数路径，因此基于内核统计的单设备下载速率可能恒为 0（顶部实时流量波形读取物理网卡计数器仍保持正常）。

---

## 支持与赞赏

本项目全部功能基于 Apache-2.0 永久免费开源。如果 MaoFan 主题帮到了你，欢迎点一颗 **Star**，也欢迎请作者喝杯咖啡支持持续适配更多机型与固件：

- ☕ **赞赏支持（微信 / 支付宝）**：https://mao.fan/fadian

---

## 许可证与致谢

- 本项目代码采用 [Apache-2.0](LICENSE) 许可证开源。
- 保留了 OpenWrt 官方 `luci-theme-bootstrap` 底层兼容样式与署名（来源 `openwrt/luci` `openwrt-24.10` 分支），详情见 [NOTICE](NOTICE)。

---

## 贡献者

感谢每一位为 MaoFan 主题提交 PR、实机测试与反馈建议的朋友！

<a href="https://github.com/huladabang/luci-theme-maofan/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=huladabang/luci-theme-maofan" alt="Contributors" />
</a>

---

## Star History

<a href="https://www.star-history.com/#huladabang/luci-theme-maofan&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=huladabang/luci-theme-maofan&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=huladabang/luci-theme-maofan&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=huladabang/luci-theme-maofan&type=Date" />
  </picture>
</a>
