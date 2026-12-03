'use strict';
'require view';
'require dom';
'require ui';
'require uci';
'require fs';
'require poll';

var HELPER = '/usr/share/openclaw/luci-helper';

function callHelper(args) {
	return L.resolveDefault(fs.exec_direct(HELPER, args), '').then(function(res) {
		try { return JSON.parse(String(res).trim()); }
		catch(e) { return {}; }
	});
}

function fmtMem(kb) {
	kb = parseInt(kb) || 0;
	if (kb <= 0) return '-';
	if (kb >= 1048576) return (kb / 1048576).toFixed(1) + ' GB';
	if (kb >= 1024) return (kb / 1024).toFixed(1) + ' MB';
	return kb + ' KB';
}

function modeLabel(mode) {
	if (mode === 'source') return _('Source (local) mode');
	if (mode === 'local') return _('Local runtime mode');
	return _('Remote Gateway mode');
}

function buildTokenUrl(base, tokenName, token) {
	if (!base) return '';
	var raw = String(base).trim();
	if (!raw || /\s/.test(raw)) return '';
	/* 拒绝 javascript:/data:/file: 等非 http(s) 协议，仅裸 host[:port] 允许补 http:// */
	if (/^[a-z][a-z0-9+.-]*:/i.test(raw) && !/^https?:\/\//i.test(raw)) {
		if (!/^[a-z0-9.-]+:\d+(\/.*)?$/i.test(raw)) return '';
	}
	var urlStr = /^https?:\/\//i.test(raw) ? raw : ('http://' + raw);
	try {
		var u = new URL(urlStr);
		if (u.protocol !== 'http:' && u.protocol !== 'https:') return '';
		if (!u.hostname) return '';
		if (token && tokenName) u.searchParams.set(tokenName, token);
		return u.toString();
	} catch (e) {
		return '';
	}
}

function validPort(v) {
	var s = String(v == null ? '' : v).trim();
	if (!/^\d+$/.test(s)) return false;
	var n = parseInt(s, 10);
	return n >= 1 && n <= 65535;
}

function currentLang() {
	var lang = (typeof L !== 'undefined' && L.env && L.env.lang) ||
		(document.documentElement && document.documentElement.lang) || '';
	return String(lang).trim();
}

/* ── Logo: official transparent vector mascot with PNG fallback ── */
function logoNode() {
	var img = E('img', {
		'src': '/luci-static/openclaw/logo.svg',
		'class': 'oc-logo',
		'width': '44', 'height': '44',
		'alt': 'OpenClaw'
	});
	var fallbackTried = false;
	img.addEventListener('error', function() {
		if (!fallbackTried) {
			fallbackTried = true;
			img.src = '/luci-static/openclaw/icon_64.png';
		} else {
			img.style.display = 'none';
		}
	});
	return img;
}

/* Crisp inline SVG icons so buttons look consistent across OSes and themes */
var ICON_PATHS = {
	play:    { fill: 'currentColor', stroke: 'none', paths: ['M6 4l14 8-14 8z'] },
	stop:    { fill: 'currentColor', stroke: 'none', paths: ['M6 6h12v12H6z'] },
	refresh: { paths: ['M21 12a9 9 0 1 1-2.64-6.36', 'M21 3v6h-6'] },
	gear:    { paths: ['M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z', 'M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.08a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.08a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z'] },
	save:    { paths: ['M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z', 'M17 21v-8H7v8', 'M7 3v5h8'] },
	search:  { paths: ['M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16z', 'M21 21l-4.35-4.35'] },
	pkg:     { paths: ['M16.5 9.4l-9-5.19', 'M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16z', 'M3.27 6.96L12 12.01l8.73-5.05', 'M12 22.08V12'] },
	trash:   { paths: ['M3 6h18', 'M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6', 'M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2'] },
	upgrade: { paths: ['M12 19V5', 'M5 12l7-7 7 7'] }
};

function svgIcon(name, size) {
	var spec = ICON_PATHS[name];
	if (!spec) return document.createTextNode('');
	var ns = 'http://www.w3.org/2000/svg';
	var svg = document.createElementNS(ns, 'svg');
	var px = String(size || 14);
	svg.setAttribute('viewBox', '0 0 24 24');
	svg.setAttribute('width', px);
	svg.setAttribute('height', px);
	svg.setAttribute('fill', spec.fill || 'none');
	svg.setAttribute('stroke', spec.stroke || 'currentColor');
	svg.setAttribute('stroke-width', '2');
	svg.setAttribute('stroke-linecap', 'round');
	svg.setAttribute('stroke-linejoin', 'round');
	svg.setAttribute('aria-hidden', 'true');
	svg.style.flexShrink = '0';
	spec.paths.forEach(function(d) {
		var p = document.createElementNS(ns, 'path');
		p.setAttribute('d', d);
		svg.appendChild(p);
	});
	return svg;
}

function ptyStatusNode(st) {
	var running = !!(st && st.pty_running);
	var dot = E('span', { 'class': 'oc-dot ' + (running ? 'oc-dot-g' : 'oc-dot-x') });
	var text = running ? (_('Running') + ' (:' + (st.pty_port || '18793') + ')') : _('Stopped');
	return E('span', { 'class': 'oc-pty-st' }, [dot, text]);
}

/* iframe 面板的占位提示：图标 + 主文案 + 可选副文案 */
function iframeMsg(icon, text, sub) {
	var nodes = [E('div', { 'class': 'icon' }, [icon]), E('div', {}, [text])];
	if (sub) nodes.push(E('div', { 'style': 'margin-top:8px;font-size:12px;color:#aaa' }, [sub]));
	return E('div', { 'class': 'oc-iframe-msg' }, nodes);
}

/* 结果区的刷新按钮：用监听器而非内联 onclick，避免被 CSP 拦掉 */
function reloadButton() {
	return E('button', {
		'class': 'oc-btn oc-btn-p',
		'style': 'margin-top:10px',
		'click': function() { window.location.reload(); }
	}, [svgIcon('refresh'), _('Refresh')]);
}

/* 顶栏/结果区的一行状态文字 */
function statusSpan(color, text) {
	return E('span', { 'style': 'color:' + color }, [text]);
}

/* 从宿主主题读取不透明表面背景色，避免 Argon 深色等未定义 --background-color-high 的主题落回白底 */
function resolveSurfaceBg() {
	var selectors = ['#maincontent', '.main-right', 'body', 'html'];
	for (var i = 0; i < selectors.length; i++) {
		var el = document.querySelector(selectors[i]);
		if (!el) continue;
		var bg = window.getComputedStyle(el).backgroundColor;
		if (bg && bg !== 'transparent' && bg !== 'rgba(0, 0, 0, 0)') return bg;
	}
	return '';
}

