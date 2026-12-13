'use strict';
import * as fs from 'fs';

const OUT_PATH = '/tmp/maofan-wallpapers.json';
const TMP_PATH = '/tmp/maofan-wallpapers.json.new';
const FLASH_DIR = '/etc/maofan';
const FLASH_PATH = '/etc/maofan/wallpapers-cache.json';
const FLASH_TMP = '/etc/maofan/wallpapers-cache.json.new';
const BING_API = 'https://cn.bing.com/HPImageArchive.aspx?format=js&idx=0&n=8&mkt=zh-CN';

function fetch_text(url) {
	let cmd = null;
	if (fs.access('/bin/uclient-fetch', 'x'))
		cmd = "/bin/uclient-fetch -q -T 4 -O - '" + url + "' 2>/dev/null";
	else if (fs.access('/usr/bin/uclient-fetch', 'x'))
		cmd = "/usr/bin/uclient-fetch -q -T 4 -O - '" + url + "' 2>/dev/null";
	else if (fs.access('/usr/bin/curl', 'x'))
		cmd = "/usr/bin/curl -fsSL --max-time 4 '" + url + "' 2>/dev/null";
	if (!cmd)
		return null;
	let p = fs.popen(cmd, 'r');
	if (!p)
		return null;
	let raw = p.read('all');
	p.close();
	return raw;
}

let raw = fetch_text(BING_API);
if (!raw || !length(trim(raw)))
	exit(1);

let parsed = null;
try {
	parsed = json(raw);
} catch (e) {}

if (type(parsed?.images) != 'array' || !length(parsed.images))
	exit(1);

let items = [];
for (let img in parsed.images) {
	let fallback_u = (type(img?.url) == 'string' && length(img.url)) ? img.url : '';
	if (length(fallback_u) && substr(fallback_u, 0, 1) == '/')
		fallback_u = 'https://cn.bing.com' + fallback_u;
	if (length(fallback_u) && !match(fallback_u, /^https?:\/\//))
		fallback_u = '';

	let uhd_u = '';
	if (type(img?.urlbase) == 'string' && length(img.urlbase)) {
		uhd_u = img.urlbase + '_UHD.jpg';
		if (substr(uhd_u, 0, 1) == '/')
			uhd_u = 'https://cn.bing.com' + uhd_u;
		if (!match(uhd_u, /^https?:\/\//))
			uhd_u = '';
	}

	let u = length(uhd_u) ? uhd_u : fallback_u;
	if (!length(u))
		continue;
	let title = (type(img.title) == 'string' && length(trim(img.title))) ? trim(img.title) : '';
	let item = { url: u, title: title };
	if (length(uhd_u) && length(fallback_u) && fallback_u != uhd_u)
		item.fallback = fallback_u;
	push(items, item);
}

if (!length(items))
	exit(1);

let payload = {
	updated: time(),
	source: 'bing',
	items: items
};

let json_body = sprintf('%J', payload);
if (fs.writefile(TMP_PATH, json_body)) {
	fs.rename(TMP_PATH, OUT_PATH);
	// Persist a tiny fallback copy to flash only when the wallpaper URL list changes
	// (at most ~1 write/day) so login wallpapers show immediately after a reboot (#29).
	let prev_items_sig = '';
	let prev_raw = fs.readfile(FLASH_PATH);
	if (prev_raw) {
		try {
			let prev_parsed = json(prev_raw);
			if (type(prev_parsed?.items) == 'array')
				prev_items_sig = sprintf('%J', prev_parsed.items);
		} catch (e) {}
	}
	let next_items_sig = sprintf('%J', items);
	if (next_items_sig != prev_items_sig) {
		if (!fs.access(FLASH_DIR))
			fs.mkdir(FLASH_DIR, 0o755);
		if (fs.writefile(FLASH_TMP, json_body))
			fs.rename(FLASH_TMP, FLASH_PATH);
	}
	exit(0);
}
exit(1);
