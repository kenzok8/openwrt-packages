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

reply({
	ok: true,
	restarted: need_restart,
	settings: {
		wan: wan_val,
		nav_layout: nav_layout,
		temp_layout: temp_layout,
		brand_title: raw_brand,
		wallpaper_mode: wp_mode,
		update_check: upd_val == '1'
	}
});
