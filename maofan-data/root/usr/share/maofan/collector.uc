'use strict';
import * as fs from 'fs';
import { connect } from 'ubus';
import { cursor } from 'uci';
import { sample_conntrack_flow, prune_conntrack_flows } from './conntrack-accounting.uc';
import { discover_wans, sample_wan_counters, read_wan_device_counters } from './wan.uc';
import { query_wireless } from './wifi.uc';
import { canon_ip } from './iputil.uc';

const HISTORY_PATH = '/tmp/maofan-history.json';
const HISTORY_TMP = '/tmp/maofan-history.json.new';
const DAILY_RAM_PATH = '/tmp/maofan-daily.json';
const DAILY_RAM_TMP = '/tmp/maofan-daily.json.new';
const DAILY_FLASH_DIR = '/etc/maofan';
const DAILY_FLASH_PATH = '/etc/maofan/daily-stats.json';
const DAILY_FLASH_TMP = '/etc/maofan/daily-stats.json.new';
const DAILY_KEEP_DAYS = 7;
const CLIENT_KEEP_DAYS = 30;
const CLIENT_MAX_KNOWN = 128;
const DAILY_FLUSH_INTERVAL = 21600; // 6 hours to minimize flash writes
const NAT_PATH = '/tmp/maofan-nat.json';
const NAT_LOCK = '/tmp/maofan-nat.lock';
const DEVICE_INTERVAL = 30;
const DEVICE_HISTORY_POINTS = 16;
const DEVICE_TTL = 1800;
const PING_INTERVAL = 15;
const NAT_REFRESH_INTERVAL = 43200; // 12 hours (twice daily)
const NAT_RETRY_COOLDOWN = 300;
const WALLPAPER_PATH = '/tmp/maofan-wallpapers.json';
const WALLPAPER_LOCK = '/tmp/maofan-wallpapers.lock';
const WALLPAPER_REFRESH_INTERVAL = 21600; // 6 hours
const WALLPAPER_RETRY_STEPS = [20, 60, 180, 900]; // Progressive boot/failure backoff (#29)

let running = true;
signal('SIGTERM', () => { running = false; });
signal('SIGINT', () => { running = false; });

const cfg = cursor();
let configured_rate_device = cfg.get('maofan', 'main', 'rate_device');
let stun_host = cfg.get('maofan', 'main', 'stun_host') ?? 'stun6.gou.fan';
let auto_nat = (cfg.get('maofan', 'main', 'auto_nat') ?? '1') != '0';
let wallpaper_mode = lc(trim(cfg.get('maofan', 'main', 'wallpaper_mode') ?? 'bing'));
let wifi_query_mode = lc(trim('' + (cfg.get('maofan', 'main', 'wifi_query') ?? 'auto')));

let interval = +(cfg.get('maofan', 'main', 'interval') ?? 3);
if (interval != interval || interval < 1)
	interval = 3;
if (interval > 30)
	interval = 30;

let history_minutes = +(cfg.get('maofan', 'main', 'history_minutes') ?? 15);
if (history_minutes != history_minutes || history_minutes < 1)
	history_minutes = 15;
if (history_minutes > 60)
	history_minutes = 60;

const history_seconds = history_minutes * 60;
const max_samples = int(history_seconds / interval) + 2;

let bus = connect();

function ubus_call(obj, method, args) {
	if (!bus)
		bus = connect();
	if (!bus)
		return {};
	try {
		return bus.call(obj, method, args ?? {}) ?? {};
	} catch (e) {
		try {
			bus.disconnect();
		} catch (err) {}
		bus = connect();
		if (!bus)
			return {};
		try {
			return bus.call(obj, method, args ?? {}) ?? {};
		} catch (err) {
			return {};
		}
	}
}

function read_num(path) {
	let v = fs.readfile(path);
	return v == null ? null : +trim(v);
}

function read_uptime() {
	let raw = fs.readfile('/proc/uptime');
	if (!raw)
		return null;
	let parts = split(trim(raw), /\s+/);
	return length(parts) ? +parts[0] : null;
}

function read_cpu_ticks() {
	let raw = fs.readfile('/proc/stat');
	if (!raw)
		return null;
	let line = split(trim(raw), '\n')[0];
	if (!line)
		return null;
	let ticks = map(split(trim(line), /\s+/), v => +v);
	shift(ticks);
	return length(ticks) >= 4 ? ticks : null;
}

function calc_cpu(now_ticks, prev_ticks) {
	if (!now_ticks || !prev_ticks || length(now_ticks) != length(prev_ticks))
		return null;
	let total = 0;
	let limit = length(now_ticks) < 8 ? length(now_ticks) : 8;
	let diffs = [];
	for (let i = 0; i < limit; i++) {
		let d = now_ticks[i] - prev_ticks[i];
		if (d < 0)
			return null;
		push(diffs, d);
		total += d;
	}
	if (total <= 0)
		return null;
	let idle = diffs[3] + (diffs[4] ?? 0);
	let pct = 100.0 * (1.0 - (idle * 1.0) / total);
	if (pct < 0)
		pct = 0;
	if (pct > 100)
		pct = 100;
	return int(pct * 10.0 + 0.5) / 10.0;
}

function run_command(cmd) {
	let p = fs.popen(cmd, 'r');
	if (p == null)
		return '';
	let out = '';
	while (true) {
		let chunk = p.read(65536);
		if (chunk == null) {
			if (fs.error() == 'Interrupted system call')
				continue;
			break;
		}
		if (!length(chunk))
			break;
		out += chunk;
		if (length(out) > 2097152)
			break;
	}
	p.close();
	return out;
}

// Guard against nlbwmon 32-bit counter wraparound on PPE/NSS hardware offload (#52)
const U32_WRAP = 4294967296;
function clean_u32(bytes, pkts) {
	let b = +bytes || 0;
	let p = +pkts || 0;
	if (p >= U32_WRAP && b >= U32_WRAP && b < p * 40) {
		let w = int(p / U32_WRAP);
		b -= w * U32_WRAP;
		if (b < 0)
			b = b % U32_WRAP;
	}
	return b > 0 ? b : 0;
}

function read_nlbw_totals() {
	let raw = run_command('/usr/libexec/maofan-run accounting 2>/dev/null');
	if (!raw || !length(raw))
		return null;
	let usage = null;
	try {
		usage = json(raw);
	} catch (e) {
		return null;
	}
	if (type(usage?.columns) != 'array')
		return null;
	let cols = {};
	for (let i, k in usage.columns)
		cols[k] = +i;
	let totals = {};
	for (let row in usage.data ?? []) {
		let mac = lc(row[cols.mac] ?? '');
		if (!mac || mac == '00:00:00:00:00:00')
			continue;
		if (!totals[mac])
			totals[mac] = { rx: 0, tx: 0 };
		totals[mac].rx += clean_u32(+row[cols.rx_bytes] || 0, +row[cols.rx_pkts] || 0);
		totals[mac].tx += clean_u32(+row[cols.tx_bytes] || 0, +row[cols.tx_pkts] || 0);
	}
	return totals;
}

function load_existing(now, wan_info) {
	let raw = fs.readfile(HISTORY_PATH);
	if (!raw)
		return null;
	try {
		let data = json(raw);
		if (type(data) != 'object')
			return null;
		let primary_name = wan_info?.primary?.name ?? 'wan';
		if (data.wan_sig != null) {
			if (data.wan_sig != wan_info.signature)
				return null;
		} else if (data.wan != primary_name) {
			return null;
		}
		if (now - (data.updated ?? 0) > history_seconds)
			return null;
		return data;
	} catch (e) {
		return null;
	}
}

let wan_device = null;
let wan_names = [];
let wan_sig = '';
let wan_up_devices = [];
let wan_samples = [];
let wan_latest = null;
let wan_rates = {};
let prev_wan_counters = {};
let prev_cpu = null;
let cpu_percent = null;

let devices = {};
let device_updated = null;
let prev_totals = null;
let prev_totals_mono = null;
let last_device_poll_mono = -DEVICE_INTERVAL;
let last_nat_attempt_mono = -NAT_RETRY_COOLDOWN;
let last_wp_attempt_mono = -9999;
let wp_fail_streak = 0;
let last_wan_state = {};
let wan_latencies = {};
let gateway_latency_ms = null;
let gateway_latency_ip = null;

