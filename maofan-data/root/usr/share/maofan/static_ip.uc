'use strict';
import * as fs from 'fs';
import { cursor } from 'uci';

const MODE_ARG = ARGV[0] || 'get';
const DG_CONFIG_PATH = '/etc/config/device-gateway';
const DG_SYNC_PATH = '/usr/libexec/device-gateway-sync';
const DHCP_CONFIG_PATH = '/etc/config/dhcp';

function respond(obj) {
	print(obj, '\n');
	exit(0);
}

function valid_ipv4(ip) {
	if (type(ip) != 'string')
		return false;
	let s = trim(ip);
	let m = match(s, /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/);
	if (!m)
		return false;
	for (let i = 1; i <= 4; i++) {
		let n = +m[i];
		if (n < 0 || n > 255 || (length(m[i]) > 1 && substr(m[i], 0, 1) == '0'))
			return false;
	}
	return true;
}

function valid_mac(mac) {
	return type(mac) == 'string' && !!match(lc(trim(mac)), /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/);
}

function trim_spaces(val) {
	if (type(val) != 'string')
		return '';
	return replace(val, /^ +| +$/g, '');
}

function valid_dhcp_hostname(val) {
	if (type(val) != 'string')
		return false;
	if (!length(val))
		return true;
	return !!match(val, /^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/);
}

function normalize_mac_list(val) {
	let out = [];
	if (type(val) == 'array') {
		for (let item in val) {
			if (type(item) == 'string') {
				for (let part in split(trim(item), /\s+/)) {
					if (length(part))
						push(out, lc(part));
				}
			}
		}
	} else if (type(val) == 'string') {
		for (let part in split(trim(val), /\s+/)) {
			if (length(part))
				push(out, lc(part));
		}
	}
	return out;
}

function normalize_dns_list(val) {
	let raw = [];
	if (type(val) == 'array') {
		for (let item in val) {
			if (type(item) == 'string')
				push(raw, item);
		}
	} else if (type(val) == 'string') {
		push(raw, val);
	}
	let out = [];
	let seen = {};
	for (let chunk in raw) {
		for (let token in split(trim(chunk), /[\s,]+/)) {
			if (length(token) && !seen[token]) {
				seen[token] = true;
				push(out, token);
			}
		}
	}
	return out;
}

function run_cmd(cmd) {
	let p = fs.popen(cmd + ' 2>&1', 'r');
	if (!p)
		return { rc: -1, out: '无法启动系统命令' };
	let out = p.read('all') ?? '';
	let rc = p.close();
	return { rc: rc ?? 0, out: trim(out) };
}

function has_device_gateway() {
	return !!(fs.access(DG_CONFIG_PATH) && fs.access(DG_SYNC_PATH, 'x'));
}

function get_lan_ip(cfg) {
	let addr = cfg.get('network', 'lan', 'ipaddr');
	if (type(addr) == 'array' && length(addr))
		addr = addr[0];
	if (type(addr) == 'string') {
		addr = split(trim(addr), '/')[0];
		if (valid_ipv4(addr))
			return addr;
	}
	return null;
}

function read_presets(cfg) {
	let list = [];
	let map = {};
	cfg.foreach('device-gateway', 'gateway_preset', (s) => {
		let id = s['.name'];
		let addr = type(s.address) == 'string' ? trim(s.address) : '';
		if (!id || !valid_ipv4(addr))
			return;
		let label = (type(s.label) == 'string' && length(trim(s.label))) ? trim(s.label) : addr;
		let item = { id, label, address: addr };
		push(list, item);
		map[id] = item;
	});
	return { list, map };
}

function find_dg_rule(cfg, mac) {
	let found = null;
	cfg.foreach('device-gateway', 'rule', (s) => {
		if (found)
			return;
		if (type(s.mac) == 'string' && lc(trim(s.mac)) == mac)
			found = s;
	});
	return found;
}

