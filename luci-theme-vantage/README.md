<div align="center">

<img src="htdocs/luci-static/vantage/logo.svg" width="64" height="64" alt="Vantage logo">

# Vantage

**A live dashboard and theme for LuCI, OpenWrt's web interface.**

See who's connected, follow traffic across access points and check Wi-Fi room by room.

[![Release](https://img.shields.io/github/v/release/anothaDev/luci-theme-vantage?style=flat-square&color=2b7a78)](https://github.com/anothaDev/luci-theme-vantage/releases/latest) [![CI](https://img.shields.io/github/actions/workflow/status/anothaDev/luci-theme-vantage/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/anothaDev/luci-theme-vantage/actions/workflows/ci.yml) ![OpenWrt 25.12 and 24.10](https://img.shields.io/badge/OpenWrt-25.12%20%7C%2024.10-00B5E2?style=flat-square) [![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-3d8b40?style=flat-square)](LICENSE)

**[Try the live demo](https://anothadev.github.io/luci-theme-vantage/demo/)** · [Install](#install) · [Add-ons](#optional-add-ons) · [Features & screenshots](docs/screenshots/README.md) · [Website](https://anothadev.github.io/luci-theme-vantage/) · [Changelog](CHANGELOG.md) · [Discussions](https://github.com/anothaDev/luci-theme-vantage/discussions)

</div>

<p align="center">
  <a id="screenshots" href="https://anothadev.github.io/luci-theme-vantage/#video-h">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/screenshots/vantage-promo-poster.png">
      <img src="docs/screenshots/vantage-promo.webp" alt="Watch the Vantage 1.5 tour of the dashboard, Wi-Fi walk test, dual WAN, phone controls and colour palettes" width="100%">
    </picture>
  </a>
</p>

## Highlights in 1.5

- **[Wi-Fi walk test](docs/screenshots/README.md#wi-fi-walk-test)** — Tap each room on your phone to compare signal strength and see where it switches access points.
- **[Network path](docs/screenshots/README.md#network-path)** — Compare IPv4 and IPv6 routes, check active connections and see which supported proxy services are running.
- **[Clients](docs/screenshots/README.md#clients)** — Sort by signal or traffic and group devices by network on a phone.
- **[Appearance](docs/screenshots/README.md#appearance)** — Pick from eight light and dark palettes, set custom colours or enable hover on the collapsed sidebar.

## Install

For the [latest release](https://github.com/anothaDev/luci-theme-vantage/releases/latest), choose your OpenWrt version and run the commands once over SSH on the router.
They verify the repository key before trusting it. Install both packages or
keep just `luci-theme-vantage` or `luci-app-vantage` on the last line.

<details>
<summary><strong>OpenWrt 25.12</strong> · apk</summary>

```sh
key=$(mktemp) &&
wget -O "$key" https://anothadev.github.io/luci-theme-vantage/vantage-signing.pem &&
echo "c8a6c83eeb49ca2407932fb5e95785776128cef87db75ebaea0fe4171eee2157  $key" | sha256sum -c - &&
cp "$key" /etc/apk/keys/vantage-signing.pem &&
echo 'https://anothadev.github.io/luci-theme-vantage/25.12/packages.adb' >> /etc/apk/repositories.d/customfeeds.list &&
apk update &&
apk add luci-theme-vantage luci-app-vantage
```

</details>

<details>
<summary><strong>OpenWrt 24.10</strong> · opkg</summary>

```sh
key=$(mktemp) &&
wget -O "$key" https://anothadev.github.io/luci-theme-vantage/vantage-24.10.usign.pub &&
echo "427da4a0b83a258f831f18b5408fd91101b8ac8d34a7d7a4011670d3b8c6d5ba  $key" | sha256sum -c - &&
opkg-key add "$key" &&
echo 'src/gz vantage https://anothadev.github.io/luci-theme-vantage/24.10' >> /etc/opkg/customfeeds.conf &&
opkg update &&
opkg install luci-theme-vantage luci-app-vantage
```

</details>

Log out of LuCI and back in to open the dashboard. With the theme,
expand the sidebar to pin pages or press <kbd>Ctrl</kbd>+<kbd>K</kbd> to search.

[Install from files](docs/INSTALL.md#from-a-github-release) · [Upgrade](docs/INSTALL.md#upgrade-vantage) · [Uninstall](docs/INSTALL.md#uninstall) · [Troubleshooting](docs/INSTALL.md#troubleshooting)

## Optional add-ons

- [`luci-app-vantage-aps`](docs/INSTALL.md#other-access-points-optional) — Show paired access points and their clients. Install on the router and each AP.
- [`luci-app-vantage-traffic`](docs/INSTALL.md#per-device-traffic-optional-experimental) — Measure traffic per device behind a shared port (experimental).
- [`luci-app-vantage-tailscale`](docs/INSTALL.md#tailscale-tile-optional) — See your tailnet, peers and routes in a read-only tile.
- [`luci-app-vantage-updater`](docs/INSTALL.md#in-luci-updater-optional) — Update installed Vantage packages from the signed repository in LuCI (admins only).

## Languages

English, German ([bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)),
Persian ([m38d1](https://github.com/m38d1)), Polish ([Payti](https://github.com/Payti)),
Russian ([akorshun](https://github.com/akorshun)), Simplified Chinese
([ntbowen](https://github.com/ntbowen)) and Traditional Chinese
([ting10688](https://github.com/ting10688)).
[Install a language](docs/INSTALL.md#languages) or [add a translation](CONTRIBUTING.md#translations).

## Security

The dashboard reads network status without reading Wi-Fi keys. Device naming,
AP pairing and upgrades have separate permissions. Browser update checks
contact GitHub Pages only on request or if you enable daily checks.
For bug reports, preview the local **Support summary** in the System tile before copying it.

[Security notes](docs/INSTALL.md#security-notes) · [Known LuCI 404 issue](docs/luci-contract.md#what-core-adds-to-every-page-whatever-the-theme) · [Report a vulnerability privately](SECURITY.md#reporting-a-vulnerability)

## Contributing

[Contributing guide](CONTRIBUTING.md) · [Roadmap](docs/ROADMAP.md) · [Build from source](docs/INSTALL.md#build-from-source) · [Offline replay](dev/replay/README.md) · [Provider tiles](docs/TILES.md) · [GPL-3.0-or-later](LICENSE) · [Notices](NOTICE)

<p align="center">
  <strong>Thanks for 1,000 stars!</strong><br>
  <sub>Every test on a real router, bug report, translation and patch helps.</sub>
</p>
<p align="center">
  <a href="https://github.com/anothaDev/luci-theme-vantage/graphs/contributors"><img src="https://contrib.rocks/image?repo=anothaDev/luci-theme-vantage&amp;columns=16" width="440" alt="Meet the Vantage contributors"></a>
</p>