// Built-in conntrack per-device live rate + fallback accounting
// Live rates update every 3s (6s/9s under high conntrack load) even when nlbwmon is active,
// eliminating nlbwmon's 30s refresh lag while keeping nlbwmon for accurate daily/monthly totals.
const CT_LIVE_INTERVAL = 3;
const CT_DEVICE_INTERVAL = 12;
let accounting_source = 'none';
let nlbw_probe_done = false;
let nlbw_available = false;
let last_nlbw_check_mono = -300;
let ct_enabled_tried = false;
const ct_flow_baselines = {};
let ct_totals = {};
let ct_live_initialized = false;
let ct_live_ready = false;
let ct_live_interval = CT_LIVE_INTERVAL;
let ct_last_poll_mono = -CT_LIVE_INTERVAL;
let ct_live_prev_mono = null;
let lan_ip_to_mac = {};
let lan_self_ip = null;
let lan_self_ips = {};
let hw_port_offload_on = false;
let hw_port_last_scan_mono = -60;
let hw_port_mac_to_dev = {};
let hw_port_prev = {};
let hw_wifi_sta_ifaces = [];
let hw_wifi_prev = {};
let hw_port_credited = {};
let hw_stall_cnt = {};
let acct_ledger = {};
let book_ledger_delta = null;

function parse_hex_int(s) {
	let t = lc(trim('' + (s ?? '')));
	if (substr(t, 0, 2) == '0x')
		t = substr(t, 2);
	if (!length(t) || !match(t, /^[0-9a-f]+$/))
		return null;
	let v = 0;
	for (let i = 0; i < length(t); i++) {
		let c = ord(t, i);
		v = v * 16 + (c >= 97 ? (c - 87) : (c - 48));
	}
	return v;
}

function is_hw_offload_configured() {
	let fw_hw = false;
	cfg.foreach('firewall', 'defaults', (s) => {
		if (s.flow_offloading_hw == '1')
			fw_hw = true;
	});
	if (fw_hw)
		return true;
	let hnat_hook = lc(trim(fs.readfile('/sys/kernel/debug/hnat/hook_toggle') ?? ''));
	if (hnat_hook == 'enabled')
		return true;
	let mtk_cfg = lc(trim('' + (cfg.get('mtkhnat', 'global', 'enable') ?? cfg.get('mtkhnat', 'global', 'enabled') ?? '')));
	let mtk_present = !!(fs.access('/sys/module/mtkhnat') || fs.access('/sys/kernel/debug/hnat'));
	if (hnat_hook != 'disabled') {
		if (mtk_cfg == '1' && mtk_present)
			return true;
		if (mtk_cfg != '0' && fs.access('/sys/kernel/debug/hnat'))
			return true;
	}
	if (fs.access('/sys/kernel/debug/ppe/bind'))
		return true;
	if (fs.access('/sys/kernel/debug/ecm') || fs.access('/sys/module/ecm')) {
		let nss_uci = lc(trim('' + (cfg.get('nss', 'general', 'enabled') ?? '')));
		let ecm_v4_stop = trim(fs.readfile('/sys/kernel/debug/ecm/front_end_ipv4_stop') ?? '');
		let ecm_v6_stop = trim(fs.readfile('/sys/kernel/debug/ecm/front_end_ipv6_stop') ?? '');
		let ecm_stopped = (ecm_v4_stop == '1' && ecm_v6_stop != '0') || (nss_uci == '0');
		if (!ecm_stopped)
			return true;
	}
	return false;
}

let hw_wifi_link_to_mld = {};

// Read per-station Wi-Fi byte counters via `iw dev <iface> station dump`.
// Under MTK HNAT+WED / NSS hardware offload, nf_conntrack misses offloaded Wi-Fi flows
// while the wireless driver's 64-bit station byte counters remain accurate.
function read_wifi_station_counters(ifaces) {
	if (!length(ifaces))
		return {};
	let iw = fs.access('/usr/sbin/iw') ? '/usr/sbin/iw' : (fs.access('/sbin/iw') ? '/sbin/iw' : null);
	if (!iw)
		return {};
	let out = {};
	for (let dev in ifaces) {
		if (type(dev) != 'string' || !match(dev, /^[A-Za-z0-9_.-]{1,24}$/))
			continue;
		let raw = run_command(iw + ' dev ' + dev + ' station dump 2>/dev/null');
		if (!length(raw))
			continue;
		let cur_mac = null, sta_rx = null, sta_tx = null;
		let flush = () => {
			if (cur_mac && sta_rx != null && sta_tx != null) {
				// Map Wi-Fi 7 MLO link MAC to canonical MLD MAC so counters align with ARP/DHCP
				let key = hw_wifi_link_to_mld[cur_mac] ?? cur_mac;
				// AP tx bytes -> client download (rx); AP rx bytes <- client upload (tx)
				if (out[key]) {
					out[key].dev = out[key].dev + '+' + dev;
					out[key].rx += sta_tx;
					out[key].tx += sta_rx;
				} else {
					out[key] = { dev: dev, rx: sta_tx, tx: sta_rx };
				}
			}
		};
		for (let line in split(raw, '\n')) {
			let sm = match(line, /^Station\s+([0-9a-fA-F:]{17})\b/);
			if (sm) {
				flush();
				cur_mac = lc(sm[1]);
				sta_rx = null;
				sta_tx = null;
				continue;
			}
			if (!cur_mac)
				continue;
			let rm = match(line, /^\s*rx bytes:\s*(\d+)/);
			if (rm) {
				sta_rx = +rm[1];
				continue;
			}
			let tm = match(line, /^\s*tx bytes:\s*(\d+)/);
			if (tm)
				sta_tx = +tm[1];
		}
		flush();
	}
	return out;
}

// Discover physical wired LAN bridge ports that have exactly ONE non-local client MAC behind them.
// Under NPU/PPE hardware offload (e.g. Airoha AN7581 where ppe/bind and nf_conntrack report 0 bytes),
// these exclusive 1-to-1 physical port counters accurately measure that client's offloaded traffic
// without ever misattributing multi-device switch ports.
function discover_exclusive_lan_ports() {
	let lan = ubus_call('network.interface.lan', 'status');
	let br = lan?.l3_device ?? lan?.device ?? 'br-lan';
	if (type(br) != 'string' || !match(br, /^[A-Za-z0-9_-]{1,32}$/))
		return {};
	let brif_dir = '/sys/class/net/' + br + '/brif';
	if (!fs.access(brif_dir))
		return {};

	let port_no_to_dev = {};
	let dev_allowed = {};
	for (let p in (fs.glob(brif_dir + '/*') ?? [])) {
		let dev = split(p, '/')[6];
		if (!dev || index(dev, '.') >= 0)
			continue;
		if (match(dev, /^(pon|br-|wl|ra|apcli|phy|ath|wlan|veth|docker|tailscale|wg|tun|tap|lo)/))
			continue;
		let ddir = '/sys/class/net/' + dev;
		if (fs.access(ddir + '/wireless') || fs.access(ddir + '/phy80211'))
			continue;
		if (trim(fs.readfile(ddir + '/carrier') ?? '') != '1')
			continue;
		let pno = parse_hex_int(fs.readfile(p + '/port_no'));
		if (pno != null && pno > 0)
			port_no_to_dev[pno] = dev;
		dev_allowed[dev] = true;
	}
	if (!length(keys(dev_allowed)))
		return {};

	let dev_macs = {};
	let add_fdb = (dev, mac) => {
		if (!dev || !dev_allowed[dev] || !mac)
			return;
		let m = lc(mac);
		if (!match(m, /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/))
			return;
		let b0 = parse_hex_int(substr(m, 0, 2));
		if (b0 == null || (b0 & 1) != 0)
			return;
		if (!dev_macs[dev])
			dev_macs[dev] = {};
		dev_macs[dev][m] = true;
	};

	let out = run_command('brctl showmacs ' + br + ' 2>/dev/null');
	if (length(trim(out))) {
		for (let line in split(out, '\n')) {
			let parts = split(trim(line), /\s+/);
			if (length(parts) >= 3 && match(parts[0], /^\d+$/) && parts[2] == 'no')
				add_fdb(port_no_to_dev[+parts[0]], parts[1]);
		}
	} else {
		let bout = run_command('bridge fdb show br ' + br + ' 2>/dev/null');
		for (let line in split(bout, '\n')) {
			let t = trim(line);
			if (!length(t) || index(t, 'permanent') >= 0 || index(t, 'self') >= 0 || index(t, 'local') >= 0)
				continue;
			let parts = split(t, /\s+/);
			if (length(parts) >= 3 && parts[1] == 'dev')
				add_fdb(parts[2], parts[0]);
		}
	}

	let excl = {};
	for (let dev, mset in dev_macs) {
		let mlist = keys(mset);
		if (length(mlist) == 1)
			excl[mlist[0]] = dev;
	}
	return excl;
}

