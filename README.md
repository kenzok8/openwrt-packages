<div align="center">
<h1 align="center"openwrt-packages</h1>
<img src="https://img.shields.io/github/issues/kenzok8/openwrt-packages?color=green">
<img src="https://img.shields.io/github/stars/kenzok8/openwrt-packages?color=yellow">
<img src="https://img.shields.io/github/forks/kenzok8/openwrt-packages?color=orange">
<img src="https://img.shields.io/github/languages/code-size/kenzok8/openwrt-packages?color=blueviolet">
</div>

<img src="https://v2.jinrishici.com/one.svg?font-size=24&spacing=2&color=Black">

#### 说明 

<br>中文 | [English](README_en.md)

* 仓库里luci-theme-argon 适配23.05 不适配18.06，切记！

* 把openwrt-packages与small仓库重新归类，ssr、passwall、homeproxy、mihomo以及依赖合并small

* 喜欢追新的可以去下载small-package，该仓库每天自动同步更新

* [small-package仓库地址](https://github.com/kenzok8/small-package) 

* 软件不定期同步大神库更新，适合一键下载用于openwrt编译

* 更新动态与踩坑记录：[X @kenzok8](https://x.com/kenzok8)


##### 插件每日更新下载:
[![GitHub release (latest by date)](https://img.shields.io/github/v/release/kenzok8/compile-package?style=for-the-badge&label=插件更新下载)](https://github.com/kenzok8/compile-package/releases/latest)

+ [ssr+passwall依赖仓库](https://github.com/kenzok8/small)

+ [openwrt固件与插件下载](https://op.dllkids.xyz/)

#### 使用
一键命令
```yaml
sed -i '1i src-git kenzo https://github.com/kenzok8/openwrt-packages' feeds.conf.default
sed -i '2i src-git small https://github.com/kenzok8/small' feeds.conf.default
git pull
./scripts/feeds update -a
./scripts/feeds install -a
# golang 需要 1.27，替换官方 golang
rm -rf feeds/packages/lang/golang
git clone https://github.com/kenzok8/golang -b 1.27 feeds/packages/lang/golang
make menuconfig
```

- openwrt 固件编译自定义主题与软件

| 软件名                       | 说明                   | 中文说明    |
| -----------------------------|------------------------| ------------|
| luci-app-alist               |  file list program   | 支持多存储的文件列表程序   |
| luci-app-advanced            | System advanced settings               | 系统高级设置        |
| luci-app-adguardhome         | Block adg          |  AdG去广告      |
| luci-theme-atmaterial_new    | atmaterial theme (adapted to luci-18.06) | Atmaterial 三合一主题        |
| luci-theme-argone            | argone theme           | 修改老竭力主题名     |
| luci-app-argone-config       | argone theme settings            |  argone主题设置      |
| luci-app-aliddns             | aliyunddns         |   阿里云ddns插件      |
| luci-app-aliyundrive-webdav  | Aliyun Disk WebDAV Service            |  阿里云盘 WebDAV 服务   |
| luci-app-dnsfilter           | dns ad filtering            | 基于DNS的广告过滤        |
| luci-theme-design            | design theme          | design 主题        |
| luci-app-amlogic             | Amlogic Service             |  晶晨宝盒   |
| luci-app-eqos                | Speed ​​limit by IP address       | 依IP地址限速      |
| luci-app-gost                | https proxy      | 隐蔽的https代理   |
| luci-app-lucky               | lucky DDNS/port forwarding/reverse proxy | IPv6/4端口转发,DDNS,反向代理,证书 |
| luci-app-wechatpush          | WeChat/DingTalk Pushed plugins    |   微信/钉钉推送        |
| luci-app-smartdns            | smartdns dns pollution prevention     |  smartdns DNS防污染       |
| luci-app-quickfile           | quickfile              | quickfile 管理       |
| luci-app-store               | store software repository            |  应用商店   |
| luci-theme-glass             | glass theme          |  Glass 玻璃主题        |
| luci-theme-mcat              | Modify topic name          |   mcat主题        |
| luci-app-mosdns              | mosdns dns offload            |DNS 国内外分流解析与广告过滤        |
| luci-app-unblockneteasemusic | Unlock NetEase Cloud Music         | 解锁网易云音乐   |
| luci-theme-vantage           | vantage theme                      | vantage 主题      |
| luci-app-vantage             | vantage dashboard                  | vantage 仪表盘    |

![Glass 登录](https://raw.githubusercontent.com/kenzok8/kenzok8/main/screenshot/openwrt-packages/Login_page_light.png)
![Glass 概览浅色](https://raw.githubusercontent.com/kenzok8/kenzok8/main/screenshot/openwrt-packages/Overview_page_light.png)
![Glass 概览深色](https://raw.githubusercontent.com/kenzok8/kenzok8/main/screenshot/openwrt-packages/Overview_page_dark.png)
![Glass 软件包](https://raw.githubusercontent.com/kenzok8/kenzok8/main/screenshot/openwrt-packages/Software_page_light.png)
![Glass 流量图](https://raw.githubusercontent.com/kenzok8/kenzok8/main/screenshot/openwrt-packages/Traffic_graph_light.png)
![Glass Clashoo](https://raw.githubusercontent.com/kenzok8/kenzok8/main/screenshot/openwrt-packages/Clashoo_page_dark.png)
