<div align="center">

<img src="src/assets/logo.svg" alt="LxinWrt" width="64" height="64">

# luci-theme-lxinwrt

极简轻量的 OpenWrt / ImmortalWrt LuCI 主题

<p>
  <a href="https://openwrt.org/"><img src="https://img.shields.io/badge/OpenWrt-%E2%89%A524.10-00B5E2?logo=openwrt&logoColor=white" alt="OpenWrt"></a>
  <a href="https://github.com/52Lxcloud/luci-theme-lxinwrt/releases"><img src="https://img.shields.io/github/v/release/52Lxcloud/luci-theme-lxinwrt?logo=github&logoColor=white&label=Release&color=24292F" alt="Release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/52Lxcloud/luci-theme-lxinwrt?logo=apache&logoColor=white&label=License" alt="License"></a>
  <a href="https://t.me/LxinDev"><img src="https://img.shields.io/badge/Telegram-LxinDev-26A5E4?logo=telegram&logoColor=white" alt="Telegram"></a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/dashboard-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/dashboard-light.png">
  <img src="docs/screenshots/dashboard-light.png" alt="LxinWrt 仪表盘" width="100%">
</picture>

</div>

<details>
<summary>查看更多预览</summary>
<br>
<p align="center">
  <img src="docs/screenshots/dashboard-light.png" alt="浅色模式" width="49%">
  &nbsp;
  <img src="docs/screenshots/dashboard-dark.png" alt="深色模式" width="49%">
</p>
<p align="center">
  <img src="docs/screenshots/login-light.png" alt="登录页" width="75%">
  &nbsp;
  <img src="docs/screenshots/mobile-light.png" alt="移动端" width="23%">
</p>
</details>

### 特性

- **极简轻量**：零外部依赖与后台进程，全量静态资源约 55 KB（Gzip），加载迅速
- **图形化仪表盘**：内置实时流量、系统资源、网络拓扑、物理网口与在线终端面板
- **防火墙可视化**：nftables 页面支持数据包流向管线、命中流量排行与链规则快速检视
- **深浅主题**：支持浅色 / 深色模式一键切换，视觉干净统一
- **响应式适配**：桌面端侧栏可折叠，移动端自动切换抽屉导航，兼顾手机与平板
- **命令面板（`⌘K`）**：快捷搜索并直达任意菜单页面，重绘原生下拉框、表单与滚动条
- **广泛兼容**：适配 OpenWrt / ImmortalWrt 24.10+ & 25.12+ 及常见第三方 LuCI 插件

### 安装

#### 方式一：国内加速安装（推荐）

```sh
sh -c "$(curl -fsSL https://res.lxin.us.ci/lxinwrt/install.sh || wget -qO- https://res.lxin.us.ci/lxinwrt/install.sh)"
```

#### 方式二：GitHub 官方直连安装

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/52Lxcloud/luci-theme-lxinwrt/main/scripts/install.sh || wget -qO- https://raw.githubusercontent.com/52Lxcloud/luci-theme-lxinwrt/main/scripts/install.sh)"
```

> 在命令末尾追加 `_ --activate` 可安装后自动启用，追加 `_ --uninstall` 可卸载，支持通过 `MIRROR` 或 `GH_PROXY` 自定义镜像前缀。

#### 编译进固件

拉取 `dist` 分支到固件 `package/` 目录，并在 `make menuconfig` 中勾选 `LuCI → Themes → luci-theme-lxinwrt`：

```sh
git clone -b dist https://github.com/52Lxcloud/luci-theme-lxinwrt.git package/luci-theme-lxinwrt
```

### 开发

需要 Node.js 20+ 与 pnpm：

```sh
pnpm install                                # 安装依赖
OPENWRT_URL=http://192.168.1.1 pnpm dev     # 代理实机 LuCI，实时热更新
pnpm build && pnpm check                    # 生产构建与完整性校验
./scripts/deploy.sh --activate 192.168.1.1  # 一键 SSH 部署并启用
```

---

### Star History

<a href="https://www.star-history.com/?repos=52Lxcloud%2Fluci-theme-lxinwrt&type=date&legend=bottom-right">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=52Lxcloud/luci-theme-lxinwrt&type=date&theme=dark&legend=bottom-right" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=52Lxcloud/luci-theme-lxinwrt&type=date&legend=bottom-right" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=52Lxcloud/luci-theme-lxinwrt&type=date&legend=bottom-right" />
 </picture>
</a>