function probe_all_gateways(mono, wan_info) {
	let active = {};
	for (let w in (wan_info?.wans ?? [])) {
		active[w.name] = true;
		let gw = w.gateway;
		if (!w.up || !gw || !match(gw, /^\d+\.\d+\.\d+\.\d+$/)) {
			wan_latencies[w.name] = { ms: null, ip: null, miss: 0, last_mono: mono ?? 0 };
			continue;
		}
		let st = wan_latencies[w.name] ?? { ms: null, ip: gw, miss: 0, last_mono: -PING_INTERVAL };
		if (st.ip != gw) {
			st.ip = gw;
			st.ms = null;
			st.miss = 0;
			st.last_mono = -PING_INTERVAL;
		}
		let ping_gap = st.miss >= 3 ? (PING_INTERVAL * 4) : PING_INTERVAL;
		if (mono != null && (mono - st.last_mono) >= ping_gap) {
			st.last_mono = mono;
			let iface_opt = (type(w.device) == 'string' && match(w.device, /^[A-Za-z0-9_.:-]{1,32}$/))
				? ('-I ' + w.device + ' ')
				: '';
			let out = run_command('/bin/ping -c 1 -W 1 ' + iface_opt + gw + ' 2>/dev/null');
			let m = match(out, /time[=<]([0-9.]+)\s*ms/);
			if (m) {
				st.ms = int((+m[1]) * 10.0 + 0.5) / 10.0;
				st.miss = 0;
			} else {
				st.miss++;
				if (st.miss >= 3)
					st.ms = null;
			}
		}
		wan_latencies[w.name] = st;
	}
	for (let k in keys(wan_latencies)) {
		if (!active[k])
			delete wan_latencies[k];
	}
	let p = wan_info?.primary;
	if (p && wan_latencies[p.name]) {
		gateway_latency_ms = wan_latencies[p.name].ms;
		gateway_latency_ip = wan_latencies[p.name].ip;
	} else {
		gateway_latency_ms = null;
		gateway_latency_ip = null;
	}
}

// 7-day per-device daily traffic ledger (RAM-first, low-frequency flash persistence)
function date_key(ts) {
	let lt = localtime(ts);
	return sprintf('%04d-%02d-%02d', lt.year, lt.mon, lt.mday);
}

function recent_date_keys(now_ts) {
	let out = [];
	for (let i = DAILY_KEEP_DAYS - 1; i >= 0; i--)
		push(out, date_key(now_ts - i * 86400));
	return out;
}

function empty_hourly() {
	let arr = [];
	for (let h = 0; h < 24; h++)
		push(arr, [0, 0]);
	return arr;
}

function load_daily_state(now_ts) {
	let today_k = date_key(now_ts);
	let state = {
		days: {},
		wan_days: {},
		wan_hourly_day: today_k,
		wan_hourly: empty_hourly(),
		known_clients: {}
	};
	for (let p in [DAILY_RAM_PATH, DAILY_FLASH_PATH]) {
		let raw = fs.readfile(p);
		if (!raw)
			continue;
		try {
			let parsed = json(raw);
			if (type(parsed) != 'object')
				continue;
			if (type(parsed.days) == 'object')
				state.days = parsed.days;
			if (type(parsed.wan_days) == 'object')
				state.wan_days = parsed.wan_days;
			if (parsed.wan_hourly_day == today_k && type(parsed.wan_hourly) == 'array' && length(parsed.wan_hourly) == 24)
				state.wan_hourly = parsed.wan_hourly;
			if (type(parsed.known_clients) == 'object')
				state.known_clients = parsed.known_clients;
			return state;
		} catch (e) {}
	}
	return state;
}

let daily_init = load_daily_state(time());
let daily_days = daily_init.days;
let wan_days = daily_init.wan_days;
let wan_hourly_day = daily_init.wan_hourly_day;
let wan_hourly = daily_init.wan_hourly;
let known_clients = daily_init.known_clients;
let daily_dirty = false;
let last_daily_day = date_key(time());
let last_daily_flush = time();

function prune_daily_days(now_ts) {
	let allowed = {};
	for (let k in recent_date_keys(now_ts))
		allowed[k] = true;
	for (let d in keys(daily_days)) {
		if (!allowed[d]) {
			delete daily_days[d];
			daily_dirty = true;
		}
	}
	for (let d in keys(wan_days)) {
		if (!allowed[d]) {
			delete wan_days[d];
			daily_dirty = true;
		}
	}
	let cutoff_client = now_ts - CLIENT_KEEP_DAYS * 86400;
	let macs = keys(known_clients);
	for (let mac in macs) {
		let item = known_clients[mac];
		if (type(item) != 'object' || (item.last_seen ?? 0) < cutoff_client) {
			delete known_clients[mac];
			daily_dirty = true;
		}
	}
	macs = keys(known_clients);
	if (length(macs) > CLIENT_MAX_KNOWN) {
		sort(macs, (a, b) => (known_clients[b]?.last_seen ?? 0) - (known_clients[a]?.last_seen ?? 0));
		for (let i = CLIENT_MAX_KNOWN; i < length(macs); i++)
			delete known_clients[macs[i]];
		daily_dirty = true;
	}
}

function build_daily_payload(now_ts) {
	prune_daily_days(now_ts);
	return {
		version: 2,
		updated: now_ts,
		today: date_key(now_ts),
		days: daily_days,
		wan_days: wan_days,
		wan_hourly_day: wan_hourly_day,
		wan_hourly: wan_hourly,
		known_clients: known_clients
	};
}

function write_daily_ram(now_ts) {
	let payload = build_daily_payload(now_ts);
	fs.writefile(DAILY_RAM_TMP, sprintf('%J', payload));
	fs.rename(DAILY_RAM_TMP, DAILY_RAM_PATH);
}

function flush_daily_flash(now_ts) {
	if (!daily_dirty && fs.access(DAILY_FLASH_PATH))
		return;
	if (!fs.access(DAILY_FLASH_DIR))
		fs.mkdir(DAILY_FLASH_DIR, 0o755);
	let payload = build_daily_payload(now_ts);
	if (fs.writefile(DAILY_FLASH_TMP, sprintf('%J', payload))) {
		fs.rename(DAILY_FLASH_TMP, DAILY_FLASH_PATH);
		daily_dirty = false;
		last_daily_flush = now_ts;
	}
}

