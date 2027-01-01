'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require request';
'require carbon.markdown as markdown';
'require carbon.home as home';

/*
 * System → Carbon Theme Settings. Every section talks to the
 * luci.carbon_update rpcd backend; status() returns what all of them show.
 */
const call = (method, params) => rpc.declare({ object: 'luci.carbon_update', method: method, params: params, expect: { '': {} }, reject: true });
const status = call('status');
const check = call('check');
const upgrade = call('upgrade', [ 'version' ]);
const configure = call('configure', [ 'mirror' ]);
const setDefaultHome = call('set_default_home', [ 'enabled' ]);
const setContentWidth = call('set_content_width', [ 'width' ]);
const setDashboard = call('set_dashboard', [ 'action', 'hero', 'topology', 'sections', 'monitor', 'tiles', 'details' ]);
const setSimpleMenu = call('set_simple_menu', [ 'action', 'common', 'system' ]);
const setLogo = call('logo', [ 'action' ]);
const callNames = (method, params) => rpc.declare({ object: 'luci.carbon_names', method: method, params: params, expect: { '': {} }, reject: true });
const listDeviceNames = callNames('list');
const setDeviceName = callNames('set', [ 'mac', 'name', 'type' ]);
const resetDeviceNames = callNames('reset');

/* Must match the rpcd backend and its ACL (the only file cgi-upload may write). */
const LOGO_UPLOAD = '/tmp/carbon-logo.upload';
const LOGO_MAX = 262144;
/* fixed path: this page also works while another theme is active */
const LOGO_DEFAULT = '/luci-static/carbon/logo.svg';
const STANDALONE_CSS = '/luci-static/carbon/update-page.css';
const I18N_BASE = '/luci-static/carbon/i18n/';
const I18N_CODES = { 'de': 1, 'es': 1, 'fr': 1, 'it': 1, 'ja': 1, 'ko': 1, 'pt-br': 1, 'ru': 1, 'tr': 1, 'vi': 1, 'zh-cn': 1, 'zh-tw': 1 };
const I18N_ALIAS = { 'zh': 'zh-cn', 'zh-hans': 'zh-cn', 'zh-sg': 'zh-cn', 'zh-hant': 'zh-tw', 'zh-hk': 'zh-tw', 'zh-mo': 'zh-tw', 'pt': 'pt-br' };
const LOGO_TYPES = /^image\/(png|jpeg|gif|webp|svg\+xml)$/;
const LOGO_NAMES = /\.(png|jpe?g|gif|webp|svg)$/i;
const MIRROR_RE = /^https:\/\/[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?(\/[A-Za-z0-9._~%+-]+)*\/?$/;

const isCarbonActive = () => !!(window.Carbon && typeof window.Carbon.t === 'function');

/* Theme strings: Carbon's bundled catalogue (preloaded by Carbon's header or
   loaded on demand below under other themes), falling back to LuCI's _(). */
const N_ = s => s;
const tr = (s, ...args) => {
	if (isCarbonActive())
		return window.Carbon.t(s, ...args);
	const dict = window.Carbon && window.Carbon.I18N;
	const raw = (dict && Object.prototype.hasOwnProperty.call(dict, s) && dict[s]) || _(s);
	const out = String(raw);
	if (!args.length) return out;
	if (typeof out.format === 'function') return out.format(...args);
	let i = 0;
	return out.replace(/%[sd]/g, (m) => (i < args.length ? String(args[i++]) : m));
};

function resolveI18nCode() {
	let raw = (typeof document !== 'undefined' && document.documentElement && document.documentElement.getAttribute('lang')) || '';
	if (!raw && typeof L !== 'undefined' && L && L.env && L.env.lang && L.env.lang !== 'auto')
		raw = L.env.lang;
	if (!raw && typeof document !== 'undefined' && document.body && typeof document.body.className === 'string') {
		const m = document.body.className.match(/\blang_([A-Za-z0-9_-]+)/);
		if (m) raw = m[1];
	}
	const norm = String(raw || 'en').trim().toLowerCase().replace(/_/g, '-');
	const base = norm.split('-')[0];
	for (const candidate of [I18N_ALIAS[norm] || norm, I18N_ALIAS[base] || base]) {
		if (I18N_CODES[candidate]) return candidate;
	}
	return null;
}

function loadHeadAsset(id, tag, attr, url) {
	if (document.getElementById(id)) return Promise.resolve();
	return new Promise((resolve) => {
		const el = document.createElement(tag);
		let done = false;
		const finish = () => { if (!done) { done = true; resolve(); } };
		const timer = setTimeout(finish, 1500);
		el.id = id;
		if (tag === 'link') el.rel = 'stylesheet';
		el.onload = el.onerror = () => { clearTimeout(timer); finish(); };
		el[attr] = url;
		document.head.appendChild(el);
	});
}

function ensureHostAssets(version) {
	if (isCarbonActive() || typeof document === 'undefined' || !document.head || typeof document.createElement !== 'function')
		return Promise.resolve();
	const qs = version && /^[0-9A-Za-z._-]{1,40}$/.test(String(version)) ? '?v=' + encodeURIComponent(version) : '';
	const tasks = [loadHeadAsset('carbon-update-css', 'link', 'href', STANDALONE_CSS + qs)];
	const i18nCode = !(window.Carbon && window.Carbon.I18N) ? resolveI18nCode() : null;
	if (i18nCode)
		tasks.push(loadHeadAsset('carbon-update-i18n', 'script', 'src', I18N_BASE + i18nCode + '.js' + qs));
	return Promise.all(tasks);
}

function detectHostDark() {
	if (isCarbonActive() || typeof document === 'undefined' || typeof window === 'undefined' || typeof window.getComputedStyle !== 'function')
		return false;
	if (document.documentElement && document.documentElement.hasAttribute('data-darkmode'))
		return false;
	for (const el of [document.body, document.documentElement]) {
		if (!el) continue;
		const bg = String(window.getComputedStyle(el).backgroundColor || '');
		const m = bg.match(/rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([0-9.]+))?\s*\)/i);
		if (!m) continue;
		if (m[4] != null && Number(m[4]) <= 0.1) continue;
		const lum = (0.2126 * Number(m[1]) + 0.7152 * Number(m[2]) + 0.0722 * Number(m[3])) / 255;
		return lum < 0.35;
	}
	return false;
}
/* backend error codes → messages */
const errors = {
	/* updates */
	network: N_('Download failed. Check internet access, DNS, router time and GitHub availability.'),
	metadata: N_('Release metadata or package version is invalid. Nothing was installed.'),
	checksum: N_('The downloaded file failed its size or SHA-256 check. Nothing was installed.'),
	signature: N_('APK signature verification failed. Nothing was installed; signature checks remain enabled.'),
	install: N_('The package manager could not finish installation. See the log below.'),
	version: N_('The installed version does not match the release. Check the installation log.'),
	settings: N_('The package was installed, but restoring theme preferences failed. Check System → Language and Style.'),
	interrupted: N_('The update was interrupted. Check the installed version before trying again.'),
	stale: N_('The release changed, expired, or is no longer newer. Check for updates again.'),
	invalid: N_('Invalid update request.'),
	busy: N_('Another update operation is running.'),
	dependencies: N_('Install curl, ca-bundle and flock, and restore the Carbon public key if missing.'),
	manual_install: N_('apk/opkg has no record of this Carbon install (for example, it was copied by an older carbon-install.sh). Run the latest carbon-install.sh once, or install the APK/IPK package, to enable online upgrades.'),
	space: N_('Not enough temporary storage or unable to create update files.'),
	state: N_('Unable to access update state storage.'),
	invalid_home: N_('Invalid homepage setting.'),
	invalid_width: N_('Invalid content width setting.'),
	invalid_dashboard: N_('Invalid dashboard layout.'),
	invalid_simple_menu: N_('Invalid simple menu configuration.'),
	invalid_mirror: N_('Enter an HTTPS mirror prefix such as https://mirror.example.com/ (letters, digits and . _ ~ % + - only).'),
	/* logo */
	logo_missing: N_('The uploaded file did not reach the router. Try again.'),
	logo_size: N_('The logo must be at most 256 KB.'),
	logo_type: N_('Unsupported file. Use a PNG, JPEG, WebP, GIF or SVG image.'),
	logo_unsafe: N_('This SVG contains scripts, event handlers, links or embedded documents and was rejected. Save it as a plain SVG or PNG.'),
	logo_denied: N_('Permission denied. Log out and log in again once after updating Carbon, then retry.')
};
const message = code => errors[code] ? tr(errors[code]) : String(code || '');
const sameVersion = (a, b) => !!a && !!b && String(a).replace(/-r?(\d+)$/, '-r$1') === String(b).replace(/-r?(\d+)$/, '-r$1');
const writable = () => L.hasViewPermission();