/* ── CSS: inherit page theme, zero custom dark rules ── */
var CSS = '\
*,*::before,*::after{box-sizing:border-box}\
#oc-app{margin:0;padding:16px 20px;width:100%;color:inherit;background:var(--oc-surface,transparent);border-radius:10px}\
.oc-header{padding:4px 0 10px;display:flex;align-items:center;gap:12px}\
.oc-header h2{margin:0;font-size:20px;font-weight:600;color:inherit}\
.oc-header .sub{font-size:11px;opacity:.5;margin-top:2px;letter-spacing:.3px}\
.oc-header>:not(.oc-logo),.oc-header h2,.oc-header .sub{background:transparent!important;box-shadow:none!important;border:none!important;border-radius:0!important;padding:0!important;margin:0!important}\
.oc-logo{width:44px;height:44px;display:block;flex-shrink:0;background:transparent!important;border:none!important;box-shadow:none!important;padding:0!important;margin:0!important}\
.oc-tabs{display:flex;border-bottom:2px solid currentColor;border-bottom-color:rgba(128,128,128,.25);overflow-x:auto;overflow-y:hidden;-webkit-overflow-scrolling:touch;scrollbar-width:none}\
.oc-tabs::-webkit-scrollbar{display:none}\
.oc-tab{padding:10px 18px;font-size:13px;font-weight:500;opacity:.6;cursor:pointer;border-bottom:2px solid transparent;margin-bottom:-2px;transition:all .2s;white-space:nowrap;user-select:none;color:inherit}\
.oc-tab:hover{opacity:.88}\
.oc-tab.active{opacity:1;border-bottom-color:var(--primary,#5e72e4)}\
.oc-panel{display:none;padding:20px 0}\
.oc-panel.active{display:block}\
.oc-cards{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;margin-bottom:16px}\
.oc-card{border:1px solid rgba(128,128,128,.22);border-radius:10px;padding:14px 16px}\
.oc-card .lbl{font-size:11px;opacity:.6;letter-spacing:.3px}\
.oc-card .val{font-size:22px;font-weight:700;margin-top:4px;line-height:1.2}\
.oc-card .val.sm{font-size:15px;font-weight:600}\
.oc-badge{display:inline-flex;align-items:center;padding:3px 12px;border-radius:20px;font-size:12px;font-weight:600}\
.oc-badge-run{background:rgba(46,160,67,.16);color:#2e9a45;border:1px solid rgba(46,160,67,.28)}\
.oc-badge-stop{background:rgba(220,53,69,.15);color:#d93848;border:1px solid rgba(220,53,69,.28)}\
.oc-badge-start{background:rgba(245,158,11,.16);color:#d97706;border:1px solid rgba(245,158,11,.3)}\
.oc-badge-off{background:rgba(128,128,128,.14);color:inherit;opacity:.7;border:1px solid rgba(128,128,128,.22)}\
.oc-dot{display:inline-block;width:8px;height:8px;border-radius:50%;margin-right:6px;flex-shrink:0}\
.oc-dot-g{background:#2e9a45}.oc-dot-r{background:#d93848}.oc-dot-y{background:#d97706}.oc-dot-x{background:#9e9e9e}\
.oc-pty-st{display:inline-flex;align-items:center}\
.oc-info{border:1px solid rgba(128,128,128,.2);border-radius:10px;padding:0;overflow:hidden;margin-bottom:20px}\
.oc-info-title{padding:12px 18px;font-size:13px;font-weight:600;opacity:.7;border-bottom:1px solid rgba(128,128,128,.15)}\
.oc-info table{width:100%;border-collapse:collapse}\
.oc-info tr,.oc-info tr:nth-of-type(2n){background:transparent!important}\
.oc-info td{padding:8px 16px;font-size:13px;border-bottom:1px solid rgba(128,128,128,.1)}\
.oc-info tr:last-child td{border-bottom:none}\
.oc-info td:first-child{width:145px;opacity:.6;font-weight:500}\
.oc-info td:last-child{word-break:break-all}\
.oc-actions{display:flex;gap:8px;align-items:center;flex-wrap:wrap;margin-bottom:16px}\
.oc-btn{padding:8px 16px;border:none;border-radius:8px;font-size:13px;font-weight:500;cursor:pointer;transition:all .15s;display:inline-flex;align-items:center;gap:6px;line-height:1.3}\
.oc-btn:hover{filter:brightness(.93)}\
.oc-btn:active{transform:scale(.97)}\
.oc-btn:disabled{opacity:.5;cursor:not-allowed;transform:none;filter:none}\
.oc-btn-p{background:var(--primary,#5e72e4);color:#fff}\
.oc-btn-s{background:#1b5e20;color:#fff;box-shadow:0 2px 6px rgba(27,94,32,.35)}\
.oc-btn-s:hover{background:#2e7d32}\
.oc-btn-d{background:#37474f;color:#fff;box-shadow:0 2px 6px rgba(55,71,79,.3)}\
.oc-btn-d:hover{background:#546e7a}\
.oc-btn-r{background:#1565c0;color:#fff;box-shadow:0 2px 6px rgba(21,101,192,.35)}\
.oc-btn-r:hover{background:#1976d2}\
.oc-btn-g{border:1px solid rgba(128,128,128,.3);color:inherit;background:transparent}\
.oc-btn-icon{padding:8px 10px;min-width:unset}\
.oc-log-wrap{margin-top:16px;display:none}\
.oc-log-hdr{display:flex;align-items:center;justify-content:space-between;margin-bottom:6px}\
.oc-log-hdr span{font-weight:600;font-size:13px;opacity:.7}\
.oc-log-st{font-size:12px}\
.oc-log{background:#1e1e2e;color:#cdd6f4;padding:14px 16px;border-radius:8px;font-family:Consolas,Monaco,"Courier New",monospace;font-size:12px;line-height:1.6;max-height:380px;overflow-y:auto;white-space:pre-wrap;word-break:break-all;border:1px solid #313244}\
.oc-log-result{margin-top:10px;padding:12px 16px;border-radius:8px;font-size:13px}\
.oc-log-ok{background:rgba(46,160,67,.14);border:1px solid rgba(46,160,67,.3);color:#2e9a45}\
.oc-log-fail{background:rgba(220,53,69,.14);border:1px solid rgba(220,53,69,.3);color:#d93848}\
.oc-release-notes{max-height:200px;overflow:auto;font-size:12px;background:rgba(128,128,128,.12);color:inherit;padding:12px;border-radius:6px;white-space:pre-wrap;word-break:break-word;border:1px solid rgba(128,128,128,.2)}\
.oc-form{border:1px solid rgba(128,128,128,.2);border-radius:10px;overflow:hidden;margin-bottom:20px}\
.oc-form-title{padding:12px 18px;font-size:13px;font-weight:600;opacity:.7;border-bottom:1px solid rgba(128,128,128,.15)}\
.oc-form-body{padding:6px 18px}\
.oc-form-row{display:flex;align-items:center;padding:12px 0;border-bottom:1px solid rgba(128,128,128,.1)}\
.oc-form-row:last-child{border-bottom:none}\
.oc-form-lbl{width:165px;font-size:13px;font-weight:500;opacity:.7;flex-shrink:0}\
.oc-form-ctl{flex:1;min-width:0}\
.oc-form-ctl input,.oc-form-ctl select{padding:7px 10px;border:1px solid rgba(128,128,128,.3);border-radius:6px;font-size:13px;width:100%;max-width:260px;outline:none;transition:border-color .2s;background:transparent;color:inherit}\
.oc-form-ctl select option{background:var(--oc-surface,var(--background-color-high,#fff));color:inherit}\
.oc-form-ctl input:focus,.oc-form-ctl select:focus{border-color:var(--primary,#5e72e4)}\
.oc-form-hint{font-size:11px;opacity:.55;margin-top:3px}\
.oc-iframe-wrap{border:2px solid rgba(128,128,128,.2);border-radius:10px;overflow:hidden;margin-top:10px}\
.oc-iframe-wrap iframe{width:100%;height:650px;border:none;display:block}\
.oc-iframe-msg{padding:48px;text-align:center;opacity:.65;font-size:14px;line-height:1.8}\
.oc-iframe-msg .icon{font-size:36px;margin-bottom:12px}\
.oc-dialog-opt{padding:12px 14px;border:2px solid rgba(128,128,128,.25);border-radius:8px;margin-bottom:10px;cursor:pointer;transition:all .2s}\
.oc-dialog-opt:hover{border-color:rgba(128,128,128,.55)}\
.oc-dialog-opt.sel{border-color:var(--primary,#5e72e4);background:rgba(94,114,228,.08)}\
.oc-dialog-opt strong{display:block;font-size:13px}\
.oc-dialog-opt small{font-size:11px;opacity:.65;display:block;margin-top:3px}\
.oc-dialog-btns{display:flex;gap:10px;justify-content:flex-end;margin-top:18px}\
.oc-switch{position:relative;display:inline-block;width:44px;height:24px}\
.oc-switch input{opacity:0;width:0;height:0}\
.oc-switch .slider{position:absolute;cursor:pointer;top:0;left:0;right:0;bottom:0;background:rgba(128,128,128,.35);border-radius:24px;transition:.3s}\
.oc-switch .slider:before{position:absolute;content:"";height:18px;width:18px;left:3px;bottom:3px;background:#fff;border-radius:50%;transition:.3s}\
.oc-switch input:checked+.slider{background:var(--primary,#5e72e4)}\
.oc-switch input:checked+.slider:before{transform:translateX(20px)}\
.oc-more-wrap{position:relative;display:inline-block}\
.oc-more-menu{position:fixed;border:1px solid rgba(128,128,128,.28);border-radius:10px;box-shadow:0 6px 24px rgba(0,0,0,.28);min-width:190px;z-index:9999;display:none;overflow:hidden;padding:4px 0;background:var(--oc-surface,var(--background-color-high,#fff));color:inherit}\
.oc-more-item{display:flex;align-items:center;gap:8px;padding:10px 16px;font-size:13px;cursor:pointer;border:none;background:none;width:100%;text-align:left;transition:background .12s;color:inherit}\
.oc-more-item:hover{background:rgba(128,128,128,.14)}\
.oc-more-item.oc-advanced{color:inherit;background:none}\
.oc-more-item.oc-advanced:hover{background:rgba(128,128,128,.14)}\
.oc-more-sep{height:1px;background:rgba(128,128,128,.18);margin:4px 0}\
@media(max-width:768px){\
#oc-app{padding:12px 10px;overflow-x:hidden}\
.oc-tabs{max-width:100%}\
.oc-header{padding:8px 0;gap:10px}\
.oc-header h2{font-size:16px}\
.oc-cards{grid-template-columns:repeat(2,1fr);gap:10px}\
.oc-card .val{font-size:17px}\
.oc-card .val.sm{font-size:13px}\
.oc-actions{gap:6px;flex-wrap:wrap;max-width:100%}\
.oc-actions>*{flex:0 1 auto;min-width:0}\
.oc-actions .oc-btn{padding:7px 10px;font-size:12px;white-space:nowrap;justify-content:center}\
.oc-form-row{flex-direction:column;align-items:stretch;gap:4px}\
.oc-form-lbl{width:auto}\
.oc-form-ctl input,.oc-form-ctl select{max-width:100%}\
.oc-iframe-wrap iframe{height:400px}\
.oc-info td:first-child{width:108px}\
}\
@media(max-width:420px){\
.oc-header{padding:6px 0}\
.oc-logo{width:36px;height:36px}\
.oc-header h2{font-size:15px}\
.oc-tab{padding:9px 14px;font-size:12px}\
.oc-btn{padding:6px 10px;font-size:12px}\
.oc-actions .oc-btn{padding:6px 8px;font-size:11px}\
.oc-info td{padding:7px 12px;font-size:12px}\
.oc-cards{gap:8px}\
.oc-card{padding:10px 12px}\
.oc-card .val{font-size:16px}\
.oc-iframe-wrap iframe{height:350px}\
}\
';

