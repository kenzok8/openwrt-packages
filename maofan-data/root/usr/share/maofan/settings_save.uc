'use strict';
import * as fs from 'fs';
import { cursor } from 'uci';

function reply(obj) {
	print(sprintf('%J\n', obj));
	exit(0);
}

let raw = '';
try {
	if (fs.stdin && !fs.stdin.isatty())
		raw = fs.stdin.read(4096) ?? '';
} catch (e) {}

let req = null;
try {
	req = length(trim(raw)) ? json(raw) : {};
} catch (e) {
	reply({ ok: false, error: '请求格式无效' });
}

if (type(req) != 'object')
	reply({ ok: false, error: '请求参数无效' });

function utf8_truncate(s, max_chars) {
	if (type(s) != 'string' || !length(s))
		return '';
	let len = length(s);
	let i = 0, chars = 0;
	while (i < len && chars < max_chars) {
		let b = ord(s, i);
		let step = (b & 0x80) == 0 ? 1 : ((b & 0xE0) == 0xC0 ? 2 : ((b & 0xF0) == 0xE0 ? 3 : ((b & 0xF8) == 0xF0 ? 4 : 1)));
		if (i + step > len)
			break;
		i += step;
		chars++;
	}
	return substr(s, 0, i);
}

// Validate wan setting: 'auto' or comma/space-separated interface names
let raw_wan = trim('' + (req.wan ?? 'auto'));
let wan_val = 'auto';
if (length(raw_wan) && lc(raw_wan) != 'auto') {
	let parts = split(raw_wan, /[ \t\r\n,]+/);
	let clean = [];
	let seen = {};
	for (let p in parts) {
		if (!length(p))
			continue;
		if (!match(p, /^[A-Za-z0-9_-]{1,32}$/))
			reply({ ok: false, error: '接口名称不合法：' + p });
		if (!seen[p]) {
			seen[p] = true;
			push(clean, p);
		}
	}
	if (length(clean) > 8)
		reply({ ok: false, error: '监控接口数量不能超过 8 个' });
	if (length(clean))
		wan_val = join(',', clean);
}

// Validate nav_layout ('side' or 'top')
let nav_layout = lc(trim('' + (req.nav_layout ?? 'side')));
if (nav_layout != 'top')
	nav_layout = 'side';

// Validate temp_layout ('grid' or 'stack')
let temp_layout = lc(trim('' + (req.temp_layout ?? 'grid')));
if (temp_layout != 'stack')
	temp_layout = 'grid';

// Validate brand_title (plain text, max 48 UTF-8 chars, no control chars or angle brackets)
let raw_brand = trim('' + (req.brand_title ?? ''));
raw_brand = replace(raw_brand, /[[:cntrl:]<>]/g, '');
raw_brand = utf8_truncate(raw_brand, 48);

// Validate wallpaper_mode
let wp_mode = lc(trim('' + (req.wallpaper_mode ?? 'bing')));
if (!(wp_mode in ['bing', 'local', 'gradient', 'custom']))
	wp_mode = 'bing';

// Validate update_check
let upd_val = (req.update_check === false || req.update_check === 0 || req.update_check === '0') ? '0' : '1';

let cfg = cursor();
let prev_wan = trim('' + (cfg.get('maofan', 'main', 'wan') ?? 'auto'));
let prev_wp = lc(trim('' + (cfg.get('maofan', 'main', 'wallpaper_mode') ?? 'bing')));

if (!cfg.get('maofan', 'main'))
	cfg.set('maofan', 'main', 'main');

cfg.set('maofan', 'main', 'wan', wan_val);
cfg.set('maofan', 'main', 'nav_layout', nav_layout);
cfg.set('maofan', 'main', 'temp_layout', temp_layout);
cfg.set('maofan', 'main', 'brand_title', raw_brand);
cfg.set('maofan', 'main', 'wallpaper_mode', wp_mode);
cfg.set('maofan', 'main', 'update_check', upd_val);

if (!cfg.commit('maofan'))
	reply({ ok: false, error: '保存配置失败，请检查只读文件系统或权限' });

// If uplink interface changed, reset cached NAT/history and restart collector asynchronously
let need_restart = (prev_wan != wan_val || prev_wp != wp_mode);
if (prev_wan != wan_val) {
	try { fs.unlink('/tmp/maofan-nat.json'); } catch (e) {}
}
if (need_restart) {
	system('/bin/sh -c \'(/etc/init.d/maofan-collector restart >/dev/null 2>&1) </dev/null >/dev/null 2>&1 &\'');
}