/* LuCI's E() renders a null array item as the text "null": never pass one */
/* Settings are grouped like a system preferences pane: a small heading over a
   card of rows. Each row is a title (with an optional "?" tip holding the long
   explanation), one short status line, and its controls on the right. */
const group = (title, rows) => E('div', { 'class': 'cb-set-group' }, [
	E('h3', { 'class': 'cb-set-heading' }, [title]),
	E('div', { 'class': 'cb-set-card' }, rows)
]);
const note = () => E('p', { 'class': 'cb-update-note cb-set-sub', 'role': 'status', 'aria-live': 'polite' });
function row({ title, labelFor, tip, status, control, extra, cls }) {
	const heading = E('h3', {}, [labelFor ? E('label', { 'for': labelFor }, [title]) : title].concat(tip ? [hint(tip)] : []));
	return E('section', { 'class': 'cbi-section cb-set-row' + (cls ? ' ' + cls : '') }, [
		E('div', { 'class': 'cb-set-label' }, [heading].concat(status ? [status] : []))
	].concat(control ? [E('div', { 'class': 'cb-set-control' }, [control])] : [], extra || []));
}
/* a collapsible row (release notes, installation log) */
const foldRow = (title, open, children) => E('details', Object.assign({ 'class': 'cb-set-row cb-set-fold' }, open ? { 'open': '' } : {}),
	[E('summary', {}, [title])].concat(children));
