<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="luci-app-openclaw — OpenWrt 路由器上的 OpenClaw AI Gateway LuCI 管理界面，默认轻量化连接远端 Gateway，高配软路由可选源码本机运行">
</p>

<div align="center">

[![Release](https://img.shields.io/github/v/release/kenzok8/luci-app-openclaw?style=flat-square&color=ff4d4d)](https://github.com/kenzok8/luci-app-openclaw/releases)
[![Downloads](https://img.shields.io/github/downloads/kenzok8/luci-app-openclaw/total?style=flat-square&color=00bfa5)](https://github.com/kenzok8/luci-app-openclaw/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/kenzok8/luci-app-openclaw/build-ipk.yml?style=flat-square&label=build)](https://github.com/kenzok8/luci-app-openclaw/actions/workflows/build-ipk.yml)
[![Last Commit](https://img.shields.io/github/last-commit/kenzok8/luci-app-openclaw?style=flat-square)](https://github.com/kenzok8/luci-app-openclaw/commits/main)
[![Stars](https://img.shields.io/github/stars/kenzok8/luci-app-openclaw?style=flat-square)](https://github.com/kenzok8/luci-app-openclaw/stargazers)
[![Closed Issues](https://img.shields.io/github/issues-closed/kenzok8/luci-app-openclaw?style=flat-square)](https://github.com/kenzok8/luci-app-openclaw/issues?q=is%3Aissue+is%3Aclosed)
[![License](https://img.shields.io/github/license/kenzok8/luci-app-openclaw?style=flat-square&color=blue)](LICENSE)

**简体中文** | [English](README_EN.md)

[界面预览](#界面预览) · [运行模式](#运行模式与特性) · [快速安装](#快速安装) · [校验文件](#安装校验) · [使用与配置](#安装后配置) · [常见问题](#常见问题)

</div>

---

## 界面预览

以下截图采集自 ImmortalWrt `25.12`（Argon 主题）真机运行界面，完整适配深浅色主题与移动端，支持 LuCI 原生英文 / 简体中文自动切换：

<table>
  <tr>
    <td width="50%">
      <img src="./assets/readme/screenshot-overview-zh.png" alt="luci-app-openclaw 概览主界面，展示服务状态、网关端口、系统信息与启停操作">
      <p align="center"><sub>概览主界面（状态卡片、系统信息与服务控制）</sub></p>
    </td>
    <td width="50%">
      <img src="./assets/readme/screenshot-settings-zh.png" alt="luci-app-openclaw 基本设置界面，支持切换远端 Gateway 与源码本机模式">
      <p align="center"><sub>基本设置（运行模式、远端地址、端口与监听接口）</sub></p>
    </td>
  </tr>
</table>

---

## 运行模式与特性

`luci-app-openclaw` 为 [OpenClaw AI Gateway](https://openclaw.ai) 提供 OpenWrt LuCI 管理面板。为避免低配路由器存储与内存被压垮，默认采用 **远端 Gateway 模式**，不在路由器上运行 Node.js。

<p align="center">
  <img src="./assets/readme/architecture.svg" width="100%" alt="远端 Gateway 轻量模式与源码本机模式对比图：远端模式仅在路由器运行约 200 KB 插件，本机模式带存储与内存预检">
</p>

- **双模式按需切换**：默认零负担连接 NAS / PVE / Linux 上的远端 Gateway；高配软路由可在 LuCI 中一键拉起带资源预检的源码本机安装。
- **全周期 LuCI 与包格式兼容**：同时提供现代 LuCI JS 视图（OpenWrt `24.10` / `25.12`）与 Lua CBI 兼容层（`18.06`），自动发布 `.ipk`（`opkg`）与 `.apk`（`apk`）。
- **原生多语言支持**：LuCI 界面遵循原生英文源码 + `po/zh_Hans/openclaw.po`（`.lmo`）机制，Web 终端外壳与 `web-pty.js` 随系统语言自动切换中英文。
- **内嵌 Web 控制台与配置终端**：在浏览器内直接打开 Gateway 控制台；本机模式下内置 `xterm.js` + WebSocket PTY 配置终端，强制 `pty_token` 鉴权。
- **专为 OpenWrt 打磨的可靠性**：适配 BusyBox 环境、`npm` 缓存重定向至 `/tmp`、双 registry 回退（`npmmirror` → `npmjs.org`）、`libstdc++.so.6` 自动从 Alpine 镜像补齐。

---

## 快速安装

### 方式一：一键脚本（推荐）

在 OpenWrt 路由器终端执行以下命令，脚本会自动识别 `apk`（OpenWrt `25.12+`）或 `opkg`（OpenWrt `24.10` 及以前），下载最新 Release 并刷新 LuCI 缓存：

```sh
sh -c "$(wget -qO- https://cdn.jsdelivr.net/gh/kenzok8/luci-app-openclaw@main/scripts/install.sh)"
```

### 方式二：手动下载安装包

OpenWrt `24.10` 及以前（`opkg`）：

```sh
wget -O /tmp/luci-app-openclaw.ipk \
  https://github.com/kenzok8/luci-app-openclaw/releases/download/v2026.12.03/luci-app-openclaw_2026.12.03_all.ipk
opkg install --force-reinstall /tmp/luci-app-openclaw.ipk
```

OpenWrt `25.12+`（`apk`）：

```sh
wget -O /tmp/luci-app-openclaw.apk \
  https://github.com/kenzok8/luci-app-openclaw/releases/download/v2026.12.03/luci-app-openclaw-2026.12.03.apk
apk add --allow-untrusted /tmp/luci-app-openclaw.apk
```

### 方式三：作为 OpenWrt Feeds 编译

```sh
# 添加到 feeds.conf.default
src-git openclaw https://github.com/kenzok8/luci-app-openclaw.git

./scripts/feeds update openclaw
./scripts/feeds install luci-app-openclaw
make package/luci-app-openclaw/compile V=s
```

### 支持平台

| 维度 | 说明 |
| --- | --- |
| 固件系统 | OpenWrt / ImmortalWrt `24.10`（`opkg`）、`25.12+`（`apk`），兼容旧版 `18.06` Lua LuCI |
| 插件包架构 | `all` / `noarch`（远端模式不限路由器 CPU 架构） |
| 源码本机架构 | `x86_64`（主测平台）、`aarch64`（树莓派 / R4S / R5S 等 ARM64 软路由） |

---

## 安装校验

每个 GitHub Release 均附带 `SHA256SUMS`。手动安装前建议下载并核对校验值：

```sh
wget -O /tmp/SHA256SUMS \
  https://github.com/kenzok8/luci-app-openclaw/releases/download/v2026.12.03/SHA256SUMS
cd /tmp && sha256sum -c SHA256SUMS --ignore-missing
```

---

## 安装后配置

### 远端 Gateway 模式（默认推荐）

1. 打开 LuCI → **服务** → **OpenClaw**。
2. 切到 **设置** 标签页，保持 **运行模式** 为 **远端 Gateway（推荐）**。
3. 填写远端主机地址（例如 `http://192.168.3.10:18789/`）与可选 Token，点击 **保存并应用**。
4. 切到 **Web 控制台** 即可直接访问远端 OpenClaw。

### 源码本机模式（高配软路由可选）

点击概览页右下角齿轮菜单 → **源码安装（高级）**，安装前会自动校验以下硬门槛：

- `/opt/openclaw` 所在分区可用空间 `≥ 2 GB`
- 根分区可用空间 `≥ 300 MB`
- 物理内存 `≥ 768 MB` 或 swap `≥ 1 GB`（不满足会拒绝安装或启动）
- 安装完成后不会自动启用或拉起本机服务，需手动在 **设置** 中切换并确认启动

> 请勿把 `/opt/openclaw` 挂载到 `tmpfs`，否则既占用内存又会在重启后丢失数据。

### 常用 UCI 配置与环境变量

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `openclaw.main.mode` | `remote` | 运行模式：`remote`（远端）、`source`（源码本机）、`local`（预置本机运行时） |
| `openclaw.main.bind` | `lan` | 配置终端（PTY，默认 `:18793`）监听地址：`lan`、`all` 或 `loopback` |
| `openclaw.main.pty_token` | 自动生成 | Web PTY 访问令牌；未设置时拒绝所有 WebSocket 连接，不退化为免鉴权 |
| `openclaw.main.update_repo` | `kenzok8/luci-app-openclaw` | 插件检查更新与在线升级使用的 GitHub 仓库 |
| `OC_SKIP_VERIFY=1` | 关闭 | 源码安装时跳过 Node.js 压缩包 sha256 校验，仅限受限网络临时排障 |

### Node.js musl 二进制

源码本机模式使用的静态编译 Node.js 托管在 [node-bins Release](https://github.com/kenzok8/luci-app-openclaw/releases/tag/node-bins)，由 [node-bins.yml](.github/workflows/node-bins.yml) 每周自动同步 LTS 版本：

| 文件 | 架构 | 说明 |
| --- | --- | --- |
| `node-v24.18.0-linux-x64-musl.tar.gz` | `x86_64` | musl libc 静态编译 |
| `node-v24.18.0-linux-arm64-musl.tar.gz` | `aarch64` | musl libc 静态编译 |

---

## 常见问题

<details>
<summary><strong>安装时提示缺少 <code>libstdc++.so.6</code> 或 <code>opkg update</code> 格式不兼容？</strong></summary>

插件已内置 Alpine Linux 镜像回退路径，当固件仓库切到 `apk` 或 `opkg` 安装失败时，会自动拉取并补齐 `libstdc++.so.6`，无需手动处理。

</details>

<details>
<summary><strong>源码安装完成后，为什么 Gateway 没有自动启动？</strong></summary>

这是主动保护行为。请先确认设备内存和存储余量，再到 LuCI → **服务** → **OpenClaw** → **设置** 中启用本机服务并保存应用。

</details>

<details>
<summary><strong>低内存或小闪存路由器怎么用？</strong></summary>

保持默认的 **远端 Gateway 模式**，把 OpenClaw 部署在 NAS、PVE LXC/VM 或 Linux 主机上，路由器仅承载约 200 KB 的 LuCI 管理界面。

</details>

<details>
<summary><strong><code>npm</code> 安装报 <code>ENOSPC</code> 空间不足？</strong></summary>

`openclaw-env` 已将 npm 日志和缓存重定向到 `/tmp`。若仍报空间不足，执行 `df -h` 确认 `/tmp` 剩余空间大于 300 MB、`/opt/openclaw` 所在分区大于 2 GB。

</details>

<details>
<summary><strong>配置终端点击后无法输入？</strong></summary>

先点击终端黑色区域使其获取键盘焦点，再输入菜单编号并按 Enter。无需额外安装 `script` 包，内置了无 PTY 的 `sh` 回显兼容模式。

</details>

---

## 致谢与许可证

- [OpenClaw AI Gateway](https://openclaw.ai) — 上游 AI 网关核心与官方品牌图标
- [ImmortalWrt](https://immortalwrt.org) / [OpenWrt](https://openwrt.org) — 路由器固件与 LuCI 框架
- [unofficial-builds.nodejs.org](https://unofficial-builds.nodejs.org/) — Node.js musl 构建来源

本项目基于 [GPL-3.0](LICENSE) 开源许可发布 © [kenzok8](https://github.com/kenzok8)
