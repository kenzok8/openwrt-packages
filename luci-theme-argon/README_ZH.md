[license]: /LICENSE
[license-badge]: https://img.shields.io/github/license/jerrykuku/luci-theme-argon?style=flat-square&a=1
[prs]: https://github.com/jerrykuku/luci-theme-argon/pulls
[prs-badge]: https://img.shields.io/badge/PRs-welcome-brightgreen.svg?style=flat-square
[issues]: https://github.com/jerrykuku/luci-theme-argon/issues/new
[issues-badge]: https://img.shields.io/badge/Issues-welcome-brightgreen.svg?style=flat-square
[release]: https://github.com/jerrykuku/luci-theme-argon/releases
[release-badge]: https://img.shields.io/github/v/release/jerrykuku/luci-theme-argon?style=flat-square
[download]: https://github.com/jerrykuku/luci-theme-argon/releases
[download-badge]: https://img.shields.io/github/downloads/jerrykuku/luci-theme-argon/total?style=flat-square
[contact]: https://t.me/jerryk6
[contact-badge]: https://img.shields.io/badge/Contact-telegram-blue?style=flat-square

<div align="center">
<img src="https://raw.githubusercontent.com/jerrykuku/staff/master/argon_title4.svg">

# 一个全新的 OpenWrt 主题 · v3

Argon 是**一款干净整洁的 OpenWrt LuCI 主题**，  
允许用户使用图片或视频自定义其登录界面。  
它还支持在浅色模式和深色模式之间自动或手动切换。

[![license][license-badge]][license]
[![prs][prs-badge]][prs]
[![issues][issues-badge]][issues]
[![release][release-badge]][release]
[![download][download-badge]][download]
[![contact][contact-badge]][contact]

[English](README.md) · **简体中文**

[![Argon 3.0 桌面演示：两套登录界面、亮暗配色与内置设置](Screenshots/argon-3-demo.gif)](Screenshots/argon-3-demo.mp4)

[观看桌面演示 · MP4](Screenshots/argon-3-demo.mp4)

</div>

## 3.2 新特性

- 后台页面可使用本地或在线壁纸，也可单独切换毛玻璃效果。
- 登录页加载更小的样式文件。在线壁纸在后台刷新，图片加载失败时会回到本地图片或视频。
- 改善了小屏无线详情、键盘导航和高对比度模式下的控件显示。

v3.1.0 及以上版本可在 **系统 → Argon 主题设置 → 主题更新** 中检查更新，然后选择 **立即更新**。v3.0.0 及更早版本需先手动安装一次 v3.2.3，之后即可在线升级。详见[更新日志](RELEASE_ZH.md)。

## 3.0 主要特性

- **内置 Argon Config**：主题设置随主题安装，无需独立插件。
- **广泛适配第三方应用**：针对大多数第三方 LuCI 应用优化布局、表单和表格，兼顾桌面、手机与亮暗模式。
- **两套登录界面**：经典侧栏与居中卡片，自由选择。
- **亮暗配色**：顶部快捷切换或跟随系统，支持自定义主色。
- **个性化外观**：调节毛玻璃效果，设置图片或视频背景，上传网站图标和登录 Logo。
- **桌面与手机适配**：适应不同屏幕尺寸的响应式布局。

## 安装