/* "?" toggletip: hover or keyboard focus shows the text, a click or tap pins it,
   Esc or a click elsewhere closes it. Keeps long explanations off the page. */
let hintSeq = 0;
function hint(text) {
	const id = 'cb-hint-' + (++hintSeq);
	let wrap = null;
	const outside = (e) => { if (!wrap.contains(e.target)) setOpen(false); };
	const setOpen = (on) => {
		wrap.classList.toggle('open', on);
		button.setAttribute('aria-expanded', on ? 'true' : 'false');
		if (on) document.addEventListener('pointerdown', outside, true);
		else document.removeEventListener('pointerdown', outside, true);
	};
	const button = E('button', {
		'type': 'button', 'class': 'cb-hint-btn', 'aria-label': tr('About this setting'),
		'aria-describedby': id, 'aria-expanded': 'false',
		'click': () => setOpen(!wrap.classList.contains('open')),
		'keydown': (e) => { if (e.key === 'Escape') setOpen(false); }
	}, ['?']);
	wrap = E('span', { 'class': 'cb-hint' }, [button, E('span', { 'class': 'cb-hint-bubble', 'id': id, 'role': 'tooltip' }, [text])]);
	return wrap;
}
const actions = (children) => E('div', { 'class': 'cb-update-actions' }, children);
const external = (href, text) => E('a', { 'href': href, 'target': '_blank', 'rel': 'noopener noreferrer' }, text);

