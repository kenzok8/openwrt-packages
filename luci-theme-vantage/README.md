<div align="center">

<img src="htdocs/luci-static/vantage/logo.svg" width="88" height="88" alt="Vantage logo">

# Vantage

**A theme and live dashboard for LuCI, OpenWrt's web interface. Log in and see who's connected, how busy your connection is, and what needs fixing. For OpenWrt 25.12 and 24.10.**

[![Release](https://img.shields.io/github/v/release/anothaDev/luci-theme-vantage?style=flat-square&color=2b7a78)](https://github.com/anothaDev/luci-theme-vantage/releases/latest) [![CI](https://img.shields.io/github/actions/workflow/status/anothaDev/luci-theme-vantage/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/anothaDev/luci-theme-vantage/actions/workflows/ci.yml) ![OpenWrt 25.12 and 24.10](https://img.shields.io/badge/OpenWrt-25.12%20%7C%2024.10-00B5E2?style=flat-square) [![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-3d8b40?style=flat-square)](LICENSE)

[Website](https://anothadev.github.io/luci-theme-vantage/) · [Packages](#packages) · [Install](#install) · [Optional add-ons](#optional-add-ons) · [Screenshots](#screenshots) · [Changelog](CHANGELOG.md) · [Discussions](https://github.com/anothaDev/luci-theme-vantage/discussions)

</div>

<br>

<p align="center">
  <a href="https://anothadev.github.io/luci-theme-vantage/"><img src="docs/screenshots/vantage-promo.webp" alt="A twenty-second tour of Vantage: the live dashboard, a warning and the client behind it, a router with its access points, WireGuard peers and ports, the firewall overview, Ctrl K search, restyled LuCI pages, dark and light, and the phone layout" width="100%"></a>
</p>

<p align="center"><sub>The video and screenshots use recorded data with addresses and names
replaced. The router and the larger access point are generated.</sub></p>

## Packages

Six architecture-independent (`noarch`) OpenWrt packages that work on any
target (MIPS, ARM, x86, …). The theme and dashboard work together or alone;
the four add-ons are opt-in (three extend the dashboard, and the updater
works with any installed Vantage packages).

| Package | What it adds | Where to install | Status |
|---|---|---|---|
| `luci-theme-vantage` | Restyled LuCI theme, dark/light/auto mode, icon rail, command palette, login page | Router / AP | Stable |
| `luci-app-vantage` | Live dashboard (`admin/dashboard`) and Firewall overview; works under any theme on its own | Router / AP | Stable |
| `luci-app-vantage-aps` | Shows your other OpenWrt access points (SSIDs, clients, wired hosts) on the router's dashboard over SSH | **Router and each AP** | Stable |
| `luci-app-vantage-traffic` | Per-device traffic behind shared ports/switches from kernel connection tracking | Router | Experimental |
| `luci-app-vantage-tailscale` | Read-only Tailscale status tile (peers, addresses, routes, exit node, DERP, warnings) | Router (with `tailscaled`) | Stable |
| `luci-app-vantage-updater` | Optional in-LuCI updater (**System → Vantage Updates**) for installed Vantage packages from the signed repository | Router / AP (admin) | Optional |

## What you get

**The dashboard** (`luci-app-vantage`) is the page you land on after login.

- **Health at a glance.** Six checks: uplink, CPU, memory, Wi-Fi, client
  signal and storage. Each gives a one-line reason, and clicking it opens
  the details.
- **A live network path.** Your internet lines, this device (including a
  `+N more` summary of its IPv4 addresses on other networks such as guest,
  VPN or VLANs), its radios and SSIDs, and its wired ports, with packets
  that move at the real uplink rate. Click anything for details. On a big
  network, **Compact** under Customize makes every network, port and access
  point one line.
- **Your other access points too** (optional add-on,
  `luci-app-vantage-aps`). Pair each OpenWrt access point once under
  **Network → Access points** and the router's dashboard draws them side by
  side under the network path (with which port each is reached through, and
  daisy-chained APs wired from their parent), listing their SSIDs, Wi-Fi
  clients and wired devices beside its own. See
  [Other access points](#other-access-points-luci-app-vantage-aps).
- **Traffic per device, also behind a switch** (optional add-on
  `luci-app-vantage-traffic`, experimental). On a router, devices that
  share a port get the traffic that passes the router for each of them,
  from the router's own connection tracking. No firewall rules. See
  [Per-device traffic](#per-device-traffic-luci-app-vantage-traffic).
- **Your tailnet** (optional add-on `luci-app-vantage-tailscale`). A tile
  with the router's Tailscale state as `tailscaled` reports it: its
  addresses, subnet routes, exit node, DERP region, peers online,
  warnings, the devices online with their addresses and the subnets
  other devices route. Read-only. See
  [Tailscale tile](#tailscale-tile-luci-app-vantage-tailscale).
- **Every client, by name.** Your alias, a name from DHCP, mDNS, WPS or
  reverse DNS, or else the vendor. You get signal, link rate, Wi-Fi
  generation, live traffic and an experience score that explains itself.
  Wired devices are listed too, with their port, VLAN and link speed, and a
  device you named stays in the list while it's offline. Sorting by Network
  groups clients by network and VLAN; typing `vlan 3` in the filter finds
  VLAN 3 wired devices; <kbd>F</kbd> focuses the filter.
- **Live charts.** Five minutes of throughput for the uplink and every
  radio, in the chart style you choose (with keyboard arrow-key scrubbing),
  plus radio cards, top talkers (Wi-Fi clients, paired access points'
  clients, and wired devices with a port to themselves, expanding up to ten
  rows where the layout leaves room) and a system tile.
- **WireGuard peers.** Where a tunnel is up, a tile lists its peers by
  name, with the time since their last handshake and their live traffic.
  For logins that may open LuCI's own WireGuard status.
- **UPnP port maps.** Where LuCI's UPnP app is installed, a tile lists
  the IPv4 ports devices on your network opened through UPnP, NAT-PMP
  or PCP: which device, which port, what for and how long. Read-only,
  for logins that may open LuCI's UPnP page.
- **Every port.** On a device with two Ethernet ports or more, a tile
  shows each one: link and speed, live traffic, the wired devices behind
  it, optional port names and icons (e.g. "Upstairs access point") and
  which port your internet line leaves through. Errors and drops show up
  only where there are any. With `ethtool` installed, the ports of a DSA
  switch chip also count what the chip forwards by itself; older `swconfig`
  switches read their WAN port counters through `swconfig`.
- **Firewall overview.** What's open from the internet, which zones reach
  which, and warnings for risky setups. Every item links to the LuCI page
  that changes it.
- **Your own layout.** Drag, resize or hide tiles, with one layout per
  screen size. With the Vantage theme, your layout, network path style and
  chart style are saved on the router, so every browser matches.
- **Tiles from other packages** (experimental). Another package can add a
  read-only tile of its own. The dashboard draws it in its own look and
  marks it with the package's id; see [`docs/TILES.md`](docs/TILES.md).
- **Settings that fit your router.** With the Vantage theme, Appearance
  shows traffic in bits or bytes per second, can rate the router's own
  Wi-Fi clients and the hosts alone on a port every 2 seconds instead of
  5 (with per-device traffic, the hosts sharing a port too, where its
  reads keep up), lets you keep motion running when the window is
  unfocused, and its Low-power router mode asks for the slow parts
  only every 30 seconds and stops the motion.
- **Text size.** Appearance has a Text size, 1× to 2×, that scales the
  whole page (text, controls, icons, the dashboard, the login page) for
  every browser of the router; the browser's own font size setting
  counts too. A larger size is laid out as a narrower window would be,
  so nothing is cut off.

**The theme** (`luci-theme-vantage`) restyles every LuCI page.

- **Quick to get around.** An icon rail, breadcrumbs, and
  <kbd>Ctrl</kbd>+<kbd>K</kbd> or <kbd>/</kbd> to search every page you
  can open. On the dashboard the search also finds clients, radios, Wi-Fi
  networks and interfaces.
- **Good on phones.** A bottom bar replaces the rail, and tables become
  cards.
- **Light, dark or auto**, with no flash on load. Your choice and your
  background picks are saved on the router, so every browser matches.
- **Tidier stock pages.** One control size, one tab style, field help
  folded to its first line, spare row actions tucked into a ⋯ menu,
  coloured firewall verdicts, and Status → Firewall as a flow chart of
  the way a packet takes.
- **Its own login page**, with moving packets, a starfield or nothing.

Nothing loads from the internet: Vantage uses system fonts, one
fixed-width font from its own package and its own icons, with no CDNs
or frameworks. The one exception is **Check for
updates** under Appearance, and only when you click it, or once a day in
a browser where you switch **Daily update check** on (off by default; it
shows GitHub Pages your computer's IP address and the address you opened
LuCI at). The dashboard's only writes are the names you give devices and
ports, plus a client's "Don't warn about its signal" mark, and it never
reads Wi-Fi keys. See [Security](#security).

## Install

These steps are for OpenWrt 25.12 (apk). On 24.10, follow the
[24.10 steps](docs/INSTALL.md#openwrt-2410). Both packages are
architecture-independent, so the same files install on any router.

**From the signed repository.** Run this on the router. It stops before
installing anything if the key's hash doesn't match. You only need to do it
once. For later versions, run
`apk update && apk upgrade luci-theme-vantage luci-app-vantage`.
Name only installed packages and include your
[add-ons and translations](docs/INSTALL.md#upgrade-vantage).

```sh
key=$(mktemp) &&
wget -O "$key" https://anothadev.github.io/luci-theme-vantage/vantage-signing.pem &&
echo "c8a6c83eeb49ca2407932fb5e95785776128cef87db75ebaea0fe4171eee2157  $key" | sha256sum -c - &&
cp "$key" /etc/apk/keys/vantage-signing.pem &&
echo 'https://anothadev.github.io/luci-theme-vantage/25.12/packages.adb' >> /etc/apk/repositories.d/customfeeds.list &&
apk update &&
apk add luci-theme-vantage luci-app-vantage
```

**From release files.** Download them from a
[release](https://github.com/anothaDev/luci-theme-vantage/releases) or
[build your own](#build), then run this in the same folder. `192.0.2.1`
stands for your router's address.

```sh
f=$(awk '/ luci-(theme|app)-vantage-[0-9].*\.apk$/ {print $2}' SHA256SUMS) &&
grep -E ' luci-(theme|app)-vantage-[0-9].*\.apk$' SHA256SUMS | sha256sum -c - &&
ssh root@192.0.2.1 'mkdir -m 700 /tmp/vantage' &&
scp -O $f root@192.0.2.1:/tmp/vantage/ &&
ssh root@192.0.2.1 'apk add --no-network --allow-untrusted /tmp/vantage/*.apk; s=$?; rm -r /tmp/vantage; exit $s'
```

Log out of LuCI and back in, and the dashboard is your landing page. A
fresh install switches to the theme for you. An upgrade keeps the theme
you chose, and removing the theme switches LuCI back to Bootstrap.

**[The install guide](docs/INSTALL.md)** covers the rest: requirements
(including browser versions and optional `ethtool` / `umdns`), verifying
packages, installing just one package, optional add-ons, upgrades,
uninstalling, building Vantage into your own firmware, troubleshooting, and
a ready-made prompt for installing with a coding agent.

## Optional add-ons

All four add-ons are in the same signed repositories and GitHub releases as
the theme and dashboard. Install the dashboard add-ons after
`luci-app-vantage`, then log out of LuCI and back in (or reload the
dashboard). `luci-app-vantage-updater` works with any Vantage packages
installed from the signed repository.

### Other access points (`luci-app-vantage-aps`)

Brings your other OpenWrt access points onto the router's dashboard: their
radios, SSIDs, Wi-Fi clients and wired devices show alongside the router's
own, in a side-by-side row under the network path, in the Clients table and
in Top talkers.

1. **Install on the router and on every access point** (each device needs
   `luci-app-vantage` already):

   ```sh
   apk add luci-app-vantage-aps        # OpenWrt 25.12
   opkg install luci-app-vantage-aps   # OpenWrt 24.10
   ```

2. **Pair each access point once** under **Network → Access points** in LuCI:
   - On the **router**, open **Add an access point** and copy the router's code.
   - On the **access point**, open **Let a router read this access point**,
     paste the code, and copy the reply it generates.
   - Back on the **router**, paste the reply and click **Add**.

**Requirements and behaviour:**

- The access point needs Dropbear SSH reachable from the router with root
  key login allowed (OpenWrt's default) and an IPv4 address on `lan`; the
  router needs `dbclient` (shipped with Dropbear).
- Pairing adds a single restricted key to `/etc/dropbear/authorized_keys`
  on the access point that can only run a read-only report command (no
  shell, no port forwarding). Nothing is shared or polled until paired, and
  the collector service (`vantage-collector`) only polls while a dashboard
  or the pairing page is open.
- If a paired AP's IPv4 address changes on the same network, the router
  finds it again automatically via its MAC in DHCP leases / neighbours.
- Unpair with **Remove** on the router and **Revoke** on the access point.
  Full details (permissions, backups, sysupgrade, `ForceCommand` checks and
  clean removal): [Other access points](docs/INSTALL.md#other-access-points-optional).

### Per-device traffic (`luci-app-vantage-traffic`)

Experimental add-on for routers. Devices sharing a port (behind a switch or
an unpaired access point) get per-device traffic rates through the router,
read from kernel connection tracking (`nf_conntrack`) with no firewall rules
or background service.

```sh
apk add luci-app-vantage-traffic        # OpenWrt 25.12 (install on the router)
opkg install luci-app-vantage-traffic   # OpenWrt 24.10
```

Counts routed traffic (not same-VLAN switch traffic); hardware flow
offloading and `nlbwmon` counter resets can lower reported rates, which the
device's details note. See
[Per-device traffic](docs/INSTALL.md#per-device-traffic-optional-experimental).

### Tailscale tile (`luci-app-vantage-tailscale`)

Adds a read-only Tailscale tile to the dashboard showing the router's
tailnet state from `tailscaled`'s local socket: online peers and addresses,
advertised and peer subnet routes, exit node status, home DERP region and
health warnings (never login URLs or keys). Does not install Tailscale.

```sh
apk add luci-app-vantage-tailscale        # OpenWrt 25.12 (install on the router)
opkg install luci-app-vantage-tailscale   # OpenWrt 24.10
```

See [Tailscale tile](docs/INSTALL.md#tailscale-tile-optional).

### In-LuCI updater (`luci-app-vantage-updater`)

Optional add-on for administrators who prefer updating Vantage from LuCI
instead of SSH. Adds **System → Vantage Updates**, which checks your
configured signed Vantage repository and upgrades only already-installed
`luci-(theme|app|i18n)-vantage*` packages in two steps (Check, then
Confirm & Upgrade), clearing LuCI's caches afterwards. Without it,
Appearance's update notice still offers a link to **System → Software**
and a one-click **Copy upgrade command** button with zero extra
permissions.

```sh
apk add luci-app-vantage-updater        # OpenWrt 25.12
opkg install luci-app-vantage-updater   # OpenWrt 24.10
```

See [In-LuCI updater](docs/INSTALL.md#in-luci-updater-optional).

## Screenshots

<p align="center">
  <img src="docs/screenshots/dashboard-dark.png" alt="The Vantage dashboard in dark mode: six health cards with their own icons and edge charts, the signal card flagging a weak client, the network path from the gateway through the access point to its radios and SSIDs, live throughput in download and upload colours, and radio cards" width="100%">
</p>

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/dashboard-light.png" alt="Dashboard in light mode with every check passing"></td>
    <td width="50%"><img src="docs/screenshots/client-drawer.png" alt="Client inspector drawer open over the clients table"></td>
  </tr>
  <tr>
    <td align="center"><sub>Light mode: health checks, network path and live throughput</sub></td>
    <td align="center"><sub>Client details: experience score, signal and link info</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="middle"><img src="docs/screenshots/network-path.png" alt="Network path of a quad-radio access point with ten SSIDs and a Wired branch of six ports"></td>
    <td width="50%"><img src="docs/screenshots/router.png" alt="Dashboard of a router without Wi-Fi: two internet lines, its own networks and switch ports, and three paired access points with their Wi-Fi networks, clients and wired devices"></td>
  </tr>
  <tr>
    <td align="center"><sub>A larger access point (generated): four radios, ten networks, six wired ports</sub></td>
    <td align="center"><sub>A router (generated): two internet lines and its paired access points</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="middle"><img src="docs/screenshots/compact-path.png" alt="The same quad-radio access point with the compact network path: every radio, network and port is one line with its clients and rates"></td>
    <td width="50%"><img src="docs/screenshots/wireguard-ports.png" alt="Lower part of the router's dashboard: the WireGuard tile with two tunnels and their peers, and the Ports tile with two internet ports and two switch ports"></td>
  </tr>
  <tr>
    <td align="center"><sub>That access point's path in compact form: one line each</sub></td>
    <td align="center"><sub>Further down the router's dashboard: WireGuard peers and every port</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/firewall-overview.png" alt="Firewall overview of the router: a warning that SSH is open to the internet, what is open on the router and forwarded into the network, the zones with where each forwards, and a port forward that is switched off"></td>
    <td width="50%"><img src="docs/screenshots/firewall-flow.png" alt="LuCI's Status Firewall page as a flow chart of the chains a packet passes, with the input and forward chains' rules below"></td>
  </tr>
  <tr>
    <td align="center"><sub>Firewall overview of that router: what's open from the internet, the zones, and a warning</sub></td>
    <td align="center"><sub>LuCI's Status → Firewall page as a flow chart</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/palette.png" alt="Command palette listing the Wi-Fi networks, clients, pages and Appearance options that match a search"></td>
    <td width="50%"><img src="docs/screenshots/status-overview.png" alt="LuCI Status Overview page restyled by the theme"></td>
  </tr>
  <tr>
    <td align="center"><sub><kbd>Ctrl</kbd>+<kbd>K</kbd> search over networks, clients, pages and Appearance options</sub></td>
    <td align="center"><sub>LuCI's Status page under the theme, with a combined memory bar</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/channel-analysis.png" alt="Channel Analysis page showing neighbouring networks"></td>
    <td width="50%" valign="middle"><img src="docs/screenshots/login.png" alt="The theme's login page with moving packet traces on a dark grid"></td>
  </tr>
  <tr>
    <td align="center"><sub>LuCI's Channel Analysis page (neighbouring networks are generated)</sub></td>
    <td align="center"><sub>Login page with grid packets, a starfield or nothing</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/mobile.png" alt="Dashboard on a phone-sized screen" width="20%"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>Phone layout with the bottom bar and Wi-Fi/Wired switch</sub></td>
  </tr>
</table>

## Security

Vantage is built to read your router, not change it. The full rules are in
the [spec](docs/SPEC.md#6-security-requirements).

- **The dashboard only reads.** Its permissions cover read methods. The
  one program they can start reads a switch's own port counters:
  `ethtool -S` for the device's own linked DSA switch ports, where `ethtool` is
  installed, or `swconfig … get mib` for an older switch's WAN port, with
  nothing from the browser on its command line. Its only writes are device
  and port names and a client's "Don't warn about its signal" mark, all
  stored in `/etc/config/vantage`, and an empty lock file in RAM while it
  reads those counters.
- **Wi-Fi keys stay out.** Wireless settings come through Vantage's own
  plugin, which leaves out Wi-Fi keys, SAE passwords and RADIUS secrets.
- **The theme writes one file.** Appearance (colour mode, Text size,
  backgrounds, speed units, client rates, Low-power router, unfocused
  motion) and the dashboard's layout, path style and chart style go to
  `/etc/config/vantage_theme` and nowhere else. A user without that
  permission keeps their picks in their own browser.
- **Other access points are opt-in.** The optional `luci-app-vantage-aps`
  is the one part that does more than read: pairing creates the router's
  own SSH key and, on an access point, adds that key to Dropbear limited
  to one read-only report command (and lets no router in while an SSH
  listener there runs a command of its own in its place). It has its own
  permission (`luci-app-vantage-aps`), meant for administrators. Seeing the paired
  access points on the dashboard is a second one
  (`luci-app-vantage-aps-view`), since asking for their reports makes the
  router log in to them with that key; the dashboard's own read
  permission does not include it.
- **Per-device traffic is opt-in.** The experimental
  `luci-app-vantage-traffic` reads the router's connection table and
  neighbour tables, in a process of its own, never changing a setting;
  it keeps its counters in RAM, readable by root alone. Its answer is a
  MAC address and two byte counts per device, and it has its own permission
  (`luci-app-vantage-traffic`), since it shows how much each device
  sends and receives.
- **The Tailscale tile only reads.** `luci-app-vantage-tailscale` runs a
  small service as root, as OpenWrt's other services run. It sends
  tailscaled one request, its status, while someone looks at the tile,
  and nothing else; nothing a dashboard sends reaches tailscaled. It
  passes on names, addresses, routes and counts, never the login link or
  keys. Its permission is its own (`vantage-tile-tailnet`).
- **The updater is opt-in and admin-only.** `luci-app-vantage-updater`
  sits in its own package and permission group
  (`luci-app-vantage-updater`). The browser sends back only the
  confirmation ID the router issued for the package list you reviewed.
  The updater only runs `apk` or `opkg` against your configured signed repository
  (never `--allow-untrusted` or `--force-*`) for already-installed
  allowlisted Vantage packages, and clears only LuCI's `/tmp` caches.
  Core packages keep zero package-manager permissions.
- **Extras are separate permissions.** Naming devices and silencing a
  device's signal warning (`luci-app-vantage-names`) and reverse DNS
  (`luci-app-vantage-rdns`) are their own groups, so you can leave them
  out. The firewall overview only
  appears for users who already hold LuCI's firewall permission, the
  WireGuard tile for those who hold LuCI's WireGuard one, and the UPnP
  tile for those who hold LuCI's UPnP one.
- **Tiles from other packages are text.** A package may add a read-only
  tile (experimental, [`docs/TILES.md`](docs/TILES.md)). The dashboard
  asks it one fixed question, only for logins that hold that package's
  own permission, and draws the answer itself, as text, with the
  package's id beside the tile's name.
- **Checked by tests.** They reject HTML built from data, render the
  theme's templates with hostile input, confirm the permissions match what
  the code calls, and keep real addresses, MACs and SSIDs out of the
  repository.

One known exception: LuCI's own header adds its `L.env` script to every
page, including the menu tree on logged-out 404 pages. That's upstream
behaviour, tracked in [`docs/luci-contract.md`](docs/luci-contract.md).

## Compatibility

| OpenWrt | Status |
|---|---|
| 25.12 | Built with the 25.12 SDK and tested |
| 24.10 | Signed `.ipk` packages, built with the 24.10 SDK and tested on a 24.10.8 router without Wi-Fi ([install](docs/INSTALL.md#openwrt-2410)) |

Browsers: Chrome or Edge 117+, Firefox 121+, Safari 16.2+ (modern CSS:
`:has()`, `color-mix()`, container range queries, subgrid).

## Languages

Vantage is available in English, Simplified Chinese (dashboard
translation by [@ntbowen](https://github.com/ntbowen)), Russian
([@akorshun](https://github.com/akorshun)), German
([@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)) and Persian
([@m38d1](https://github.com/m38d1)). Each language
installs as its own packages (one per Vantage package you have), for example
`apk add luci-i18n-vantage-zh-cn luci-i18n-vantage-theme-zh-cn` (and
`luci-i18n-vantage-aps-<lang>`, `luci-i18n-vantage-traffic-<lang>`,
`luci-i18n-vantage-tailscale-<lang>`, `luci-i18n-vantage-updater-<lang>`
for the add-ons); see
[Languages](docs/INSTALL.md#languages) in the install guide.

Translations are very welcome. In a fork, run
`dev/i18n/update.sh --add <lang>`, translate the new `.po` files and
open a pull request that touches only `po/` files.
[Translations](CONTRIBUTING.md#translations) has the details.

## Build

With podman and the official OpenWrt SDK image:

```sh
dev/build/sdk-build.sh 25.12.6          # builds HEAD into dist/25.12.6/
```

The same commit and SDK always produce byte-identical packages, and each
package is checked against the source before it reaches `dist/`. Signing
and the other details are in the
[install guide](docs/INSTALL.md#build-from-source).

## Develop

Start with `node dev/e2e/run.js` for the self-contained browser checks
with Node.js and Chromium. Run `./dev/verify.sh --e2e` for the full suite.

For full LuCI pages, the [offline replay](dev/replay/README.md) needs
both a local recording and a LuCI 25.12 root filesystem. The example uses
`../vantage-mirror` and `../vantage-rootfs`. Use `--rootfs` or
`VANTAGE_ROOTFS` for another location. Reload after editing. Only take
screenshots in `--demo` mode and check them for identifying details.

```sh
node dev/replay/server.js --mirror ../vantage-mirror --port 8106 --demo \
    --theme-dir luci-theme-vantage/htdocs/luci-static/vantage --theme vantage \
    --app-dir luci-app-vantage
```

Add `--app-dir luci-app-vantage-aps` and synthetic flags (`--aps`,
`--traffic`, `--wg`, `--upnp`, `--tiles`) to exercise the add-ons and
optional tiles; see [`dev/replay/README.md`](dev/replay/README.md).

[`CONTRIBUTING.md`](CONTRIBUTING.md) has the setup and the checks to run,
[`docs/SPEC.md`](docs/SPEC.md) describes the product, and
[`docs/luci-contract.md`](docs/luci-contract.md) lists what LuCI expects
from a theme. Coding agents should read [`AGENTS.md`](AGENTS.md).
To put a tile of your own package on the dashboard, see
[`docs/TILES.md`](docs/TILES.md) (experimental).

## Contributing

Issues and pull requests are welcome; see
[`CONTRIBUTING.md`](CONTRIBUTING.md). For a bug report, include your
OpenWrt version (`cat /etc/openwrt_release`), your browser, and screenshots
with personal data removed: no real IP addresses, MACs or SSIDs. Report
security problems privately as described in [`SECURITY.md`](SECURITY.md),
not in a public issue.

Past releases are in [`CHANGELOG.md`](CHANGELOG.md), and planned work is in
[`docs/ROADMAP.md`](docs/ROADMAP.md).

## License

GPL-3.0-or-later. See [`LICENSE`](LICENSE) and
[`luci-theme-vantage/NOTICE`](NOTICE).