function find_dhcp_host(cfg, mac) {
	let found = null;
	cfg.foreach('dhcp', 'host', (s) => {
		if (found)
			return;
		let macs = normalize_mac_list(s.mac);
		for (let m in macs) {
			if (m == mac) {
				found = {
					section: s,
					sid: s['.name'],
					macs,
					multi_mac: length(macs) > 1,
					dg_owned: s.dg_owner == 'device-gateway'
				};
				break;
			}
		}
	});
	return found;
}

function check_ip_conflict(cfg, ip, mac, include_dg) {
	let conflict = null;
	cfg.foreach('dhcp', 'host', (s) => {
		if (conflict)
			return;
		if (type(s.ip) != 'string' || trim(s.ip) != ip)
			return;
		let macs = normalize_mac_list(s.mac);
		let is_self = false;
		for (let m in macs) {
			if (m == mac) {
				is_self = true;
				break;
			}
		}
		if (!is_self) {
			let who = (type(s.name) == 'string' && length(trim(s.name))) ? trim(s.name) : (macs[0] ?? '其他设备');
			conflict = `IP ${ip} 已被静态租约「${who}」占用`;
		}
	});
	if (conflict || !include_dg)
		return conflict;

	cfg.foreach('device-gateway', 'rule', (s) => {
		if (conflict)
			return;
		if (s.enabled == '0')
			return;
		if (type(s.ip) != 'string' || trim(s.ip) != ip)
			return;
		let rmac = type(s.mac) == 'string' ? lc(trim(s.mac)) : '';
		if (rmac != mac) {
			let who = (type(s.name) == 'string' && length(trim(s.name))) ? trim(s.name) : (rmac || '其他规则');
			conflict = `IP ${ip} 已被指定网关规则「${who}」占用`;
		}
	});
	return conflict;
}

function restore_file(path, content) {
	if (type(content) == 'string') {
		try {
			fs.writefile(path, content);
		} catch (e) {}
	}
}

let req = null;
try {
	if (fs.stdin && !fs.stdin.isatty()) {
		let raw = fs.stdin.read(8192);
		if (raw && length(trim(raw)))
			req = json(raw);
	}
} catch (e) {}

if (type(req) != 'object' || !valid_mac(req.mac))
	respond({ ok: false, error: '缺少有效的 MAC 地址' });

const mac = lc(trim(req.mac));
const dg_avail = has_device_gateway();
let cfg = cursor();

if (MODE_ARG == 'get') {
	let lan_ip = get_lan_ip(cfg);
	let dhcp_entry = find_dhcp_host(cfg, mac);
	let dg_enabled = true;
	let presets = [];
	let dg_rule = null;

	if (dg_avail) {
		dg_enabled = (cfg.get('device-gateway', 'main', 'enabled') != '0');
		let p = read_presets(cfg);
		presets = p.list;
		dg_rule = find_dg_rule(cfg, mac);
	}

	let binding = {
		bound: false,
		source: 'none',
		multi_mac: dhcp_entry ? dhcp_entry.multi_mac : false,
		ip: '',
		name: '',
		gateway_mode: 'inherit',
		dns_mode: 'inherit',
		dns: ''
	};

	if (dg_avail && dg_rule && dg_rule.enabled != '0') {
		let gw_mode = type(dg_rule.gateway_mode) == 'string' ? trim(dg_rule.gateway_mode) : '';
		if (!length(gw_mode)) {
			if (type(dg_rule.gateway) == 'string' && valid_ipv4(dg_rule.gateway))
				gw_mode = 'gw_' + replace(trim(dg_rule.gateway), /\./g, '_');
			else
				gw_mode = 'inherit';
		}
		let dns_arr = normalize_dns_list(dg_rule.dns);
		let dns_mode = type(dg_rule.dns_mode) == 'string' ? trim(dg_rule.dns_mode) : '';
		if (!length(dns_mode))
			dns_mode = length(dns_arr) ? 'custom' : 'inherit';

		let dg_name = type(dg_rule.name) == 'string' ? trim_spaces(dg_rule.name) : '';
		let native_dhcp_name = (dhcp_entry && !dhcp_entry.dg_owned && type(dhcp_entry.section.name) == 'string')
			? trim_spaces(dhcp_entry.section.name)
			: '';
		let effective_name = dg_name;
		if (length(native_dhcp_name) && !valid_dhcp_hostname(native_dhcp_name))
			effective_name = native_dhcp_name;
		else if (!length(effective_name) && length(native_dhcp_name))
			effective_name = native_dhcp_name;

		binding = {
			bound: true,
			source: 'device-gateway',
			multi_mac: dhcp_entry ? dhcp_entry.multi_mac : false,
			ip: type(dg_rule.ip) == 'string' ? trim(dg_rule.ip) : '',
			name: effective_name,
			gateway_mode: gw_mode,
			dns_mode,
			dns: dns_mode == 'custom' ? join(', ', dns_arr) : ''
		};
	} else if (dhcp_entry) {
		binding = {
			bound: true,
			source: 'dhcp',
			multi_mac: dhcp_entry.multi_mac,
			ip: type(dhcp_entry.section.ip) == 'string' ? trim(dhcp_entry.section.ip) : '',
			name: type(dhcp_entry.section.name) == 'string' ? trim(dhcp_entry.section.name) : '',
			gateway_mode: 'inherit',
			dns_mode: 'inherit',
			dns: ''
		};
	}

	respond({
		ok: true,
		mode: dg_avail ? 'device-gateway' : 'dhcp',
		dg_enabled,
		lan_ip,
		presets,
		binding
	});
}