/* ---- custom logo: preview, upload (cgi-upload → rpcd validation), restore default ---- */
function logoSection(data) {
	let logoUrl = data.logo || '';
	const preview = E('img', { 'class': 'cb-logo-preview', 'width': '44', 'height': '44', 'alt': tr('Current logo') });
	const state = note();
	const input = E('input', {
		'type': 'file', 'id': 'carbon-logo-file', 'hidden': true,
		'accept': 'image/png,image/jpeg,image/webp,image/gif,image/svg+xml,.svg',
		'change': () => {
			const file = input.files && input.files[0];
			input.value = '';
			if (!file) return;
			if (!LOGO_TYPES.test(file.type) && !LOGO_NAMES.test(file.name)) { state.textContent = message('logo_type'); return; }
			if (!file.size || file.size > LOGO_MAX) { state.textContent = message('logo_size'); return; }
			return apply(() => upload(file), tr('Logo saved.'));
		}
	});
	const uploadButton = E('button', { 'class': 'cbi-button cbi-button-action', 'click': () => input.click() }, tr('Upload logo…'));
	const resetButton = E('button', { 'class': 'cbi-button cbi-button-reset', 'click': () => apply(() => setLogo('reset'), tr('The default logo is restored.')) }, tr('Restore default'));

	const paint = () => {
		const src = logoUrl || LOGO_DEFAULT;
		preview.src = src;
		uploadButton.disabled = !writable();
		resetButton.disabled = !logoUrl || !writable();
		/* the rest of the page follows without a reload when Carbon is active */
		document.querySelectorAll('.cb-brand-logo, .cb-hero-icon img').forEach((img) => {
			img.src = src;
			if (logoUrl) img.setAttribute('data-custom', ''); else img.removeAttribute('data-custom');
		});
		if (isCarbonActive()) {
			document.querySelectorAll('link[rel="icon"], link[rel="apple-touch-icon"]').forEach((link) => {
				link.href = src;
				if (logoUrl) link.removeAttribute('type');
			});
		}
	};
	async function upload(file) {
		const form = new FormData();
		form.append('sessionid', rpc.getSessionID());
		form.append('filename', LOGO_UPLOAD);
		form.append('filedata', file);
		const res = await request.post(L.env.cgi_base + '/cgi-upload', form, { timeout: 0 });
		if (res.status === 403) return { error: 'logo_denied' };
		if (!res.ok) throw new Error(res.statusText || ('HTTP ' + res.status));
		return setLogo('set');
	}
	async function apply(action, done) {
		uploadButton.disabled = resetButton.disabled = true;
		state.textContent = tr('Saving…');
		try {
			const result = await action();
			if (result.error) state.textContent = message(result.error);
			else { logoUrl = result.logo || ''; state.textContent = done; }
		}
		catch (e) { state.textContent = e.message; }
		paint();
	}
	paint();

	return row({
		title: tr('Logo'), status: state,
		tip: tr('Shown in the sidebar, on the login page, on the overview and as the browser icon. PNG, JPEG, WebP, GIF or SVG up to 256 KB; a square image of at least 128 × 128 pixels looks best. The logo is kept across theme updates and firmware upgrades that keep settings.'),
		control: E('div', { 'class': 'cb-logo-row' }, [preview, E('div', { 'class': 'cb-logo-actions' }, [uploadButton, resetButton, input])])
	});
}

/* The stock overview already contains Carbon; offer an override only when
 * the firmware actually selects another page as its home. */
function homeSection(data) {
	let enabled = data.default_home === true;
	const state = note();
	const input = E('input', {
		'type': 'checkbox', 'id': 'carbon-default-home',
		'change': async () => {
			if (!writable() || input.disabled) return;
			const next = input.checked;
			input.disabled = true;
			state.textContent = tr('Saving…');
			try {
				const result = await setDefaultHome(next ? '1' : '0');
				if (result.error) state.textContent = message(result.error);
				else { enabled = result.default_home === true; state.textContent = tr('Saved.'); }
			}
			catch (e) { state.textContent = e.message; }
			finally { input.checked = enabled; input.disabled = !writable(); }
		}
	});
	input.checked = enabled;
	input.disabled = !writable();
	return row({
		title: tr('Use Carbon as the homepage'), labelFor: 'carbon-default-home', status: state,
		tip: tr('Off keeps the firmware homepage. On opens the overview with Carbon. The logo always opens the Carbon overview.'),
		control: E('span', { 'class': 'cbi-checkbox' }, [input])
	});
}