function poll_known_clients(now_ts, wan_info) {
	let lan = ubus_call('network.interface.lan', 'status');
	let lan_dev = lan.l3_device;
	lan_self_ip = lan['ipv4-address']?.[0]?.address ?? null;
	let next_self = {};
	for (let a in (lan['ipv4-address'] ?? []))
		if (a?.address) next_self[canon_ip(a.address)] = true;
	for (let a in (lan['ipv6-address'] ?? []))
		if (a?.address) next_self[canon_ip(a.address)] = true;
	for (let p in (lan['ipv6-prefix-assignment'] ?? []))
		if (p?.['local-address']?.address) next_self[canon_ip(p['local-address'].address)] = true;
	lan_self_ips = next_self;
	if (!lan_dev)
		return false;

	let hints = ubus_call('luci-rpc', 'getHostHints');
	let names = {};
	for (let mac, v in hints)
		names[lc(mac)] = v;

	let wan_dev_set = {};
	if (wan_info?.role != 'lan') {
		for (let w in (wan_info?.wans ?? [])) {
			if (type(w?.device) == 'string' && length(w.device))
				wan_dev_set[w.device] = true;
			if (type(w?.phys_device) == 'string' && length(w.phys_device))
				wan_dev_set[w.phys_device] = true;
		}
	}
	let has_relay_proto = false;
	cfg.foreach('network', 'interface', (s) => {
		if (lc(trim('' + (s.proto ?? ''))) == 'relay')
			has_relay_proto = true;
	});

	let wifi_band = {};
	let next_link_to_mld = {};
	let next_wifi_ifaces = [];
	let seen_wifi_ifaces = {};
	let wifi_res = query_wireless(ubus_call, wifi_query_mode);
	for (let entry in (wifi_res.list ?? [])) {
		let rinfo = entry.info ?? {};
		let assoc = entry.assoc ?? [];
		let mode_l = lc(trim('' + (rinfo.mode ?? '')));
		let dev_l = lc(entry.device ?? '');
		let ssid_l = lc(rinfo.ssid ?? '');
		let is_master = (mode_l == 'master') && !match(dev_l, /^(apcli|sta|wds)/);
		let in_lan_bridge = type(entry.device) == 'string' && length(entry.device) &&
			(fs.access('/sys/class/net/' + lan_dev + '/brif/' + entry.device) ||
			 fs.access('/sys/class/net/' + entry.device + '/upper_' + lan_dev));
		// Allow bridged/WDS/RelayD wireless repeater stations (#106); skip only routed WAN STA uplinks.
		let is_routed_wan_sta = !is_master && !!wan_dev_set[entry.device] && !in_lan_bridge && !has_relay_proto;
		if (is_routed_wan_sta)
			continue;
		let is_bh = match(ssid_l, /^(bh[-_]|backhaul)/) != null || match(dev_l, /(^|[-_])(bh|backhaul|mesh)/) != null;
		let band = (rinfo.frequency ?? 0) >= 5900 ? '6 GHz' : ((rinfo.frequency ?? 0) >= 5000 ? '5 GHz' : '2.4 GHz');
		if (is_master && !is_bh && length(assoc) && type(entry.device) == 'string' && !seen_wifi_ifaces[entry.device]) {
			seen_wifi_ifaces[entry.device] = true;
			push(next_wifi_ifaces, entry.device);
		}
		for (let st in assoc) {
			if (st.mac)
				wifi_band[lc(st.mac)] = band;
			if (st.link_mac && st.mac)
				next_link_to_mld[lc(st.link_mac)] = lc(st.mac);
		}
	}
	hw_wifi_sta_ifaces = next_wifi_ifaces;
	hw_wifi_link_to_mld = next_link_to_mld;

	let neigh_map = {};
	for (let line in split(run_command('ip neigh show 2>/dev/null'), '\n')) {
		let m = match(line, /^([0-9a-fA-F:.]+) dev ([A-Za-z0-9_.:-]+).*lladdr ([0-9a-fA-F:]{17}).* (REACHABLE|STALE|DELAY|PROBE|PERMANENT)/);
		if (!m || m[2] != lan_dev)
			continue;
		let addr = m[1];
		let mac = lc(m[3]);
		let state = m[4];
		let is_v4 = match(addr, /^\d+\.\d+\.\d+\.\d+$/) != null;
		let is_active = (state == 'REACHABLE' || state == 'DELAY' || state == 'PROBE' || state == 'PERMANENT');
		let is_router = index(line, ' router ') >= 0;
		let cur = neigh_map[mac] ?? { ip: null, ipv6: null, ipv6s: [], v4_active: false, v4_stale: false, v6_active: false };
		if (is_v4) {
			if (!cur.ip || is_active)
				cur.ip = addr;
			if (is_active)
				cur.v4_active = true;
			else if (state == 'STALE')
				cur.v4_stale = true;
		} else {
			if (!cur.ipv6 || is_active)
				cur.ipv6 = addr;
			if (substr(lc(addr), 0, 5) != 'fe80:')
				push(cur.ipv6s, addr);
			if (is_active && !is_router)
				cur.v6_active = true;
		}
		neigh_map[mac] = cur;
	}

	let seen_now = {};
	for (let mac in keys(wifi_band)) {
		let n = neigh_map[mac] ?? {};
		seen_now[mac] = { ip: n.ip ?? null, ipv6: n.ipv6 ?? null };
	}
	for (let mac, n in neigh_map) {
		if (seen_now[mac])
			continue;
		let prev_acc = known_clients[mac]?.access ?? '';
		let was_wifi = index(prev_acc, 'Wi-Fi') >= 0;
		// Online non-Wi-Fi criteria:
		// - Active IPv4 (REACHABLE/DELAY/PROBE/PERMANENT)
		// - Active non-router IPv6 (REACHABLE/DELAY/PROBE)
		// - Idle wired IPv4 STALE (only if not a previously-known Wi-Fi client)
		// Pure IPv6 STALE (e.g. lingering fe80:: entries) is never considered online.
		if (n.v4_active || n.v6_active || (n.v4_stale && !was_wifi)) {
			seen_now[mac] = { ip: n.ip, ipv6: n.ipv6 };
		}
	}

	let changed = false;
	for (let mac, info in seen_now) {
		let prev = known_clients[mac] ?? {};
		let ip = info.ip ?? (type(names[mac]?.ipaddrs) == 'array' ? names[mac].ipaddrs[0] : null) ?? prev.ip ?? null;
		let ipv6 = info.ipv6 ?? prev.ipv6 ?? null;
		let hname = names[mac]?.name ?? prev.name ?? null;
		// Skip anonymous IPv6-only ghost entries without Wi-Fi association, IPv4, or hostname
		if (!wifi_band[mac] && !ip && !hname)
			continue;
		let access = wifi_band[mac]
			? ('Wi-Fi · ' + wifi_band[mac])
			: ((prev.access && index(prev.access, 'Wi-Fi') < 0) ? prev.access : '有线');
		known_clients[mac] = {
			name: hname,
			ip: ip,
			ipv6: ipv6,
			access: access,
			last_seen: now_ts
		};
		changed = true;
	}

	// Refresh canonical IP -> MAC lookup table for built-in conntrack accounting fallback
	let next_ip_map = {};
	function add_ip_map(addr, mac) {
		if (!addr || !mac)
			return;
		let k = canon_ip(addr);
		if (!length(k) || lan_self_ips[k] || substr(k, 0, 5) == 'fe80:')
			return;
		next_ip_map[k] = mac;
	}
	for (let mac, item in known_clients) {
		add_ip_map(item?.ip, mac);
		add_ip_map(item?.ipv6, mac);
	}
	for (let mac, v in names) {
		for (let ip in (v?.ipaddrs ?? []))
			add_ip_map(ip, mac);
		for (let ip6 in (v?.ip6addrs ?? []))
			add_ip_map(ip6, mac);
	}
	for (let lease in (ubus_call('luci-rpc', 'getDHCPLeases').dhcp_leases ?? [])) {
		if (lease?.ipaddr && lease?.macaddr)
			add_ip_map(lease.ipaddr, lc(lease.macaddr));
	}
	for (let mac, n in neigh_map) {
		add_ip_map(n?.ip, mac);
		add_ip_map(n?.ipv6, mac);
		for (let ip6 in (n?.ipv6s ?? []))
			add_ip_map(ip6, mac);
	}
	lan_ip_to_mac = next_ip_map;

	return changed;
}