// MODE_ARG == 'save'
const action = (req.action == 'delete') ? 'delete' : 'save';

if (action == 'delete') {
	let backup_dhcp = fs.readfile(DHCP_CONFIG_PATH);
	let backup_dg = dg_avail ? fs.readfile(DG_CONFIG_PATH) : null;
	let removed_dg = false;
	let removed_native_dhcp = false;

	if (dg_avail) {
		let to_del = [];
		cfg.foreach('device-gateway', 'rule', (s) => {
			if (type(s.mac) == 'string' && lc(trim(s.mac)) == mac)
				push(to_del, s['.name']);
		});
		for (let sid in to_del) {
			cfg.delete('device-gateway', sid);
			removed_dg = true;
		}
		if (removed_dg && !cfg.commit('device-gateway')) {
			restore_file(DG_CONFIG_PATH, backup_dg);
			respond({ ok: false, error: '写入指定网关配置失败' });
		}
	}

	let dhcp_entry = find_dhcp_host(cfg, mac);
	if (dhcp_entry && !dhcp_entry.dg_owned) {
		if (dhcp_entry.multi_mac) {
			let remain = [];
			for (let m in dhcp_entry.macs) {
				if (m != mac)
					push(remain, m);
			}
			if (length(remain))
				cfg.set('dhcp', dhcp_entry.sid, 'mac', remain);
			else
				cfg.delete('dhcp', dhcp_entry.sid);
		} else {
			cfg.delete('dhcp', dhcp_entry.sid);
		}
		if (!cfg.commit('dhcp')) {
			restore_file(DHCP_CONFIG_PATH, backup_dhcp);
			if (dg_avail)
				restore_file(DG_CONFIG_PATH, backup_dg);
			respond({ ok: false, error: '写入 DHCP 配置失败' });
		}
		removed_native_dhcp = true;
	}

	if (dg_avail && removed_dg) {
		let res = run_cmd(DG_SYNC_PATH);
		if (res.rc != 0) {
			restore_file(DG_CONFIG_PATH, backup_dg);
			restore_file(DHCP_CONFIG_PATH, backup_dhcp);
			respond({ ok: false, error: res.out || '同步指定网关规则失败，已恢复原配置' });
		}
	}
	if (removed_native_dhcp) {
		run_cmd('/etc/init.d/dnsmasq reload');
	}

	respond({
		ok: true,
		mode: dg_avail ? 'device-gateway' : 'dhcp',
		bound: false,
		message: '已取消静态 IP 绑定，设备将恢复动态获取'
	});
}

// action == 'save'
let ip = type(req.ip) == 'string' ? trim(req.ip) : '';
if (!valid_ipv4(ip))
	respond({ ok: false, error: '请输入有效的 IPv4 地址（例如 192.168.1.100）' });