function widthSection(data) {
	let width = data.content_width === 'full' ? 'full' : 'standard';
	const options = [
		{ value: 'standard', label: tr('Standard') },
		{ value: 'full', label: tr('Full width') }
	];
	const state = note();
	const applyDom = (next) => {
		if (window.Carbon && window.Carbon.contentWidth && typeof window.Carbon.contentWidth.set === 'function')
			window.Carbon.contentWidth.set(next);
		else if (document.documentElement) {
			if (next === 'full') document.documentElement.setAttribute('data-content-width', 'full');
			else document.documentElement.removeAttribute('data-content-width');
		}
	};
	let input = null;
	const syncValue = (next) => {
		if (picker) picker.set(next);
		if (input) input.value = next;
	};
	const onSelect = async (next) => {
		if (!writable() || input.disabled || next === width) return;
		input.disabled = true;
		state.textContent = tr('Saving…');
		try {
			const result = await setContentWidth(next);
			if (result && result.error) state.textContent = message(result.error);
			else {
				width = result && result.content_width === 'full' ? 'full' : 'standard';
				applyDom(width);
				state.textContent = tr('Saved.');
			}
		}
		catch (e) {
			state.textContent = /denied|forbidden|403|-32002|ubus code 6/i.test(String(e && e.message || e)) ? message('logo_denied') : e.message;
		}
		finally {
			syncValue(width);
			input.disabled = !writable();
		}
	};
	/* Reuse the theme picker; keep this page usable under other themes too. */
	const picker = window.Carbon && typeof window.Carbon.listbox === 'function' ? window.Carbon.listbox({
		options, value: width, label: tr('Content width'), matchWidth: true,
		onChange: next => onSelect(next)
	}) : null;
	input = picker ? picker.el : E('select', {
		'id': 'carbon-content-width', 'class': 'cbi-input-select',
		'change': () => onSelect(input.value)
	}, options.map(option => E('option', { 'value': option.value }, option.label)));
	input.id = 'carbon-content-width';
	input.value = width;
	input.disabled = !writable();
	return row({
		title: tr('Content width'), labelFor: 'carbon-content-width', status: state,
		tip: tr('Standard keeps a consistent maximum width across pages (1240–1720 px by screen size). Full width fills the available screen width. Saved on this router across devices and firmware upgrades.'),
		control: input
	});
}

function dashboardSection(data) {
	let custom = !!data.dashboard_custom;
	const state = note();
	const openLink = E('a', {
		'class': 'cbi-button cbi-button-action',
		'href': (typeof L.url === 'function' ? L.url('admin', 'status', 'overview') : '#') + '#customize'
	}, tr('Customize on Overview'));
	const resetButton = E('button', {
		'type': 'button',
		'class': 'cbi-button cbi-button-reset',
		'click': async () => {
			resetButton.disabled = true;
			state.textContent = tr('Saving…');
			try {
				const result = await setDashboard('reset', '', '', '', '', '', '');
				if (result && result.error) state.textContent = message(result.error);
				else { custom = false; state.textContent = tr('Default dashboard layout restored.'); }
			}
			catch (e) {
				state.textContent = /denied|forbidden|403|-32002|ubus code 6/i.test(String(e && e.message || e)) ? message('logo_denied') : e.message;
			}
			finally { resetButton.disabled = !custom || !writable(); }
		}
	}, tr('Restore default'));
	state.textContent = custom ? tr('Using a custom dashboard layout.') : tr('Using the default dashboard layout.');
	resetButton.disabled = !custom || !writable();
	return row({
		title: tr('Dashboard layout'), status: state,
		tip: tr('Choose which panels appear on Overview and arrange them in sections. Saved on this router across devices and firmware upgrades.'),
		control: actions([openLink, resetButton])
	});
}

function simpleMenuSection(data) {
	let custom = !!data.simple_menu_custom;
	const canOpen = !!(window.Carbon && typeof window.Carbon.openSimpleMenuCustomizer === 'function');
	const state = note();
	const openButton = E('button', {
		'type': 'button',
		'class': 'cbi-button cbi-button-action',
		'click': () => {
			if (window.Carbon && typeof window.Carbon.openSimpleMenuCustomizer === 'function')
				window.Carbon.openSimpleMenuCustomizer(openButton);
		}
	}, tr('Customize simple menu'));
	const resetButton = E('button', {
		'type': 'button',
		'class': 'cbi-button cbi-button-reset',
		'click': async () => {
			openButton.disabled = resetButton.disabled = true;
			state.textContent = tr('Saving…');
			try {
				const result = await setSimpleMenu('reset', '', '');
				if (result && result.error) state.textContent = message(result.error);
				else {
					custom = false;
					if (window.Carbon && typeof window.Carbon.setSimpleMenuAttr === 'function')
						window.Carbon.setSimpleMenuAttr('');
					state.textContent = tr('Default simple menu restored.');
				}
			}
			catch (e) {
				state.textContent = /denied|forbidden|403|-32002|ubus code 6/i.test(String(e && e.message || e)) ? message('logo_denied') : e.message;
			}
			finally {
				openButton.disabled = !canOpen || !writable();
				resetButton.disabled = !custom || !writable();
			}
		}
	}, tr('Restore default'));
	const paintState = () => {
		state.textContent = !canOpen ? tr('Switch to Carbon theme to customize the simple menu.') :
			(custom ? tr('Using a custom simple menu.') : tr('Using the default simple menu.'));
		openButton.disabled = !canOpen || !writable();
		resetButton.disabled = !custom || !writable();
	};
	if (typeof document !== 'undefined' && typeof document.addEventListener === 'function') {
		document.addEventListener('carbon:simple-menu-change', (e) => {
			custom = !!(e && e.detail && e.detail.custom);
			paintState();
		});
	}
	paintState();
	return row({
		title: tr('Simple menu'), status: state,
		tip: tr('Choose which pages appear in the Simple sidebar and arrange their order. Saved on this router across devices and firmware upgrades.'),
		control: actions([openButton, resetButton])
	});
}

