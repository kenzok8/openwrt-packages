# luci-app-autosign

**中文** | [English](README_EN.md)

[![Release](https://img.shields.io/github/v/release/shamisen-dev/luci-app-autosign?color=5e72e4)](https://github.com/shamisen-dev/luci-app-autosign/releases)
[![Downloads](https://img.shields.io/github/downloads/shamisen-dev/luci-app-autosign/total?color=15803d)](https://github.com/shamisen-dev/luci-app-autosign/releases)
[![Size](https://img.shields.io/badge/installer-~26KB-blue)](#安装)
[![OpenWrt](https://img.shields.io/badge/OpenWrt-21.02%20~%2025.12%2B-00b5e2)](#安装)
[![License](https://img.shields.io/badge/License-Apache--2.0-orange)](LICENSE)

OpenWrt / iStoreOS 轻量定时自动签到 LuCI 插件。纯 Shell + UCI + LuCI JS 实现，**不依赖 Docker、Python 或 Node**，安装包仅 **~26 KB**，硬路由和小内存设备也能轻松长期挂机。

| 对比维度 | luci-app-autosign | 青龙面板 / Docker 方案 |
| :--- | :--- | :--- |
| **运行依赖** | 仅 `curl`（OpenWrt 内置/极轻） | Docker + Node / Python（需大内存软路由） |
| **磁盘占用** | **~26 KB**（硬路由 Flash 友好） | 数百 MB ~ 数 GB |
| **上手门槛** | 浏览器复制 cURL 一键导入 / 内置预设模板 | 需配置容器、拉库、环境变量 |
| **推送与防打扰** | 10 种渠道 + 仅失败告警 + 每日汇总日报 | 需额外配置通知脚本 |

## 功能

- 多任务独立定时：每个任务单独设置每天的执行时间（小时、分钟），也支持自定义 5 段 Cron 表达式（前后端格式校验，任务列表直接展示）
- HTTP 与脚本任务：支持 GET/POST/PUT/PATCH/DELETE、两步签到（前置 GET/POST 提取 `{{token}}` 与 Cookie）、主请求 `Set-Cookie` 自动续期回写、动态变量（`{{timestamp}}`/`{{date}}`/`{{rand}}`）、全局/单任务代理、多关键词（`|` 分隔）与正则校验；支持本地脚本与网页「在线脚本」
- 便捷导入与迁移：支持 cURL（bash / cmd / PowerShell）/ 原始 HTTP 报文导入、内置预设模板（含贴吧全关注批量签到、米游社原神签到、Discuz!、GLaDOS、V2EX）、一键复制任务、JSON 导入/导出（可选脱敏 Cookie）
- 延迟、重试与熔断：支持到点随机延迟、失败自动重试（手动测试跳过长间隔防超时）、连续失败自动暂停熔断保护
- 多渠道推送与日报：支持 PushPlus、Server酱、Telegram（反代/代理）、Bark（自建）、企业微信、钉钉（加签）、飞书、Gotify、Ntfy 和自定义模板 Webhook；支持「仅失败时推送」「附带响应摘要」与「每日汇总日报」
- 状态与日志：顶部健康度概览、任务列表显示上次状态与连续失败次数，日志支持按任务/关键词/仅看异常实时筛选

## 界面预览

主界面与任务列表：

![主界面与任务列表](docs/main.png)

从 cURL / HTTP 报文导入：

![从 cURL / HTTP 报文导入](docs/import.png)

消息推送与运行日志：

![消息推送与运行日志](docs/log.png)

## 安装

### 方式一：SSH 一键安装

```sh
wget -O /tmp/luci-app-autosign.run https://github.com/shamisen-dev/luci-app-autosign/releases/download/v1.4.0/luci-app-autosign-1.4.0.run && sh /tmp/luci-app-autosign.run install && rm -f /tmp/luci-app-autosign.run
```

> 如路由器访问 GitHub 较慢，可手动下载后再上传安装。

### 方式二：iStore 网页上传安装

1. 从 [Releases](https://github.com/shamisen-dev/luci-app-autosign/releases) 下载 `luci-app-autosign-1.4.0.run`。
2. 进入路由器后台，打开 **iStore** -> **手动安装**，上传该文件并安装。
3. 刷新页面后，在左侧 **服务** -> **定时签到** 中配置。

### 方式三：随固件源码编译

在 OpenWrt 源码目录下拉取仓库：

```sh
git clone https://github.com/shamisen-dev/luci-app-autosign.git package/luci-app-autosign
```

在 `make menuconfig` 中选中 `LuCI -> Applications -> luci-app-autosign`，然后编译：

```sh
make package/luci-app-autosign/compile V=s
```

## 快速上手（导入 cURL）

1. 浏览器打开目标站点并按 `F12` 切换到 **Network（网络）** 面板，触发一次签到。
2. 找到对应的签到请求，右键选择 **复制 -> 复制为 cURL**（或复制原始 HTTP 请求报文）。
3. 进入路由器 **服务 -> 定时签到**，点击 **从 cURL / 报文导入**，粘贴后核对参数并点击 **保存并应用**。

## 卸载

使用安装包卸载：

```sh
sh luci-app-autosign-1.4.0.run uninstall
```

或者手动清理：

```sh
/etc/init.d/autosign stop 2>/dev/null
/etc/init.d/autosign disable 2>/dev/null
sed -i '/autosign.sh/d' /etc/crontabs/root 2>/dev/null
rm -f /usr/share/autosign/autosign.sh
rmdir /usr/share/autosign 2>/dev/null || true
rm -rf /www/luci-static/resources/view/autosign
rm -f /usr/share/luci/menu.d/luci-app-autosign.json \
      /usr/share/rpcd/acl.d/luci-app-autosign.json \
      /etc/init.d/autosign /etc/config/autosign \
      /var/log/autosign.log /tmp/autosign_status.txt
rm -f /tmp/luci-indexcache /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd restart 2>/dev/null
```

如果是通过 `opkg` / `apk` 安装的，直接用对应的包管理器卸载即可：

```sh
opkg remove luci-app-autosign
# OpenWrt 25+
apk del luci-app-autosign
```

## 目录结构

```text
luci-app-autosign/
├── Makefile
├── build_packages.py
├── control/
└── root/
    ├── etc/
    │   ├── config/autosign
    │   └── init.d/autosign
    ├── usr/share/
    │   ├── autosign/autosign.sh
    │   ├── luci/menu.d/luci-app-autosign.json
    │   └── rpcd/acl.d/luci-app-autosign.json
    └── www/luci-static/resources/view/autosign/
        └── tasks_140.js
```

## 自行打包

本地执行打包脚本会在 `dist/` 下生成 `.run`、`.ipk` 和 `.apk`：

```sh
python3 build_packages.py
```

## License

[Apache-2.0](LICENSE)