function poll_conntrack_accounting(mono, now) {
	// Per-direction live rate selection with independent >= 2-tick stall fallback to conntrack
	// and historical catchup subtraction so delayed HW dumps don't cause fake rate spikes.
	// Separates stall credit (hd == 0) from bypass credit (0 < hd < cd, e.g. MTK HNAT #102) so:
	//   - Delayed flush after idle (hw_late / partial_late) is absorbed without spikes
	//   - Live HW takeover immediately after bypassed CT (wired_takeover) reports full rate
	let apply_hw_counter_delta = (mac, hrx, htx, mono, tk, step_deltas) => {
		let ct_pair = step_deltas[mac] ?? [0, 0];
		let sc = hw_stall_cnt[mac];
		if (!sc) {
			sc = [
				{ stalls: 0, pending: 0, shown_stall: 0, shown_bypass: 0, bypass_ticks: 0, peak_ct: 0, idle_ticks: 0, last_mono: 0 },
				{ stalls: 0, pending: 0, shown_stall: 0, shown_bypass: 0, bypass_ticks: 0, peak_ct: 0, idle_ticks: 0, last_mono: 0 }
			];
			hw_stall_cnt[mac] = sc;
		}
		let rate_out = [0, 0];
		let hw_d = [hrx, htx];
		for (let i = 0; i < 2; i++) {
			let st = sc[i];
			let hd = hw_d[i];
			let cd = ct_pair[i] ?? 0;

			// Expire prior reconciliation state after the same 120s idle boundary as book_ledger_delta
			if (mono != null && st.last_mono > 0 && (mono - st.last_mono) > 120) {
				st.stalls = 0;
				st.pending = 0;
				st.shown_stall = 0;
				st.shown_bypass = 0;
				st.bypass_ticks = 0;
				st.peak_ct = 0;
				st.idle_ticks = 0;
			}

			if (hd > 0) {
				let rem_hd = hd;
				if (st.shown_stall > 0) {
					if (rem_hd >= st.shown_stall) {
						rem_hd -= st.shown_stall;
						st.shown_stall = 0;
					} else {
						st.shown_stall -= rem_hd;
						rem_hd = 0;
					}
				}
				if (cd > rem_hd) {
					rate_out[i] = cd;
					st.shown_bypass += (cd - rem_hd);
					st.bypass_ticks++;
					if (cd > st.peak_ct)
						st.peak_ct = cd;
				} else {
					if (st.shown_bypass > 0) {
						let is_late_dump = (st.idle_ticks >= 1) ||
							(st.peak_ct > 0 && rem_hd > st.peak_ct * 1.5) ||
							(st.bypass_ticks == 1 && rem_hd <= st.shown_bypass);
						if (is_late_dump) {
							if (rem_hd >= st.shown_bypass) {
								rem_hd -= st.shown_bypass;
								st.shown_bypass = 0;
								st.bypass_ticks = 0;
							} else {
								st.shown_bypass -= rem_hd;
								rem_hd = 0;
							}
						} else {
							// Continuous live HW takeover after steady partial bypass: do not
							// subtract old bypassed gap from new live offloaded traffic.
							st.shown_bypass = 0;
							st.bypass_ticks = 0;
						}
					}
					// Reconciling delayed hardware bytes must not erase live CT traffic.
					rate_out[i] = cd > rem_hd ? cd : rem_hd;
				}
				st.stalls = 0;
				st.pending = 0;
				st.idle_ticks = 0;
				if (mono != null)
					st.last_mono = mono;
			} else if (cd <= 0) {
				rate_out[i] = 0;
				st.stalls = 0;
				st.pending = 0;
				st.idle_ticks++;
			} else {
				st.stalls++;
				st.idle_ticks = 0;
				if (cd > st.peak_ct)
					st.peak_ct = cd;
				if (mono != null)
					st.last_mono = mono;
				if (st.stalls >= 2) {
					rate_out[i] = cd;
					st.shown_stall += st.pending + cd;
					st.pending = 0;
				} else {
					rate_out[i] = 0;
					st.pending = cd;
				}
			}
		}
		step_deltas[mac] = rate_out;
		return book_ledger_delta(mac, 'hw', hrx, htx, mono, tk);
	};

	if (!fs.access('/proc/net/nf_conntrack'))
		return false;
	if (!ct_enabled_tried) {
		ct_enabled_tried = true;
		let acct = trim(fs.readfile('/proc/sys/net/netfilter/nf_conntrack_acct') ?? '');
		if (acct == '0')
			fs.writefile('/proc/sys/net/netfilter/nf_conntrack_acct', '1\n');
	}
	let ct_file = fs.open('/proc/net/nf_conntrack', 'r');
	if (!ct_file)
		return false;

	let is_warmup = !ct_live_initialized;
	let has_any_bytes = false;
	let saw_hw_offload = false;
	let step_deltas = {};
	let ct_canon_cache = {};
	let ct_canon = (ip) => {
		if (!ip)
			return '';
		if (index(ip, ':') < 0)
			return ip;
		let v = ct_canon_cache[ip];
		if (v == null) {
			v = canon_ip(ip);
			ct_canon_cache[ip] = v;
		}
		return v;
	};
	let line;
	while ((line = ct_file.read('line')) != null && length(line)) {
		let tline = trim(line);
		if (!length(tline))
			continue;
		if (!saw_hw_offload && index(tline, '[HW_OFFLOAD]') >= 0)
			saw_hw_offload = true;
		let parts = split(tline, /\s+/);
		let plen = length(parts);
		if (plen < 12)
			continue;
		let proto = parts[2];
		let s1 = null, d1 = null, sp1 = '', dp1 = '', b1 = null;
		let s2 = null, d2 = null, b2 = null;
		for (let i = 4; i < plen; i++) {
			let tok = parts[i];
			let p4 = substr(tok, 0, 4);
			if (p4 == 'src=') {
				if (s1 == null) s1 = substr(tok, 4);
				else if (s2 == null) s2 = substr(tok, 4);
			} else if (p4 == 'dst=') {
				if (d1 == null) d1 = substr(tok, 4);
				else if (d2 == null) d2 = substr(tok, 4);
			} else {
				let p6 = substr(tok, 0, 6);
				if (p6 == 'sport=') {
					if (!length(sp1)) sp1 = substr(tok, 6);
				} else if (p6 == 'dport=') {
					if (!length(dp1)) dp1 = substr(tok, 6);
				} else if (p6 == 'bytes=') {
					if (b1 == null) b1 = +substr(tok, 6);
					else if (b2 == null) { b2 = +substr(tok, 6); break; }
				}
			}
		}
		if (b1 == null || b2 == null || !s1 || !d1)
			continue;
		has_any_bytes = true;

		let s1k = ct_canon(s1);
		let d1k = ct_canon(d1);
		let s2k = s2 ? ct_canon(s2) : null;
		let m1 = lan_ip_to_mac[s1k];
		let m2 = lan_ip_to_mac[d1k];
		let m2r = s2k ? lan_ip_to_mac[s2k] : null;

		let mac = null, rx = 0, tx = 0;
		if (m1 && !m2 && !lan_self_ips[d1k]) {
			mac = m1;
			tx = b1;
			rx = b2;
		} else if (!m1 && !lan_self_ips[s1k] && (m2 || m2r)) {
			mac = m2 ?? m2r;
			rx = b1;
			tx = b2;
		} else {
			continue;
		}

		let fkey = proto + '|' + s1k + '|' + sp1 + '|' + d1k + '|' + dp1;
		let prior = ct_flow_baselines[fkey];
		let drx = 0, dtx = 0;
		if (is_warmup) {
			sample_conntrack_flow(ct_flow_baselines, fkey, rx, tx, mono);
		} else if (!prior) {
			// New flow started after warmup: count its bytes unless implausibly huge (>2GB in one tick)
			ct_flow_baselines[fkey] = [rx, tx, mono];
			drx = (rx > 0 && rx <= 2147483648) ? rx : 0;
			dtx = (tx > 0 && tx <= 2147483648) ? tx : 0;
		} else if (rx < prior[0] || tx < prior[1]) {
			// Counter reset (e.g. nlbwmon periodic reset-on-read): use post-reset bytes as delta
			ct_flow_baselines[fkey] = [rx, tx, mono];
			drx = (rx >= prior[0]) ? (rx - prior[0]) : ((rx > 0 && rx <= 2147483648) ? rx : 0);
			dtx = (tx >= prior[1]) ? (tx - prior[1]) : ((tx > 0 && tx <= 2147483648) ? tx : 0);
		} else {
			let delta = sample_conntrack_flow(ct_flow_baselines, fkey, rx, tx, mono);
			drx = delta[0];
			dtx = delta[1];
		}

		if (!ct_totals[mac])
			ct_totals[mac] = { rx: 0, tx: 0 };
		if (drx > 0) ct_totals[mac].rx += drx;
		if (dtx > 0) ct_totals[mac].tx += dtx;
		if (!step_deltas[mac])
			step_deltas[mac] = [0, 0];
		step_deltas[mac][0] += drx;
		step_deltas[mac][1] += dtx;
	}
	ct_file.close();
	prune_conntrack_flows(ct_flow_baselines, mono);
	let acct_now = trim(fs.readfile('/proc/sys/net/netfilter/nf_conntrack_acct') ?? '');
	let ok = has_any_bytes || acct_now == '1';
	if (ok) {
		if (mono != null && (mono - hw_port_last_scan_mono) >= 15) {
			hw_port_last_scan_mono = mono;
			hw_port_offload_on = saw_hw_offload || is_hw_offload_configured();
			hw_port_mac_to_dev = hw_port_offload_on ? discover_exclusive_lan_ports() : {};
		} else if (saw_hw_offload && !hw_port_offload_on) {
			hw_port_offload_on = true;
			hw_port_last_scan_mono = mono ?? 0;
			hw_port_mac_to_dev = discover_exclusive_lan_ports();
		}

		let ct_raw_deltas = {};
		for (let mac, pair in step_deltas)
			ct_raw_deltas[mac] = [pair[0], pair[1]];
		let ct_daily_updated = false;
		let tk = date_key(now);
		if (hw_port_offload_on && mono != null) {
			let next_prev = {};
			let hw_wired_seen = {};
			for (let mac, dev in hw_port_mac_to_dev) {
				let base = '/sys/class/net/' + dev + '/statistics/';
				let cur_rx = read_num(base + 'tx_bytes'); // router TX -> client download
				let cur_tx = read_num(base + 'rx_bytes'); // router RX <- client upload
				if (cur_rx == null || cur_tx == null)
					continue;
				let prev = hw_port_prev[dev];
				next_prev[dev] = { rx: cur_rx, tx: cur_tx, mono: mono, mac: mac };
				if (is_warmup || !prev || prev.mac != mac)
					continue;
				let dt_p = mono - prev.mono;
				let pdrx = cur_rx - prev.rx;
				let pdtx = cur_tx - prev.tx;
				if (dt_p >= 1.0 && dt_p <= 60.0 && pdrx >= 0 && pdtx >= 0 &&
				    pdrx <= dt_p * 2147483648 && pdtx <= dt_p * 2147483648) {
					hw_wired_seen[mac] = true;
					if (apply_hw_counter_delta(mac, pdrx, pdtx, mono, tk, step_deltas))
						ct_daily_updated = true;
				}
			}
			hw_port_prev = next_prev;

			// Wi-Fi per-station counter fallback under HW offload (e.g. MTK HNAT+WED / NSS)
			// Uses station driver counters as primary source for associated clients to avoid
			// cross-tick double counting when conntrack and iw update on different ticks.
			let sta_counters = read_wifi_station_counters(hw_wifi_sta_ifaces);
			let next_wifi_prev = {};
			for (let mac, cur in sta_counters) {
				if (hw_wired_seen[mac])
					continue;
				let prev = hw_wifi_prev[mac];
				next_wifi_prev[mac] = { dev: cur.dev, rx: cur.rx, tx: cur.tx, mono: mono };
				if (is_warmup || !prev || prev.dev != cur.dev)
					continue;
				let dt_w = mono - prev.mono;
				let wdrx = cur.rx - prev.rx;
				let wdtx = cur.tx - prev.tx;
				if (dt_w >= 1.0 && dt_w <= 60.0 && wdrx >= 0 && wdtx >= 0 &&
				    wdrx <= dt_w * 2147483648 && wdtx <= dt_w * 2147483648) {
					if (apply_hw_counter_delta(mac, wdrx, wdtx, mono, tk, step_deltas))
						ct_daily_updated = true;
				}
			}
			hw_wifi_prev = next_wifi_prev;
		} else {
			hw_port_prev = {};
			hw_wifi_prev = {};
			hw_stall_cnt = {};
		}

		// Feed raw per-tick conntrack deltas into the unified 3-source daily ledger
		if (!is_warmup) {
			for (let mac, cpair in ct_raw_deltas) {
				if (book_ledger_delta(mac, 'ct', cpair[0], cpair[1], mono, tk))
					ct_daily_updated = true;
			}
		}

		if (!is_warmup && ct_live_prev_mono != null) {
			let dt_live = mono - ct_live_prev_mono;
			if (dt_live >= 1.0 && dt_live <= 60.0) {
				let touched = {};
				for (let mac, pair in step_deltas) {
					touched[mac] = true;
					let rx_rate = int(pair[0] / dt_live + 0.5);
					let tx_rate = int(pair[1] / dt_live + 0.5);
					let entry = devices[mac] ?? { rx: 0, tx: 0, history: [], seen: now };
					entry.rx = rx_rate;
					entry.tx = tx_rate;
					entry.seen = now;
					push(entry.history, [rx_rate, tx_rate]);
					while (length(entry.history) > DEVICE_HISTORY_POINTS)
						shift(entry.history);
					devices[mac] = entry;
				}
				if (ct_daily_updated)
					write_daily_ram(now);
				// Decay active devices with zero new bytes this tick smoothly back to 0
				for (let mac, entry in devices) {
					if (touched[mac])
						continue;
					if ((now - (entry.seen ?? 0)) > DEVICE_TTL)
						continue;
					if ((entry.rx ?? 0) > 0 || (entry.tx ?? 0) > 0 || length(entry.history ?? []) > 0) {
						entry.rx = 0;
						entry.tx = 0;
						push(entry.history, [0, 0]);
						while (length(entry.history) > DEVICE_HISTORY_POINTS)
							shift(entry.history);
					}
				}
				device_updated = now;
				ct_live_ready = true;
			}
		}
		ct_live_initialized = true;
		ct_live_prev_mono = mono;
	}
	return ok;
}