function deviceNamesSection(data) {
	const canManage = !!(window.Carbon && typeof window.Carbon.openDeviceNamesManager === 'function' && window.Carbon.deviceNames);
	const deniedRe = /denied|forbidden|403|-32002|ubus code 6/i;
	const mapErr = (e) => {
		const msg = String(e && (e.message || e.code || e) || '');
		if (deniedRe.test(msg)) {
			const err = new Error('denied');
			err.code = 'denied';
			throw err;
		}
		throw e;
	};
	const adapter = {
		load: () => listDeviceNames().then((res) => (res && typeof res.devices === 'object' ? res.devices : {})).catch(() => ({})),
		save: (mac, name, type) => setDeviceName(mac, name, type).then((res) => {
			if (res && (res.ok === false || res.error)) {
				const err = new Error(res.error || 'state');
				err.code = res.error || 'state';
				throw err;
			}
			return res;
		}, mapErr),
		reset: () => resetDeviceNames().then((res) => {
			if (res && (res.ok === false || res.error)) {
				const err = new Error(res.error || 'state');
				err.code = res.error || 'state';
				throw err;
			}
			return res;
		}, mapErr)
	};
	if (canManage) {
		if (!window.Carbon.deviceNames.hasAdapter())
			window.Carbon.deviceNames.configure(adapter);
		if (data.device_names && typeof data.device_names === 'object')
			window.Carbon.deviceNames.set(data.device_names, true);
	}

	let count = data.device_names && typeof data.device_names === 'object'
		? Object.keys(data.device_names).length
		: (canManage ? window.Carbon.deviceNames.count(window.Carbon.deviceNames.get()) : 0);
	let busy = false;
	const state = note();
	const countText = (n) => n === 0 ? tr('No custom device names.') : (n === 1 ? tr('1 custom device name.') : tr('%d custom device names.', n));

	const manageButton = E('button', {
		'type': 'button',
		'class': 'cbi-button cbi-button-action',
		'click': () => {
			if (window.Carbon && typeof window.Carbon.openDeviceNamesManager === 'function')
				window.Carbon.openDeviceNamesManager(manageButton, { adapter: adapter });
		}
	}, tr('Manage'));

	async function doClearAll() {
		if (busy || !writable() || count === 0) return;
		busy = true;
		manageButton.disabled = clearButton.disabled = true;
		state.textContent = tr('Saving…');
		try {
			if (canManage)
				await window.Carbon.deviceNames.resetAll(adapter);
			else
				await adapter.reset();
			count = 0;
			state.textContent = tr('All custom device names cleared.');
		}
		catch (e) {
			state.textContent = (e && e.code === 'denied') || deniedRe.test(String(e && e.message || e))
				? message('logo_denied')
				: tr('Unable to save device name.');
		}
		finally {
			busy = false;
			manageButton.disabled = !canManage || !writable();
			clearButton.disabled = count === 0 || !writable();
		}
	}

	const clearButton = E('button', {
		'type': 'button',
		'class': 'cbi-button cbi-button-reset',
		'click': () => {
			if (busy || !writable() || count === 0) return;
			if (typeof ui.showModal === 'function' && typeof ui.hideModal === 'function') {
				ui.showModal(tr('Clear all custom device names?'), [
					E('p', {}, tr('Devices will return to their detected names.')),
					E('div', { 'class': 'right' }, [
						E('button', { 'type': 'button', 'class': 'cbi-button', 'click': ui.hideModal }, tr('Cancel')), ' ',
						E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-negative', 'click': () => { ui.hideModal(); return doClearAll(); } }, tr('Clear all'))
					])
				]);
			}
			else {
				return doClearAll();
			}
		}
	}, tr('Clear all'));

	const paintState = () => {
		state.textContent = !canManage
			? countText(count) + ' ' + tr('Switch to Carbon theme to manage custom device names.')
			: countText(count);
		manageButton.disabled = busy || !canManage || !writable();
		clearButton.disabled = busy || count === 0 || !writable();
	};
	if (typeof document !== 'undefined' && typeof document.addEventListener === 'function') {
		document.addEventListener('carbon:device-names-change', (e) => {
			if (e && e.detail && typeof e.detail.count === 'number') {
				count = e.detail.count;
				paintState();
			}
		});
	}
	paintState();
	return row({
		title: tr('Device names'), status: state,
		tip: tr('Give connected devices custom names and icons by MAC address. Saved on this router without modifying DHCP static leases, and kept across theme and firmware upgrades.'),
		control: actions([manageButton, clearButton])
	});
}

