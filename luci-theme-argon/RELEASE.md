# Update log for master branch

## v3.2.3 [ 2026.12.22 ]

### 更新内容

- 在 **系统 → Argon 主题设置** 中新增五档界面圆角，可从直角调至默认圆角的两倍，并实时预览效果（[#758](https://github.com/jerrykuku/luci-theme-argon/issues/758)）。
- 修复部分手机浏览器在系统暗色、Argon 亮色时自动压暗登录页和后台的问题（[#760](https://github.com/jerrykuku/luci-theme-argon/issues/760)）。
- 修复部分固件的 BusyBox `flock` 不支持等待参数，导致无法检查更新的问题（[#759](https://github.com/jerrykuku/luci-theme-argon/issues/759)）。
- 修复 Safari 中实时连接列表刷新时跳回顶部的问题（[#757](https://github.com/jerrykuku/luci-theme-argon/issues/757)）。
- 侧栏会根据可用宽度调整长主机名的字号。修复主机名中连字符不显示的问题，亮色登录页改用常规字重和主题色显示主机名（[#574](https://github.com/jerrykuku/luci-theme-argon/issues/574)、[#754](https://github.com/jerrykuku/luci-theme-argon/issues/754)、[#756](https://github.com/jerrykuku/luci-theme-argon/issues/756)）。
- 为禁用的表单字段加上虚线边框和独立底色，用斜体区分提示文字和已填入的值（[#755](https://github.com/jerrykuku/luci-theme-argon/issues/755)）。
- 改善暗色模式下网络接口和防火墙自定义区域标签的可读性（[#205](https://github.com/jerrykuku/luci-theme-argon/issues/205)、[#554](https://github.com/jerrykuku/luci-theme-argon/issues/554)）。
- 按钮和选中项保留设定的主题色，文字保持白色。若文字不够清晰，请选择较深的主题色（[#753](https://github.com/jerrykuku/luci-theme-argon/issues/753)）。
- 在提供软件包更新时间的 LuCI 版本中，升级软件包后浏览器会重新加载脚本和翻译，避免沿用旧缓存（[#648](https://github.com/jerrykuku/luci-theme-argon/issues/648)）。

### What changed

- Preview five corner radius settings in **System → Argon Config**, from square corners to twice the default radius ([#758](https://github.com/jerrykuku/luci-theme-argon/issues/758)).
- Prevent mobile browsers from darkening the login page and admin interface when the system uses dark mode and Argon uses light mode ([#760](https://github.com/jerrykuku/luci-theme-argon/issues/760)).
- Restore update checks on firmware that ships BusyBox `flock` without the wait option ([#759](https://github.com/jerrykuku/luci-theme-argon/issues/759)).
- Keep the scroll position in Safari when the real-time connections table refreshes ([#757](https://github.com/jerrykuku/luci-theme-argon/issues/757)).
- Fit long hostnames to the sidebar and restore missing hyphens. The light login page now shows the hostname in regular weight and the theme color ([#574](https://github.com/jerrykuku/luci-theme-argon/issues/574), [#754](https://github.com/jerrykuku/luci-theme-argon/issues/754), [#756](https://github.com/jerrykuku/luci-theme-argon/issues/756)).
- Give disabled fields a dashed border and a distinct background. Italic placeholders make hints easier to distinguish from entered values ([#755](https://github.com/jerrykuku/luci-theme-argon/issues/755)).
- Improve the contrast of custom zone labels on the network interfaces and firewall pages in dark mode ([#205](https://github.com/jerrykuku/luci-theme-argon/issues/205), [#554](https://github.com/jerrykuku/luci-theme-argon/issues/554)).
- Keep the selected accent color behind white text on buttons and selected items. Choose a darker accent if the text is hard to read ([#753](https://github.com/jerrykuku/luci-theme-argon/issues/753)).
- Refresh cached scripts and translations after package upgrades on LuCI versions that expose the package update time ([#648](https://github.com/jerrykuku/luci-theme-argon/issues/648)).

使用 v3.1.0 或更高版本的用户可在 **系统 → Argon 主题设置 → 主题更新** 中检查并安装本版。

From v3.1.0 or later, open **System → Argon Config → Theme updates** to check for and install this release.

[中文安装说明](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.3/README_ZH.md#安装) · [English installation guide](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.3/README.md#install)


**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v3.2.2...v3.2.3

## v3.2.2 [ 2026.12.14 ]

### 更新内容

- 恢复手机端页眉和侧栏选中项的白色文字与图标。使用较浅的主题色时，自动加深背景以保持文字清晰（[#751](https://github.com/jerrykuku/luci-theme-argon/issues/751)）。
- 修复手机端状态总览中 NSS 负载和温度读数被截断的问题。空间不足时，最小值、平均值和最大值分行显示，每个标签与对应数值保持在一起（[#752](https://github.com/jerrykuku/luci-theme-argon/issues/752)）。
- 修复浅色模式下 OpenClash 主按钮和选中标签页显示黑字的问题，统一使用白色文字（[#753](https://github.com/jerrykuku/luci-theme-argon/issues/753)）。

### What changed

- Restore white text and icons in the mobile header and on selected sidebar items. Light accent backgrounds now darken automatically to keep text readable ([#751](https://github.com/jerrykuku/luci-theme-argon/issues/751)).
- Prevent NSS load and temperature readings from being clipped on narrow screens. The status overview now puts minimum, average and maximum readings on separate lines when space is limited, keeping each label with its value ([#752](https://github.com/jerrykuku/luci-theme-argon/issues/752)).
- Restore white text on OpenClash primary buttons and selected tabs in light mode ([#753](https://github.com/jerrykuku/luci-theme-argon/issues/753)).

使用 v3.1.0 或更高版本的用户可在 **系统 → Argon 主题设置 → 主题更新** 中检查并安装本版。

From v3.1.0 or later, open **System → Argon Config → Theme updates** to check for and install this release.

[中文安装说明](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.2/README_ZH.md#安装) · [English installation guide](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.2/README.md#install)


**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v3.2.1...v3.2.2

## v3.2.1 [ 2026.12.08 ]

### 更新内容

- 改善后台加载时的侧栏布局，恢复默认主题色下侧栏高亮项的文字和图标颜色（[#746](https://github.com/jerrykuku/luci-theme-argon/issues/746)）。
- 恢复默认主按钮的白色文字，并提高文字对比度（[#747](https://github.com/jerrykuku/luci-theme-argon/issues/747)）。
- 恢复旧版表单内容与「保存并应用」「保存」「重置」按钮之间的间距（[#749](https://github.com/jerrykuku/luci-theme-argon/issues/749)）。
- 修复点击仪表盘后按键时出现的整页焦点边框，补齐 ShadowsocksR 状态页的行距和留白（[#750](https://github.com/jerrykuku/luci-theme-argon/issues/750)）。

### What changed

- Stabilize the sidebar layout during page load and restore the default highlight colors for sidebar text and icons ([#746](https://github.com/jerrykuku/luci-theme-argon/issues/746)).
- Restore white text on default primary buttons and improve text contrast ([#747](https://github.com/jerrykuku/luci-theme-argon/issues/747)).
- Restore spacing between legacy forms and their Save & Apply, Save, and Reset buttons ([#749](https://github.com/jerrykuku/luci-theme-argon/issues/749)).
- Remove the page-wide focus outline that appeared after clicking the dashboard and pressing a key, and restore spacing on the ShadowsocksR status page ([#750](https://github.com/jerrykuku/luci-theme-argon/issues/750)).

从 v3.1.0 及以上版本，可在 **系统 → Argon 主题设置 → 主题更新** 中检查并安装本版。

From v3.1.0 or later, open **System → Argon Config → Theme updates** to check for and install this release.

[中文安装说明](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.1/README_ZH.md#安装) · [English installation guide](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.1/README.md#install)


**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v3.2.0...v3.2.1

## v3.2.0 [ 2026.11.24 ]

### 更新内容

- 后台页面可使用图片或视频壁纸，并可单独切换毛玻璃效果。默认保留原有后台外观。
- 登录页只加载所需样式，在线壁纸在后台刷新。图片源不可用时，自动回到上传的本地图片或视频。
- 改善小屏无线详情、侧栏键盘导航、强制颜色模式和自定义主题色的文字对比度。升级后浏览器会获取新版主题脚本和样式。
- Unsplash 与 Wallhaven 分别保存密钥。原先使用 Unsplash 的配置会自动迁移。归属不明的旧密钥保留在本地 `legacy_wallpaper_api_key`，Wallhaven 标签源使用 `wallhaven_api_key`。

### What changed

- Use image or video wallpapers on admin pages and toggle the glass effect independently. Existing admin layouts keep their default appearance.
- Load only the styles needed for sign-in and refresh online wallpapers in the background. Failed image requests fall back to an uploaded image or video.
- Improve narrow-screen wireless details, keyboard navigation, forced colors and text contrast with custom theme colors. Browsers refresh Argon scripts and styles after upgrades.
- Store Unsplash and Wallhaven keys separately. Existing Unsplash configurations migrate automatically. Unassigned keys stay local in `legacy_wallpaper_api_key`. Tagged Wallhaven sources use `wallhaven_api_key`.

从 v3.1.0 及以上版本，可在 **系统 → Argon 主题设置 → 主题更新** 中检查并安装本版。

From v3.1.0 or later, open **System → Argon Config → Theme updates** to check for and install this release.

[中文安装说明](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.0/README_ZH.md#安装) · [English installation guide](https://github.com/jerrykuku/luci-theme-argon/blob/v3.2.0/README.md#install)


### What's Changed
* feat(ui): background image by @Sn0wo2 in https://github.com/jerrykuku/luci-theme-argon/pull/744

### New Contributors
* @Sn0wo2 made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/744

**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v3.1.4...v3.2.0

## v3.1.4 [ 2026.11.13 ]

- Fix inline alerts obscuring dropdowns and clipped dropdown options in tables (#740, #741).
- Support newer LuCI dashboard layouts and configurable widget interactions (#742).
- Improve Firefox ESR appearance controls, joined inputs, dropdowns and port statistics (#739).
- Add background video playback controls and a keyboard skip link, and reduce realtime chart layout work.

## v3.1.3 [ 2026.11.06 ]

- Preserve bundled Argon translations during upgrades and synchronize language packages in subsequent online updates (#737).
- Fix online wallpapers failing on firmware that selects a downloader without HTTPS support (#738).
- Keep bridge VLAN dropdown labels readable instead of wrapping one character per line (#738).

## v3.1.2 [ 2026.11.02 ]

- Fix port card wrapping and alignment, including ImmortalWrt.
- Fix invisible OpenList2 button text and overflowing OpenClash status logs.
- Improve Dockerman, Passwall and system notes layouts.

## v3.1.1 [ 2026.10.28 ]

### Fixed / 修复

- Fix mobile sidebar controls that could fail to open, including in Chrome.
- Keep overview port counters and Wi-Fi signal/noise readings readable in narrow layouts and with larger text.
- Prevent wireless client Disconnect menu buttons from wrapping vertically; improve the layout of network names, MAC addresses and host details.
- Refresh stylesheet cache keys when CSS changes, including source rebuilds using the same package version.
- Correct card layouts and spacing on system logs, processes, package management, cron, SSH access, public keys, diagnostics and reboot pages.
- Improve OpenClash update/log pages, Wake on LAN settings/output and Tailscale status/device tables, including both Services and VPN menu paths.

- 修复手机侧栏菜单可能无法打开的问题，包括 Chrome 浏览器下的点击响应。
- 改善概览端口收发计数与 Wi-Fi 信号／噪声显示，兼顾窄屏和大字号。
- 修复无线客户端 Disconnect 菜单按钮文字竖排，优化网络名称、MAC 地址与主机信息布局。
- CSS 更新时自动变更缓存标识，覆盖使用相同包版本号重新编译的情况。
- 修正系统日志、进程、软件包管理、计划任务、SSH 管理、公钥、网络诊断及重启页面的卡片布局和间距。
- 改善 OpenClash 更新／日志、网络唤醒设置／输出及 Tailscale 状态／设备表格，兼容 Services 与 VPN 两种菜单路径。

### Upgrade notes / 升级说明

Users on v3.1.0 can upgrade through **System → Argon Config → Theme updates**. Users on v3.0.0 or earlier must install v3.1.1 manually once. Online installation updates the theme package and preserves settings; install separate translation packages in the usual way.

v3.1.0 用户可通过**系统 → Argon 配置 → 主题更新**升级。v3.0.0 及更早版本用户需先手动安装一次 v3.1.1。在线安装更新主题主包并保留设置；独立语言包仍按原方式安装。

### Installation / 安装说明

| Firmware / 固件 | Package / 安装包 |
| --- | --- |
| Native `opkg`, including OpenWrt 23.05 / 24.10 and GL.iNet firmware based on them / 原生使用 `opkg` 的固件 | `.ipk` → `opkg install` |
| Native APK v3 with `apk-tools 3.x` / 原生使用 APK v3 的固件 | `.apk` → `apk add --allow-untrusted` |

APK assets use **APK v3** and cannot be read by `apk-tools 2.x`, including `2.14.0`. Having an `apk` command installed on an opkg-based firmware does not make it APK v3 compatible. `--allow-untrusted` does not change format compatibility, and `apk` cannot install IPK files.

APK 附件采用 **APK v3 格式**，`apk-tools 2.x`（包括 `2.14.0`）无法读取。在原生使用 opkg 的固件上额外安装 `apk`，并不会让固件兼容 APK v3；`--allow-untrusted` 不能解决格式不兼容，`apk` 也不能安装 IPK。

APK builds use the OpenWrt **25.12.5 stable SDK**. Theme templates are shipped as source to avoid snapshot-specific ucode bytecode requirements. If an older APK reports `ucode>=2026.02.27`, use a package rebuilt with the [#715 fix](https://github.com/jerrykuku/luci-theme-argon/issues/715); bypassing dependency checks does not make that bytecode compatible.

APK 使用 OpenWrt **25.12.5 稳定版 SDK** 构建，主题模板保留源码，避免 snapshot 的 ucode 字节码版本限制。若旧 APK 提示需要 `ucode>=2026.02.27`，请使用包含 [#715 修复](https://github.com/jerrykuku/luci-theme-argon/issues/715) 的重新构建包；绕过依赖检查不能解决字节码不兼容。

Download the theme and required language packages in the **same format**. Use the exact asset filenames below. For GL.iNet / OpenWrt 23.05, use IPK files with the firmware's existing `opkg`.

主题和需要的语言包应选择**相同格式**，以本页附件实际文件名为准。GL.iNet / OpenWrt 23.05 请下载 IPK 并使用固件原有的 `opkg` 安装。

### Argon 3.0 settings integration / 设置集成

Settings are included in `luci-theme-argon`. Fresh installations need only the theme and desired `luci-i18n-argon-config-*` translations.

设置已内置主题，新安装无需配置插件。已有旧插件时，先单独安装本次发行的 `luci-app-argon-config` 空兼容包，再安装主题；该顺序会保留旧配置并完成文件归属交接。

For an existing configuration plugin, install this release's empty `luci-app-argon-config` compatibility package first, then install the theme in a separate command. Do not install both in one transaction or force overwrites.


### What's Changed
* fix(wol): correct settings and output spacing by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/722
* fix(openclash): align layouts and restore theme accents by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/723
* fix(pages): correct native LuCI card layouts by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/727
* fix(tailscale): unify status and device table styling by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/724


**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v3.1.0...v3.1.1

## v3.1.0 [ 2026.10.22 ]

### Added / 新功能

- Add stable release checks and online theme installation under **System → Argon Config → Theme updates**, using the firmware's native APK or OPKG package manager and preserving Argon settings.
- Verify package SHA256 and size before installation, reject downgrades, and show installation progress and logs with monitoring that resumes after a page refresh.

- 新增稳定版检查与在线安装，可在**系统 → Argon 配置 → 主题更新**中通过固件原生 APK 或 OPKG 包管理器升级，并保留 Argon 设置。
- 新增安装包校验、降级保护、安装进度和日志，刷新页面后可继续跟踪安装状态。

### Changed / 改进

- Improve compatibility with stable OpenWrt firmware.

- 改善稳定版 OpenWrt 固件上的兼容性。

### Fixed / 修复

- Fix dashboard action spacing and overview layouts.
- Fix dynamic list controls and custom IP/MAC input borders across narrow screens, light/dark modes and RTL layouts.

- 修复 Dashboard 操作区间距和概览布局。
- 修复动态列表控件及自定义 IP/MAC 输入框边框，兼顾窄屏、亮暗色和 RTL 布局。

### Upgrade notes / 升级说明

**First upgrade:** users on v3.0.0 or earlier must install v3.1.0 manually once. Later releases can be installed through Theme updates. Online installation updates the theme package; install separate translation packages in the usual way.

**首次升级：** v3.0.0 及更早版本用户需先手动安装一次 v3.1.0，之后可使用主题更新功能在线升级。在线安装仅更新主题主包，独立语言包仍按原方式安装。

### Installation / 安装说明

| Firmware / 固件 | Package / 安装包 |
| --- | --- |
| Native `opkg`, including OpenWrt 23.05 / 24.10 and GL.iNet firmware based on them / 原生使用 `opkg` 的固件 | `.ipk` → `opkg install` |
| Native APK v3 with `apk-tools 3.x` / 原生使用 APK v3 的固件 | `.apk` → `apk add --allow-untrusted` |

APK assets use **APK v3** and cannot be read by `apk-tools 2.x`, including `2.14.0`. Having an `apk` command installed on an opkg-based firmware does not make it APK v3 compatible. `--allow-untrusted` does not change format compatibility, and `apk` cannot install IPK files.

APK 附件采用 **APK v3 格式**，`apk-tools 2.x`（包括 `2.14.0`）无法读取。在原生使用 opkg 的固件上额外安装 `apk`，并不会让固件兼容 APK v3；`--allow-untrusted` 不能解决格式不兼容，`apk` 也不能安装 IPK。

APK builds use the OpenWrt **25.12.5 stable SDK**. Theme templates are shipped as source to avoid snapshot-specific ucode bytecode requirements. If an older APK reports `ucode>=2026.02.27`, use a package rebuilt with the [#715 fix](https://github.com/jerrykuku/luci-theme-argon/issues/715); bypassing dependency checks does not make that bytecode compatible.

APK 使用 OpenWrt **25.12.5 稳定版 SDK** 构建，主题模板保留源码，避免 snapshot 的 ucode 字节码版本限制。若旧 APK 提示需要 `ucode>=2026.02.27`，请使用包含 [#715 修复](https://github.com/jerrykuku/luci-theme-argon/issues/715) 的重新构建包；绕过依赖检查不能解决字节码不兼容。

Download the theme and required language packages in the **same format**. Use the exact asset filenames below. For GL.iNet / OpenWrt 23.05, use IPK files with the firmware's existing `opkg`.

主题和需要的语言包应选择**相同格式**，以本页附件实际文件名为准。GL.iNet / OpenWrt 23.05 请下载 IPK 并使用固件原有的 `opkg` 安装。

#### Argon 3.0 settings integration / 设置集成

Settings are included in `luci-theme-argon`. Fresh installations need only the theme and desired `luci-i18n-argon-config-*` translations.

设置已内置主题，新安装无需配置插件。已有旧插件时，先单独安装本次发行的 `luci-app-argon-config` 空兼容包，再安装主题；该顺序会保留旧配置并完成文件归属交接。

For an existing configuration plugin, install this release's empty `luci-app-argon-config` compatibility package first, then install the theme in a separate command. Do not install both in one transaction or force overwrites.


**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v3.0.0...v3.1.0

## v3.0.0 [ 2026.10.16 ]

### Argon 3.0

- Integrate Argon Config, wallpaper uploads and custom branding into the theme package, with a compatibility package for existing installations.
- Add classic-sidebar and centered-card login layouts, persistent light/dark/system appearance switching, and automatic dark accent colors.
- Improve desktop and mobile layouts, shared controls, tables, tabs, dialogs and most third-party LuCI applications.
- Replace icon fonts with SVG menu/control icons and complete Argon Config translations.
- Refresh the English/Chinese README, desktop demo, screenshots and development guides.
- Fix translation package versions and upgrade ordering; verify every language package before publication.
- Reduce package size with a WebP login background and optimized WOFF2 fonts, retaining all font characters and rendering instructions.

- 将 Argon Config、背景上传和自定义图标集成到主题，提供旧版配置插件迁移包。
- 提供经典侧栏、居中卡片两套登录布局，持久化亮色／暗色／跟随系统切换，以及自动暗色配色。
- 优化桌面与手机布局、通用控件、表格、标签页、弹窗和大多数第三方 LuCI 应用的适配。
- 使用 SVG 菜单／控件图标替代图标字体，补全 Argon Config 翻译。
- 更新中英文 README、桌面演示动画、截图和开发说明。
- 修复语言包版本及升级顺序，发布前逐包核验全部语言包版本。
- 使用 WebP 登录背景并精简 WOFF2 字体，保留全部字符和渲染指令，减小安装包体积。

This v3.0.0 rebuild uses package revision **2**: IPK `3.0.0-2`, APK `3.0.0-r2`. Translation versions are `v3.0.0-2` (IPK) and `3.0.0-r2` (APK), allowing normal upgrades from the original `unknown` / `0` language packages.

本次 v3.0.0 重发采用安装包修订号 **2**：IPK 为 `3.0.0-2`，APK 为 `3.0.0-r2`。语言包分别为 `v3.0.0-2`（IPK）和 `3.0.0-r2`（APK），可从原 `unknown`／`0` 语言包正常升级。

### Installation / 安装说明

| Firmware / 固件 | Package / 安装包 |
| --- | --- |
| Native `opkg`, including OpenWrt 23.05 / 24.10 and GL.iNet firmware based on them / 原生使用 `opkg` 的固件 | `.ipk` → `opkg install` |
| Native APK v3 with `apk-tools 3.x` / 原生使用 APK v3 的固件 | `.apk` → `apk add --allow-untrusted` |

APK assets use **APK v3** and cannot be read by `apk-tools 2.x`, including `2.14.0`. Having an `apk` command installed on an opkg-based firmware does not make it APK v3 compatible. `--allow-untrusted` does not change format compatibility, and `apk` cannot install IPK files.

APK 附件采用 **APK v3 格式**，`apk-tools 2.x`（包括 `2.14.0`）无法读取。在原生使用 opkg 的固件上额外安装 `apk`，并不会让固件兼容 APK v3；`--allow-untrusted` 不能解决格式不兼容，`apk` 也不能安装 IPK。

APK builds use the OpenWrt **25.12.5 stable SDK**. Theme templates are shipped as source to avoid snapshot-specific ucode bytecode requirements. If an older APK reports `ucode>=2026.02.27`, use a package rebuilt with the [#715 fix](https://github.com/jerrykuku/luci-theme-argon/issues/715); bypassing dependency checks does not make that bytecode compatible.

APK 使用 OpenWrt **25.12.5 稳定版 SDK** 构建，主题模板保留源码，避免 snapshot 的 ucode 字节码版本限制。若旧 APK 提示需要 `ucode>=2026.02.27`，请使用包含 [#715 修复](https://github.com/jerrykuku/luci-theme-argon/issues/715) 的重新构建包；绕过依赖检查不能解决字节码不兼容。

Download the theme and required language packages in the **same format**. Use the exact asset filenames below. For GL.iNet / OpenWrt 23.05, use IPK files with the firmware's existing `opkg`.

主题和需要的语言包应选择**相同格式**，以本页附件实际文件名为准。GL.iNet / OpenWrt 23.05 请下载 IPK 并使用固件原有的 `opkg` 安装。

### Argon 3.0 settings integration / 设置集成

Settings are included in `luci-theme-argon`. Fresh installations need only the theme and desired `luci-i18n-argon-config-*` translations.

设置已内置主题，新安装无需配置插件。已有旧插件时，先单独安装本次发行的 `luci-app-argon-config` 空兼容包，再安装主题；该顺序会保留旧配置并完成文件归属交接。

For an existing configuration plugin, install this release's empty `luci-app-argon-config` compatibility package first, then install the theme in a separate command. Do not install both in one transaction or force overwrites.


### What's Changed
* fix(cascade): add bottom spacing for argon config form by @TuringTrail in https://github.com/jerrykuku/luci-theme-argon/pull/709
* feat(sysauth): render Authentication Login plugins on the login page by @FuSan21 in https://github.com/jerrykuku/luci-theme-argon/pull/710
* fix(sysauth): avoid blue outline on focused login inputs by @TuringTrail in https://github.com/jerrykuku/luci-theme-argon/pull/712

### New Contributors
* @TuringTrail made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/709

**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v2.4.7...v3.0.0

## v2.4.8 [ 2026.10.08 ]

### v2.4.8 r2 rebuild / 修订版重发

Republished on 2026-10-09 with package revision 2: APK packages use `2.4.8-r2`; IPK packages use `2.4.8-2` so both package managers recognize the update.

2026-10-09 重发，主题及配置插件包修订号更新为 2：APK 版本为 `2.4.8-r2`，IPK 版本为 `2.4.8-2`，便于从旧包升级。

- Fix stable OpenWrt 25.12 APK installation (#715): build with SDK 25.12.5 and ship template source.
- Improve dark sysupgrade dialog contrast and wrapping (`1055e79`).
- Correct notification banner positioning and spacing (`c70ed6b`).
- Keep the configuration plugin at `9bafffa`; login-page layout selection and custom favicon/Logo settings are not included.

- 修复稳定版 OpenWrt 25.12 的 APK 安装问题（#715）：使用 25.12.5 SDK，模板保留源码。
- 修复深色升级弹窗的对比度与换行（`1055e79`）。
- 修复通知横幅位置和内部间距（`c70ed6b`）。
- 配置插件固定为 `9bafffa`，不包含登录页样式切换及自定义网站图标／Logo 设置。

### Installation / 安装说明

| Firmware / 固件 | Package / 安装包 |
| --- | --- |
| Native `opkg`, including OpenWrt 23.05 / 24.10 and GL.iNet firmware based on them / 原生使用 `opkg` 的固件 | `.ipk` → `opkg install` |
| Native APK v3 with `apk-tools 3.x` / 原生使用 APK v3 的固件 | `.apk` → `apk add --allow-untrusted` |

APK assets use **APK v3** and cannot be read by `apk-tools 2.x`, including `2.14.0`. Having an `apk` command installed on an opkg-based firmware does not make it APK v3 compatible. `--allow-untrusted` does not change format compatibility, and `apk` cannot install IPK files.

APK 附件采用 **APK v3 格式**，`apk-tools 2.x`（包括 `2.14.0`）无法读取。在原生使用 opkg 的固件上额外安装 `apk`，并不会让固件兼容 APK v3；`--allow-untrusted` 不能解决格式不兼容，`apk` 也不能安装 IPK。

APK builds use the OpenWrt **25.12.5 stable SDK**. Theme templates are shipped as source to avoid snapshot-specific ucode bytecode requirements. If an older APK reports `ucode>=2026.02.27`, use a package rebuilt with the [#715 fix](https://github.com/jerrykuku/luci-theme-argon/issues/715); bypassing dependency checks does not make that bytecode compatible.

APK 使用 OpenWrt **25.12.5 稳定版 SDK** 构建，主题模板保留源码，避免 snapshot 的 ucode 字节码版本限制。若旧 APK 提示需要 `ucode>=2026.02.27`，请使用包含 [#715 修复](https://github.com/jerrykuku/luci-theme-argon/issues/715) 的重新构建包；绕过依赖检查不能解决字节码不兼容。

Download the theme, configuration plugin, and required language packages in the **same format**. Use the exact asset filenames below. For GL.iNet / OpenWrt 23.05, use IPK files with the firmware's existing `opkg`.

主题、配置插件和需要的语言包应选择**相同格式**，以本页附件实际文件名为准。GL.iNet / OpenWrt 23.05 请下载 IPK 并使用固件原有的 `opkg` 安装。


### What's Changed
* fix(cascade): add bottom spacing for argon config form by @TuringTrail in https://github.com/jerrykuku/luci-theme-argon/pull/709
* feat(sysauth): render Authentication Login plugins on the login page by @FuSan21 in https://github.com/jerrykuku/luci-theme-argon/pull/710
* fix(sysauth): avoid blue outline on focused login inputs by @TuringTrail in https://github.com/jerrykuku/luci-theme-argon/pull/712

### New Contributors
* @TuringTrail made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/709

**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v2.4.7...v2.4.8

## v2.4.7 [ 2026.08.24 ]

### What's Changed
* fix(openclash): correct form spacing and custom table styles by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/698
* fixed: Issue where browser tabs were displayed incorrectly. by @smallprogram in https://github.com/jerrykuku/luci-theme-argon/pull/700
* refactor(openclash): unify Argon theme integration by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/702

### New Contributors
* @smallprogram made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/700

**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v2.4.6...v2.4.7
## v2.4.6 [ 2026.07.31 ]

### What's Changed
* 修改警告提示对比度弱、系统设置按钮组间距，新增新版隐藏按钮样式 by @sydnkj in https://github.com/jerrykuku/luci-theme-argon/pull/688
* fix(openclash): normalize config switcher tab height by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/689
* fix(pr) 修复#688，仅修改了编译产物，没有修改less源代码的问题 by @sydnkj in https://github.com/jerrykuku/luci-theme-argon/pull/692
* fix(issues) 解决#691提到的暗黑主题白色线问题 by @sydnkj in https://github.com/jerrykuku/luci-theme-argon/pull/693


**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v2.4.5...v2.4.6
## v2.4.5 [ 2026.07.18 ]

### What's Changed
* 修复输入框显示不全 by @Rain-Maple in https://github.com/jerrykuku/luci-theme-argon/pull/684
* fix(apk): avoid replacing uclient-fetch with wget-nossl by @jelipo in https://github.com/jerrykuku/luci-theme-argon/pull/685
* fix(openclash): align CBI zebra row spacing by @Aethersailor in https://github.com/jerrykuku/luci-theme-argon/pull/686

### New Contributors
* @Rain-Maple made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/684
* @jelipo made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/685
* @Aethersailor made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/686

**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v2.4.4...v2.4.5
## v2.4.4 [ 2026.07.16 ]

### What's Changed
* Dynlist indicate drop target by @jjm2473 in https://github.com/jerrykuku/luci-theme-argon/pull/590
* feat(online_wallpaper): get rid of curl by @1715173329 in https://github.com/jerrykuku/luci-theme-argon/pull/603
* chore(template): rewrite into ucode by @msylgj in https://github.com/jerrykuku/luci-theme-argon/pull/602
* fix some css style error by @msylgj in https://github.com/jerrykuku/luci-theme-argon/pull/607
* WIP: fix(css): fix some css issues by @msylgj in https://github.com/jerrykuku/luci-theme-argon/pull/617
* 修复luci-app-poweroffdevice、admin-system-reboot的按钮宽度问题，修复首页/状态页的 Hide、Show 按钮 by @yhl452493373 in https://github.com/jerrykuku/luci-theme-argon/pull/622
* 修复两处样式异常 by @guowenju in https://github.com/jerrykuku/luci-theme-argon/pull/632
* Wallhaven.cc loading fix by @AcidSlide in https://github.com/jerrykuku/luci-theme-argon/pull/634
* MWAN3 specific only - css fix by @AcidSlide in https://github.com/jerrykuku/luci-theme-argon/pull/633
* 优化openclash的公告栏边距 by @yhl452493373 in https://github.com/jerrykuku/luci-theme-argon/pull/637
* fix(nlbw): 修复`带宽监控`页面选择器并优化按钮布局 by @guowenju in https://github.com/jerrykuku/luci-theme-argon/pull/649
* fix: smartdns: fix padding loss in layout style by @sydnkj in https://github.com/jerrykuku/luci-theme-argon/pull/650
* luci-static/menu-argon: add missing ModeMenu handling by @feckert in https://github.com/jerrykuku/luci-theme-argon/pull/651
* fix(nftables): 修复`检测到旧版规则` `alert-message` 弹窗点击关闭按钮无效的问题 by @guowenju in https://github.com/jerrykuku/luci-theme-argon/pull/652
* 修复某些弹窗loading图标位置问题 by @yhl452493373 in https://github.com/jerrykuku/luci-theme-argon/pull/659
* Comment out X-Frame-Options meta tag by @yws112358 in https://github.com/jerrykuku/luci-theme-argon/pull/663
* 修复在最新openwrt上的一些问题 by @yhl452493373 in https://github.com/jerrykuku/luci-theme-argon/pull/666
* 修复OpenWrt 25.12主页样式异常 by @guowenju in https://github.com/jerrykuku/luci-theme-argon/pull/658
* 修复一些发现的问题 by @yhl452493373 in https://github.com/jerrykuku/luci-theme-argon/pull/668
* Fix Safari rendering issues on login and LuCI pages by @Nonosword in https://github.com/jerrykuku/luci-theme-argon/pull/670
* Update LUCI_DEPENDS to use wget-any by @1-1-2 in https://github.com/jerrykuku/luci-theme-argon/pull/671
* Revert "Update LUCI_DEPENDS to use wget-any" by @jerrykuku in https://github.com/jerrykuku/luci-theme-argon/pull/673
* 修复主页(dashboard)DHCP设备表格布局异常 by @guowenju in https://github.com/jerrykuku/luci-theme-argon/pull/674
* fix(css): remove transform on tooltip by @ckorber in https://github.com/jerrykuku/luci-theme-argon/pull/678

### New Contributors
* @1715173329 made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/603
* @guowenju made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/632
* @sydnkj made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/650
* @feckert made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/651
* @yws112358 made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/663
* @Nonosword made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/670
* @1-1-2 made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/671
* @ckorber made their first contribution in https://github.com/jerrykuku/luci-theme-argon/pull/678

**Full Changelog**: https://github.com/jerrykuku/luci-theme-argon/compare/v2.4.3...v2.4.4
## v2.4.3 [ 2025.07.22 ]

- **Refactor**: Remove jQuery dependency, fully replace with vanilla JavaScript
- **Modernize**: Upgrade HTML meta tags for better security and compatibility
- **Security**: Add security-related HTTP headers (CSP, XSS protection, clickjacking protection, etc.)
- **Font System**: Modernize font system with Google Sans font support
- **Font Optimization**: Replace legacy font formats (eot/svg/ttf) with woff2 for better performance
- **CSS Upgrade**: Upgrade Pure CSS to v3.0.0
- **Menu Enhancement**: Improve menu animations, remove jQuery dependency and sync animation timing
- **Style Improvement**: Add dockerman related style support
- **Mobile Optimization**: Optimize mobile and PWA related meta tag configurations
- **Icon Organization**: Reorganize website icon links following modern standards
- **Accessibility**: Improve web accessibility by allowing user scaling
- **Code Structure**: Optimize code structure with logical grouping comments

## v2.3.1 [ 2023.04.20 ]

- Fixed the issue where the dropdown menu was being clipped.
- Fixed the problem where the exit icon was replaced with the app store icon.
- Fixed the issue where some colors were out of control in dark mode.
- Fixed the problem where the local startup script textarea could not be scrolled in the startup item.
- Fixed the problem where the Passwall node list button was misaligned.
- Fixed the text overflow problem in dynlist 
- Support wallpaper from Unsplashargon
- Fix menu style mis-match on macOS+Chrome
- Fixed the issue of the login page icon becoming larger
- Support wallpaper from wallhaven
  > open footer links in new tab
- Remake theme icon

## v2.3 [ 2023.04.03 ]

- Updated the style of Loading.
- Fixed a large number of CSS style errors and made the overall more uniform.
- Fixed the problem of uncontrolled individual colors in dark mode.

## v2.2.9

- Unify the settings of css spacing
- Refactored the code of the login page
- Fix the problem that the Minify Css option is turned on when compiling, which causes the
- Fix the problem that the menu could not pop up in mobile mode
- Unify the settings of css spacing
- Refactored the code of the login page

## v2.2.8

- Fix the problem that the Minify Css option is turned on when compiling, which causes the frosted glass effect to be invalid and the logo font is lost.

## v2.2.5

- New config app for argon theme. You can set the blur and transparency of the login page of argon theme, and manage the background pictures and videos.[Chrome is recommended] [Download](https://github.com/jerrykuku/luci-app-argon-config/releases/download/v0.8-beta/luci-app-argon-config_0.8-beta_all.ipk)
- Automatically set as the default theme when compiling.
- Modify the file structure to adapt to luci-app-argon-config. The old method of turning on dark mode is no longer applicable, please use it with luci-app-argon-config.
- Adapt to Koolshare lede 2.3.6。
- Fix some Bug。

## v2.2.4

- Fix the problem that the login background cannot be displayed on some phones.
- Remove the dependency of luasocket.

## v2.2.3

- Fix Firmware flash page display error in dark mode.
- Update font icon, add a default icon of undefined menu.

## v2.2.2

- Add custom login background,put your image (allow png jpg gif) or MP4 video into /www/luci-static/argon/background, random change.
- Add force dark mode, login ssh and type "touch /etc/dark" to open dark mode.
- Add a volume mute button for video background, default is muted.
- fix login page when keyboard show the bottom text overlay the button on mobile.
- fix select color in dark mode,and add a style for scrollbar.
- jquery update to v3.5.1.
- change request bing api method form wget to luasocket (DEPENDS).

## v2.2.1

- Add blur effect for login form.
- New login theme, Request background imge from bing.com, Auto change everyday.
- New theme icon.
- Add more menu category icon.
- Fix font-size and padding margin.
- Restructure css file.
- Auto adapt to dark mode.