**3.0 已将主题和配置功能合并到 `luci-theme-argon`，全新安装只需这一个包。** 前往 [Releases](https://github.com/jerrykuku/luci-theme-argon/releases) 下载与固件原生包管理器匹配的格式。已有旧版独立配置插件的用户，请先按下方迁移步骤操作。

| 包管理器 | 包格式 | 安装命令 |
| --- | --- | --- |
| `opkg` | `.ipk` | `opkg install ./luci-theme-argon_*.ipk` |
| APK v3（`apk-tools 3.x`） | `.apk` | `apk add --allow-untrusted ./luci-theme-argon-*.apk` |

安装前执行 `opkg update` 或 `apk update`。APK v2 无法读取本项目的 APK 包，请沿用固件原生包管理器。

**在 OpenWrt 25.12 上安装 Argon 3.1.3 至 3.2.3 时**，请在 `apk update` 成功后先执行 `apk add uclient-fetch`，再安装主题。即使系统已有 `uclient-fetch`，这一步也能让 apk 在下载 `wget-ssl` 前保留它（[#761](https://github.com/jerrykuku/luci-theme-argon/issues/761)）。

需要翻译时，安装同次发行、相同格式的 `luci-i18n-argon-config-<语言>` 语言包。

在 **系统 → 系统 → 语言和界面 → 主题** 中选择 **Argon**。

<details>
<summary>已安装旧版 luci-app-argon-config？如何迁移到 3.0</summary>

仅适用于已安装旧版独立配置插件的用户；没有安装过该插件可跳过。

3.0 的设置页面、配色、背景和 Logo 管理都在主题包内。发行附件中的 `luci-app-argon-config` 是**沿用旧包名的空迁移包**，用于保留旧配置并将文件交给主题，不是另一个配置插件。

1. 从**主题仓库同一次发行**中下载 `luci-app-argon-config` 迁移包和 `luci-theme-argon` 主题包，格式一致。
2. 将两个文件放到路由器同一目录，在该目录打开终端。**无需先卸载旧插件**，按固件选择下面一组命令；第一条成功后，再执行第二条。

```sh
# opkg
opkg install ./luci-app-argon-config_*.ipk
opkg install ./luci-theme-argon_*.ipk

# APK v3
apk add --allow-untrusted ./luci-app-argon-config-*.apk
apk add --allow-untrusted ./luci-theme-argon-*.apk
```

第一步将旧插件升级为空迁移包，第二步安装包含配置功能的新主题，并恢复已有设置。之后继续在 **系统 → Argon 主题设置** 中配置即可。

</details>

## 自定义

打开 **系统 → Argon 主题设置**，调整登录布局、配色、毛玻璃、壁纸和图标。页面右上角可切换**亮色模式、暗色模式、跟随系统**，也会应用于登录页。

**界面圆角**按比例调整按钮、卡片和弹窗的圆角。选择 **0%（直角）** 可去掉圆角，选择 **100%（默认）** 可恢复原样。切换时可在当前页预览，保存后会应用到后台和登录页。

背景支持本地图片、视频，以及 Bing、Unsplash、Wallhaven 在线壁纸；Unsplash 需填写 API Access Key，切换壁纸源会保留密钥。首次使用在线源时，页面先显示本地背景，路由器在后台获取壁纸地址。下次打开页面即可使用已缓存的地址。网站图标和登录 Logo 支持 PNG，每边 16–1024 像素、最大 1 MiB，网站图标需为正方形。

升级时，如果原壁纸源是 Unsplash 或其合集，旧密钥会迁移到 `unsplash_api_key`。归属不明的旧值会保留在本地 `legacy_wallpaper_api_key` 中。确认密钥由哪个服务签发后，再为该服务填写。通过 UCI 配置的 Wallhaven 标签源使用独立的 `wallhaven_api_key`。

在**主题更新**中手动检查最新稳定版、查看更新日志，并下载与固件包管理器匹配的安装包。

检测到更高版本后，可点击**立即更新**并确认，通过固件自带的 APK 或 OPKG 安装主题，保留当前 Argon 配置。页面显示下载、校验、安装状态及安装日志，刷新页面后可继续查看进度；安装完成后重新加载页面。更新器会先下载并校验主题与现有 Argon 翻译对应的语言包，再执行安装；如果发布中提供了 LuCI 当前配置语言的翻译，也会一并安装。自动安装要求对应安装包及 SHA256 校验值，不降级主题。现有翻译缺少可校验的语言包信息时，请从同一次发布中手动安装主题和语言包。

从 KWRT 等将中文翻译内嵌在主题主包的固件升级时，首次安装官方主题会保留原有翻译，使用旧版更新器发起升级也适用。之后安装独立语言包即可完成翻译文件的归属交接。

自行编译固件时，不要再同时引入旧版独立 `luci-app-argon-config` 插件；它会与主题内置文件冲突。已有自动编译脚本的调整方式见[源码构建说明](docs/DEVELOPMENT_ZH.md#源码构建)。

## 效果展示

亮暗两色，展示桌面与手机端的首页和两套登录界面。

![浅色：桌面首页、经典侧栏与居中登录](Screenshots/preview-light.png)

![手机浅色：经典侧栏登录、居中登录和首页](Screenshots/mobile-light.png)

![深色：桌面首页、经典侧栏与居中登录](Screenshots/preview-dark.png)

![手机深色：经典侧栏登录、居中登录和首页](Screenshots/mobile-dark.png)

## 贡献者

<a href="https://github.com/jerrykuku/luci-theme-argon/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=jerrykuku/luci-theme-argon" />
</a>

Made with [contrib.rocks](https://contrib.rocks).

## 开发

源码构建、LESS、模板、图标和检查说明见[开发文档](docs/DEVELOPMENT_ZH.md)。

[下载](https://github.com/jerrykuku/luci-theme-argon/releases) · [版本历史](RELEASE_ZH.md) · [贡献者](https://github.com/jerrykuku/luci-theme-argon/graphs/contributors) · [反馈问题](https://github.com/jerrykuku/luci-theme-argon/issues)

采用 [Apache-2.0](LICENSE) 许可证。感谢 [luci-theme-material](https://github.com/LuttyYang/luci-theme-material/)。