/* ---- download mirror for online updates ---- */
function mirrorSection(data) {
	const input = E('input', {
		'class': 'cbi-input-text', 'id': 'carbon-mirror', 'type': 'url', 'inputmode': 'url', 'maxlength': '200',
		'placeholder': 'https://mirror.example.com/', 'spellcheck': 'false', 'autocomplete': 'off', 'value': data.mirror || ''
	});
	const state = note();
	const save = E('button', { 'class': 'cbi-button cbi-button-save', 'click': async () => {
		const value = input.value.trim();
		if (value && !MIRROR_RE.test(value)) { state.textContent = message('invalid_mirror'); return; }
		save.disabled = true;
		try {
			const result = await configure(value);
			if (result.error) state.textContent = message(result.error);
			else {
				input.value = result.mirror || '';
				state.textContent = result.mirror ? tr('Saved. Downloads try the mirror first, then GitHub.') : tr('Saved. Downloads use GitHub directly.');
			}
		}
		catch (e) { state.textContent = e.message; }
		finally { save.disabled = !writable(); }
	} }, tr('Save'));
	if (!writable()) { input.disabled = true; save.disabled = true; }

	return row({
		title: tr('Download mirror'), labelFor: 'carbon-mirror', status: state, cls: 'cb-set-wide',
		tip: tr('Optional. If GitHub downloads are slow or blocked, enter an HTTPS prefix that proxies GitHub links, for example https://mirror.example.com/ for https://mirror.example.com/https://github.com/…. Release information is still read from GitHub, and the downloaded file must match the size and SHA-256 published there; GitHub is tried if the mirror fails.'),
		control: E('div', { 'class': 'cb-update-field' }, [input, save])
	});
}