function clone_ct_totals() {
	let out = {};
	for (let mac, v in ct_totals)
		out[mac] = { rx: v.rx, tx: v.tx };
	return out;
}

// Unified 3-source high-watermark daily ledger per MAC+direction:
// Tracks cumulative deltas from 'hw' (wired port / iw station), 'nlbw' (nlbwmon), and 'ct' (conntrack).
// Only books into daily_days when max(hw, nlbw, ct) exceeds already-booked bytes, preventing
// both out-of-order double counting and stalled/missing-source undercounting.
book_ledger_delta = function(mac, src, drx, dtx, mono, tk) {
	if (drx <= 0 && dtx <= 0)
		return false;
	let s = acct_ledger[mac];
	if (!s) {
		s = {
			hw: [0, 0],
			nlbw: [0, 0],
			ct: [0, 0],
			booked: [0, 0],
			ts: mono ?? 0,
			active_ts: [mono ?? 0, mono ?? 0]
		};
		acct_ledger[mac] = s;
	}
	let d = [drx > 0 ? drx : 0, dtx > 0 ? dtx : 0];
	let added = [0, 0];
	for (let i = 0; i < 2; i++) {
		if (d[i] <= 0)
			continue;
		// All sources in a direction share the same idle boundary. Keep the
		// comparison state across midnight; only the daily bucket changes.
		if (mono != null && (mono - s.active_ts[i]) > 120) {
			s.hw[i] = 0;
			s.nlbw[i] = 0;
			s.ct[i] = 0;
			s.booked[i] = 0;
		}
		s[src][i] += d[i];
		s.active_ts[i] = mono ?? s.ts;
		let target = s.hw[i];
		if (s.nlbw[i] > target) target = s.nlbw[i];
		if (s.ct[i] > target) target = s.ct[i];
		if (target > s.booked[i]) {
			added[i] = target - s.booked[i];
			s.booked[i] = target;
		}
	}
	if (mono != null)
		s.ts = mono;
	let tot0 = s.nlbw[0] > s.ct[0] ? s.nlbw[0] : s.ct[0];
	let tot1 = s.nlbw[1] > s.ct[1] ? s.nlbw[1] : s.ct[1];
	let b0 = s.hw[0] - tot0;
	let b1 = s.hw[1] - tot1;
	if (b0 == 0 && b1 == 0)
		delete hw_port_credited[mac];
	else
		hw_port_credited[mac] = [b0, b1, mono ?? 0];

	if (added[0] > 0 || added[1] > 0) {
		if (!daily_days[tk])
			daily_days[tk] = {};
		let acc = daily_days[tk][mac] ?? [0, 0];
		acc[0] += added[0];
		acc[1] += added[1];
		daily_days[tk][mac] = acc;
		daily_dirty = true;
		return true;
	}
	return false;
};