// Optional GL-VB7200BE screen settings (only touched when screen_enabled is provided and binary exists)
let screen_reply = null;
if (exists(req, 'screen_enabled') && req.screen_enabled != null && fs.access('/usr/libexec/maofan-screen', 'x')) {
	let sc_en = (req.screen_enabled === false || req.screen_enabled === 0 || req.screen_enabled === '0') ? '0' : '1';
	let sc_br = int(req.screen_brightness ?? 120);
	if (sc_br == null || sc_br < 5) sc_br = 30;
	if (sc_br > 120) sc_br = 120;
	let sc_sl = int(req.screen_sleep_sec ?? 0);
	if (sc_sl == null || sc_sl < 0) sc_sl = 0;
	if (sc_sl > 86400) sc_sl = 86400;
	let sc_pg = int(req.screen_default_page ?? 0);
	if (sc_pg == null || sc_pg < 0 || sc_pg > 3) sc_pg = 0;

	if (!fs.access('/etc/config/maofan_screen')) {
		try { fs.writefile('/etc/config/maofan_screen', "config main 'main'\n"); } catch (e) {}
	}
	let prev_sc_en = trim('' + (cfg.get('maofan_screen', 'main', 'enabled') ?? ''));
	let prev_sc_br = trim('' + (cfg.get('maofan_screen', 'main', 'brightness') ?? ''));
	let prev_sc_sl = trim('' + (cfg.get('maofan_screen', 'main', 'sleep_sec') ?? ''));
	let prev_sc_pg = trim('' + (cfg.get('maofan_screen', 'main', 'default_page') ?? ''));
	let prev_sc_qr = trim('' + (cfg.get('maofan_screen', 'main', 'wifi_qr') ?? ''));
	let sc_qr = (exists(req, 'screen_wifi_qr') && req.screen_wifi_qr != null)
		? ((req.screen_wifi_qr === false || req.screen_wifi_qr === 0 || req.screen_wifi_qr === '0') ? '0' : '1')
		: (prev_sc_qr == '0' ? '0' : '1');

	if (!cfg.get('maofan_screen', 'main'))
		cfg.set('maofan_screen', 'main', 'main');
	cfg.set('maofan_screen', 'main', 'enabled', sc_en);
	cfg.set('maofan_screen', 'main', 'brightness', '' + sc_br);
	cfg.set('maofan_screen', 'main', 'sleep_sec', '' + sc_sl);
	cfg.set('maofan_screen', 'main', 'default_page', '' + sc_pg);
	cfg.set('maofan_screen', 'main', 'wifi_qr', sc_qr);

	if (!cfg.commit('maofan_screen'))
		reply({ ok: false, error: '保存副屏配置失败，请检查只读文件系统或权限' });

	let sc_running = false;
	for (let entry in fs.lsdir('/proc') ?? []) {
		if (match(entry, /^[0-9]+$/) && fs.readlink('/proc/' + entry + '/exe') == '/usr/libexec/maofan-screen') {
			sc_running = true;
			break;
		}
	}

	let sc_changed = (prev_sc_en != sc_en || prev_sc_br != ('' + sc_br) || prev_sc_sl != ('' + sc_sl) || prev_sc_pg != ('' + sc_pg) || (prev_sc_qr != '' ? prev_sc_qr : '1') != sc_qr);
	if (sc_en == '1') {
		if (sc_changed || !sc_running) {
			system('/bin/sh -c \'(/etc/init.d/maofan-screen enable >/dev/null 2>&1; /etc/init.d/maofan-screen restart >/dev/null 2>&1) </dev/null >/dev/null 2>&1 &\'');
		}
	} else {
		if (sc_changed || sc_running) {
			system('/bin/sh -c \'(/etc/init.d/maofan-screen disable >/dev/null 2>&1; /etc/init.d/maofan-screen stop >/dev/null 2>&1) </dev/null >/dev/null 2>&1 &\'');
		}
	}

	screen_reply = {
		supported: true,
		installed: true,
		enabled: sc_en == '1',
		running: sc_en == '1',
		brightness: sc_br,
		sleep_sec: sc_sl,
		default_page: sc_pg,
		wifi_qr: sc_qr == '1'
	};
}

let out_settings = {
	wan: wan_val,
	nav_layout: nav_layout,
	temp_layout: temp_layout,
	brand_title: raw_brand,
	wallpaper_mode: wp_mode,
	update_check: upd_val == '1'
};
if (screen_reply)
	out_settings.screen = screen_reply;

reply({
	ok: true,
	restarted: need_restart,
	settings: out_settings
});