return view.extend({

	load: function() {
		return Promise.all([
			uci.load('openclaw'),
			callHelper(['status'])
		]);
	},

	render: function(data) {
		var st = data[1] || {};
		this._st = st;
		this._jobTimer = null;
		this._tabEls = {};
		this._consoleSig = null;
		this._terminalSig = null;

		var contentEl = E('div', { 'id': 'oc-content' }, [
			this._overview(st),
			this._settings(),
			this._console(st),
			this._terminal(st)
		]);
		this._contentEl = contentEl;

		var app = E('div', { 'id': 'oc-app' }, [
			E('style', {}, [CSS]),
			this._header(),
			this._tabBar(),
			contentEl
		]);
		var surface = resolveSurfaceBg();
		if (surface) app.style.setProperty('--oc-surface', surface);

		this._switchTab('overview');
		poll.add(L.bind(this._poll, this), 5);

		document.addEventListener('click', function() {
			var m = document.getElementById('oc-more-menu');
			if (m) m.style.display = 'none';
		});

		return app;
	},

	/* ═══ Header ═══ */
	_header: function() {
		return E('div', { 'class': 'oc-header' }, [
			logoNode(),
			E('div', {}, [
				E('h2', {}, ['OpenClaw AI Gateway']),
				E('div', { 'class': 'sub' }, [_('Intelligent AI routing on your OpenWrt router')])
			])
		]);
	},

	/* ═══ Tabs ═══ */
	_tabBar: function() {
		var self = this;
		var tabs = [
			['overview', _('Overview')],
			['settings', _('Settings')],
			['console',  _('Web Console')],
			['terminal', _('Config Terminal')]
		];
		var bar = E('div', { 'class': 'oc-tabs' });
		tabs.forEach(function(t) {
			var el = E('div', {
				'class': 'oc-tab',
				'data-tab': t[0],
				'click': function() { self._switchTab(t[0]); }
			}, [t[1]]);
			self._tabEls[t[0]] = el;
			bar.appendChild(el);
		});
		return bar;
	},

	_switchTab: function(id) {
		var self = this;
		Object.keys(this._tabEls).forEach(function(k) {
			self._tabEls[k].classList.toggle('active', k === id);
		});
		var root = this._contentEl || document.getElementById('oc-content');
		if (root) {
			var panels = root.querySelectorAll('.oc-panel');
			if (panels) panels.forEach(function(p) {
				p.classList.toggle('active', p.getAttribute('data-panel') === id);
			});
		}
	},

	/* ═══ Overview Panel ═══ */
	_overview: function(st) {
		return E('div', { 'class': 'oc-panel', 'data-panel': 'overview' }, [
			/* Status Cards */
			E('div', { 'class': 'oc-cards' }, [
				this._card('status',  _('Service Status'), this._badge(st)),
				this._card('port',    _('Gateway Port'),   st.port || '18789', true),
				this._card('memory',  _('Memory'),         fmtMem(st.memory_kb), true),
				this._card('uptime',  _('Uptime'),         st.uptime || '-', true)
			]),
			/* Version Info */
			this._infoTable(st),
			/* Action Buttons */
			this._actionBtns(),
			/* Log Viewer */
			this._logViewer()
		]);
	},

	_card: function(id, label, value, small) {
		var val = E('div', { 'class': 'val' + (small ? ' sm' : ''), 'id': 'oc-c-' + id });
		if (value instanceof Node) val.appendChild(value);
		else val.textContent = value || '-';
		return E('div', { 'class': 'oc-card' }, [E('div', { 'class': 'lbl' }, [label]), val]);
	},

	_badge: function(st) {
		var state = ['oc-badge-off', 'oc-dot-x', _('Unknown')];
		if (!st || !st.enabled) state = ['oc-badge-off', 'oc-dot-x', _('Unknown')];
		else if ((st.mode || 'remote') === 'remote') state = ['oc-badge-run', 'oc-dot-g', _('Remote Mode')];
		else if (st.enabled !== '1') state = ['oc-badge-off', 'oc-dot-x', _('Disabled')];
		else if (st.gateway_running) state = ['oc-badge-run', 'oc-dot-g', _('Running')];
		else if (st.gateway_starting) state = ['oc-badge-start', 'oc-dot-y', _('Starting')];
		else state = ['oc-badge-stop', 'oc-dot-r', _('Stopped')];
		var dot = state[1] ? E('span', { 'class': 'oc-dot ' + state[1] }) : '';
		return E('span', { 'class': 'oc-badge ' + state[0] }, [dot, state[2]]);
	},

	_infoTable: function(st) {
		var rows = [
			[_('Run Mode'),        'oc-i-mode',     modeLabel(st.mode || 'remote')],
			['Node.js',            'oc-i-node',     st.node_version || _('Not installed')],
			['OpenClaw',           'oc-i-oc',       st.oc_version || _('Not installed')],
			[_('Plugin'),          'oc-i-plugin',   st.plugin_version || '-'],
			[_('Active Model'),    'oc-i-model',    st.active_model || '-'],
			[_('Channels'),        'oc-i-channels', st.channels || '-'],
			['PID',                'oc-i-pid',      st.pid || '-'],
			[_('Config Terminal'), 'oc-i-pty',      ptyStatusNode(st)]
		];
		var tbody = E('tbody');
		rows.forEach(function(r) {
			var td = E('td', { 'id': r[1] });
			if (r[2] instanceof Node) td.appendChild(r[2]);
			else td.textContent = r[2];
			tbody.appendChild(E('tr', {}, [
				E('td', {}, [r[0]]),
				td
			]));
		});
		return E('div', { 'class': 'oc-info' }, [
			E('div', { 'class': 'oc-info-title' }, [_('System Information')]),
			E('table', {}, [tbody])
		]);
	},

	_actionBtns: function() {
		var self = this;
		var wrap = E('div', { 'class': 'oc-actions' });

		/* 主操作：启动 / 停止 / 重启 */
		wrap.appendChild(E('button', {
			'class': 'oc-btn oc-btn-s', 'id': 'oc-btn-start',
			'click': function() { self._svcCtl('start'); }
		}, [svgIcon('play'), _('Start')]));

		wrap.appendChild(E('button', {
			'class': 'oc-btn oc-btn-d', 'id': 'oc-btn-stop',
			'click': function() { self._svcCtl('stop'); }
		}, [svgIcon('stop'), _('Stop')]));

		wrap.appendChild(E('button', {
			'class': 'oc-btn oc-btn-r', 'id': 'oc-btn-restart',
			'click': function() { self._svcCtl('restart'); }
		}, [svgIcon('refresh'), _('Restart')]));

		/* 设置齿轮：放低频操作（检查更新 / 源码安装 / 卸载） */
		var gearWrap = E('div', { 'class': 'oc-more-wrap' });
		gearWrap.appendChild(E('button', {
			'class': 'oc-btn oc-btn-g oc-btn-icon', 'title': _('More Actions'),
			'click': function(ev) {
				ev.stopPropagation();
				var m = document.getElementById('oc-more-menu');
				if (!m) return;
				if (m.style.display === 'block') { m.style.display = 'none'; return; }
				var rect = ev.currentTarget.getBoundingClientRect();
				m.style.display = 'block';
				var mh = m.offsetHeight;
				var topPos = rect.top - mh - 6;
				if (topPos < 8) topPos = rect.bottom + 6;
				m.style.top = topPos + 'px';
				m.style.left = 'auto';
				m.style.right = Math.max(8, window.innerWidth - rect.right) + 'px';
			}
		}, [svgIcon('gear', 15)]));

		gearWrap.appendChild(E('div', { 'class': 'oc-more-menu', 'id': 'oc-more-menu' }, [
			E('div', { 'class': 'oc-more-item', 'id': 'oc-btn-update', 'click': function() { self._closeMenu(); self._checkUpdate(); } }, [svgIcon('search'), E('span', {}, [_('Check Plugin Updates')])]),
			E('div', { 'class': 'oc-more-item oc-advanced', 'id': 'oc-btn-source-setup', 'click': function() { self._closeMenu(); self._showSetupDialog(); } }, [svgIcon('pkg'), E('span', {}, [_('Source Install (Advanced)')])]),
			E('div', { 'class': 'oc-more-sep' }),
			E('div', { 'class': 'oc-more-item', 'click': function() { self._closeMenu(); self._uninstall(); } }, [svgIcon('trash'), E('span', {}, [_('Uninstall')])])
		]));

		wrap.appendChild(gearWrap);
		return wrap;
	},

	_closeMenu: function() {
		var m = document.getElementById('oc-more-menu');
		if (m) m.style.display = 'none';
	},

	_logViewer: function() {
		return E('div', { 'class': 'oc-log-wrap', 'id': 'oc-log-wrap' }, [
			E('div', { 'class': 'oc-log-hdr' }, [
				E('span', { 'id': 'oc-log-title' }, [_('Log')]),
				E('span', { 'class': 'oc-log-st', 'id': 'oc-log-st' })
			]),
			E('pre', { 'class': 'oc-log', 'id': 'oc-log' }),
			E('div', { 'id': 'oc-log-result' })
		]);
	},

	/* ═══ Settings Panel ═══ */
	_settings: function() {
		var self = this;
		var enabled = uci.get('openclaw', 'main', 'enabled') === '1';
		var mode = uci.get('openclaw', 'main', 'mode') || 'remote';
		var port = uci.get('openclaw', 'main', 'port') || '18789';
		var bind = uci.get('openclaw', 'main', 'bind') || 'lan';
		var remoteUrl = uci.get('openclaw', 'main', 'remote_url') || '';
		var remoteToken = uci.get('openclaw', 'main', 'remote_token') || '';
		var ptyPort = uci.get('openclaw', 'main', 'pty_port') || '18793';

		return E('div', { 'class': 'oc-panel', 'data-panel': 'settings' }, [
			E('div', { 'class': 'oc-form' }, [
				E('div', { 'class': 'oc-form-title' }, [_('Basic Settings')]),
				E('div', { 'class': 'oc-form-body' }, [
					this._formRow(_('Run Mode'), this._select('oc-f-mode', mode, [
						['remote', _('Remote Gateway (Recommended)')],
						['source', _('Source Local (Advanced)')],
						['local', _('Bundled Local Runtime')]
					])),
					this._formRow(_('Remote URL'), this._input('oc-f-remote-url', remoteUrl, 'text', _('e.g. http://192.168.3.10:18789/'))),
					this._formRow(_('Remote Token'), this._input('oc-f-remote-token', remoteToken, 'password', _('Remote Gateway token, may be left empty'))),
					this._formRow(_('Enable Local Service'), this._toggle('oc-f-enabled', enabled)),
					this._formRow(_('Gateway Port'), this._input('oc-f-port', port, 'number', _('Default: 18789'))),
					this._formRow(_('Listen Interface'), this._select('oc-f-bind', bind, [
						['lan', 'LAN'],
						['loopback', 'Loopback'],
						['all', _('All Interfaces')]
					])),
					this._formRow(_('PTY Port'), this._input('oc-f-pty-port', ptyPort, 'number', _('Default: 18793')))
				])
			]),
			E('div', { 'class': 'oc-actions' }, [
				E('button', { 'class': 'oc-btn oc-btn-p', 'click': function() { self._saveSettings(); } }, [svgIcon('save'), _('Save & Apply')]),
				E('button', { 'class': 'oc-btn oc-btn-g', 'click': function() { location.reload(); } }, [_('Reset')])
			])
		]);
	},

	_formRow: function(label, control) {
		return E('div', { 'class': 'oc-form-row' }, [
			E('div', { 'class': 'oc-form-lbl' }, [label]),
			E('div', { 'class': 'oc-form-ctl' }, [control])
		]);
	},

	_toggle: function(id, checked) {
		var box = E('input', { 'type': 'checkbox', 'id': id });
		box.checked = !!checked;
		return E('label', { 'class': 'oc-switch' }, [box, E('span', { 'class': 'slider' })]);
	},

	_input: function(id, value, type, hint) {
		var wrap = E('div');
		wrap.appendChild(E('input', { 'type': type || 'text', 'id': id, 'value': value }));
		if (hint) wrap.appendChild(E('div', { 'class': 'oc-form-hint' }, [hint]));
		return wrap;
	},

	_select: function(id, value, opts) {
		var sel = E('select', { 'id': id });
		opts.forEach(function(o) {
			var opt = E('option', { 'value': o[0] }, [o[1]]);
			if (o[0] === value) opt.setAttribute('selected', 'selected');
			sel.appendChild(opt);
		});
		return sel;
	},

	/* ═══ Console Panel ═══ */
	_console: function(st) {
		var panel = E('div', { 'class': 'oc-panel', 'data-panel': 'console' });
		var container = E('div', { 'class': 'oc-iframe-wrap' });
		this._consoleContainer = container;
		this._renderConsole(st);
		panel.appendChild(container);
		return panel;
	},

	_renderConsole: function(st) {
		var container = this._consoleContainer;
		if (!container) return;
		var mode = st.mode || 'remote';
		var remoteUrl = st.remote_url || uci.get('openclaw', 'main', 'remote_url') || '';
		var remoteToken = uci.get('openclaw', 'main', 'remote_token') || '';
		var sig = [mode, remoteUrl, remoteToken, st.port || '18789', !!st.gateway_running].join('|');
		if (sig === this._consoleSig) return;
		this._consoleSig = sig;

		if (mode === 'remote') {
			var finalUrl = buildTokenUrl(remoteUrl, 'token', remoteToken);
			if (finalUrl) {
				container.replaceChildren(E('iframe', {
					'src': finalUrl,
					'id': 'oc-console-iframe',
					'allow': 'clipboard-read; clipboard-write',
					'style': 'width:100%;height:650px;border:none;display:block',
					'loading': 'lazy'
				}));
			} else {
				container.replaceChildren(iframeMsg('🖥️', _('Remote Gateway mode is active.'), _('Enter a valid http(s) remote URL in Settings to open the console.')));
			}
		} else if (st.gateway_running) {
			var proto = window.location.protocol;
			var host = window.location.hostname;
			var base = proto + '//' + host + ':' + (st.port || '18789') + '/';

			/* 先加载占位，再异步拿 token 拼到 URL，避免登录弹窗 */
			container.replaceChildren(iframeMsg('⏳', _('Connecting...')));
			callHelper(['get_token']).then(function(tok) {
				var url = base;
				if (tok && tok.token) url += '?token=' + encodeURIComponent(tok.token);
				container.replaceChildren(E('iframe', {
					'src': url,
					'id': 'oc-console-iframe',
					'allow': 'clipboard-read; clipboard-write',
					'style': 'width:100%;height:650px;border:none;display:block',
					'loading': 'lazy'
				}));
			});
		} else {
			container.replaceChildren(iframeMsg('🖥️', _('Web console is not available.'), _('Please start the OpenClaw service first.')));
		}
	},

	/* ═══ Terminal Panel ═══ */
	_terminal: function(st) {
		var panel = E('div', { 'class': 'oc-panel', 'data-panel': 'terminal' });
		var container = E('div', { 'class': 'oc-iframe-wrap' });
		this._terminalContainer = container;
		this._renderTerminal(st);
		panel.appendChild(container);
		return panel;
	},

	_renderTerminal: function(st) {
		var container = this._terminalContainer;
		if (!container) return;
		var mode = st.mode || 'remote';
		var ptyPort = parseInt(st.pty_port, 10) || 18793;
		var sig = [mode, ptyPort, !!st.pty_running].join('|');
		if (sig === this._terminalSig) return;
		this._terminalSig = sig;

		if (mode === 'remote') {
			container.replaceChildren(iframeMsg('⌨️', _('Remote mode does not start a local config terminal.'), _('Use a terminal on the remote Gateway host instead.')));
		} else if (st.pty_running) {
			var proto = window.location.protocol;
			var host = window.location.hostname;
			var targetPort = (proto === 'https:') ? (ptyPort + 1) : ptyPort;
			var url = proto + '//' + host + ':' + targetPort + '/';
			var lang = currentLang();

			/* Load PTY token then build iframe */
			container.replaceChildren(iframeMsg('⏳', _('Connecting to config terminal...')));
			callHelper(['get_token']).then(function(tok) {
				var qs = [];
				if (tok && tok.pty_token)
					qs.push('pty_token=' + encodeURIComponent(tok.pty_token));
				if (lang)
					qs.push('lang=' + encodeURIComponent(lang));
				if (qs.length) url += '?' + qs.join('&');
				container.replaceChildren(E('iframe', {
					'src': url,
					'allow': 'clipboard-read; clipboard-write',
					'style': 'width:100%;height:650px;border:none;display:block',
					'loading': 'lazy'
				}));
			});
		} else {
			container.replaceChildren(iframeMsg('⌨️', _('Config terminal is not running.'), _('Please start the OpenClaw service first.')));
		}
	},

	/* ═══ Status Polling ═══ */
	_poll: function() {
		var self = this;
		return callHelper(['status']).then(function(st) {
			self._st = st;
			self._updateDisplay(st);
		});
	},

	_updateDisplay: function(st) {
		var el;
		/* Status card */
		el = document.getElementById('oc-c-status');
		if (el) el.replaceChildren(this._badge(st));
		/* Port */
		el = document.getElementById('oc-c-port');
		if (el) el.textContent = st.port || '18789';
		/* Memory */
		el = document.getElementById('oc-c-memory');
		if (el) el.textContent = fmtMem(st.memory_kb);
		/* Uptime */
		el = document.getElementById('oc-c-uptime');
		if (el) el.textContent = st.uptime || '-';
		/* Info rows */
		var map = {
			'oc-i-mode': modeLabel(st.mode || 'remote'),
			'oc-i-node': st.node_version || _('Not installed'),
			'oc-i-oc': st.oc_version || _('Not installed'),
			'oc-i-plugin': st.plugin_version || '-',
			'oc-i-model': st.active_model || '-',
			'oc-i-channels': st.channels || '-',
			'oc-i-pid': st.pid || '-'
		};
		Object.keys(map).forEach(function(id) {
			el = document.getElementById(id);
			if (el) el.textContent = map[id];
		});
		el = document.getElementById('oc-i-pty');
		if (el) el.replaceChildren(ptyStatusNode(st));
		/* Button states */
		var startBtn = document.getElementById('oc-btn-start');
		var stopBtn = document.getElementById('oc-btn-stop');
		var restartBtn = document.getElementById('oc-btn-restart');
		var remoteMode = (st.mode || 'remote') === 'remote';
		if (startBtn) startBtn.disabled = !remoteMode && !!st.gateway_running;
		if (stopBtn) stopBtn.disabled = !remoteMode && !st.gateway_running;
		if (restartBtn) restartBtn.disabled = !remoteMode && !st.gateway_running;
		/* 状态或配置变更时自动刷新控制台/终端 iframe */
		this._renderConsole(st);
		this._renderTerminal(st);
	},

	/* ═══ Service Control ═══ */
	_svcCtl: function(action) {
		var self = this;
		if (this._st && (this._st.mode || 'remote') === 'remote') {
			ui.showModal(_('Remote Mode'), [
				E('p', {}, [_('Remote Gateway mode is active — there is no local OpenClaw service on the router to start or stop.')]),
				E('p', {}, [_('To control a local service, switch to "Source Local" or "Bundled Local Runtime" in Settings and make sure the device has enough resources.')]),
				E('div', { 'style': 'display:flex;gap:10px;justify-content:flex-end;margin-top:16px' }, [
					E('button', { 'class': 'oc-btn oc-btn-g', 'click': function() { ui.hideModal(); } }, [_('Close')]),
					E('button', { 'class': 'oc-btn oc-btn-p', 'click': function() { ui.hideModal(); self._switchTab('settings'); } }, [_('Go to Settings')])
				])
			]);
			return Promise.resolve();
		}
		ui.showModal(_('Service Control'), [
			E('p', {}, [_('Executing: ') + action + '...']),
			E('div', { 'class': 'spinning' })
		]);
		var prep = Promise.resolve();
		if (action === 'start' || action === 'restart') {
			uci.set('openclaw', 'main', 'enabled', '1');
			prep = uci.save().then(function() { return uci.apply(); });
		}
		return prep.then(function() {
			return fs.exec('/etc/init.d/openclaw', [action]);
		}).then(function() {
			if (action === 'stop') {
				uci.set('openclaw', 'main', 'enabled', '0');
				return uci.save().then(function() { return uci.apply(); });
			}
		}).then(function() {
			return new Promise(function(resolve) { window.setTimeout(resolve, 2500); });
		}).then(function() {
			return self._poll();
		}).then(function() {
			ui.hideModal();
		}).catch(function(e) {
			ui.hideModal();
			ui.addNotification(null, E('p', {}, [_('Error: ') + (e.message || e)]));
		});
	},

	/* ═══ Setup Dialog ═══ */
	_showSetupDialog: function() {
		var self = this;
		var choice = 'stable';

		ui.showModal(_('Source Install (Advanced)'), [
			E('div', { 'id': 'oc-setup-dlg' }, [
				E('p', {}, [_('Source install downloads Node.js and npm packages and requires plenty of storage, memory and swap. Installation is refused if the resource pre-check fails.')]),
				E('p', { 'style': 'color:#d93848' }, [_('After installation the local service is not enabled or started automatically — you must switch and confirm manually.')]),
				E('div', {
					'class': 'oc-dialog-opt sel', 'id': 'oc-opt-stable',
					'click': function() { choice = 'stable'; self._selOpt('stable'); }
				}, [
					E('strong', {}, [_('Stable (Recommended)')]),
					E('small', {}, [_('Tested and verified for compatibility')])
				]),
				E('div', {
					'class': 'oc-dialog-opt', 'id': 'oc-opt-latest',
					'click': function() { choice = 'latest'; self._selOpt('latest'); }
				}, [
					E('strong', {}, [_('Latest')]),
					E('small', {}, [_('Latest npm release, may have untested issues')])
				]),
				E('div', { 'class': 'oc-dialog-btns' }, [
					E('button', { 'class': 'oc-btn oc-btn-g', 'click': function() { ui.hideModal(); } }, [_('Cancel')]),
					E('button', { 'class': 'oc-btn oc-btn-p', 'click': function() { ui.hideModal(); self._doSetup(choice); } }, [_('Install')])
				])
			])
		]);
	},

	_selOpt: function(which) {
		var stable = document.getElementById('oc-opt-stable');
		var latest = document.getElementById('oc-opt-latest');
		if (stable) stable.classList.toggle('sel', which === 'stable');
		if (latest) latest.classList.toggle('sel', which === 'latest');
	},

	_doSetup: function(version) {
		var self = this;
		callHelper(['preflight_setup']).then(function(pre) {
			if (!pre || pre.status !== 'ok') {
				ui.addNotification(null, E('p', {}, [_('Source install pre-check failed: ') + ((pre && pre.message) || _('Insufficient resources'))]));
				return;
			}
			if (pre.level === 'warn') {
				ui.showModal(_('Resource Pre-check Warning'), [
					E('p', {}, [pre.message || _('Device resources are tight.')]),
					E('p', {}, [_('Recommendation: keep using Remote Gateway mode. Source install starts only after your confirmation.')]),
					E('div', { 'style': 'display:flex;gap:10px;justify-content:flex-end;margin-top:16px' }, [
						E('button', { 'class': 'oc-btn oc-btn-g', 'click': function() { ui.hideModal(); } }, [_('Cancel')]),
						E('button', { 'class': 'oc-btn oc-btn-p', 'click': function() { ui.hideModal(); self._startSetup(version); } }, [_('Continue Source Install')])
					])
				]);
				return;
			}
			self._startSetup(version);
		});
	},

	_startSetup: function(version) {
		var self = this;
		var logWrap = document.getElementById('oc-log-wrap');
		var logEl = document.getElementById('oc-log');
		var stEl = document.getElementById('oc-log-st');
		var resultEl = document.getElementById('oc-log-result');

		if (logWrap) logWrap.style.display = 'block';
		if (logEl) logEl.textContent = _('Starting installation') + ' (' + version + ')...\n';
		if (stEl) stEl.replaceChildren(statusSpan('#1565c0', _('Installing...')));
		if (resultEl) { resultEl.replaceChildren(); resultEl.className = ''; }

		callHelper(['setup', version]).then(function(r) {
			if (r && r.status === 'error') {
				if (stEl) stEl.replaceChildren(statusSpan('#d93848', _('Pre-check failed')));
				if (logEl) logEl.textContent += (r.message || _('Insufficient resources')) + '\n';
				return;
			}
			self._pollJobLog('setup_log', {
				running: _('Installing...'),
				doneBadge: _('Complete'),
				doneTitle: _('Installation successful!'),
				doneSub: _('Switched to source mode, but the local service was not enabled or started. Enable it in Settings after checking resources.'),
				failMsg: _('Installation failed. Check the log above for details.')
			});
		});
	},

	_pollJobLog: function(logCmd, labels) {
		var self = this;
		var lastLen = 0;
		var idleCount = 0;
		if (this._jobTimer) clearInterval(this._jobTimer);

		this._jobTimer = setInterval(function() {
			callHelper([logCmd]).then(function(r) {
				var logEl = document.getElementById('oc-log');
				var stEl = document.getElementById('oc-log-st');
				var resultEl = document.getElementById('oc-log-result');
				if (!logEl) { clearInterval(self._jobTimer); return; }

				if (r.log && r.log.length > lastLen) {
					logEl.textContent += r.log.substring(lastLen);
					lastLen = r.log.length;
				}
				logEl.scrollTop = logEl.scrollHeight;

				if (r.state === 'running') {
					idleCount = 0;
					if (stEl) stEl.replaceChildren(statusSpan('#1565c0', labels.running));
				} else if (r.state === 'success') {
					clearInterval(self._jobTimer);
					if (stEl) stEl.replaceChildren(statusSpan('#2e9a45', labels.doneBadge));
					if (resultEl) {
						resultEl.className = 'oc-log-result oc-log-ok';
						var nodes = [E('strong', {}, [labels.doneTitle])];
						if (labels.doneSub) {
							nodes.push(E('br'), E('span', { 'style': 'font-size:12px' }, [labels.doneSub]));
						}
						nodes.push(E('br'), reloadButton());
						resultEl.replaceChildren.apply(resultEl, nodes);
					}
				} else if (r.state === 'failed') {
					clearInterval(self._jobTimer);
					if (stEl) stEl.replaceChildren(statusSpan('#d93848', _('Failed')));
					if (resultEl && labels.failMsg) {
						resultEl.className = 'oc-log-result oc-log-fail';
						resultEl.textContent = labels.failMsg;
					}
				} else if (++idleCount >= 5) {
					clearInterval(self._jobTimer);
				}
			});
		}, 1500);
	},

	/* ═══ Check Update ═══ */
	_checkUpdate: function() {
		var self = this;
		var btn = document.getElementById('oc-btn-update');
		var label = btn && btn.querySelector('span');
		if (label) label.textContent = _('Checking...');

		callHelper(['check_update']).then(function(r) {
			if (label) label.textContent = _('Check Plugin Updates');
			if (r.plugin_has_update) {
				ui.showModal(_('Update Available'), [
					E('p', {}, [_('Current: ') + (r.plugin_current || '-')]),
					E('p', {}, [_('Latest: ') + (r.plugin_latest || '-')]),
					r.release_notes ? E('pre', { 'class': 'oc-release-notes' }, [r.release_notes]) : E('span'),
					E('div', { 'style': 'display:flex;gap:10px;justify-content:flex-end;margin-top:16px' }, [
						E('button', { 'class': 'oc-btn oc-btn-g', 'click': function() { ui.hideModal(); } }, [_('Later')]),
						E('button', { 'class': 'oc-btn oc-btn-p', 'click': function() { ui.hideModal(); self._doUpgrade(r.plugin_latest); } }, [svgIcon('upgrade'), _('Upgrade')])
					])
				]);
			} else {
				var cur = r && r.plugin_current ? ' (' + r.plugin_current + ')' : '';
				ui.addNotification(null, E('p', {}, [_('Already up to date') + cur]));
			}
		});
	},

	_doUpgrade: function(version) {
		var self = this;
		var logWrap = document.getElementById('oc-log-wrap');
		var logEl = document.getElementById('oc-log');
		var stEl = document.getElementById('oc-log-st');
		var resultEl = document.getElementById('oc-log-result');
		if (logWrap) logWrap.style.display = 'block';
		if (logEl) logEl.textContent = _('Upgrading to ') + version + '...\n';
		if (stEl) stEl.replaceChildren(statusSpan('#1565c0', _('Upgrading...')));
		if (resultEl) { resultEl.replaceChildren(); resultEl.className = ''; }

		callHelper(['plugin_upgrade', version]).then(function(r) {
			if (r && r.status === 'error') {
				if (stEl) stEl.replaceChildren(statusSpan('#d93848', _('Failed')));
				if (logEl) logEl.textContent += (r.message || _('Upgrade failed to start')) + '\n';
				return;
			}
			self._pollJobLog('plugin_upgrade_log', {
				running: _('Upgrading...'),
				doneBadge: _('Upgrade complete'),
				doneTitle: _('Upgrade successful!'),
				failMsg: _('Plugin upgrade failed. Check the log above.')
			});
		});
	},

	/* ═══ Uninstall ═══ */
	_uninstall: function() {
		var self = this;
		ui.showModal(_('Confirm Uninstall'), [
			E('p', { 'style': 'color:#c62828' }, [
				_('This will remove Node.js, OpenClaw runtime, and all related data.')
			]),
			E('p', {}, [_('This action cannot be undone.')]),
			E('div', { 'style': 'display:flex;gap:10px;justify-content:flex-end;margin-top:16px' }, [
				E('button', { 'class': 'oc-btn oc-btn-g', 'click': function() { ui.hideModal(); } }, [_('Cancel')]),
				E('button', { 'class': 'oc-btn oc-btn-d', 'click': function() {
					ui.hideModal();
					ui.showModal(_('Uninstalling...'), [E('div', { 'class': 'spinning' })]);
					callHelper(['uninstall']).then(function() {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, [_('Environment uninstalled successfully')]));
						return self._poll();
					});
				} }, [svgIcon('trash'), _('Confirm Uninstall')])
			])
		]);
	},

	/* ═══ Save Settings ═══ */
	_saveSettings: function() {
		var self = this;
		var enabled = document.getElementById('oc-f-enabled');
		var mode = document.getElementById('oc-f-mode');
		var port = document.getElementById('oc-f-port');
		var bind = document.getElementById('oc-f-bind');
		var remoteUrl = document.getElementById('oc-f-remote-url');
		var remoteToken = document.getElementById('oc-f-remote-token');
		var ptyPort = document.getElementById('oc-f-pty-port');

		if (port && !validPort(port.value)) {
			ui.addNotification(null, E('p', {}, [_('Gateway port must be a number between 1 and 65535')]));
			return Promise.resolve();
		}
		if (ptyPort && !validPort(ptyPort.value)) {
			ui.addNotification(null, E('p', {}, [_('PTY port must be a number between 1 and 65535')]));
			return Promise.resolve();
		}
		var rawRemote = remoteUrl ? remoteUrl.value.trim() : '';
		if (rawRemote && !buildTokenUrl(rawRemote, '', '')) {
			ui.addNotification(null, E('p', {}, [_('Invalid remote URL — only http:// or https:// addresses are supported')]));
			return Promise.resolve();
		}

		uci.set('openclaw', 'main', 'enabled', enabled && enabled.checked ? '1' : '0');
		if (mode) uci.set('openclaw', 'main', 'mode', mode.value);
		if (port) uci.set('openclaw', 'main', 'port', port.value.trim());
		if (bind) uci.set('openclaw', 'main', 'bind', bind.value);
		if (remoteUrl) uci.set('openclaw', 'main', 'remote_url', rawRemote);
		if (remoteToken) uci.set('openclaw', 'main', 'remote_token', remoteToken.value);
		if (ptyPort) uci.set('openclaw', 'main', 'pty_port', ptyPort.value.trim());

		return uci.save().then(function() {
			return uci.apply();
		}).then(function() {
			ui.addNotification(null, E('p', {}, [_('Settings saved successfully')]));
			return self._poll();
		}).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_('Error: ') + (e.message || e)]));
		});
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