write_daily_ram(time());

function maybe_trigger_nat(now, mono, wan_info) {
	let reconnected = false;
	let online_wans = [];
	let active = {};

	for (let w in (wan_info?.wans ?? [])) {
		active[w.name] = true;
		let is_up = !!w.up;
		let wan_uptime = w.uptime;
		let prev_st = last_wan_state[w.name];
		if (is_up) {
			if (prev_st && prev_st.up === false)
				reconnected = true;
			else if (prev_st && prev_st.uptime != null && wan_uptime != null && wan_uptime + 10 < prev_st.uptime)
				reconnected = true;
			if (w.ip && w.device)
				push(online_wans, w);
		}
		last_wan_state[w.name] = {
			up: is_up,
			uptime: wan_uptime ?? prev_st?.uptime ?? null
		};
	}
	for (let k in keys(last_wan_state)) {
		if (!active[k])
			delete last_wan_state[k];
	}

	if (!auto_nat || !length(online_wans))
		return;
	if (fs.access(NAT_LOCK))
		return;
	if (!reconnected && mono != null && (mono - last_nat_attempt_mono) < NAT_RETRY_COOLDOWN)
		return;

	let nat = null;
	let raw = fs.readfile(NAT_PATH);
	if (raw) {
		try { nat = json(raw); } catch (e) {}
	}

	let need = reconnected || !nat || type(nat) != 'object';
	if (!need) {
		for (let w in online_wans) {
			let wnat = nat.wans?.[w.name];
			if (!wnat && !nat.wans && nat.wan_ip == w.ip && nat.device == w.device)
				wnat = nat;
			if (!wnat || type(wnat) != 'object') {
				need = true;
				break;
			}
			if (wnat.wan_ip != w.ip || wnat.device != w.device || wnat.server != stun_host) {
				need = true;
				break;
			}
			if (wnat.error || !wnat.public_ip) {
				if ((now - (wnat.time ?? 0)) >= NAT_RETRY_COOLDOWN) {
					need = true;
					break;
				}
			} else if ((now - (wnat.time ?? 0)) >= NAT_REFRESH_INTERVAL) {
				need = true;
				break;
			}
		}
	}

	if (!need)
		return;

	last_nat_attempt_mono = mono ?? 0;
	system('/bin/sh -c \'if mkdir /tmp/maofan-nat.lock 2>/dev/null; then ( trap "rmdir /tmp/maofan-nat.lock 2>/dev/null" EXIT; /usr/libexec/maofan-run nat > /tmp/maofan-nat.log 2>&1 ) </dev/null >/dev/null 2>&1 & fi\'');
}

// Warm restore recent RAM history on service reload/restart.
let init_wan_info = discover_wans(cfg, ubus_call);
wan_names = map(init_wan_info.wans, w => w.name);
wan_sig = init_wan_info.signature;
wan_up_devices = init_wan_info.up_devices;
let existing = load_existing(time(), init_wan_info);
let rate_device = existing?.rate_device ?? null;
if (existing) {
	wan_device = existing.device;
	if (type(existing.wan_samples) == 'array') {
		let cutoff = time() - history_seconds;
		for (let pt in existing.wan_samples) {
			if (type(pt) == 'array' && length(pt) >= 3 && pt[0] >= cutoff)
				push(wan_samples, [pt[0], pt[1], pt[2]]);
		}
	}
	if (type(existing.devices) == 'object') {
		let now_ts = time();
		for (let mac, item in existing.devices) {
			if (type(item) == 'object') {
				devices[mac] = {
					rx: item.rx ?? null,
					tx: item.tx ?? null,
					history: type(item.history) == 'array' ? item.history : [],
					seen: item.seen ?? now_ts
				};
			}
		}
	}
	device_updated = existing.device_updated ?? null;
	cpu_percent = existing.cpu_percent ?? null;
}

function write_history(now, mono, primary_name) {
	let exported_devices = {};
	for (let mac, item in devices) {
		exported_devices[mac] = {
			rx: item.rx,
			tx: item.tx,
			history: item.history,
			seen: item.seen
		};
	}
	let exported_lat = {};
	for (let name, st in wan_latencies)
		exported_lat[name] = { ms: st.ms, ip: st.ip, miss: st.miss };
	let payload = {
		version: 2,
		updated: now,
		uptime: mono,
		interval: interval,
		wan: primary_name ?? 'wan',
		wan_sig: wan_sig,
		rate_device: rate_device,
		wans: wan_names,
		device: wan_device,
		up_devices: wan_up_devices,
		cpu_percent: cpu_percent,
		gateway_latency_ms: gateway_latency_ms,
		gateway_latency_ip: gateway_latency_ip,
		wan_latencies: exported_lat,
		wan_rates: wan_rates,
		wan_latest: wan_latest,
		wan_samples: wan_samples,
		accounting_source: accounting_source,
		device_interval: ct_live_ready ? ct_live_interval : (accounting_source == 'conntrack' ? CT_DEVICE_INTERVAL : DEVICE_INTERVAL),
		device_updated: device_updated,
		devices: exported_devices
	};
	fs.writefile(HISTORY_TMP, sprintf('%J', payload));
	fs.rename(HISTORY_TMP, HISTORY_PATH);
}

function sleep_interruptible(seconds) {
	let remaining = int(seconds * 1000);
	while (running && remaining > 0) {
		let step = remaining > 500 ? 500 : remaining;
		sleep(step);
		remaining -= step;
	}
}

