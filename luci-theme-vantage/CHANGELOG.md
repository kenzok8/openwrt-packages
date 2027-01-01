# Changelog

User-visible changes per release, newest first. Dates are the tag dates.
Each release ships all packages, `luci-theme-vantage`,
`luci-app-vantage` and the optional add-ons, at the same version; the
packages are listed at
<https://github.com/anothaDev/luci-theme-vantage/releases> and in the
[signed repositories](https://anothadev.github.io/luci-theme-vantage/).

## 1.5.3 - 2027-01-01

Mostly security and robustness fixes, from two reviews of all packages.
If you use the in-LuCI updater, please update. No permission changes.

- **Updater** (`luci-app-vantage-updater`, #420).
  - Security: up to 1.5.2, the cleanup after an upgrade could be used by
    another local account or service on the router to make root delete
    other files. It now removes only LuCI's index cache files.
  - A package manager that hangs is stopped together with everything it
    started, after 5 minutes for a check and 15 for an upgrade, and the
    next check can start right away.
  - The log stays within a fixed size, and the page shows its end, where
    an error is. An answer that was cut short counts as a failed check.
  - An upgrade is only offered when the package database was read in
    full. One that ended without a saved result says so and asks you to
    check again.
- **Access points** (`luci-app-vantage-aps`).
  - A client that no paired access point has seen for more than five
    minutes now counts as a new join, not as a move (#310, #415). Thanks
    to Vikk20.
  - Files written while pairing are readable by root alone from the
    start, and pairing works again after an interrupted first attempt
    left an empty key file (#420).
  - Removing the package also clears its lock directory and reloads rpcd
    (#420).
- **Temperatures from more sensors** (#409, #412, #422). The dashboard
  now also reads the sensors a router lists under `/sys/class/hwmon`,
  such as those of Wi-Fi chips or an x86 CPU. The temperature beside the
  CPU load is still the CPU's where the router has a sensor for it.
  Thanks to HyperdrivzZ and Vikk20.
- **Steady Wired count** (#406, #410). A Wi-Fi client that leaves a paired
  access point no longer shows up as a wired device for a few minutes.
- **Uplink providers (experimental)** (#312, #414). A provider that sends
  only its IPv4 share is now shown as IPv4, not as the share of all
  connections. Thanks to Vikk20.
- **Advanced Reboot icon** (#407, #408). The page has its own icon in
  the sidebar and in Pinned. Thanks to ok8688 and AndrewDisco.

## 1.5.2 - 2026-12-30

- **Uplink load-balancer providers (experimental)** (#312, #393).
  Packages can now publish a read-only `vantage.uplink.<id> status`
  object behind their own `vantage-uplink-<id>` ACL group to annotate
  existing WAN cards and the uplink drawer with role, IPv4/IPv6 share
  of new connections, health dot and status notes without taking a
  provider-tile slot. Pick the active provider (or None) under
  **Customize**. Thanks to Vikk20.
- **Recent moves across paired access points** (#310, #392).
  `luci-app-vantage-aps` now infers recent client moves between paired
  access points in RAM inside the collector (up to 64 moves over 30
  minutes, no flash writes or ACL changes), marks clients with three
  or more moves in five minutes with a **Roaming** badge, and lists
  **Recent moves** (with pause gaps and **Hide details** coverage) in
  the client drawer. Thanks to Vikk20.
- **Shared WAN and LAN port rates under flow offloading** (#166, #394).
  When an untagged WAN shares a port with a LAN VLAN without a
  dedicated WAN counter, `luci.vantage routes` now reports read-only
  offload state so download and upload are checked separately, showing
  **Unavailable** with a chart gap and short explanation for any
  unreliable direction while keeping measured zeroes and reliable
  directions live.
- **Reorder pinned pages in the sidebar** (#386, #391). When more than
  one page is pinned, each row now shows a reorder grip supporting
  pointer dragging (with Escape cancellation), keyboard movement
  (Up/Down/Home/End) and cross-tab sync in `vantage.nav.pins`. Thanks
  to bakaranadnan-a11y.
- **Proxy suites on the network path** (#388, #396, #398, #399, #402,
  #404). Added read-only **ShellCrash** (`/etc/init.d/shellcrash`)
  detection on OpenWrt and ImmortalWrt, added a bounded read-only
  fallback for non-procd **PassWall** and **PassWall 2**
  (`/etc/init.d/passwall*` and `/tmp/etc/passwall*/bin/` or
  `/var/etc/passwall*/bin/` command-line prefixes), omitted stopped
  standalone `sing-box` core dependencies (such as those pulled in by
  HomeProxy or PassWall) and omitted idle `mihomo` beside `nikki`.
  Thanks to LUCK777777 and ok8688.
- **Sidebar menu icons** (#401, #403). Added dedicated log and package
  icons and mapped missing OpenWrt / ImmortalWrt pages (`routesj`,
  System Log / Kernel Log, Software `package-manager` / `opkg` /
  `plugins`, Mount Points, Attended Sysupgrade, Vantage Updates) plus
  common third-party plugins (such as Nikki, PassWall, OpenClash,
  Mihomo, HomeProxy, WireGuard, Tailscale, AdGuard Home, SQM and ttyd)
  in both the sidebar and Pinned links instead of the blank page
  fallback. Thanks to ShicYang.
- **Trunk-port VLAN stability** (#347, #395). When a host's MAC appears
  across multiple addressed VLANs on the same bridge trunk port with
  uneven bridge FDB ages, the dashboard now keeps the VLAN matching
  the host's IPv4 subnet and resolves custom-named 802.1q VLAN devices
  (such as `vlan200`). Thanks to steindevices.
- **Wide dashboard defaults** (#388, #397). Default wide-screen
  **WireGuard** and **UPnP** tiles now span three columns to align
  flush with the **Clients** stack above them (existing saved layouts
  are untouched and tiles remain resizable under **Customize**).
- **AmneziaWG tunnel detection** (#346, #390). Full-tunnel `amneziawg`
  interfaces now ride over the active WAN uplink on the network path
  like WireGuard and never count as Ethernet ports. Documented the
  same-process `rpcd` self-call deadlock in `docs/TILES.md`. Thanks to
  wellbob.
- **Proton2025 Temperature page** (#387, #389). Added page-scoped
  compatibility styles for `luci-theme-proton2025`'s **Status →
  Realtime Graphs → Temperature** page so its chart plot, grid, labels,
  controls and cards render cleanly in dark and light modes under
  Vantage. Thanks to tommiahonen.

## 1.5.1 - 2026-12-28

- **Collapsed sidebar** (#345, #382). With **Hover to open sidebar**
  enabled, hover over **Network** to reach **Interfaces → Devices** and
  other tab shortcuts without opening each submenu. Pinned navigation
  and touch controls still open on click or tap.
- **Multi-WAN** (#383). When a lower-metric default route outside netifd
  moves traffic to another active WAN, the dashboard now follows it.
  Open the uplink details to see the effective metric alongside the
  configured metric and gateway. Vantage leaves routing unchanged.

## 1.5.0 - 2026-12-28

- **[Wi-Fi walk test](docs/screenshots/README.md#wi-fi-walk-test)** (#306).
  Open the details for the phone you're carrying and choose **Walk test**.
  Tap each room as you enter. The timeline shows signal, band and changes
  of access point, with gaps when there's no fresh reading. Compare the
  median and weakest signal in each room. This tab can resume an unfinished
  walk after a reload. JSON exports omit the client's name, MAC address
  and Wi-Fi names unless you include them. Thanks to Vikk20.
- **Offloaded Wi-Fi traffic** (#374). On routers where hardware wireless
  offload (such as MediaTek `mt76` WED) bypasses AP netdev byte
  counters, radio and wireless network rates now fall back per interface
  and direction to the local station rate sum so charts and network
  rates stay live. Thanks to Payti.
- **Collapsed sidebar hover option** (#345). Appearance → Display now
  includes a per-browser **Hover to open sidebar** toggle (off by
  default). When enabled on desktop, hovering a category icon in the
  collapsed rail opens its floating flyout with submenus already
  expanded, while keeping the pinned sidebar and touch navigation
  unchanged.
- **Theme palettes and custom colours.** Appearance now includes a
  Colors tab with eight paired light/dark predefined palettes (Vantage,
  OLED, Nord, Catppuccin, Tokyo Night, Gruvbox, Rosé Pine and
  Solarized), quick accent presets, and custom colour overrides for
  Accent, Active, Warning, Error, Info and Surface. Custom picks can
  auto-adapt across dark and light modes (maintaining >= 4.5:1 contrast
  for text, inks and hovered rows) or override Dark and Light
  separately, apply on the login page before first paint, and save
  router-wide in `/etc/config/vantage_theme` with no ACL changes.
- **Appearance on phones** (#377, #378). Opening Colors no longer
  crashes the affected WebKit builds. Long translated labels have
  more room, and the eight accent presets form two rows of four
  when they cannot fit across the screen.
- **Proxies in the network path** (#7). Known proxy suites (OpenClash,
  PassWall, PassWall 2, Mihomo, Nikki, HomeProxy and sing-box) now
  appear with their running state on the main uplink in the Network path
  and in the Uplink drawer, linking to their LuCI page when your login
  has access. Adds one read-only, argument-free rpcd method
  (`luci.vantage proxies`) that reads procd's `service list` inside rpcd
  and returns only allowlisted `{ id, running }` pairs (no command
  arguments, environment variables or other services).
- **Support summary.** Open Support summary from the System tile footer
  or Device details to preview and copy a local plain-text summary of
  software versions, sampling mode, observed capabilities and aggregate
  counts for bug reports. Addresses, SSIDs, names, error details and
  provider text are excluded, and permission-hidden data is labelled
  unavailable.
- **Clients on phones.** When narrow tiles switch the Clients table to
  cards, a sort bar now offers order, direction and a "By network"
  grouping toggle (when two or more networks are present), reusing each
  list's saved sort order.
- **Larger text on phones** (#379). The client filters and memory
  breakdown now fit narrow screens with long labels in German and
  Polish. You can reach the wired filter without scrolling sideways.
- **Command palette.** Pages that answer device search (such as the
  dashboard) now mention devices in the command palette prompt and its
  accessible label.
- **Network path** (#344). See the active connection count and limit
  when your login can read LuCI's status counters. IPv4 and IPv6 now
  show their own addresses, gateways, DNS and uptime on each uplink.
- **Languages.** Polish and Traditional Chinese are available for all six
  packages. Thanks to Payti and ting10688 for the new translations.
  The client drawer and traffic chart now keep their own labels when
  LuCI uses the same English words for network setup or file transfers.
- **Vantage Updates.** The updater now checks all 42 packages if you
  have every translation installed. Above the limit it stops before
  offering a partial upgrade.
- **Copied apk upgrade command** (#332). The command from Appearance
  checks for a repository source for every selected package before it
  changes any file pins. If the feed is incomplete, it tells you which
  package is missing. Thanks to BalderSKY.
- **PassWall** (#335). Component update buttons now line up with the
  other fields on desktop and stack under their labels on phones.
- **Uplink traffic** (#348, #351). On a dedicated port, a VLAN uplink
  can use the parent port's counters when hardware offload bypasses
  the VLAN counters. Thanks to Payti. Two lines sharing one physical port
  keep their own VLAN counters. Switching lines starts a fresh measurement,
  even when an earlier read is still in flight. A missing byte counter
  no longer causes a false reading when the counter returns.
- **Cellular uplinks** (#358). Modems identified as WWAN can report
  their USB bus speed as a half-duplex link. The dashboard now skips
  the cable warning for that reading. Thanks to Payti.
- **Paired access points.** The collector spreads requests across the
  ten-second interval. Repeated reports keep the original Last seen
  time. Gaps in coverage no longer look like confirmed departures.
  A client changing radios or taking over a wired port starts with a
  fresh traffic measurement.
- **Dashboard performance.** The timer and chart pointer do less work
  between polls. The walk test loads on first use. A missing sensor
  no longer speeds up unrelated reads in Low-power mode. Each wireless
  status poll closes its ubus connection immediately (#343). Thanks to
  Alex-WU-Gen-9-png for the connection fix.
- **Switch counters** (#357). When the time budget runs out, ports
  later in the list get a turn on subsequent reads.
- **Per-device traffic.** The add-on uses less memory when connections
  turn over quickly. If it cannot save its counters, opening more
  dashboards no longer triggers a new scan for every viewer.
- **Wired clients on VLAN trunks** (#347). When a bridge learns a
  device's MAC across more than one VLAN on the same trunk port, each
  VLAN now keeps its own last-heard age instead of sharing the youngest
  one across cached polls, and ties on equal age prefer the VLAN whose
  subnet holds the device's address.
- **Low-power router.** On a stable network the dashboard now samples
  CPU, traffic and switch counters every 10 seconds after startup.
  It still checks links and routes every 5 seconds while you watch,
  and refreshes the dashboard on a change. Standard mode is unchanged.
- **Traffic rates.** A counter reset clears the old uplink, port,
  Wi-Fi client or WireGuard rate until the next valid measurement.
  Duplicate readings keep the previous rate. The switch chip's
  20-second fallback window is unchanged.
- **[Interactive demo](https://anothadev.github.io/luci-theme-vantage/#whats-new)**
  (#376). Try a walk test with simulated signal readings, explore two
  uplinks or change the colour palette and see it on the login page.
  The updated 27-second tour loads when you open it.

## 1.4.1 - 2026-12-20

- **Pick the provider tiles** (#308). With tiles from more than three
  packages, Customize now lists them all and lets you choose which three
  show. Only those are polled. Until you choose, the first three by ID
  show as before. A chosen one that is missing keeps its place.
- **Firewall Overview** (#321). When a side router shares its only
  active LAN with a private upstream gateway, masquerading alone no
  longer marks that LAN as exposed to the internet. Check the upstream
  firewall for IPv4 and IPv6. Input warnings now explain how changing
  the policy can block access to LuCI and SSH.
- **[Browser demo](https://anothadev.github.io/luci-theme-vantage/demo/)** (#327).
  Try four simulated networks, open a client or inspect firewall rules
  without installing anything. The website also lets you choose add-ons
  and copy the install commands for your OpenWrt version.

## 1.4.0 - 2026-12-18

- **Navigation.** Click a category to open or close it. Click the arrow
  beside a page for its subpages and LuCI tabs. In the expanded sidebar,
  use the star to pin a page and × to remove it. Pins stay in this browser.
  Submenus have the same row height as their parents. Stars and arrows
  line up at the edge. The × appears on hover or keyboard focus and stays
  visible on touch. Backup/Firmware has a shorter sidebar label.
  An expanded destination stays open when you follow a link. A spinner
  holds the arrow's place until LuCI confirms the available tabs.
  On supporting browsers the rail and top bar stay visible between pages.
- **Appearance.** Open the gear for Display, Dashboard and Updates.
  Dashboard appears when you have access to it. Its Client rates help
  opens on demand. The daily update check stays off by default and
  applies only to this browser.
- **Tabs.** The selection glides between page and form tabs, Appearance
  options and client filters. Panels stay legible while switching.
  Quick page loads skip the spinner. On slower loads, Dashboard and
  Status Overview show placeholders for their cards and rows. Other
  views show a larger ring and Loading centred in the content area.
  Reduced motion and Low-power router keep the switch instant.
- **More device icons** (#304). Pick from 35 device icons and 36 port
  icons, including NAS, smart plugs, network switches and appliances.
  The picker shows each icon's name. Automatic guesses are unchanged.
- **Multi-WAN route weights** (#270, #292). WAN cards show the kernel's
  relative IPv4 weights when each next hop matches one active uplink.
  A failed lookup or an ambiguous match hides the weights. Vendor
  policy settings and measured traffic shares may differ.
- **WAN failover.** When a secondary line takes over while the dashboard
  is open, it keeps showing its own address even if its name lacks “wan”.
  A new page with only one route still uses the normal gateway rules.
- **Paired AP diagnostics** (#307, #309). The Clients list and drawer
  flag a Wi-Fi 4 link observed in both directions on a Wi-Fi 6 or 7
  radio. The drawer shows sent, retry and failure counts, channel
  width and radio transmit power when available.
  The failure rate contributes to the experience score when both counts
  are known. Update the dashboard and the access points add-on on the
  router, and the add-on on each AP you want to test.

## 1.3.9 - 2026-12-17

- **Update Vantage from LuCI** (#291). The optional
  `luci-app-vantage-updater` adds System → Vantage Updates for
  administrators. Review the installed packages and available versions
  before upgrading from your configured signed repository. Each check
  replaces the previous confirmation, including in other tabs. If the
  package list changes, check again. The add-on has its own admin-only
  permission group. The theme and dashboard gain no package-manager
  permissions.
- **Update shortcuts in Appearance.** A new release notice can open the
  updater or Software. Copy upgrade command handles file-installed apk
  packages as well as repository installs.
- **Dashboard fixes.** The dashboard stays usable when the browser
  cannot draw the network background (#297). An unreadable UPnP reply
  is retried on the next poll (#293). On bridges without VLAN filtering,
  wired clients can be placed by address (#284).
- **Network path.** Secondary WAN lines show live rates and the physical
  link speed is available sooner (#276). The gateway and device labels
  keep their space on narrower screens (#281, #282).
- **Theme fixes.** The Software disk meter fills its row (#294).
  Focused fields keep their outline in forced colours (#279), and the
  Back button has a Persian translation (#289).
- **All clients in one list** (#287). On a device with Wi-Fi and wired
  clients, the Clients tile has an All tab beside Wi-Fi and Wired: both
  kinds in one list under Device, Link, Network, Live and Seen, one
  search over both. Wi-Fi stays the tab it opens on. In All, "wifi" and
  "wired" in the search box narrow it to one kind. Everywhere in the
  Clients search, a MAC address is found without its colons, with
  dashes or in dotted groups (`00005e005333`, `00-00-5E-00-53-33`; four
  digits at least), and a station is found by the name of its network
  as a wired host already was.
- **Hide details for screenshots.** A button beside Customize covers
  client names, the hostname, MAC and IP addresses, SSIDs, access point
  names and addresses, WireGuard peers, UPnP hosts and descriptions,
  and the Clients search text. Solid blocks keep the layout in place
  while identifying tooltips are hidden. The browser remembers the
  setting, and the firewall overview honours it.
  The theme's header and the command palette are not covered.
- **Why did it restart?** When the kernel kept the end of its log from a
  panic or an oops in pstore (`/sys/fs/pstore`, ramoops on most
  routers), the System tile names the last crash ("Last crash: <date> ·
  Kernel oops in <function> [<module>]"), the device's details show its
  time, cause and function, and a Restart warning joins the health
  cards for the first day after a crash restarted the router. The
  dashboard's plugin has a new read method, `luci.vantage crash`, in the
  read group `luci-app-vantage` (an ACL change): it reads the records on
  the router and answers only the kind, the panic's reason, the function
  and its module, each checked, and the record's time; never the log
  itself, which holds addresses, MACs and SSIDs.
- **Open the router from the home screen like an app.** The theme ships a
  web app manifest (`luci-static/vantage/manifest.json`, the name
  "OpenWrt", LuCI as the start page, standalone display) with icons drawn
  from its logo (192 and 512 px, a maskable 512 px one, and a 180 px
  `apple-touch-icon` for iOS), linked from every page. Added to a phone's
  home screen or installed from a desktop browser, the router opens in a
  window of its own; on a logged-in page iOS offers the router's hostname
  as the icon's name. Such a window has no browser back button, so the
  top bar gets one; the browser's bars take the page's colour, light or
  dark as picked; the bars and the page keep clear of a phone's notch
  (also in a normal tab on its side). Browsers offer to install only over
  HTTPS (`docs/INSTALL.md`, Open from the home screen). No service worker:
  nothing of the router is kept offline.

## 1.3.8 - 2026-12-13

- **Wired-only devices with payload-free empty ubus replies** (#271,
  [@ok8688](https://github.com/ok8688)). When OpenWrt's `uhttpd-mod-ubus`
  serializes an empty top-level ubus table (`luci.vantage wireless` on a
  device with no radios or `/etc/config/wireless`, or `luci-rpc
  getHostHints` with no hosts) as `{"result":[0]}` with no second
  element, LuCI's `rpc.js` resolves the call to `0` (`UBUS_STATUS_OK`).
  Top-level `reject: true` table calls now normalize `0` (and
  `undefined`) to `{}` while keeping non-zero ubus errors and malformed
  payloads as failures, restoring the wired-only layout and its network
  path interfaces (`lan`, WireGuard, VLANs).

## 1.3.7 - 2026-12-13

- **Wired-only devices without wireless config** (#265,
  [@ok8688](https://github.com/ok8688)). When OpenWrt serializes an
  empty `ubus` table as `[]` over JSON-RPC (`luci.vantage wireless` on
  a router with no radios, empty host hints, or an idle SSID's
  `hostapd get_clients`), 1.3.5 rejected the array as a failed read,
  leaving wired-only routers with `"Client list incomplete"` and a
  Wi-Fi tab. Empty-array table replies now normalize to `{}` while
  failed calls remain errors.
- **Qualcomm IPQ60xx DSA WAN download rate and switch counters** (#266,
  [@pxianghui](https://github.com/pxianghui)). `luci.vantage.ports` now
  skips Linux's four leading DSA-core `ethtool -S` lines and recognizes
  Qualcomm PPE's `rx_good_bytes` / `tx_bytes` hardware MIB pair. In
  addition, a hardware-offloaded DSA uplink no longer switches its
  statistics device to a conduit whose RX or TX byte counter is stuck
  at zero while the DSA port itself counts traffic.
- **Dashboard motion: lower browser CPU usage** (#263, #264,
  [@Avinava](https://github.com/Avinava)). The network path's flow dots
  now pause while the path is scrolled out of view and resume where they
  stood when it returns. The status circle's ring, the Live beat and the
  flow dots now run as native browser animations with stepped timing
  (`steps()`, 20 steps a second) instead of being moved by a 20 Hz
  script clock, removing thousands of main-thread style recalculations a
  minute.

## 1.3.6 - 2026-12-12

- **Radio spectrum on wide channels** (#259,
  [@KonnoYuuki06](https://github.com/KonnoYuuki06)). On 802.11be MLO
  links, vendor drivers and disabled radios where `iwinfo` omits
  `center_chan1` (or reports the primary channel), wide 5 GHz, 6 GHz
  and 2.4 GHz radio cards lost their channel blocks in 1.3.5 and left
  empty bars behind. Vantage now resolves the standard IEEE 802.11
  bonded channel block from the band, primary channel and configured
  width whenever a valid `center_chan1` is not reported, and omits the
  spectrum bar altogether when a radio's channel or width is genuinely
  unknown.
- **Disabled and down radios with incomplete-read tracking.** Failing
  `iwinfo assoclist` calls on disabled, down, monitor or removed
  dynamic-VLAN interfaces no longer mark the client list incomplete on
  every poll or blank out the Signal card when active radios report
  clients.
- **Persian (`fa`) translations** (#215,
  [@m38d1](https://github.com/m38d1)). Adds full Persian catalogues for
  the theme, dashboard and all three add-ons
  (`luci-i18n-vantage-fa`, `luci-i18n-vantage-theme-fa`,
  `luci-i18n-vantage-aps-fa`, `luci-i18n-vantage-traffic-fa`,
  `luci-i18n-vantage-tailscale-fa`).

## 1.3.5 - 2026-12-12

- **Client presence.** An incomplete list now says so. Failed status
  calls and truncated bridge dumps no longer mark named devices offline.
  A station with no measurements has no experience score. The headline
  counts local Wi-Fi clients explicitly.
- **Network path.** A network opens its own clients, even when other
  networks share its name or start with it. An unreachable AP keeps
  its own empty view. Following a branch can temporarily reveal a hidden
  Clients tile. Reopening details during the close animation works again.
- **Accessibility.** Health cards retain their link and button roles.
  Narrow phones give large text and radio labels more room.
- **Radio readings.** The spectrum omits uncertain channel ranges.
  Paired APs discard implausible 6 GHz readings. A late live report no
  longer replaces a newer refresh on the Access points page.
- **Polling.** Hidden WireGuard and UPnP tiles stop polling after discovery.
  The dashboard waits up to two seconds for WireGuard in a separate
  request. Per-device traffic polling pauses when no host can use it.
  Hidden Clients and Throughput tiles skip rendering until shown.
- **Installation and publishing.** The guide names packages on upgrade
  and checks selected APKs individually. Pages checks both feeds against
  the latest release before deployment. The multi-WAN replay now supplies
  both IPv6 arrays needed by Status → Overview.
- **Radios: 802.11be MLO channel width and frequency** (#250,
  [@awsl1414](https://github.com/awsl1414)). Where `iwinfo` has no MLO
  support and reports `NOHT` (and an out-of-band frequency), a radio
  showed as 20 MHz without its Wi-Fi generation. A configured
  HT/VHT/HE/EHT mode now wins over `NOHT`, an out-of-band `iwinfo`
  frequency falls back to hostapd's or the channel's frequency, and a
  radio whose width is genuinely unknown shows its channel alone
  ("Ch 60") instead of 20 MHz.
- **Dashboard & Access points page: less work per poll** (#247, #248,
  #249, [@Avinava](https://github.com/Avinava)). The dashboard asks
  hostapd for `get_clients` only when an interface's stations change
  or every 30 s, and writes its session history at most every 30 s
  (and immediately when the tab is hidden or left). The Access points
  page reads its pairing status once a minute while polling live
  reports every 5 s, refreshing immediately after actions or on return
  to the tab.

## 1.3.4 - 2026-12-11

- **Network path: access points side by side.** Paired access points
  are drawn in a row of their own under the path, side by side, each
  with its networks and their clients under its card, instead of one
  under another in the right-hand column; with more than one, the path
  is shorter. One plugged into another comes right after it, wired from
  it. On a phone and in the compact path they stay as they were. Where
  the cards are narrow, as with three or more in a row, their clients'
  addresses are left out; the clients' details have them.
- **Network path: a shorter card for an access point** (#233, #228,
  [@Avinava](https://github.com/Avinava)). It has its name, its address
  and client counts in one line, and its rate; its uptime moved to the
  tooltip. It also says which port of the router it is reached through
  ("via lan1"). A port named as an access point's no longer looks like
  a second one while a paired access point is on it.
- **Network path: cards that say more** (#239, #240, #241, #242, #243,
  [@Avinava](https://github.com/Avinava)). A network with a weak client
  says so beside its count ("2 clients · 1 weak"), and a paired access
  point's networks have their signal dots. Wi-Fi and wired cards carry a
  small icon in their corner, and the Wired card is titled. A named port
  that several devices share shows which port it is ("lan1 · 2
  devices"). Radios and the Wired card show their rate both ways. The
  gateway's "No default route" wraps instead of being cut.
- **Dashboard: Top talkers fills its tile** (#230,
  [@hrw](https://github.com/hrw)). Where the layout makes the tile
  taller than its three rows, beside a tall one for instance, the rest
  of it was empty. It now lists as many devices as fit there, up to
  ten; the tile and the page keep their size. A row reached with the
  keyboard keeps the focus when the tile refreshes.
- **Clients list: filter by VLAN** (#232,
  [@ok8688](https://github.com/ok8688)). Typing "vlan 3" in the filter
  lists the wired devices tagged VLAN 3.
- **UPnP tile: there from the start** (#205,
  [@VIKINGYFY](https://github.com/VIKINGYFY)). The tile came with the
  UPnP app's first answer, so where that answer took more than two
  seconds the dashboard opened without it, and it turned up some
  seconds or minutes later, again after every reload. It is now there
  when the page opens and says "Reading the port maps…" until the
  answer is in, and shows a late answer as it comes in, not up to five
  seconds later.
- **Access points add-on: no timers left behind** (#234,
  [@Avinava](https://github.com/Avinava)). While the dashboard was open
  the router's service kept a used timer every two seconds, until it
  was restarted.
- **Switch counters: skip ports without a link** (#237,
  [@Avinava](https://github.com/Avinava)). With `ethtool` installed, the
  router no longer runs it for a port without a link: less work at each
  refresh.
- **Wired clients: less work on a crowded network** (#244,
  [@Avinava](https://github.com/Avinava)). With more than 512
  addresses on its bridges, the router read the whole table at every
  refresh. It now reads it every 30 seconds, so the wired list there
  can be that old.
- **Dashboard: less work on every poll and chart paint** (#235, #236,
  [@Avinava](https://github.com/Avinava); #238). The Clients list
  changes only what is new in a row, so text selected there stays
  selected, and the throughput chart builds its time axis once.

## 1.3.3 - 2026-12-08

- **Theme: Text size under Appearance** (#208,
  [@hrw](https://github.com/hrw)): 1×, 1.25×, 1.5× or 2×, for the whole
  page: text, controls, icons, the dashboard and the login page. It is
  saved on the router like the other picks. A larger size lays the page
  out as a narrower window would, so nothing is cut off; a narrow window
  or a phone holds the size down to what its width can show, and
  Appearance says so. LuCI's own pixel-drawn plots (the Realtime graphs,
  Channel Analysis) keep their size.
- **Theme: the page follows the browser's font size setting** (#208).
  Every size was fixed in pixels, so a larger default font size in the
  browser's settings changed nothing. The page now scales with that
  setting as it does with Text size, also when it is changed while a
  page is open; with the browser's default of 16 px it is the same as
  before. Touch targets stay 44 px with a smaller setting.
- **Theme: iStoreOS's QuickStart and Network Guide follow the theme's
  dark mode** (#203, [@ET-010](https://github.com/ET-010)). The two apps
  chose light or dark by the system's colour scheme, so under a dark
  theme on a light system their cards stayed white with unreadable text,
  and the other way round. Their own palettes now follow the theme's
  switch on their pages, and the parts they colour by hand (the device
  table, its tabs, links, pager and dialogs, the home tiles and quick
  action cards, Network Guide's headings and code) are repainted under
  a dark theme. From QuickStart 0.18 its rebuilt home and device
  management follow the app's own scheme (the system's, unless the
  app's switch is set), while Network Guide follows the theme's switch;
  charts keep the app's colours.
- **Theme: a table that a page moves keeps its header in place.** Moved
  into or out of a box that scrolls on its own, or when that box starts
  or stops scrolling, its header stayed where it was until the window
  was resized: behind the top bar, or a bar's height into the box.
- **Theme: the Wireless scan's column titles stay at the top of the
  dialog** while the list scrolls. They stood well down the dialog,
  with networks passing above them.
- **Theme: AntiBlock's Statistics wraps its long lines on phones in
  every browser.** The System Log's phone rules reached that page too,
  and a browser that cannot grow a text box showed its lines unwrapped.
- **Theme: help boxes.** Moving from one (i) to another while the page
  redrew its form could leave the second box closed, and a box could
  open in the window's corner for an (i) that had just gone.
- **Phones: nothing reaches past the screen's edge on a narrow phone**.
  On a 320 px touch screen the top bar's buttons and the dashboard's
  client cards were wider than the page. In the network path there, a
  paired access point's client rows and the compact form's lines put
  the name above its numbers; a network's band label could be cut off
  beside them.
- **Dashboard: naming a device or a port leaves other people's unsaved
  changes alone.** If someone had staged a change to
  `/etc/config/vantage` with `uci set` and not committed it, saving a
  name (or "Don't warn about its signal") committed it with the name,
  and a name that could not be written threw it away. Their change now
  stays staged until their own `uci commit`. A new entry's section is
  named after its device (`config port 'port_lan3'`,
  `config client 'client_00005e005321'`) instead of counted (`port1`),
  so a change staged for an entry that was removed since cannot land on
  another device's; saved entries keep their names.
- **Dashboard: a port's details.**
  - A switch port that carries several VLANs lists the devices of all of
    them, not only the first VLAN's.
  - With too many devices to list, the details say so instead of "No
    devices heard on this port"; where the Clients tile is hidden, "+N
    more" opens the rest in place.
  - The keyboard focus stays on the same device after a refresh, and
    Escape closes a name form from any of its controls.
  - A name saved for a port that is no longer reported is listed at the
    bottom of the Ports tile and can be removed from that port's details.
- **Dashboard: Top talkers.** An empty tile no longer says that ports
  are shared, or that nobody is moving data, when it cannot tell; the
  shares shown never add up to more than 100 %.
- **Qualcomm `qcawificfg80211` radios: no false rates.** A station the
  driver reports without byte counters shows no rate, instead of
  0 bit/s or a spike of several Gbit/s when the counters come back.
- **Tailscale add-on: "Routes from other devices" counts every route.**
  A device that serves more than sixteen was counted as sixteen, so
  "+n more" came out too low.
- **Network path: this device's other addresses** (#213,
  [@hrw](https://github.com/hrw)). The device's node showed one address,
  whatever the number of its networks. It now counts its other IPv4
  addresses beside it ("+3 more"), an access point's own LAN addresses
  included; a click on that label lists each with its network's name.
  The device's details have a "Networks" section with the IPv4
  addresses of every network, up to eight a network.
- **Other access points: clients of MediaTek and Qualcomm vendor
  drivers** (#214, [@doudou0424](https://github.com/doudou0424)). Those
  drivers report every client as "not authorized", and the access
  point's report left all of them out, so its node showed no clients.
  The report lists them now, as the device's own dashboard does. On
  Qualcomm `qcawificfg80211` radios, whose station list has no byte
  counters, the report takes each client's traffic from the driver, as
  the access point's own dashboard does; a client the driver has no
  counters for shows no rate instead of 0 bit/s. The access point needs
  the new `luci-app-vantage-aps` too.
- **Other access points: a client that changed networks on its access
  point** is shown on the one it joined last. While both networks still
  listed it, it could stay on the one it had left.
- **Theme: the login fields are 16 px on phones and touch screens**,
  like every other field: iPhones zoom into a smaller one when it is
  tapped.

## 1.3.2 - 2026-12-08

- **Theme: Safari's own bars on iPhones and iPads follow the theme**
  (#199, [@Avinava](https://github.com/Avinava)). After a switch between
  light and dark in the page, Safari 26 kept its status area and the
  strip around its toolbar in the other theme's colour. The top bar and
  the phone's bottom bar are solid there now, which is what Safari takes
  its colours from, and in Safari on Apple Vision Pro, which a stylesheet
  cannot tell from an iPad; every other browser keeps the frosted bars.
- **Dashboard: Top talkers ranks a paired access point's clients too**
  (#204, [@MohdMusab](https://github.com/MohdMusab)). With
  `luci-app-vantage-aps` the Clients list showed a satellite's clients
  and their live rates, while Top talkers ranked only this router's own,
  so the busiest device of the network could be missing from it. They
  now rank together, and such a row says "via" and the access point's
  name. Mesh peers and the access points themselves stay out, as before.
- **Dashboard: a wired device no longer shows a paired access point's
  Wi-Fi traffic as its own.** Where an access point's clients sit on a
  VLAN that its own address is not on, the one wired device left on
  that VLAN's port got the whole port's rate in the Clients list and in
  Top talkers. It now shows the rate its access point counts for it, or
  none.
- **Dashboard: details of a device that moved from Wi-Fi to a cable**
  no longer say it is disconnected for the first minutes.
- **Theme: a table's header no longer covers its first rows in a list
  that scrolls on its own** (#206,
  [@qiyuey](https://github.com/qiyuey),
  [@taoquanooo](https://github.com/taoquanooo)). An app that puts its
  table in a box with a height of its own, such as the Devices list of
  the Tailscale community app or the client list of ApFree WiFiDog, had
  the header pushed down over the first row on wide screens. The header
  now sticks at the top of that box; tables in the page keep theirs
  under the top bar.
- **Dashboard: the UPnP tile says when the port maps could not be read**
  (#205, [@VIKINGYFY](https://github.com/VIKINGYFY)). A UPnP app whose
  status answers with an error in place of the maps made the tile say
  there were none. The tile now says it can't tell, from the first load
  on.

## 1.3.1 - 2026-12-04

- **Dashboard: name a port** (#196,
  [@Avinava](https://github.com/Avinava)). A port can carry a name for
  what it leads to, such as an access point that can't be paired or a
  switch: the name shows in place of `lan3` in the network path, the
  Ports tile and the wired filter, and the search finds its devices by
  it. With the access point icon the port's box in the path looks like a
  paired access point's.
- **Dashboard: a port's details.** A port in the Ports tile now opens its
  details: link, traffic, error counters, the devices heard on it, and
  its name, set there in the form a device's name has. Before, a port
  with devices jumped to the wired list; that is one control further, in
  the details. A wired device's details lead to its port's by their Port
  line. Naming a port needs the permission that naming devices needs,
  `luci-app-vantage-names`, which now also covers
  `luci.vantage set_port`: a checked name for a port in
  `/etc/config/vantage`, at most 64.
- **Tailscale add-on: the subnets other devices route** (#194,
  [@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)). The tile
  lists each subnet an online device of the tailnet serves, with that
  device's name, under the devices. It lists what they serve, whether or
  not this router accepts routes. The router's own subnet routes stay
  where they were.
- **Provider tiles: two lists.** A tile may carry two lists instead of
  one ([TILES.md](docs/TILES.md)).
- **System Log and Kernel Log on phones: Scroll to tail and Scroll to
  head reach the log's ends again** (#195,
  [@HyperdrivzZ](https://github.com/HyperdrivzZ)). The theme wraps the
  log's long lines on a narrow screen, and the wrapped log scrolled
  inside its box, so the two buttons stopped at the box's edge. The log
  now grows to its text. A browser that cannot grow it (before Chrome
  and Edge 123, Firefox 152 and Safari 26.2, which is every browser on
  an iPhone below iOS 26.2) shows the log's lines unwrapped there, as
  LuCI does, and the buttons work in it too.
- **Dashboard: a client that moved between two of the router's Wi-Fi
  networks** no longer shows one wrong traffic rate right after the move
  (the difference between the two connections' counters).
- **Names: a new name could take the place of another saved one.** On a
  router whose Vantage settings had been restored from an export that
  writes out section names (`uci -n export`), a name given after
  another had been removed could overwrite one that was still saved.
  Device names and the "Don't warn about its signal" list were affected
  in every release, and port names would have been. A new entry now
  gets a section name of its own, such as `config port 'port1'`; saved
  entries stay as they are.

## 1.3.0 - 2026-12-01

- **New optional package `luci-app-vantage-tailscale`: a Tailscale tile**
  (#188, [@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y);
  #174, [@Vikk20](https://github.com/Vikk20)). A read-only tile with the
  router's tailnet: its state, peers online, the number of health
  warnings, DERP region, subnet routes, the exit node in use, and the
  devices online with their IPv4 and IPv6 addresses. A small service
  reads tailscaled's status while someone looks at the dashboard. It
  runs as root, as OpenWrt's services do, sends tailscaled one request,
  its status, and nothing else, and never passes on the login link or a
  key. Devices of people the router is shared to are left out, as
  `tailscale status` leaves them out. No page, no settings: Tailscale
  itself is set up as before. Install it beside the dashboard; see the
  install notes.
- **Dashboard: a UPnP tile** (#185,
  [@HyperdrivzZ](https://github.com/HyperdrivzZ)). Where LuCI's UPnP app
  is installed, a tile lists the IPv4 port maps devices have opened
  through UPnP IGD, PCP or NAT-PMP: the device under its dashboard name,
  protocol and port, the client's description and the time left. It only
  reads, from LuCI's own UPnP status, for a login that may open LuCI's
  UPnP page; Vantage's permissions do not change. With the service off,
  or on with no map, it says "No IPv4 port maps right now." Ports the
  service opens for IPv6 addresses are in no list LuCI gives, so the
  tile cannot show them, and says so.
- **Dashboard: a network leads to its own port, and clients grouped by
  network** (#178, [@Omoinemie](https://github.com/Omoinemie)). On a
  router whose networks sit on adapters of their own (no bridge), the
  network path leads from each network to its port and the devices on
  it, where a separate Wired node stood beside the networks. In the
  Clients list, sorting by the Network column groups the clients under a
  heading per network, with the address this device has on it and how
  many are on it; a paired access point's clients go to the network
  their address is in. A router with one network, and every bridged
  path, look as before.
- **Dashboard: client rates every 2 s, as a choice** (#178). Appearance →
  Client rates refreshes them every 2 s instead of every 5 s: this
  router's Wi-Fi clients, devices that have a port to themselves, and,
  with the traffic add-on, devices sharing a port, whose plugin then
  reads connection tracking every 2 s where a read is quick enough (on a
  slower router it reads as often as it can afford, and the details say
  how often). The default stays 5 s; Low-power router turns the choice
  off. Switch-chip ports and paired access points keep their own pace.
- **Traffic add-on: no average over a pause.** The first reading after a
  hidden tab or any pause showed each device's rate averaged over the
  whole pause. It now starts over: the first reading is the baseline and
  the next one gives the rate.
- **Dashboard: Wi-Fi client traffic on Qualcomm vendor firmware** (#182,
  [@milkman-wang](https://github.com/milkman-wang)). On QSDK-based
  firmware (qcawificfg80211 radios) every Wi-Fi client showed 0 traffic:
  the driver answers no station list with counters. The dashboard now
  asks it for each station's counters, on those radios only. Where
  Qualcomm's Wi-Fi DS carries an interface's frames past the host the
  counters would be far too low, so such an interface stays at "not
  counted". The dashboard's read permission (`luci-app-vantage`) grants
  the one call for this, `luci.vantage stations`.
- **Provider tiles: a list item.** A provider tile can show a short list
  (`rows`: up to eight rows of one to three texts, with `total` for
  "+n more"), next to its values and texts. See
  [docs/TILES.md](docs/TILES.md).
- **Theme: a layout saved for every browser may hold thirteen tiles**
  (it was twelve), now that the dashboard has ten of its own beside
  three providers'.

## 1.2.3 - 2026-12-01

- **Dashboard: the uplink's download on a router with an older switch
  and flow offloading** (#166,
  [@milindpatel63](https://github.com/milindpatel63)). With the WAN on a
  port of a swconfig switch and software flow offloading on, the kernel
  counts only part of the traffic on the WAN's device, and 1.2.1 could
  only get the upload right: the download still had the upload in it.
  The dashboard now reads that port's own counters from the switch
  (`swconfig … get mib`, which only reads), as it does on DSA switches,
  and the uplink's two rates are the port's. It applies where the WAN is
  the switch's WAN port (the one the device's board file names), tagged
  or untagged, the port carries no other VLAN (IPTV beside the internet,
  say), and the switch's driver gives byte counters (ar8xxx, b53, the
  Realtek ones); elsewhere the rates are as before. An Atheros
  switch gives them only with its counter polling on: some boards start
  that way, on others it is `option ar8xxx_mib_poll_interval '500'` in
  the switch's section of `/etc/config/network`.
- **Theme: log and text boxes are fixed-width on every device** (#186,
  [@VIKINGYFY](https://github.com/VIKINGYFY)). The theme asked the
  system for a fixed-width font, and a system whose own "monospace" is
  not fixed-width showed the system and kernel logs, the scheduled
  tasks, Diagnostics and every other such box in its ordinary font. The
  theme now carries one: JetBrains Mono (SIL Open Font License), 25 kB
  in the package for Latin and Cyrillic, without its code ligatures, so
  `->` in a log stays two characters. The router serves it, as it does
  the stylesheet; nothing comes from another host. A box whose own
  inline style asks for "monospace" (the output of Diagnostics) gets it
  as well, and so do addresses and counters on the dashboard under this
  theme.
- **Theme: Safari 16.2 and 16.3.** One pattern in the theme's script used
  a regular-expression feature (lookbehind) that Safari has only since
  16.4, and a browser without it reads none of the file: no menu. The
  install notes have named 16.2 as the oldest Safari all along. The
  pattern is rewritten without it; I have no such Safari to try it on.
- **Theme: buttons in a field's description are no longer cut in half**
  (#184, [@Sia7ash](https://github.com/Sia7ash)). The theme folds a long
  help text under a field to one line; an app that puts controls where the
  help goes (Passwall2's "Check update" rows, before its 26.11.11) had
  them folded too. A description that comes with a control or one of
  LuCI's widgets in it now stays whole.
- **Dashboard: wired devices on a router whose networks have no bridge**
  (#178, [@Omoinemie](https://github.com/Omoinemie)). The wired list came
  only from what the bridges had learned, so a router with `lan` set
  directly on an adapter (`eth0`, common on x86 boxes) listed nobody. On
  such a network the dashboard now lists the devices from the kernel's
  neighbour table (ARP, IPv6 neighbour discovery) that the router
  confirmed within the last five minutes, with their port, network, name
  and addresses. Only on a network the router has a fixed address on
  (protocol `static`), on a port that carries no line to the internet; a
  router with every network on a bridge shows what it did. The time
  shown for such a device is the router's last check of it, about once a
  minute while it sends to it, not the device's last frame.

## 1.2.2 - 2026-11-27

- **Paired access points: their own addresses leave the wired list on a
  wire that carries several VLANs** (#167,
  [@milindpatel63](https://github.com/milindpatel63)). Where each VLAN is
  a device of its own (`eth0.3` beside `eth0.1`), an access point knew
  its uplink in its own network only and reported what it heard on the
  other VLANs as its wired hosts: the other access points' bridges, and
  every host of those networks. The router then saw two claims on such
  an address and took neither, so the bridges stayed listed, each
  "behind" another access point, and a host plugged in elsewhere could
  carry that note too. An access point now leaves out the other VLANs of
  its uplink's device, and its own address stands when another access
  point lists it as a wired host. Needs 1.2.2 on the access points as
  well. On an access point with an older built-in switch (swconfig),
  whose ports all arrive through one device, a host plugged into it
  cannot be told from the rest of its VLAN. 1.2.1 noted all of that
  VLAN's hosts "behind" the access point; now none is, and the host
  stays in the router's wired list without the note.
- **Clients: a mesh's other nodes are peers, not clients** (#167). The
  far end of a mesh interface was listed and counted as a Wi-Fi client.
  Its row now has a "Mesh peer" tag, and the mesh's node in the network
  path and search count peers. A peer no longer counts among the
  device's or the radio's clients, is not ranked in Top talkers, and is
  left out of the Signal check's client counts; a weak one still warns.
- **Dashboard: no hole above a card that spans several columns** (#173,
  [@VIKINGYFY](https://github.com/VIKINGYFY)). A short card beside a
  taller one, with a wide card under both, left an empty space below it.
  The short card now reaches down to the wide one. Cards keep their size
  by content otherwise, and a short column at the end of the page still
  just ends.
- **Paired access points: no router is let in beside an SSH listener
  that runs its own command.** Dropbear can run several listeners, each
  may be given a command that it runs for every login (`ForceCommand`),
  and it runs that command in place of the one a key is limited to. The
  add-on checked only the first listener, so on an access point with a
  second one set up that way, a paired router's key ran that listener's
  command as root there instead of the read-only report. Every Dropbear
  that OpenWrt's service manager runs and that takes root logins is
  checked now, as configured and as running, and no router is let in
  while one has such a command. Where routers were let in before, their
  keys stay until you revoke them: the access point's pairing page says
  so (remove the command or revoke the routers), and the access point
  gives no report meanwhile, so the router shows it as not reporting. An
  access point with a single listener, as OpenWrt ships it, was not
  affected. Needs 1.2.2 on the access points.
- **Firewall overview: IPv6 uplinks are checked too.** The overview
  found the internet side by masquerading, the wan names and the IPv4
  default route. With a separate IPv6 uplink (a tunnel, say) in a zone
  under another name it could say "Nothing is open" while that zone
  accepted every connection. An interface with the IPv6 default route
  and a global address or delegated prefix now counts as an uplink, and
  its zone faces the internet for IPv6. Where the overview cannot place
  an IPv6 default route it gives no verdict instead of an all-clear;
  that includes an access point that still has a wan zone in its
  firewall config and gets IPv6 over its bridge, which read "Nothing is
  open" before. The page says there that the router in front decides
  what gets through.
- **Dashboard: a device that stops answering is no longer shown as
  Live.** Every call fell back to an empty answer, so a router that was
  rebooting or unreachable kept its "Live" pill over emptied tiles. The
  last readings now stay on screen and the pill says "Reconnecting" with
  their age.
- **Wireless networks: a network that also allows TKIP is marked
  weak.** The cipher list was dropped before rating, so `psk2+tkip+ccmp`
  (or the older `wpa2/tkip+aes`) read as plain WPA2. It now has the
  weak-security mark with "(TKIP allowed)", and is listed apart from a
  network of the same name without TKIP.
- **Clients: a device that gets another device's old address no longer
  shows that device's name.** A reverse-DNS answer was kept per address
  for the whole session and ranked above the DHCP name. It now belongs
  to the device that held the address when it was asked, and is asked
  again after 10 minutes.
- **Radios: the noise floor is the channel survey's reading again.** It
  was fetched on every poll but never reached the page since 1.0.19,
  which showed iwinfo's value or none.
- **Per-device traffic: totals no longer grow without traffic where
  conntrack zones are in use.** The same connection in two zones was
  taken for one, and each read counted the difference between the two.
  Each zone's entry now counts on its own. An address that two
  interfaces give different MACs is counted for nobody instead of for
  whichever was listed last. A full `/tmp` can no longer replace the
  counters' state with a cut-off file. The counters start over once
  after the upgrade.
- **Status → Firewall flow: a rule's conditions and what it does come
  from one read of the ruleset.** A rule edited between LuCI's read and
  the flow's could show the old conditions beside the new verdict.
- **Access points page: a service that does not start is said.** When
  the service that reads access points cannot be set up or shut down, or
  does not run afterwards, the page says so and a second try sets it
  right; adding the same access point again no longer answers "already
  on this dashboard". An access point whose network was renumbered a
  second time is found again, and its old address is no longer asked
  once it belongs to another network. An access point with 16 Wi-Fi
  networks no longer loses the clients on their VLAN interfaces.
- **Network → Wireless: Mode, Band, Channel and Width open the theme's
  own list.** These four selects of "Operating frequency" were the last
  that still opened the browser's plain list.
- **Smaller fixes.** Tab and Shift+Tab stay inside the open details
  drawer. A rename that finishes late no longer closes an editor opened
  in the meantime, and Enter cannot save twice. Two tabs saving
  Appearance at the same moment no longer undo each other's setting. A
  login that is explicitly denied the theme's group is no longer told to
  log in again. When LuCI's config cannot be written at install (a full
  overlay), the theme's registration is tried again at the next boot.

## 1.2.1 - 2026-11-25

- **Dashboard: the uplink's download and upload on a port that also
  carries the LAN** (#166,
  [@milindpatel63](https://github.com/milindpatel63)). With the WAN
  untagged on the device the LAN's VLANs are on (`eth0` beside `eth0.3`:
  a switch's CPU port, or one port for everything), the uplink showed
  the same rate in both directions: the kernel counts the VLANs' traffic
  on that device too, so each direction read download plus upload. The
  dashboard now takes the rates of those VLANs off the line's own, in
  the uplink card, the chart and the network path. The counters since
  boot in the uplink's details are still the device's. With software
  flow offloading on, the upload is right and the download still
  includes the upload: the kernel does not count what an offloaded
  connection brings in on a VLAN's device.
- **Wi-Fi: clients on a VLAN of their own are listed** (#164,
  [@milindpatel63](https://github.com/milindpatel63)). Where a network's
  passwords (or RADIUS) give each client its VLAN, hostapd puts the
  client on an interface of that VLAN, and neither the dashboard nor
  LuCI's Wireless page listed it there. The dashboard now asks those
  interfaces too and shows their clients under the network, with the
  interface in a client's details, and counts their traffic to the
  network and its radio. It reads no password for this, as before. A
  paired access point reports such clients too
  (`luci-app-vantage-aps`).
- **Other access points: an access point's own bridges are no wired
  clients** (#167,
  [@milindpatel63](https://github.com/milindpatel63)). A paired access
  point with several networks has a bridge with an address of its own
  for each, and the router listed each as one more wired device. The
  access point now reports its own addresses and the router leaves them
  out; the access point's own row says how many, and its details name
  them. A router whose VLANs are devices of their own (`eth0.1`,
  `eth0.3`) also shows an access point's clients on another VLAN than
  its own as that access point's, where they stayed wired hosts of the
  router. The first needs 1.2.1 on the access points as well.
- **Ports tile and LuCI's Port status: no line broken before its last
  word** (#168, [@VIKINGYFY](https://github.com/VIKINGYFY)). A port's
  errors and drops broke before the last word in a narrow cell, in
  Chinese at any width near the smallest: the line now breaks between
  its label and its counts. In LuCI's Port status a counter stays on
  one line with its unit.

## 1.2.0 - 2026-11-23

- **Dashboard: a module that cannot load no longer costs LuCI its
  login** (#134, [@HachiMiku39](https://github.com/HachiMiku39)). The
  dashboard's rpcd plugin needs two netlink modules of ucode. Where one
  of them cannot load (taken from another distribution's feed, on vendor
  firmware), the plugin fails, and on ucode from before late 2024
  (OpenWrt 23.05 and firmware built on it) that failure could leave
  LuCI's own rpcd script on freed memory and bring rpcd down, and every
  login with it. This is read from that ucode's source; I could not
  reproduce it on a device. The plugin now loads those two modules
  first, so such a failure costs the dashboard its data and nothing
  else. OpenWrt 24.10 and 25.12 were not affected. See
  [Troubleshooting](docs/INSTALL.md#no-login-works-after-installing-the-dashboard).
- **Other access points: a device wired to one shows its traffic where
  it has a port to itself there** (#110). The Clients list had "Shared
  port" and no traffic for every device behind a paired access point,
  because the router sees only the access point's port. Where the access
  point has the device alone on one of its own ports, the list and the
  device's details now show the rate the access point counts there, and
  say so. Top talkers still ranks none of a paired access point's
  devices.
- **Tiles from other packages, experimental** (#129,
  [@nubbhr](https://github.com/nubbhr)). Another package can put a
  read-only tile on the dashboard: it answers one ubus call with numbers
  and short texts, and the dashboard draws them in its own look, with
  the package's id in a small tag beside the tile's name, so that it
  cannot pass for one of the dashboard's own tiles. The tile shows only
  for logins that hold that package's own permission; the dashboard's
  permissions are unchanged, and without such a package the dashboard
  makes one call more per page and looks as before. Experimental: what
  a package sends and how the dashboard shows it may change in any
  release. For package authors: [Provider tiles](docs/TILES.md).
- **Traffic per device for devices that share a port** (optional add-on
  `luci-app-vantage-traffic`, experimental; #110,
  [@MohdMusab](https://github.com/MohdMusab)). On a router, devices
  behind a switch, or behind an access point that is not paired, share
  one port, and the Clients list had no traffic for them. With this
  add-on on the router, the list and a device's details show the traffic
  that passes the router for each of them, counted from the router's own
  connection tracking, and say so: what devices of one network send each
  other is not in it. It adds no firewall rule and changes no setting.
  It reads in a process of its own, so LuCI keeps answering meanwhile,
  whatever the size of the router's connection table; one read serves
  every open dashboard, and a slow read makes the next wait longer, so
  it takes about a tenth of one core. A device's own port and a paired
  access point's count still come first, and Top talkers is unchanged.
  Seeing it needs a permission of its own, `luci-app-vantage-traffic`.
  Install it on the router: `apk add luci-app-vantage-traffic` (24.10:
  `opkg install luci-app-vantage-traffic`). See
  [Per-device traffic](docs/INSTALL.md#per-device-traffic-optional-experimental).
- **Dashboard: a compact network path** (in answer to #157,
  [@Vikk20](https://github.com/Vikk20)). With several access points and
  many ports, the network path runs several screens long. Under
  Customize, beside the throughput chart's style, **Network path** now
  offers **Compact, one line each**: every Wi-Fi network, every
  Ethernet port and every access point becomes one line with its name,
  how many clients or devices it has and its live rate, and the client
  rows go. A red dot before the count still marks a client with a weak
  signal, and a click on a line does what a click on the card did. It
  is saved like the chart style: on the router for every browser where
  your login may, otherwise in this browser. **Full**, the path as
  before, stays the default.
- **Ports tile and Wired branch: a DSA switch's ports count what the
  switch passes on by itself** (#156,
  [@Vikk20](https://github.com/Vikk20)). On a router whose Ethernet
  ports are a switch chip's under DSA, the kernel counts on each port
  only what passes the router's CPU, so a port whose traffic the chip
  forwards to another port (an access point plugged into it, a NAS)
  read near zero. Where `ethtool` is installed, the dashboard now reads
  the chip's own counters for its ports, one `ethtool -S` a port at
  each poll, and shows those in the Ports tile, the Wired branch and
  for a device that has a port to itself; a paired access point's
  report carries its own. This is the one program the dashboard starts,
  in a process of rpcd's, with nothing from the browser on its command
  line, and the read permission `luci-app-vantage` grants the one call
  more for it. `ethtool` is not a dependency: `apk add ethtool` (24.10:
  `opkg install ethtool`). Without it, or without a DSA switch, nothing
  changes and nothing is started. The counters are known for the
  mt7530, qca8k, mv88e6xxx, b53, bcm_sf2, lantiq_gswip and rtl8366rb
  drivers. See
  [Packages on the router](docs/INSTALL.md#packages-on-the-router).
- **Other access points: a device wired behind one counts in its
  branch** (#153, [@Vikk20](https://github.com/Vikk20)). For the router
  such a device sits on the port that leads to the access point, so the
  router's Wired node counted it and listed it under a shared port. It
  now belongs to the access point's own Wired node, and the router's
  count and list leave it out.
- **Network path: "+n more" opens the rest** (#154,
  [@Vikk20](https://github.com/Vikk20)). A Wi-Fi or Wired node lists
  five clients; a click on the "+n more" line under them now shows the
  rest in place, and "Show fewer" folds them back.
- **Other access points: their clients' Wi-Fi standard and channel
  width** (#155, [@Vikk20](https://github.com/Vikk20)). A paired access
  point's report now carries each station's link as the access point
  sees it, so its clients show their Wi-Fi generation like the router's
  own, once the access point runs this version of the add-on too. Update
  the router first: these reports are larger, and a router still on
  1.1.0 or 1.1.1 refuses the report of an access point with more than
  about 150 clients.
- **WireGuard tile: no long silence after the computer slept.** After a
  slow answer the tile waits ten times as long before it asks again. A
  call that was out while the computer slept counted as slow and could
  leave the tile unasked for hours; such a call no longer counts, and
  the wait is four minutes at most.
- **Client details: "short GI" only where it is one.** Wi-Fi 6 and 7
  links on their longer guard intervals (1.6 and 3.2 µs) were labelled
  "short GI". The label now stands for Wi-Fi 4 and 5's short interval
  alone.
- **No second config file after an upgrade.** Once a device name or an
  Appearance setting was saved, every upgrade left the package's own copy
  beside it (`/etc/config/vantage-opkg` and `vantage_theme-opkg`, or
  `vantage.apk-new` and `vantage_theme.apk-new` on 25.12). That copy holds
  no setting; the dashboard's and the theme's installs now remove it.

## 1.1.1 - 2026-11-21

- **Speed units** ([#145](https://github.com/anothaDev/luci-theme-vantage/pull/145),
  [@m38d1](https://github.com/m38d1)). A new option under Appearance,
  between the network path's background and Low-power router: the
  dashboard's traffic in Bits/s, as before, or in Bytes/s (B/s, kB/s,
  MB/s). The cards, the charts and their axes, the client rows and Top
  talkers follow it at once; link and Wi-Fi rates stay in bits, since
  they are negotiated speeds, not traffic.
- **Login page: a switch to stay on HTTP** (#137,
  [@qiyuey](https://github.com/qiyuey)). Opened over plain HTTP, the
  login page moves to HTTPS where the browser accepts the router's
  certificate, as LuCI's base login page does (Bootstrap's does not). An
  administrator can now switch that off:
  `uci set luci.main.vantage_https='stay'`, then
  `uci commit luci`. The default is unchanged. See
  [Troubleshooting](docs/INSTALL.md#the-login-page-moves-from-http-to-https).

## 1.1.0 - 2026-11-21

- **Your other access points on the dashboard** (optional add-on
  `luci-app-vantage-aps`; ideas from #5 by
  [@nhAsif](https://github.com/nhAsif), #127 and #130 by
  [@Vikk20](https://github.com/Vikk20)). Pair each OpenWrt access point
  once under Network → Access points and the router's dashboard shows
  its Wi-Fi networks, their clients and its wired hosts beside its own:
  in the network path, in the Clients list and in a client's details.
  An access point plugged into another is drawn under it. The router
  reads each access point over SSH with a key that can do one thing
  there, run a read-only report, and only from the access point whose
  host key it pinned at pairing; nothing is broadcast on the network.
  When an access point's address changes the router finds it again by
  its MAC, on the network it was paired on, also after that network was
  given another subnet. Seeing the paired access points needs its own
  permission, `luci-app-vantage-aps-view`; pairing needs
  `luci-app-vantage-aps`, for administrators. Install the add-on on the
  router and on each access point:
  `apk add luci-app-vantage-aps` (24.10: `opkg install
  luci-app-vantage-aps`). See
  [Other access points](docs/INSTALL.md#other-access-points-optional).
- **Search finds clients, radios and networks** (Ctrl+K or `/`). On the
  dashboard the command palette also lists clients by name, MAC or
  address, radios by band or channel, Wi-Fi networks and interfaces,
  and Enter opens what a click on them opens.
- **WireGuard tile** (#129, [@nubbhr](https://github.com/nubbhr)).
  Where a tunnel exists, a tile lists its peers with their name, the
  time since the last handshake and their traffic. It reads LuCI's own
  WireGuard status, so it shows for logins that may open that page; the
  dashboard's own permissions are unchanged.
- **Ports tile.** On a device with two Ethernet ports or more, a tile
  with a cell for each port: its link and negotiated speed, its
  traffic, how many wired hosts sit behind it, and a mark on the port a
  line to the internet leaves through. Error, drop and collision
  counters show only where they are not zero. It is read from what the
  dashboard already polls. A saved layout may now hold twelve tiles.
- **Top talkers on routers without Wi-Fi** (#129). Wired devices that
  have a port to themselves are ranked with the Wi-Fi clients, and the
  tile now exists on a wired-only device, whose default layout has five
  tiles. The clients of a paired access point are not ranked: the
  router counts their traffic on the access point's port, not per
  device.
- **Named devices that are offline.** A device you gave a name is no
  longer gone from the Clients tile five minutes after it left: an
  Offline filter lists the named devices that are not connected, with
  their last address and when they were last seen where the page knows.
- **Daily update check, if you want one** (#133,
  [@HyperdrivzZ](https://github.com/HyperdrivzZ)). A new option under
  Appearance, off by default and kept in this browser only: once a day
  the browser reads the project's package list and puts a dot on the
  gear when a newer version is out. It tells the list's host (GitHub
  Pages) your computer's address, which is why it is off unless you
  switch it on. Updating stays with the package manager.
- **Attention in the tab's title.** While something needs attention the
  dashboard's tab reads "(2) Dashboard · hostname", so a tab left in
  the background shows it.
- **"What's new" after an upgrade.** The first time a browser loads the
  dashboard after an upgrade, one line links to this file; it goes when
  closed or followed. Nothing is fetched for it.
- **Details that were missing.** The uplink's details show the
  delegated IPv6 prefix and say when the line sits behind another NAT
  (a private or carrier-grade address); MAC and IP addresses have a
  Copy button; the device's details list every temperature sensor and
  the firmware's build date.
- **No slow-link warning for a port that can do no better.** An uplink
  under 1 Gbit/s warned for good on a router with Fast Ethernet ports
  or behind a 100 Mbit/s modem. The warning now stays away when the
  link runs at the fastest speed both ends offer.
- **Qualcomm QSDK radios from the wireless config** (#138,
  [@milkman-wang](https://github.com/milkman-wang)). On firmware whose
  radios are driven by `qcawificfg80211` (QWRT) the dashboard listed no
  Wi-Fi; it now reads the networks from the wireless configuration and
  shows Wi-Fi 6 and 7 radios as such.
- **Firewall overview: a negative prefix length is a rule in effect**
  (#144, [@FanxJK](https://github.com/FanxJK)). A rule that matches an
  address by its last bits, such as `::1234/-64`, was listed under "Not
  in effect" as refused by firewall4, which loads it. The overview now
  reads a prefix length the way firewall4 does.
- **Tables: the title of an actions column lines up with its buttons**
  (#143, [@VIKINGYFY](https://github.com/VIKINGYFY)). "Static Lease"
  over the leases' buttons was right-aligned, apart from every other
  title, wherever the button is the wider of the two.
- **Smaller fixes.** A client's Radio row no longer prints "channel 0 ·
  20 MHz" for a radio whose channel is not known; the storage check
  reads the root filesystem by name.
- **Translations.** German is new ([#142](https://github.com/anothaDev/luci-theme-vantage/pull/142),
  [@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)): the
  dashboard, the theme and the access points page, as
  `luci-i18n-vantage-de`, `luci-i18n-vantage-theme-de` and
  `luci-i18n-vantage-aps-de`. Russian covers the new texts and the
  access points page (`luci-i18n-vantage-aps-ru`).

## 1.0.21 - 2026-11-19

- **Dashboard: the client lists keep their order** (#132,
  [@comozen](https://github.com/comozen)). The Wi-Fi list was in order
  of live traffic and the wired one in order of last heard, so the rows
  changed places at every refresh. Both now start in name order, and the
  column you click is remembered in that browser.
- **Appearance: Motion when not in focus** (#131,
  [@smallprogram](https://github.com/smallprogram)). Since 1.0.19
  nothing moves while another window has the focus. A new option under
  the gear, off by default, lets the dashboard, the refresh dot and the
  login page keep moving then, for a dashboard kept in view beside other
  work. A hidden tab, reduced motion and Low-power router still stop
  motion.
- **Network path: a device can no longer pass for the gateway by
  claiming its address.** The dashboard took the last device that
  claimed the gateway's address for the gateway, and one ARP packet from
  any LAN or guest device was enough to claim it: that device was then
  marked as the gateway among the wired hosts, and its port could be
  taken for the uplink. The gateway is now the device the line itself
  hears; where two cannot be told apart, none is marked. Not told apart:
  a device on the uplink's own network that replaces the gateway's
  entry (ARP spoofing).
- **Network path: each line shows its own address** (#88). Two lines of
  one provider, such as two PPPoE sessions, end at the same gateway, so
  both showed the same address. A line now shows its own IPv4 address,
  with the gateway in its tooltip and details; this device shows its LAN
  address. An access point's path is unchanged.
- **Tables: numbers and addresses stay on one line in every language**
  (#111, [@VIKINGYFY](https://github.com/VIKINGYFY)). Under a translated
  column title, a value such as a lease's remaining time ("11h 50m 29s")
  wrapped.
- **Dialogs: wide dialogs are wide again** (#128,
  [@smallprogram](https://github.com/smallprogram)). The maps of banIP
  and adblock and the Wireless scan ask for a dialog 90% wide; the theme
  held them at its own width.
- **Russian translation** (#135,
  [@akorshun](https://github.com/akorshun)), dashboard and theme:
  `apk add luci-i18n-vantage-ru luci-i18n-vantage-theme-ru` (24.10:
  `opkg install` the same two). See
  [Languages](docs/INSTALL.md#languages).

## 1.0.20 - 2026-11-12

- **rpcd no longer crashes on MediaTek mtwifi routers** (#124,
  [@zy912172991-cell](https://github.com/zy912172991-cell)). 1.0.19's
  dashboard asked rpcd for the radios' channel survey on every refresh,
  and rpcd calls a function that only libiwinfo's nl80211 backend has:
  on any other, such as MediaTek's mtwifi in the mt798x builds, each
  refresh crashed rpcd and took LuCI down with it. Vantage's own plugin
  now reads the survey from the kernel, and only for interfaces that
  cfg80211 drives. The dashboard's read permission (`luci-app-vantage`)
  no longer grants `iwinfo survey` and grants `luci.vantage survey`
  instead; the app now depends on `ucode-mod-nl80211`. **If 1.0.19 took
  LuCI down on your router, close every LuCI tab and upgrade over SSH:**
  `apk update && apk add --upgrade luci-app-vantage luci-theme-vantage`
  (24.10: `opkg update && opkg upgrade luci-app-vantage
  luci-theme-vantage`), then `/etc/init.d/rpcd restart`.
- **Dashboard: radio cards wide enough for their channel** (#122,
  [@VIKINGYFY](https://github.com/VIKINGYFY)). The radio cards widen
  together, up to 240 px, when a label such as "Ch 128 · 160 MHz" needs
  it, instead of cutting it off.
- **Dashboard: the uplink's link rate on a line of its own when needed**
  (#122). When the uplink card's line does not fit, the link rate moves
  whole to the next line instead of breaking after "Gbit/" or inside
  "链路".
- **Wireless: a tidier list** (#122). No empty band above the first
  radio, a network's second line starts under its name, radios are
  separated by one line instead of two, and the signal in a network's
  status keeps one width, so the details beside it no longer move.

## 1.0.19 - 2026-11-11

- **Dashboard: less router work again** (#101,
  [@Groupguanfang](https://github.com/Groupguanfang)). Radio details
  (16-22 ms a radio on an access point) are asked every 30 seconds, or
  at once when a radio's channel or state changes; the noise floor still
  comes every poll, from the radio's channel survey (1.5-2 ms); device
  names from the DHCP leases every 30 seconds, and right after a device
  appears. On a 4-core access point a minute of polling went from about
  850 ms of CPU to 490 ms. The dashboard's read permission
  (`luci-app-vantage`) now also grants `iwinfo survey` (read-only).
- **Dashboard: wired devices on routers with a switch chip** (#101). The
  full read of the bridges' device table also has the switch driver read
  its chip's own table (29 ms on a MediaTek MT7981); it now runs only
  when a device joins, leaves or changes port, or every 30 seconds, and
  most refreshes read the kernel's own copy (0.1 ms).
- **Dashboard: the CPU card no longer says "Measuring"** (#101). Until
  its first reading, about a second after the page opens, it shows this
  browser's last reading of the router (under ten minutes old) or 0%.
- **Dashboard: Wi-Fi clients on a router keep their IPv4 address**
  (#110, [@MohdMusab](https://github.com/MohdMusab)). They were filtered
  by the internet line's subnet, so they showed only an IPv6 address and
  reverse DNS and mDNS could not name them.
- **Lighter motion.** The pulses (the status circle's ring, the Live
  beat, the top bar's refresh dot on every refreshing page) and the
  network path's backdrop move 15-20 times a second instead of 60, and
  look the same: the browser draws far fewer frames for them.
- **Appearance: options of equal width**; "Grid packets" is now "Grid".

## 1.0.18 - 2026-11-10

- **Dashboard: much less work for the router** (#101,
  [@Groupguanfang](https://github.com/Groupguanfang)). The dashboard's
  server side rebuilt its text patterns on every check, which cost
  milliseconds each on a router, and radio details were asked once a
  network instead of once a radio: on a 4-core access point a whole
  5-second poll went from about 180 ms of CPU to 70 ms (the dashboard's
  own calls from about 120 ms to 15 ms), with the same answers. A reload
  no longer polls twice or reads the page's own build as the CPU load, so
  the CPU card stops jumping to 100% on every refresh.
- **Dashboard: Low-power router** (#101). Appearance → Low-power router
  (with the dashboard; off by default) keeps the live numbers but asks
  for the slow parts (Wi-Fi state, radio details, temperatures, wired
  hosts) every 30 seconds, drops the network path's backdrop and moving
  dots and the login page's particles, and after 5 minutes without input
  refreshes every 30 seconds until you touch the page again.
- **Dashboard: a far-away device needn't warn** (#110,
  [@MohdMusab](https://github.com/MohdMusab)). A device's details have
  "Don't warn about its signal": its weak signal then stays out of the
  Signal warning, for every browser. It is kept beside the names in
  `/etc/config/vantage`, through the dashboard's names permission
  (`luci-app-vantage-names` now also grants `luci.vantage set_quiet`).
- **Dashboard: a radio you switched off is no warning** (#110). The Wi-Fi
  card still says it is off.
- **Theme: a one-click light/dark switch and a gear for Appearance**
  (#109, [@Gimenz](https://github.com/Gimenz)). The sun/moon cycles
  automatic, the look your system doesn't use, the one it does; the gear
  next to it opens Appearance. The hostname · model chip opens Status →
  Overview.
- **Check for updates works.** The package build's minifier changed one
  pattern, so the check could never read the list on a router (#109).
- **Theme: wide screens** (#113,
  [@smallprogram](https://github.com/smallprogram)). Past about 1920
  pixels the content column grows with the window, up to 2400 pixels,
  instead of leaving most of a 2K or 4K screen empty.
- **Theme: PassWall's node list is opaque again** (#112,
  [@trosh2023](https://github.com/trosh2023)). Since Chrome 135 it copied
  a see-through colour from the selected option.
- **Theme: logins with a second factor** (#114,
  [@yipush](https://github.com/yipush)). With LuCI's authentication
  plugins (luci-plugin-2fa, after 25.12) the login page shows their
  fields, guidance and errors, and their own content.
- **Motion stops while you're in another window**: the dashboard's
  moving parts and the top bar's refresh dot stand still until the window
  has the focus again; the numbers keep updating.

## 1.0.17 - 2026-11-08

- **Install commands stop when a check fails.** Each pasted block now
  chains its steps, so a key or file that doesn't match its published
  SHA-256 stops it before anything is trusted or installed. On 24.10 the
  key is checked by its file's SHA-256: the `usign -F` fingerprint is
  stored in the key itself and proved nothing. Files are fetched into a
  private `/tmp/vantage` folder, and Uninstall now also removes the
  signing key and the feed line, on both package managers.
- **Theme: the pulse is back** (#100,
  [@smallprogram](https://github.com/smallprogram)). The dashboard's
  status circle pulses slowly while all is fine and faster when something
  needs attention, and the top bar's refresh dot does the same: soft green
  while refreshing, amber and faster on a warning or while reconnecting,
  red on an error. The login page has no dot.
- **Theme: the login page shows the router's hostname** instead of
  "Authorization Required" (#100).
- **Theme: a name next to the logo** (#100). Appearance → Next to the
  logo shows the hostname or the model beside the logo; the default stays
  the logo only.
- **Installed version and a Check for updates button** (#102,
  [@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)). The
  dashboard's System tile and Appearance show the version. Check for
  updates reads the project's package list from your browser, only when
  you click it, without cookies or a referrer; nothing installs by itself.
- **Theme: the memory meter on Kwrt** (#103,
  [@keriesli](https://github.com/keriesli)). Status → Overview showed
  100% available and 0 B in use with luci-mod-status builds that have no
  "Total Available" row; those are read too now, swap included.
- **Dashboard: on routers without Wi-Fi the network path shows the Wired
  branch** (#98, [@VIKINGYFY](https://github.com/VIKINGYFY)), with its
  hosts, as on Wi-Fi devices.
- **Theme: text fields in tables keep their width** (#106,
  [@elonnzhang](https://github.com/elonnzhang)). A column with a short
  header, such as Name and Path in Network Shares, shrank to a sliver
  and hid its value.
- **Dashboard: pausing stops the motion.** Paused from the top bar's
  refresh pill, the status ring, the flow dots and the backdrop stand
  still; the CPU reading starts over on resume.
- **Dashboard: history stays with one login.** The charts' history kept
  in the browser tab is dropped at logout and ignored by another login in
  the same tab.

## 1.0.16 - 2026-11-06

- **Theme: Appearance is saved on the router** (#89,
  [@smallprogram](https://github.com/smallprogram)). The colour mode
  (auto, light or dark), the login page's background and the dashboard's
  network path background were kept in each browser, so another computer
  showed the defaults. They are now saved in `/etc/config/vantage_theme`
  and the same in every browser, the login page included, from the first
  paint. With the theme installed, the dashboard's layout and chart style
  are saved there too, when you press Done under Customize; each screen
  size keeps its own layout. A browser keeps its earlier picks until
  someone changes the setting. Saving needs the theme's new rpcd group,
  `luci-theme-vantage` (root has it), which may write that one config
  only; without it a
  change stays in that browser, as before, and Appearance says so. Logins
  already open get the group too, when the install reloads rpcd.
- **Dashboard: right download rate on PPPoE with flow offloading** (#92,
  [@Omoinemie](https://github.com/Omoinemie)). Offloaded downloads skip
  `pppoe-wan`'s counters, so the uplink read a few kbit/s during a speed
  test. A PPPoE line now counts on the port under it.
- **Dashboard: the network path at medium widths.** Between about 860 and
  1050 pixels the rates slid under the device card and a long tag ran out
  of its card.
- **Esc in the Ctrl K search stays there.** It also closed a drawer behind
  the search.
- **Dashboard: every line to the internet in the network path** (#88,
  [@Bryce199805](https://github.com/Bryce199805)). With two or more WANs
  (failover by metric, or mwan3) the path showed one, and on a router
  without Wi-Fi the others appeared among the local networks. Every up
  interface with a default route of its own now sits on the internet
  side (the main one and up to four more), each with its own wire into the
  device and its live rates, and opens its own details; the one whose
  default route has the lowest metric is marked "default route", and on a
  tie the one the kernel takes (with mwan3, its own rules decide where
  traffic goes). IPv6 on the same device, on the port under a PPPoE
  session (`wan6`), or through 6rd, 6in4 or 6to4 stays part of its line. The throughput chart has a row
  per line, and each line keeps its own history across a failover. A WAN
  that is down shows nowhere until it comes up again. With one line the
  path is as before.
- **A full-tunnel VPN is drawn as a tunnel through the line.** When
  ordinary traffic goes through a VPN (WireGuard, OpenVPN, GRE, ...), the
  path shows the line it leaves by with the tunnel on its wire: a lock and
  the VPN's name under the line's rates, "default route via vpn" beside
  other lines, and the tunnel and its own rates in the line's details. The
  VPN no longer stands in for the line, and it shows on routers with
  Wi-Fi too, where the networks are not listed. Which route wins comes
  from the kernel (a new read-only `luci.vantage routes` asks it which
  route it takes to the internet, as `ip route get` does, one lookup for
  IPv4 and one for IPv6): with a VPN and a WAN of the same metric, as
  WireGuard and DHCP leave them, the kernel keeps the route added last,
  which netifd's list cannot tell, and OpenVPN adds its own. Without that
  answer, only a VPN with a lower metric than the line's counts. An IPv4
  VPN over an IPv6-only line rides it too. A VPN that holds the only
  default route is still the uplink; a backup VPN, one in its own routing
  table, and OpenVPN's `redirect-gateway def1` stay among the networks.
  With several lines the tunnel is drawn on the main one.
- **The throughput chart stops flipping to "collecting".** With five
  minutes of history, its subtitle kept switching between "last 5 min" and
  "collecting · 4 min of data", because the oldest sample kept is usually a
  few seconds short of five minutes.

## 1.0.15 - 2026-11-04

- **The dashboard and LuCI's pages look like one product.** The dashboard
  takes the theme's buttons, focus ring, tabs (the Wi-Fi/Wired switch),
  tables, menus and phone sheet, the same status colours on every
  Firewall tab and one blue meter for memory and storage, with one scale
  of weights and corners in both packages.
- **Vantage's dashboard goes with Vantage's theme** (#83,
  [@smallprogram](https://github.com/smallprogram)). With both packages
  installed and another theme selected, such as Argon, the dashboard
  still opened after login and looked broken in that theme. Dashboard
  and the page after login now open LuCI's own: Status → Dashboard when
  `luci-mod-dashboard` is installed, otherwise Status → Overview.
  Installed without the theme, the dashboard still works under any
  theme.
- **Health cards with their own icons and a picture each.** The six
  cards above the network path all carried the same check mark. Each now
  has its own icon in the corner (port, CPU, memory, Wi-Fi, signal,
  storage), coloured only when it needs attention, and a picture along
  its bottom edge: the last minutes of download and CPU, how full memory
  and storage are, the Wi-Fi clients by band (or each radio's airtime
  where the driver reports it), and how the clients' signals spread.
  Signal shows the weakest client instead of "All good".
- **Uplink traffic and CPU update every 2 seconds** instead of every 5,
  on the cards, the network path and the throughput chart. They are two
  small reads of their own (CPU times and the uplink's counters); the
  rest of the dashboard still refreshes every 5 seconds, and nothing
  polls while the tab is hidden.
- **The throughput chart's minute labels stay put** (#71,
  [@HyperdrivzZ](https://github.com/HyperdrivzZ)). While the five minutes
  of history filled, the time axis stretched with it and "−2 min" slid
  into "3 min ago" on a phone. The axis is now always five minutes, and
  the lines start part way across until the history is full.
- **The network path's background is under Appearance**, next to the
  login page's, instead of in the dashboard's Customize bar. A dashboard
  installed without the theme keeps it under Customize.
- **Less repetition on the dashboard.** The four numbers under the network
  path, which repeated the cards, are gone, and so are the hints and the
  "which is fine" notes. A device without a name is "Private device" next
  to its MAC address and "Private device 53:0F" where it has one line.
  Rates in rows carry their unit, link speeds read "2.5 Gbit/s" on the
  cards and in the details, and only open or weak networks show a lock. Noise and
  airtime rows appear only where the driver reports them. Nothing pulses
  while everything is fine, and under the Vantage theme the dashboard's
  own Live pill shows only when updates pause or fail.
- **The network path is open on phones.** It used to start folded, with
  the four numbers that are now gone as its summary. I'd like feedback on
  this one: tell me in an
  [issue](https://github.com/anothaDev/luci-theme-vantage/issues) if
  you'd rather it started folded. A fold you choose is still remembered.
- **Firewall:** reject and drop are no longer painted red, on Overview or
  in General Settings' policies; only an internet zone that accepts input
  is, in red on both. Overview's admin warning names the service and port
  it lets in (SSH, Telnet, HTTP, HTTPS), and addresses wrap instead of
  losing their port on a phone.
- **Less repetition in the shell.** A breadcrumb title shows once
  ("System", not "System › System"), the palette names each category
  once and "wire" finds the Wireless pages rather than eight firewall
  pages, the rail's flyouts drop their counts and Ctrl K footer, the host
  chip leaves out a name the other contains, and the word "Vantage" is
  gone from the rail and the login page. Storage bars label their total.
- **The shell's dots stay still.** The auto-refresh pill has a still
  dot (a pause or play sign on narrow screens), and Status → Overview
  marks only boxes that are down, not every one that is up.
- **File Manager in dark mode** (#84, [@QiuSimons](https://github.com/QiuSimons)).
  `luci-app-filemanager` brings a light palette of its own, so its status
  bar was a white band with unreadable text and a hovered row washed out;
  they take the theme's colours now.
- **Fixes:** theme buttons render at their intended weight, pages before
  login are titled "LuCI" instead of "LuCI · LuCI", a page that does not
  exist says "Not found" instead of "Administration", the memory bar
  clears when memory stops being reported, switching Clients between
  Wi-Fi and Wired no longer leaves a tall empty tile for 30 s, and the
  address follows when you open a client from a radio's details.

## 1.0.14 - 2026-11-03

- **The spinner while changes are applied turns smoothly** (#71,
  [@HyperdrivzZ](https://github.com/HyperdrivzZ)). LuCI rebuilds the
  "Applying configuration changes… 89s" notice every second, and the
  spinner started over from the top each time.
- **Software on a phone** (#71). The Actions buttons wrap instead of
  running past the card, which made the page wider than the screen and
  pushed its dialogs off the right edge, and a package's dependency tree
  wraps inside its dialog instead of cutting off the status labels.
- **"Signal · 3 weak" lists all three** (#71). With more than one weak
  client, the dashboard's Signal check opens the clients list on its Weak
  signal filter instead of only the weakest client's details.
- **Wireless's Associated Stations stay in their card** (#74,
  [@kylesean](https://github.com/kylesean)). LuCI 25.12 now puts the list
  in a section of its own, and with names and addresses in Host it ran
  past the card's edge on narrower desktop windows. The rate lines wrap
  when space runs short, and on 25.12 the card scrolls if it still
  doesn't fit.
- **Vantage's dashboard and `luci-mod-dashboard` side by side** (#77,
  [@smallprogram](https://github.com/smallprogram)). Both use the
  `admin/dashboard` menu entry, and LuCI showed its own dashboard there.
  Vantage's now opens after login, and LuCI's is under Status →
  Dashboard.
- **Dashboard: its stylesheet comes from the browser's cache** until a
  package changes, versioned the way LuCI versions its scripts, instead
  of being rechecked with the device on every page load.
- **LuCI 25.12's apply warnings read again.** "Connectivity change",
  "Configuration changes have been rolled back!" and "Device
  unreachable!" put their title, text and any buttons side by side, the
  text squeezed into a narrow column; they stack now, the buttons on the
  right.

## 1.0.13 - 2026-11-02

- **Dashboard: a port's traffic on its node** (#67,
  [@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)). Each port
  node in the network path's Wired branch shows the port's live traffic,
  and a device on a shared port (a switch or another access point behind
  it) shows the port's total in its details, under "Not counted per
  device". It stays the port's: no device gets a share of it.
- **Dashboard: the switch ports behind a swconfig VLAN** (#67). Where a
  port is a VLAN on a swconfig switch (`eth1.1` on routers with a
  hardware switch), a device's details list the VLAN's switch ports and
  their links, from LuCI's own switch port state, asked at most every
  30 seconds. Ports are named as swconfig numbers them ("Port 1") unless
  the board description numbers them per role ("LAN 2"). When only one of them has a link, the devices behind it get
  that port's speed instead of the switch's link to the CPU. Which port
  each device is on stays unknown otherwise. The app's read permission
  gains `luci getSwconfigPortState`.

## 1.0.12 - 2026-11-01

- **Dashboard: an animated network path.** The path's dot grid carries
  packets now, the login page's "Grid packets": downloads run from the
  gateway's side, uploads back, more and faster with the live uplink
  rate. Under Customize, "Network path background" switches to the
  login page's starfield, streaming out of the device's node, or turns
  it off. It runs at 20 frames a second on a quiet uplink and up to 30
  on a busy one, pauses while another window has the focus, the tab is
  hidden or the tile is out of view, and stands still with reduced
  motion.
- **Dashboard: a jump from the network path stops below the top bar.**
  Clicking an SSID, Wired or port node scrolled the Clients tile's head
  under the sticky top bar.
- **Dashboard: the numbers under the network path stay in their cells**
  on a phone; a long line such as the clients per band ends with "…"
  instead of running into the next cell.
- **Dashboard: wired devices** (#62,
  [@HyperdrivzZ](https://github.com/HyperdrivzZ)). The Clients tile now
  lists the devices on Ethernet ports too, with a Wi-Fi/Wired switch
  where a device has both: name, address, vendor, port, link speed and
  live traffic for a device alone on its port, and when each was last
  heard. Routers without Wi-Fi get the Clients tile for them, and the
  network path shows a Wired branch with a node per port. The quick
  filters moved into a menu at the end of the search box, so the tile
  fits on a phone. Wired devices get reverse DNS names and vendors like
  Wi-Fi clients, and those on a bridge VLAN their network and address;
  devices reached through the uplink port are tagged Upstream. At most
  128 are listed per port, and none when the bridges have learned 4,096
  addresses or more, so a flood of made-up addresses cannot exhaust the
  device's memory.
- **Dashboard: the right uplink port on a bridge with several.** An
  access point whose LAN bridge has more than one Ethernet port took the
  first one as its uplink, for the uplink's traffic, link speed and
  "No link" check. It now takes the port the bridge learned the gateway
  on (also over IPv6, and through a VLAN on the bridge), else one with a
  link.
- **Dashboard: Wi-Fi on firmware without netifd's wireless status** (#60,
  [@bakaranadnan-a11y](https://github.com/bakaranadnan-a11y)). Vendor
  drivers that bypass netifd, such as MediaTek's mtkwifi on GL.iNet
  firmware, left the Wi-Fi section empty. The radios and networks now
  come from the wireless configuration there, with run state from
  iwinfo, and a configured Wi-Fi 7 (EHT) mode is shown even when the
  driver reports Wi-Fi 6, also where netifd answers but lists no radio.
  OpenWrt's own drivers are read as before.
- **Firmware upload: the progress bar fills its dialog** (#59,
  [@VIKINGYFY](https://github.com/VIKINGYFY)), and the upload dialog's
  Cancel and Upload buttons sit on the line with Browse….
- **Realtime Graphs on a phone:** the current, average and peak values
  of each line get a row each instead of running into each other.

## 1.0.11 - 2026-10-30

- **Dashboard: the uplink in use when there are several** (#56,
  [@wolvth](https://github.com/wolvth)). With two WANs the dashboard
  showed the one named wan, even when traffic left through the other,
  preferred by its lower metric. It now picks as the kernel does for
  ordinary traffic: a default route in the main table, IPv4 before IPv6,
  then the lowest metric; the name only breaks a tie. With DS-Lite or
  MAP-E it shows the IPv6 line, not the tunnel.
- **Dashboard: temperature** (#56). The CPU check and the System tile
  show the hottest temperature sensor, and the tile's tooltip lists each
  one. A new read-only plugin method, `luci.vantage thermal`, reads the
  thermal zones in `/sys/class/thermal` and nothing else; LuCI grants it
  at login, so the reading appears after your next login. A device
  without thermal zones shows none.
- **Theme: login page backgrounds and an Appearance menu.** Behind the
  login form, lime packets run along the grid lines (the default) or a
  starfield flies past, and logging in speeds them up. One canvas and no
  libraries; it pauses while the window is in the background and stays
  still with reduced motion. The colour-scheme button in the header now
  opens an Appearance menu: colour (auto, light or dark) and login
  background (grid packets, starfield or none), kept per browser; the
  command palette (Ctrl+K) offers both.
- **Theme: field help.** Descriptions use the full width of the form
  (#51, [@VIKINGYFY](https://github.com/VIKINGYFY)). Help that needs
  more than one line folds to its first line, ending after the first
  sentence where that fits, and the ⓘ beside it opens the whole text.
- **Theme: dropdowns.** In Chrome, Edge and other Chromium browsers,
  plain dropdowns such as Language and Design open a themed list; on
  them ↓ opens the list instead of stepping to the next value, as
  Chromium handles styled lists, and Escape in a dialog closes only the
  list. Firefox and Safari keep their own list, now with readable
  colours. LuCI's dropdowns in a card that scrolls sideways open at full
  height below the field (DHCP and DNS → Log facility, Firewall →
  offloading), Save & Apply's menu reaches "Apply unchecked" by
  keyboard, and lists on touch screens stay on screen. The Network →
  Diagnostics dropdowns open past their card and no longer jump while
  they open (#55, [@VIKINGYFY](https://github.com/VIKINGYFY)).
- **Theme: phones.** The bottom bar brings a clipped active entry into
  view after every page load (#47, #48,
  [@LianXia233](https://github.com/LianXia233)).
- **Theme: layout fixes** ([@VIKINGYFY](https://github.com/VIKINGYFY)):
  no extra gap under a status card header above a table (#49);
  multi-line editors such as Scheduled Tasks fill their form column
  (#50); progress bar labels stay clear of the heading above at larger
  font sizes (#52); read-only log dialogs widen to 1080 px (#53); wide
  tables such as DHCP leases scroll inside their card instead of being
  cut off (#54).

## 1.0.10 - 2026-10-28

- **Simplified Chinese for the theme**, shipped as
  `luci-i18n-vantage-theme-zh-cn`, and a reworked, complete dashboard
  catalogue (#40, [@ntbowen](https://github.com/ntbowen)). Words another
  package translates differently, such as luci-app-oaf's "Free" (a free
  tier), have a context of their own, so the dashboard keeps its own
  wording; words LuCI itself translates still come from LuCI in every
  language. The Status → Firewall flow chart's labels can now be
  translated; before, none of them could.
- **Larger text no longer breaks a few layouts** (#39), as with
  Firefox's minimum font size, common for Chinese:
  - Status → Overview, Port status: the boxes fill their column and
    share one height, so a counter no longer wraps and pushes its box
    above the others on ImmortalWrt.
  - Folded field help and page intros show their whole first line;
    the bottom was cut off.
  - A table card that scrolls sideways no longer scrolls up and down by
    a few pixels, and a table in a nested section (HomeProxy's
    subscriptions) keeps the bottom of its last row (#43,
    [@VIKINGYFY](https://github.com/VIKINGYFY)).
- **Theme: a card ending in a paragraph** (HomeProxy's status) has the
  same space below the text as above it (#44,
  [@VIKINGYFY](https://github.com/VIKINGYFY)).
- **Theme: buttons and tabs** (#42, [@VIKINGYFY](https://github.com/VIKINGYFY)).
  LuCI's plain action, reload, edit, find, link and download buttons
  (Open, Restart and Refresh in add-ons such as AxonHub) are outlined in
  the accent, as Bootstrap outlines them; in table rows only Edit is, so
  rows of buttons (System → Startup) stay plain. The selected tab
  carries the accent in its text and ring.
- **Theme: Status → Overview, Port status.** Each port shows a link dot
  by its name and its speed as the figure; a port without link is
  muted. The ▲ sent and ▼ received arrows take the dashboard's upload
  and download colours, the zone is a plain bar, and LuCI's port
  picture, which only repeated the link state, is hidden. A PoE port's
  power line is readable in dark mode; it was black on black.

## 1.0.9 - 2026-10-20

- **Status → Firewall as a flow chart.** A Flow / Rules table switch over
  LuCI's page; LuCI's tables are one click away. One chart shows the way
  a packet takes (prerouting, then input, this device and output, or
  forward, then postrouting), which steps drop unmatched packets or have
  rules that drop some, and ingress, bridge and egress chains where a
  packet meets them. A second row shows traffic bridged between ports,
  such as Wi-Fi and LAN on an access point, which never reaches the
  forward chain, and says when no bridge chain filters it; a note says
  when flow offloading lets established connections skip the chains.
  Below, each chain lists its rules as steps: fw4's rule name, the
  conditions as LuCI words them, the verdict and the traffic matched; a
  jump opens the chain it jumps to in place, and a return or the end of
  a chain names where the packet goes next. It reads the ruleset with
  the command and permission LuCI's page already uses.
- **Dashboard: Top talkers keeps its height.** It shows the top three,
  always three rows tall, names on one line; before, it grew with every
  extra talker or long name and took long to shrink back.
- **Dashboard: the throughput chart picker's open list** is drawn like
  the theme's dropdowns in Chromium (rounded, themed, current choice
  marked) and keeps one width whatever is chosen.
- **Dashboard: the uplink is the interface carrying the default route.**
  Interfaces named `wan`, `wan6` or `*wan*` still win among those, so
  routers are unchanged. An access point whose WAN port was bridged into
  LAN and kept an up, unmanaged `wan` interface no longer shows "No
  default route" and keeps its gateway, DNS and management address. A
  router whose WAN has no default route of its own, with all traffic
  routed through a VPN tunnel, now shows the tunnel as the uplink, with
  its counters and addresses, labelled Gateway instead of Internet.
  (#32, [@ronger-x](https://github.com/ronger-x))
- **Tooling:** the device recorder is no longer part of the repository.
  The replay's README describes the recording format instead; the request
  policy it shared with the replay moved to `dev/replay/policy.js`.

## 1.0.8 - 2026-10-15

- **OpenWrt 24.10.** Signed `.ipk` packages and an opkg repository next
  to the 25.12 apk one, built with the pinned 24.10.8 SDK. The 24.10
  signing key is in `keys/vantage-24.10.usign.pub`; its fingerprint is in
  the [install guide](docs/INSTALL.md#openwrt-2410). Tested on a 24.10.8
  router without Wi-Fi: install, upgrade, removal, tampered index refused.
- **Theme:** an opkg upgrade keeps Vantage selected; before, the theme's
  removal script could switch LuCI back to Bootstrap during the upgrade.
- **Security:** fixes for the Low findings of the 1.0.7 review. The
  dashboard prunes per-client signal history and reverse-DNS results it
  no longer needs and caps the addresses kept per host hint; the name
  plugin's `set_alias` reverts its staged change after a failed commit;
  the spec states that DHCP, mDNS and WPS names are self-reported by the
  client and that an alias always wins.
- **Release signing** runs only in the approved `release-signing`
  environment and only for `v*` tags.

## 1.0.7 - 2026-10-15

- **Firewall overview reads the config the way firewall4 does.** Zones
  match on devices, not network names (a modem's dynamic `wan_4` is no
  longer "in no zone"); a redirect to any of the router's own addresses
  is local; an ipset restricts the source only when it matches the
  source; every zone option fw4 parses is validated and a value fw4
  refuses skips the zone; disabled zones do not exist; IKE/ESP/AH to the
  router is an opening; a ubus error is a failed read, never "Nothing is
  open". When a setup is beyond what the page checks (shared internet
  devices, covered subnets, sets a service defines) it says so and lists
  the settings to check instead of guessing (#28).
- **Theme, row action menus:** a row folds its buttons into a ⋯ menu
  only when it has a main action (Edit, else the highlighted one) and at
  least two others; Add, highlighted and an app's own buttons stay
  visible, so Wake on LAN, Startup, Processes and radio rows are back to
  their 1.0.5 layout. The menu shows LuCI's busy state, closes on Escape
  and Tab, follows label and disabled changes, and never covers its own
  button.
- **Theme, firewall pages:** badge text keeps 4.5:1 contrast on hovered
  rows; switched-off rules are greyed instead of faded; the zones table
  fits down to about 880 px and wide tables show a scroll shade; the
  rule on/off box has a 44 px target on phones; port status tooltips are
  no longer clipped (#26).
- **Theme, other LuCI versions:** Status → Firewall (nftables) and the
  log filters of LuCI 26.x are styled; OpenWrt 24.10's Status overview
  and its firewall tables (which render no name cell) display correctly;
  fixes from a sweep of OpenWrt 25.12.5 (Interfaces tooltip, crumb caret,
  phone cards, Diagnostics, Software, Connections, Repo Public Keys,
  forms).
- **Dashboard:** lane charts label each lane at its top; the chart
  picker spans the bar on phones; links to pages the router lacks are
  hidden; narrow tiles get a one-row handle bar; the CPU sparkline moves
  under the numbers when narrow; restored history is bounded to the
  rate ceiling.
- **Docs:** the install guide and security policy describe 24.10. The
  Simplified Chinese catalogue covers the new strings.

## 1.0.6 - 2026-10-14

- **Dashboard: five throughput chart styles** under Customize: overlaid,
  log scale, mirrored, separate lanes and the previous one (the chart
  part of #7).
- **New Network → Firewall → Overview tab** (`luci-app-vantage`): what is
  open from the internet, which zone reaches which, what is switched off
  or ignored, and warnings for the risky cases, each item linking to the
  LuCI page that changes it. Read-only; shown only to sessions that hold
  LuCI's `luci-app-firewall` group. The app grants nothing new.
- **Theme, firewall pages:** verdicts and policies are coloured badges,
  with a warning colour where the internet-facing zone accepts traffic;
  rules that are off are dimmed; table rows with three or more actions
  put the extra ones under a ⋯ menu.

## 1.0.5 - 2026-10-13

- **Theme: one tab style at every level** (a segmented control that
  wraps instead of scrolling tabs out of sight); page tabs sit at the top
  of the content and the current breadcrumb becomes a page switcher, a
  dropdown or the bottom sheet on phones (#21).
- **Theme, phones and add-ons:** the bottom bar reaches every category
  and keeps its layout; phone cards keep their names and grow with their
  content; modal tables become cards; adblock and banIP follow the theme
  toggle; Save & Apply opens upwards; wide tables no longer scroll the
  page; visible focus on fields; log viewers take the full width;
  contrast fixes; tabs, crumbs and top-bar buttons meet 36/44 px (#22).
- **Lighter polling:** the "Refreshing" and "Live" pulses animate on the
  compositor; the dashboard updates in place and no longer forces a
  layout per poll (idle frames per 11 s: 637 → 12).
- **Dev tooling:** `dev/replay/addons.sh` renders 15 official LuCI
  add-ons with fixture data; `check_dom_sinks.js` also checks
  `el.animate()` keyframes.

## 1.0.4 - 2026-10-12

- **Theme: calmer forms.** One control height for fields, buttons, tabs
  and chips, 36 px with a mouse and 44 px on touch, with 16 px text in
  touch fields; a 180 px label column and fields up to 360 px; one look
  per tab level; a type scale shared with the dashboard. Field help and
  long page or section intros fold to their first line with an (i)
  button; a heading that only repeats the breadcrumb is hidden visually
  and kept for screen readers (#18).
- **Theme, Channel Analysis:** the device's own network is drawn in the
  accent colour.
- **Fixes:** "Generate QR" was a blank tile; tables in nested sections
  had a stray scrollbar.
- Screenshots retaken for the new sizes and tabs.

## 1.0.3 - 2026-10-12

- **Fix stale dashboard styles after an upgrade:** the app stylesheet is
  revalidated on every load, so a browser no longer keeps the 1.0.1
  sheet after upgrading (broken layout controls, overlapping scale
  labels).
- **Throughput chart:** download and upload in their own colours in
  every row, a legend, coloured arrows in the readouts and a tooltip
  with one row per direction (#14).
- Simplified Chinese: "Uplink" translated as the link, not as upload.
- Install guide: reload with Ctrl+Shift+R after an upgrade.

## 1.0.2 - 2026-10-11

- **Wired-only layout** for devices without radios: no empty Radios
  tile or Wi-Fi checks; the device's other interfaces show in the
  network path with live rates (#9, from #7). The replay gets `--wired`.
- **Mirrored throughput chart:** download above the middle line, upload
  below, each with its own scale, instead of a Download/Upload toggle
  (#10). The network path spans the row; System heads the right column.
- **Arrange the dashboard:** a Layout button lets you drag tiles, change
  their width or hide them; saved in the browser per screen size, with a
  reset to the default. Nothing is written to the device (#11).

## 1.0.1-r3 - 2026-10-01

- **Simplified Chinese** translation of the dashboard, shipped as
  `luci-i18n-vantage-zh-cn` (#1, [@ntbowen](https://github.com/ntbowen)).
- **Translation support:** each `po/<lang>/` becomes a language package
  (`luci-i18n-vantage-<lang>`, `luci-i18n-vantage-theme-<lang>`);
  `dev/i18n/update.sh` maintains the templates and catalogues with
  LuCI's own tools; CI checks they are current; the replay previews a
  language with `--lang` (#2).

## 1.0.1-r2 - 2026-09-28

- **Signed apk repository** published from CI to GitHub Pages, so the
  packages install and upgrade with `apk` without `--allow-untrusted`.
  Releases also carry `packages.adb`. The install guide documents the
  repository, the key fingerprint and upgrades; `docs/ROADMAP.md` added.

## 1.0.1 - 2026-09-28

First public release.

- **`luci-theme-vantage`:** icon rail with flyouts, bottom bar on phones,
  breadcrumb and page tabs, Ctrl+K command palette, light, dark and auto
  modes without a flash, host chip and indicator pills, its own login
  page, restyled stock pages, forms, tables, charts and status icons;
  system fonts and self-drawn icons, no CDNs.
- **`luci-app-vantage`:** the dashboard at `admin/dashboard` with health
  checks, the network path, live throughput, radio cards, clients with
  human names and an experience score, the client inspector, top
  talkers, wireless networks and the system tile. Read-only rpcd ACL;
  wireless data comes from the app's own rpcd plugin without keys; device
  names are the one write, through the plugin, into
  `/etc/config/vantage`.
- **Tooling:** read-only recorder, offline replay with a pseudonymising
  demo mode, reproducible SDK builds verified against the source, the
  test suite and the four security checks, GitHub Actions CI publishing
  releases only when the build matches the committed manifest.