let name_provided = exists(req, 'name');
let raw_name = (type(req.name) == 'string') ? trim_spaces(req.name) : '';
if (name_provided && req.name != null && type(req.name) != 'string')
	respond({ ok: false, error: '主机名必须为字符串' });
if (length(raw_name) && !valid_dhcp_hostname(raw_name))
	respond({ ok: false, error: '主机名仅支持英文字母、数字和短横线（-），不能包含中文、空格或特殊符号（可留空）' });
let name = raw_name;
let conflict = check_ip_conflict(cfg, ip, mac, dg_avail);
if (conflict)
	respond({ ok: false, error: conflict });

if (dg_avail) {
	if (cfg.get('device-gateway', 'main', 'enabled') == '0')
		respond({ ok: false, error: '「指定网关」插件当前已停用，请先到指定网关页面启用后再保存' });

	let presets = read_presets(cfg).map;
	let gw_mode = type(req.gateway_mode) == 'string' ? trim(req.gateway_mode) : 'inherit';
	if (!length(gw_mode))
		gw_mode = 'inherit';
	if (gw_mode != 'inherit' && !presets[gw_mode])
		respond({ ok: false, error: '所选网关预设不存在，请刷新后重试' });

	let dns_mode = type(req.dns_mode) == 'string' ? trim(req.dns_mode) : 'inherit';
	if (!length(dns_mode))
		dns_mode = 'inherit';
	const VALID_DNS_MODES = { inherit: true, ali: true, tencent: true, '114': true, custom: true };
	if (!VALID_DNS_MODES[dns_mode])
		respond({ ok: false, error: '无效的 DNS 模式' });

	let dns_list = [];
	if (dns_mode == 'custom') {
		dns_list = normalize_dns_list(req.dns);
		if (!length(dns_list))
			respond({ ok: false, error: '自定义 DNS 不能为空，请填写至少一个 IPv4 地址' });
		for (let d in dns_list) {
			if (!valid_ipv4(d))
				respond({ ok: false, error: `自定义 DNS 地址无效：${d}` });
		}
	}

	let backup_dg = fs.readfile(DG_CONFIG_PATH);
	let backup_dhcp = fs.readfile(DHCP_CONFIG_PATH);
	let touched_dhcp = false;

	// If a native (non-dg_owned) dhcp host already exists for this MAC, keep its IP & hostname aligned
	// (including explicitly clearing an invalid legacy hostname #78).
	let dhcp_entry = find_dhcp_host(cfg, mac);
	if (dhcp_entry && !dhcp_entry.dg_owned) {
		if (dhcp_entry.multi_mac) {
			let cur_ip = type(dhcp_entry.section.ip) == 'string' ? trim(dhcp_entry.section.ip) : '';
			let cur_name = type(dhcp_entry.section.name) == 'string' ? trim_spaces(dhcp_entry.section.name) : '';
			let sync_name = name_provided && (cur_name != name);
			if (cur_ip != ip || sync_name || gw_mode != 'inherit' || dns_mode != 'inherit')
				respond({ ok: false, error: '该 MAC 属于多 MAC 静态租约，请前往「DHCP/DNS」页面单独调整' });
		} else {
			let cur_ip = type(dhcp_entry.section.ip) == 'string' ? trim(dhcp_entry.section.ip) : '';
			let cur_name = type(dhcp_entry.section.name) == 'string' ? trim_spaces(dhcp_entry.section.name) : '';
			let sync_name = name_provided && (cur_name != name);
			if (cur_ip != ip || sync_name) {
				cfg.set('dhcp', dhcp_entry.sid, 'ip', ip);
				if (sync_name) {
					if (length(name))
						cfg.set('dhcp', dhcp_entry.sid, 'name', name);
					else
						cfg.delete('dhcp', dhcp_entry.sid, 'name');
				}
				if (!cfg.commit('dhcp')) {
					restore_file(DHCP_CONFIG_PATH, backup_dhcp);
					respond({ ok: false, error: '更新已有系统静态租约失败' });
				}
				touched_dhcp = true;
			}
		}
	}

	let rule = find_dg_rule(cfg, mac);
	let sid = rule ? rule['.name'] : cfg.add('device-gateway', 'rule');
	if (!sid) {
		if (touched_dhcp)
			restore_file(DHCP_CONFIG_PATH, backup_dhcp);
		respond({ ok: false, error: '无法创建指定网关规则' });
	}

	cfg.set('device-gateway', sid, 'enabled', '1');
	cfg.set('device-gateway', sid, 'mac', mac);
	cfg.set('device-gateway', sid, 'ip', ip);
	if (name_provided) {
		if (length(name))
			cfg.set('device-gateway', sid, 'name', name);
		else
			cfg.delete('device-gateway', sid, 'name');
	}
	cfg.set('device-gateway', sid, 'gateway_mode', gw_mode);
	cfg.delete('device-gateway', sid, 'gateway');
	cfg.set('device-gateway', sid, 'dns_mode', dns_mode);
	if (dns_mode == 'custom')
		cfg.set('device-gateway', sid, 'dns', dns_list);
	else
		cfg.delete('device-gateway', sid, 'dns');

	if (!cfg.commit('device-gateway')) {
		restore_file(DG_CONFIG_PATH, backup_dg);
		if (touched_dhcp)
			restore_file(DHCP_CONFIG_PATH, backup_dhcp);
		respond({ ok: false, error: '保存指定网关配置失败' });
	}

	let res = run_cmd(DG_SYNC_PATH);
	if (res.rc != 0) {
		restore_file(DG_CONFIG_PATH, backup_dg);
		if (touched_dhcp)
			restore_file(DHCP_CONFIG_PATH, backup_dhcp);
		respond({ ok: false, error: res.out || '同步规则失败，已保留原配置' });
	}
	if (touched_dhcp) {
		let reload_res = run_cmd('/etc/init.d/dnsmasq reload');
		if (reload_res.rc != 0) {
			restore_file(DG_CONFIG_PATH, backup_dg);
			restore_file(DHCP_CONFIG_PATH, backup_dhcp);
			run_cmd(DG_SYNC_PATH);
			run_cmd('/etc/init.d/dnsmasq reload');
			respond({ ok: false, error: reload_res.out || '重载 dnsmasq 失败，已恢复原配置' });
		}
	}

	respond({
		ok: true,
		mode: 'device-gateway',
		bound: true,
		ip,
		message: '静态 IP 配置已生效，设备重连或租约续期后即可使用'
	});
}