while (running) {
	let now = time();
	let mono = read_uptime();

	// 1. Aggregated multi-WAN / bypass LAN counters & rate history
	let wan_info = discover_wans(cfg, ubus_call);
	let primary = wan_info.primary;
	let ctr = read_wan_device_counters(wan_info, configured_rate_device);
	if ((wan_sig != null && wan_info.signature != wan_sig) || rate_device != ctr.rate_device) {
		wan_samples = [];
		wan_latest = null;
		prev_wan_counters = {};
	}
	rate_device = ctr.rate_device;
	wan_names = map(wan_info.wans, w => w.name);
	wan_sig = wan_info.signature;
	wan_up_devices = wan_info.up_devices;
	wan_device = primary?.device ?? null;

	let cur_devs = ctr.list;

	if (length(cur_devs) && mono != null) {
		let res = sample_wan_counters(prev_wan_counters, cur_devs, mono, interval);
		prev_wan_counters = res.next_prev;

		let next_rates = {};
		for (let wname, cinfo in ctr.by_wan) {
			if (cinfo?.dev && res.per_dev[cinfo.dev]) {
				let r = res.per_dev[cinfo.dev];
				next_rates[wname] = { time: now, rx: r.rx, tx: r.tx };
			}
		}
		wan_rates = next_rates;

		if (!res.has_sample) {
			wan_latest = null;
		} else {
			wan_latest = { time: now, rx: res.total_rx_rate, tx: res.total_tx_rate };
			push(wan_samples, [now, res.total_rx_rate, res.total_tx_rate]);

			// Accumulate whole-home WAN hourly & daily totals
			let lt_now = localtime(now);
			let cur_day = sprintf('%04d-%02d-%02d', lt_now.year, lt_now.mon, lt_now.mday);
			if (wan_hourly_day != cur_day) {
				wan_hourly_day = cur_day;
				wan_hourly = empty_hourly();
			}
			let hr = lt_now.hour ?? 0;
			if (hr >= 0 && hr < 24 && (res.total_drx > 0 || res.total_dtx > 0)) {
				wan_hourly[hr][0] += res.total_drx;
				wan_hourly[hr][1] += res.total_dtx;
				let wd = wan_days[cur_day] ?? [0, 0];
				wd[0] += res.total_drx;
				wd[1] += res.total_dtx;
				wan_days[cur_day] = wd;
				daily_dirty = true;
			}
		}
	} else {
		prev_wan_counters = {};
		wan_rates = {};
		wan_latest = null;
	}

	let cutoff = now - history_seconds;
	while (length(wan_samples) > max_samples || (length(wan_samples) > 0 && wan_samples[0][0] < cutoff))
		shift(wan_samples);

	// 2. CPU utilization
	let ticks = read_cpu_ticks();
	if (ticks) {
		let pct = calc_cpu(ticks, prev_cpu);
		if (pct != null)
			cpu_percent = pct;
		prev_cpu = ticks;
	}

	// 3. Per-device accounting rate, known-client roster & daily stats
	// Probe nlbwmon availability once on start (and re-check every 5 min if absent).
	if (mono != null && (!nlbw_probe_done || (!nlbw_available && (mono - last_nlbw_check_mono) >= 300))) {
		last_nlbw_check_mono = mono;
		nlbw_probe_done = true;
		if (!length(keys(lan_ip_to_mac)))
			poll_known_clients(now, wan_info);
		let probe = read_nlbw_totals();
		if (probe != null) {
			if (accounting_source != 'nlbwmon') {
				prev_totals = probe;
				prev_totals_mono = mono;
			}
			nlbw_available = true;
			accounting_source = 'nlbwmon';
		} else {
			nlbw_available = false;
			if (poll_conntrack_accounting(mono, now)) {
				accounting_source = 'conntrack';
				ct_last_poll_mono = mono;
			}
		}
	}

	// Dual-track live per-device rates: scale /proc/net/nf_conntrack sampling with table size
	// to keep idle CPU low on routers with thousands of flows (#51), while WAN rates stay 3s.
	if (mono != null) {
		let ct_cnt = read_num('/proc/sys/net/netfilter/nf_conntrack_count') ?? 0;
		let ct_gap = ct_cnt > 3000 ? 15 : (ct_cnt > 800 ? 12 : (ct_cnt > 300 ? 9 : CT_LIVE_INTERVAL));
		ct_live_interval = ct_gap;
		if ((mono - ct_last_poll_mono) >= ct_gap) {
			if (!length(keys(lan_ip_to_mac)))
				poll_known_clients(now);
			ct_last_poll_mono = mono;
			if (poll_conntrack_accounting(mono, now) && !nlbw_available)
				accounting_source = 'conntrack';
		}
	}

	let eff_dev_interval = (accounting_source == 'conntrack') ? CT_DEVICE_INTERVAL : DEVICE_INTERVAL;
	if (mono != null && (mono - last_device_poll_mono) >= eff_dev_interval) {
		last_device_poll_mono = mono;
		let roster_changed = poll_known_clients(now, wan_info);
		let totals = null;
		if (nlbw_available) {
			totals = read_nlbw_totals();
			if (totals == null) {
				nlbw_available = false;
				prev_totals = null;
				prev_totals_mono = null;
				if (poll_conntrack_accounting(mono, now)) {
					accounting_source = 'conntrack';
					totals = clone_ct_totals();
				}
			}
		} else if (accounting_source == 'conntrack') {
			totals = clone_ct_totals();
		}
		let today_k = date_key(now);
		let need_daily_write = roster_changed || daily_dirty;
		if (totals != null) {
			if (prev_totals != null && prev_totals_mono != null) {
				let dt_dev = mono - prev_totals_mono;
				let min_dt = (accounting_source == 'conntrack') ? 8 : 20;
				if (!daily_days[today_k])
					daily_days[today_k] = {};
				if (dt_dev >= min_dt && dt_dev <= 120) {
					let day_bucket = daily_days[today_k];
					let day_changed = false;
					for (let mac, cur in totals) {
						let before = prev_totals[mac];
						if (!before) {
							if (!ct_live_ready) {
								if (!devices[mac])
									devices[mac] = { rx: null, tx: null, history: [], seen: now };
								else
									devices[mac].seen = now;
							}
							continue;
						}
						let drx = cur.rx - before.rx;
						let dtx = cur.tx - before.tx;
						if (drx < 0 || dtx < 0)
							continue;
						if (!ct_live_ready) {
							let rx_rate = int(drx / dt_dev + 0.5);
							let tx_rate = int(dtx / dt_dev + 0.5);
							let entry = devices[mac] ?? { rx: null, tx: null, history: [], seen: now };
							entry.rx = rx_rate;
							entry.tx = tx_rate;
							entry.seen = now;
							push(entry.history, [rx_rate, tx_rate]);
							while (length(entry.history) > DEVICE_HISTORY_POINTS)
								shift(entry.history);
							devices[mac] = entry;
						}

						if (accounting_source == 'nlbwmon') {
							if (book_ledger_delta(mac, 'nlbw', drx, dtx, mono, today_k))
								day_changed = true;
						} else if (!ct_live_ready) {
							if (book_ledger_delta(mac, 'ct', drx, dtx, mono, today_k))
								day_changed = true;
						}
					}
					for (let lmac in keys(acct_ledger)) {
						let s = acct_ledger[lmac];
						if (!s || (mono != null && (mono - (s.ts ?? 0)) > 120)) {
							delete acct_ledger[lmac];
							delete hw_port_credited[lmac];
							delete hw_stall_cnt[lmac];
						}
					}
					if (!ct_live_ready)
						device_updated = now;
					if (day_changed) {
						daily_dirty = true;
						need_daily_write = true;
					}
				}
			}
			prev_totals = totals;
			prev_totals_mono = mono;

			// Prune stale device entries
			for (let mac, entry in devices) {
				if (now - (entry.seen ?? 0) > DEVICE_TTL)
					delete devices[mac];
			}
		}
		if (need_daily_write)
			write_daily_ram(now);
		if (today_k != last_daily_day) {
			last_daily_day = today_k;
			write_daily_ram(now);
			flush_daily_flash(now);
		} else if ((now - last_daily_flush) >= DAILY_FLUSH_INTERVAL) {
			flush_daily_flash(now);
		}
	}

	// 4. Low-frequency per-WAN gateway ICMP latency probe (every 15s, backs off if unreachable)
	probe_all_gateways(mono, wan_info);

	// 5. Auto NAT & public IPv4 refresh (on boot, WAN IP change, or before 12h expiry)
	maybe_trigger_nat(now, mono, wan_info);

	// 6. Refresh Bing daily wallpaper URL cache in RAM (every 6h, non-blocking, progressive boot backoff #29)
	let wp_cooldown = wp_fail_streak <= 0 ? 0 : WALLPAPER_RETRY_STEPS[min(wp_fail_streak - 1, length(WALLPAPER_RETRY_STEPS) - 1)];
	if (wallpaper_mode == 'bing' && wan_info.any_up && mono != null && (mono - last_wp_attempt_mono) >= wp_cooldown && !fs.access(WALLPAPER_LOCK)) {
		let wp_need = true;
		let wp_raw = fs.readfile(WALLPAPER_PATH);
		if (wp_raw) {
			try {
				let wp = json(wp_raw);
				if (type(wp?.items) == 'array' && length(wp.items) > 0 && (now - (wp.updated ?? 0)) < WALLPAPER_REFRESH_INTERVAL) {
					wp_need = false;
					wp_fail_streak = 0;
				}
			} catch (e) {}
		}
		if (wp_need) {
			last_wp_attempt_mono = mono;
			wp_fail_streak++;
			system("if mkdir '" + WALLPAPER_LOCK + "' 2>/dev/null; then ( trap 'rmdir \"" + WALLPAPER_LOCK + "\" 2>/dev/null' EXIT; /usr/libexec/maofan-run wallpapers ) </dev/null >/dev/null 2>&1 & fi");
		}
	}

	write_history(now, mono, primary?.name);
	sleep_interruptible(interval);
}

// Graceful shutdown: persist accumulated daily stats to flash once
let exit_now = time();
write_daily_ram(exit_now);
flush_daily_flash(exit_now);