/* ---- online updates: status polled every 2 s; returns the sections and the poll ---- */
function updateSections(data) {
	let current = data, pending = false, renderedNotes;
	const installedText = E('strong');
	const latestText = E('strong');
	const stateText = note();
	const errorText = E('p', { 'role': 'alert', 'class': 'alert-message warning cb-set-alert', 'hidden': true });
	const securityText = E('span');
	const notes = E('div', { 'class': 'cb-release-notes', 'tabindex': '0', 'role': 'region', 'aria-label': tr('Release notes') });
	const logs = E('pre', { 'style': 'white-space:pre-wrap;overflow-wrap:anywhere;max-height:16rem;overflow:auto' });
	const refresh = E('button', { 'class': 'cbi-button cbi-button-action', 'click': () => {
		ui.menu.flushCache();
		window.location.reload();
	} }, tr('Reload page'));
	const checkButton = E('button', { 'class': 'cbi-button cbi-button-action', 'click': () => run(check) }, tr('Check for updates'));
	const updateButton = E('button', { 'class': 'cbi-button cbi-button-positive', 'click': () => {
		if (!current.can_upgrade || current.busy || pending || !writable()) return;
		const version = current.latest;
		ui.showModal(tr('Update Carbon'), [
			E('p', {}, tr('Install version %s? Your theme preferences will be retained. Do not power off the router during installation.', version)),
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'cbi-button', 'click': ui.hideModal }, tr('Cancel')), ' ',
				E('button', { 'class': 'cbi-button cbi-button-positive', 'click': () => { ui.hideModal(); return run(() => upgrade(version)); } }, tr('Confirm update'))
			])
		]);
	} }, tr('Install update'));

	function paint(value) {
		current = value;
		installedText.textContent = value.current || tr('Unknown');
		latestText.textContent = value.latest || tr('Not checked');
		const labels = {
			checking: N_('Checking for updates…'), downloading: N_('Downloading update…'),
			verifying: N_('Verifying update…'), installing: N_('Installing update…'),
			success: N_('Update complete. Reload this page to use the new version.'),
			failed: N_('Update failed.')
		};
		stateText.textContent = labels[value.state] ? tr(labels[value.state]) :
			value.can_upgrade ? tr('A new version is available.') :
			sameVersion(value.current, value.latest) ? tr('You are using the latest version.') : tr('Check the latest stable Carbon release.');
		const issue = value.error || value.reason;
		errorText.textContent = message(issue); errorText.hidden = !issue;
		securityText.textContent = value.manager === 'apk' ?
			tr('APK signature, SHA-256 and file size are verified before installation. Your signature checks remain enabled.') :
			tr('IPK updates are downloaded over HTTPS and checked against the release SHA-256 and file size.');
		// Keep selection, focus and scroll position while status polls every 2s.
		const nextNotes = value.notes || '';
		if (nextNotes !== renderedNotes) {
			if (nextNotes) notes.innerHTML = markdown.render(nextNotes);
			else notes.textContent = tr('Release notes will appear after checking.');
			renderedNotes = nextNotes;
		}
		logs.textContent = value.log || tr('No installation log yet.');
		checkButton.disabled = pending || value.busy || !!value.reason;
		updateButton.disabled = pending || value.busy || !value.can_upgrade || !writable();
		refresh.hidden = value.state !== 'success';
	}
	async function sync() {
		try { paint(await status()); }
		catch (e) {
			errorText.hidden = false;
			errorText.textContent = tr('Connection interrupted. Progress will resume when LuCI reconnects. %s', e.message);
			checkButton.disabled = true; updateButton.disabled = true;
		}
	}
	async function run(action) {
		if (pending) return;
		pending = true; paint(current);
		let issue;
		try { const result = await action(); if (result.error) issue = message(result.error); }
		catch (e) { issue = e.message; }
		finally { pending = false; await sync(); }
		if (issue) { errorText.textContent = issue; errorText.hidden = false; }
	}
	paint(data);

	return {
		sync: sync,
		main: row({
			title: E('span', { 'class': 'cb-update-versions' }, [
				E('span', {}, [tr('Installed version'), ' ', installedText]),
				E('span', {}, [tr('Latest stable version'), ' ', latestText])
			]),
			tip: securityText, status: stateText,
			control: actions([checkButton, updateButton, refresh]),
			extra: [errorText]
		}),
		/* open while there is something new to read */
		notes: foldRow(tr('Release notes'), !!data.can_upgrade, [
			notes,
			E('p', { 'class': 'cb-set-link' }, [external('https://github.com/mrjoechen/luci-theme-carbon/releases', tr('View releases on GitHub'))])
		]),
		log: foldRow(tr('Installation log'), false, [logs])
	};
}

return view.extend({
	load() {
		return Promise.all([
			status(),
			ui.menu.load().catch(() => null),
			listDeviceNames().catch(() => null)
		]).then(([data, tree, namesRes]) =>
			ensureHostAssets(data && data.current).then(() =>
				Object.assign({}, data, {
					home_info: home.inspect(tree),
					device_names: namesRes && typeof namesRes.devices === 'object' ? namesRes.devices : null
				})));
	},
	render(data) {
		const updates = updateSections(data);
		this.pollStatus = updates.sync;
		poll.add(updates.sync, 2);
		const customHome = data.home_info?.hasOverview && data.home_info.path && data.home_info.path !== 'admin/status/overview';
		const attrs = { 'class': 'cbi-map cb-update' };
		if (detectHostDark()) attrs['data-dark'] = 'true';
		return E('div', attrs, [
			E('h2', {}, tr('Carbon Theme Settings')),
			group(tr('Appearance'), [...(customHome ? [homeSection(data)] : []), logoSection(data), widthSection(data)]),
			group(tr('Customize'), [dashboardSection(data), simpleMenuSection(data), deviceNamesSection(data)]),
			group(tr('Updates'), [updates.main, updates.notes, mirrorSection(data), updates.log])
		]);
	},
	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