// Generic OpenWrt DHCP fallback mode (no device-gateway installed)
let backup_dhcp = fs.readfile(DHCP_CONFIG_PATH);
let dhcp_entry = find_dhcp_host(cfg, mac);
if (dhcp_entry && dhcp_entry.multi_mac)
	respond({ ok: false, error: '该 MAC 属于多 MAC 静态租约，请前往「DHCP/DNS」页面修改' });

let sid = dhcp_entry ? dhcp_entry.sid : cfg.add('dhcp', 'host');
if (!sid)
	respond({ ok: false, error: '无法创建 DHCP 静态租约' });

if (!dhcp_entry)
	cfg.set('dhcp', sid, 'mac', [mac]);
cfg.set('dhcp', sid, 'ip', ip);
if (name_provided) {
	if (length(name))
		cfg.set('dhcp', sid, 'name', name);
	else
		cfg.delete('dhcp', sid, 'name');
} else if (!dhcp_entry) {
	cfg.delete('dhcp', sid, 'name');
}

if (!cfg.commit('dhcp')) {
	restore_file(DHCP_CONFIG_PATH, backup_dhcp);
	respond({ ok: false, error: '写入 DHCP 配置失败' });
}

let reload_res = run_cmd('/etc/init.d/dnsmasq reload');
if (reload_res.rc != 0) {
	restore_file(DHCP_CONFIG_PATH, backup_dhcp);
	run_cmd('/etc/init.d/dnsmasq reload');
	respond({ ok: false, error: reload_res.out || '重载 dnsmasq 失败，已恢复原配置' });
}

respond({
	ok: true,
	mode: 'dhcp',
	bound: true,
	ip,
	message: '静态 IP 已保存并生效，设备重连或租约续期后即可使用'
});
