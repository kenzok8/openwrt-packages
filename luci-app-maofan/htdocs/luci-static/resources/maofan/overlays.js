'use strict';
'require baseclass';
'require maofan.core as core';

var SVG_NS = 'http://www.w3.org/2000/svg';

var ICON_CHOICES = [
	{ key: 'auto', label: '自动' },
	{ key: 'phone', label: '手机' },
	{ key: 'laptop', label: '笔记本' },
	{ key: 'desktop', label: '台式机' },
	{ key: 'tablet', label: '平板' },
	{ key: 'tv', label: '电视' },
	{ key: 'nas', label: 'NAS' },
	{ key: 'router', label: '路由/AP' },
	{ key: 'speaker', label: '音箱' },
	{ key: 'game', label: '游戏机' },
	{ key: 'camera', label: '摄像头' },
	{ key: 'printer', label: '打印机' },
	{ key: 'ac', label: '空调家电' },
	{ key: 'docker', label: '容器/VM' },
	{ key: 'iot', label: '智能家居' }
];

var EXTRA_ICONS = {
	close: 'M6 6l12 12M18 6L6 18',
	copy: 'M9 9h10v11H9zM5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1',
	edit: 'M4 20h4l10.5-10.5a2.1 2.1 0 0 0-3-3L5 17v3zM13.5 6.5l4 4',
	pause: 'M8 5v14M16 5v14',
	play: 'M7 5l12 7-12 7V5z',
	search: 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM20 20l-4.2-4.2',
	settings: 'M12 8.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7zM19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-1.8-.3 1.6 1.6 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.6 1.6 0 0 0-1-1.5 1.6 1.6 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.6 1.6 0 0 0 .3-1.8 1.6 1.6 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.6 1.6 0 0 0 1.5-1 1.6 1.6 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 1.8.3h.1a1.6 1.6 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.6 1.6 0 0 0 1 1.5 1.6 1.6 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0-.3 1.8v.1a1.6 1.6 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.6 1.6 0 0 0-1.5 1z',
	sparkles: 'M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8L12 3z',
	desktop: 'M3 5a1.5 1.5 0 0 1 1.5-1.5h10A1.5 1.5 0 0 1 16 5v7a1.5 1.5 0 0 1-1.5 1.5h-10A1.5 1.5 0 0 1 3 12V5zM7 17.5h5M9.5 13.5v4M19 4h1.5a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H19a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM19.8 8h.01',
	camera: 'M3 8a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8zM16 10l5-3v10l-5-3M9.5 10a2 2 0 1 0 0 4 2 2 0 0 0 0-4z',
	printer: 'M6 9V4h12v5M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2M6 14h12v6H6v-6zM17 12h.01',
	ac: 'M3 6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6zM6 9h12M8 16c0 1.4-1 2.2-1 3.5M12 16c0 1.4-1 2.2-1 3.5M16 16c0 1.4-1 2.2-1 3.5',
	docker: 'M12 3l8 4.5v9L12 21l-8-4.5v-9L12 3zM12 12l8-4.5M12 12v9M12 12L4 7.5',
	game: 'M6 9h12a4 4 0 0 1 3.9 4.8l-.8 3.6A2.5 2.5 0 0 1 18.7 19c-.9 0-1.7-.4-2.2-1.1L15 16H9l-1.5 1.9A2.7 2.7 0 0 1 5.3 19a2.5 2.5 0 0 1-2.4-1.6l-.8-3.6A4 4 0 0 1 6 9zM8 12v3M6.5 13.5h3M15.5 12.5h.01M17.5 14.5h.01',
	iot: 'M4 10.5L12 4l8 6.5V19a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 19v-8.5zM9.5 15a3.5 3.5 0 0 1 5 0M12 17.5h.01'
};

function el(tag, cls, text) {
	var n = document.createElement(tag);
	if (cls)
		n.className = cls;
	if (text != null)
		n.textContent = String(text);
	return n;
}

function add(parent, children) {
	children.forEach(function(n) {
		if (n)
			parent.appendChild(n);
	});
	return parent;
}

function setText(node, value) {
	var text = value == null ? '—' : String(value);
	if (node.textContent !== text)
		node.textContent = text;
}

function svgNode(tag, attrs) {
	var n = document.createElementNS(SVG_NS, tag);
	Object.keys(attrs || {}).forEach(function(k) {
		n.setAttribute(k, attrs[k]);
	});
	return n;
}

function copyText(text, triggerEl) {
	if (!text)
		return;
	function showCopied() {
		if (!triggerEl)
			return;
		triggerEl.classList.add('is-copied');
		clearTimeout(triggerEl._copyTimer);
		triggerEl._copyTimer = setTimeout(function() {
			triggerEl.classList.remove('is-copied');
		}, 1400);
	}
	if (navigator.clipboard && navigator.clipboard.writeText) {
		navigator.clipboard.writeText(text).then(showCopied, fallbackCopy);
	} else {
		fallbackCopy();
	}
	function fallbackCopy() {
		var ta = document.createElement('textarea');
		ta.value = text;
		ta.style.position = 'fixed';
		ta.style.opacity = '0';
		document.body.appendChild(ta);
		ta.select();
		try {
			document.execCommand('copy');
			showCopied();
		} catch (e) {}
		ta.remove();
	}
}

function formatLastSeenText(ts, nowSec) {
	if (!ts || !Number.isFinite(ts))
		return '近期曾在线';
	var diff = Math.max(0, (nowSec || Math.floor(Date.now() / 1000)) - ts);
	var d = new Date(ts * 1000);
	var hh = String(d.getHours()).padStart(2, '0');
	var mm = String(d.getMinutes()).padStart(2, '0');
	if (diff < 120)
		return '刚刚离线';
	if (diff < 3600)
		return Math.floor(diff / 60) + ' 分钟前 · ' + hh + ':' + mm;
	if (diff < 86400)
		return Math.floor(diff / 3600) + ' 小时前 · ' + hh + ':' + mm;
	var days = Math.floor(diff / 86400);
	if (days === 1)
		return '昨天 ' + hh + ':' + mm;
	return days + ' 天前 · ' + (d.getMonth() + 1) + '-' + d.getDate();
}

function formatDuration(sec) {
	if (sec == null || !Number.isFinite(sec) || sec < 0)
		return '—';
	var d = Math.floor(sec / 86400);
	var h = Math.floor((sec % 86400) / 3600);
	var m = Math.floor((sec % 3600) / 60);
	if (d > 0)
		return d + ' 天 ' + h + ' 小时';
	if (h > 0)
		return h + ' 小时 ' + m + ' 分钟';
	return Math.max(1, m) + ' 分钟';
}

function formatStateLabel(entry) {
	var s = String(entry.state || '').toUpperCase();
	if (s === 'ESTABLISHED')
		return { text: '已建立', cls: 'ok' };
	if (s === 'ASSURED' || s === 'ACTIVE')
		return { text: '活跃', cls: 'ok' };
	if (s === 'TIME_WAIT' || s === 'CLOSE_WAIT' || s === 'FIN_WAIT' || s === 'LAST_ACK' || s === 'CLOSE')
		return { text: '等待关闭', cls: 'warn' };
	if (s === 'SYN_SENT' || s === 'SYN_RECV')
		return { text: '连接中', cls: 'info' };
	return { text: s || '活跃', cls: 'muted' };
}

function signalQuality(dbm) {
	if (dbm == null)
		return { bars: 0, text: '未知', cls: 'muted' };
	if (dbm >= -60)
		return { bars: 4, text: '极佳', cls: 'ok' };
	if (dbm >= -70)
		return { bars: 3, text: '良好', cls: 'ok' };
	if (dbm >= -80)
		return { bars: 2, text: '一般', cls: 'warn' };
	return { bars: 1, text: '较弱', cls: 'danger' };
}

function createSignalBarsSvg(bars, cls) {
	var svg = svgNode('svg', { viewBox: '0 0 20 16', 'aria-hidden': 'true', class: 'mf-sig-bars tone-' + cls });
	var heights = [4, 7, 10, 14];
	heights.forEach(function(h, idx) {
		svg.appendChild(svgNode('rect', {
			x: 1 + idx * 5,
			y: 15 - h,
			width: 3.4,
			height: h,
			rx: 1,
			class: idx < bars ? 'is-on' : 'is-off'
		}));
	});
	return svg;
}

function createMiniAreaChart(history) {
	var W = 388, H = 96, X0 = 8, X1 = 380, Y0 = 10, Y1 = 86;
	var svg = svgNode('svg', { viewBox: '0 0 ' + W + ' ' + H, role: 'img', 'aria-label': '设备近期流量趋势', class: 'mf-drawer-chart-svg' });

	var defs = svgNode('defs');
	var gD = svgNode('linearGradient', { id: 'mf-dev-gd', x1: '0', y1: '0', x2: '0', y2: '1' });
	gD.appendChild(svgNode('stop', { offset: '0%', 'stop-color': 'var(--mf-down)', 'stop-opacity': '0.28' }));
	gD.appendChild(svgNode('stop', { offset: '100%', 'stop-color': 'var(--mf-down)', 'stop-opacity': '0.01' }));
	var gU = svgNode('linearGradient', { id: 'mf-dev-gu', x1: '0', y1: '0', x2: '0', y2: '1' });
	gU.appendChild(svgNode('stop', { offset: '0%', 'stop-color': 'var(--mf-up)', 'stop-opacity': '0.18' }));
	gU.appendChild(svgNode('stop', { offset: '100%', 'stop-color': 'var(--mf-up)', 'stop-opacity': '0.01' }));
	defs.appendChild(gD);
	defs.appendChild(gU);
	svg.appendChild(defs);

	for (var i = 0; i < 3; i++) {
		var gy = Y0 + (i / 2) * (Y1 - Y0);
		svg.appendChild(svgNode('line', {
			x1: X0, x2: X1, y1: gy.toFixed(1), y2: gy.toFixed(1),
			stroke: 'var(--mf-border)', 'stroke-dasharray': i === 2 ? '' : '3,3', 'stroke-width': 1
		}));
	}

	var pts = (history || []).filter(function(p) { return Array.isArray(p) && p.length >= 2; });
	if (pts.length < 2) {
		var empty = svgNode('text', { x: W / 2, y: 52, 'font-size': 11, 'text-anchor': 'middle', fill: 'var(--mf-muted)' });
		empty.textContent = '趋势数据积累中…';
		svg.appendChild(empty);
		return svg;
	}

	var max = 1;
	pts.forEach(function(p) {
		if (p[0] > max) max = p[0];
		if (p[1] > max) max = p[1];
	});

	[0, 1].forEach(function(idx) {
		var lineD = '';
		var firstX = X0, lastX = X1;
		pts.forEach(function(p, k) {
			var x = X0 + (k / (pts.length - 1)) * (X1 - X0);
			var y = Y1 - ((p[idx] || 0) / max) * (Y1 - Y0);
			if (k === 0) firstX = x;
			lastX = x;
			lineD += (k === 0 ? 'M' : 'L') + x.toFixed(1) + ',' + y.toFixed(1);
		});
		var areaD = lineD + 'L' + lastX.toFixed(1) + ',' + Y1 + 'L' + firstX.toFixed(1) + ',' + Y1 + 'Z';
		svg.appendChild(svgNode('path', {
			d: areaD,
			fill: idx === 0 ? 'url(#mf-dev-gd)' : 'url(#mf-dev-gu)'
		}));
		svg.appendChild(svgNode('path', {
			d: lineD,
			fill: 'none',
			stroke: idx === 0 ? 'var(--mf-down)' : 'var(--mf-up)',
			'stroke-width': 2,
			'stroke-linecap': 'round',
			'stroke-linejoin': 'round'
		}));
	});

	return svg;
}

function createDailyBarChart(dates, series) {
	var W = 388, H = 114, X0 = 8, X1 = 380, Y0 = 12, Y1 = 88;
	var wrap = el('div', 'mf-daily-chart-box');
	var svg = svgNode('svg', { viewBox: '0 0 ' + W + ' ' + H, role: 'img', 'aria-label': '最近 7 天每日上下行流量柱状图', class: 'mf-drawer-chart-svg mf-daily-svg' });
	var tip = el('div', 'mf-chart-tip mf-daily-tip');
	tip.style.display = 'none';

	for (var g = 0; g < 3; g++) {
		var gy = Y0 + (g / 2) * (Y1 - Y0);
		svg.appendChild(svgNode('line', {
			x1: X0, x2: X1, y1: gy.toFixed(1), y2: gy.toFixed(1),
			stroke: 'var(--mf-border)', 'stroke-dasharray': g === 2 ? '' : '3,3', 'stroke-width': 1
		}));
	}

	var rows = (series && series.length === 7)
		? series
		: [[0,0],[0,0],[0,0],[0,0],[0,0],[0,0],[0,0]];
	var maxBytes = 0;
	rows.forEach(function(pair) {
		var rx = pair[0] || 0, tx = pair[1] || 0;
		if (rx > maxBytes) maxBytes = rx;
		if (tx > maxBytes) maxBytes = tx;
	});

	var hasAny = maxBytes > 0;
	if (!hasAny)
		maxBytes = 1;

	var slotW = (X1 - X0) / 7;
	var barW = 12;

	var hoverRect = svgNode('rect', {
		y: Y0 - 4,
		width: (slotW - 6).toFixed(1),
		height: (Y1 - Y0 + 8).toFixed(1),
		rx: 6,
		class: 'mf-daily-hover-bg'
	});
	hoverRect.style.display = 'none';
	svg.appendChild(hoverRect);

	function showDayTip(i, cx, dStr, shortLabel, rx, tx) {
		hoverRect.setAttribute('x', (X0 + slotW * i + 3).toFixed(1));
		hoverRect.style.display = '';

		var dateTitle = i === 6 && dStr ? ('今日 · ' + dStr.slice(5)) : (dStr || shortLabel);
		tip.replaceChildren(
			el('div', 'mf-tip-time', dateTitle),
			add(el('div', 'mf-tip-row'), [el('i', 'mf-tip-dot down'), el('span', '', '下载'), el('strong', '', core.bytes(rx))]),
			add(el('div', 'mf-tip-row'), [el('i', 'mf-tip-dot up'), el('span', '', '上传'), el('strong', '', core.bytes(tx))]),
			add(el('div', 'mf-tip-row mf-tip-total'), [el('span', '', '合计'), el('strong', '', core.bytes(rx + tx))])
		);
		tip.style.display = '';
		var pct = (cx / W) * 100;
		if (pct > 54) {
			tip.style.left = '';
			tip.style.right = ((100 - pct) + 2) + '%';
			tip.classList.add('is-right');
		} else {
			tip.style.right = '';
			tip.style.left = (pct + 2) + '%';
			tip.classList.remove('is-right');
		}
	}

	function hideDayTip() {
		hoverRect.style.display = 'none';
		tip.style.display = 'none';
	}

	rows.forEach(function(pair, i) {
		var rx = pair[0] || 0;
		var tx = pair[1] || 0;
		var cx = X0 + slotW * (i + 0.5);
		var dStr = (dates && dates[i]) ? dates[i] : '';
		var shortLabel = i === 6 ? '今日' : (dStr.length >= 10 ? dStr.slice(5) : dStr);

		var group = svgNode('g', { class: 'mf-daily-slot' });

		var rxH = rx > 0 ? Math.max(3, (rx / maxBytes) * (Y1 - Y0)) : 2;
		var txH = tx > 0 ? Math.max(3, (tx / maxBytes) * (Y1 - Y0)) : 2;

		group.appendChild(svgNode('rect', {
			x: (cx - barW - 1.5).toFixed(1),
			y: (Y1 - rxH).toFixed(1),
			width: barW,
			height: rxH.toFixed(1),
			rx: 3,
			fill: rx > 0 ? 'var(--mf-down)' : 'var(--mf-border)',
			opacity: rx > 0 ? '0.92' : '0.45'
		}));
		group.appendChild(svgNode('rect', {
			x: (cx + 1.5).toFixed(1),
			y: (Y1 - txH).toFixed(1),
			width: barW,
			height: txH.toFixed(1),
			rx: 3,
			fill: tx > 0 ? 'var(--mf-up)' : 'var(--mf-border)',
			opacity: tx > 0 ? '0.88' : '0.45'
		}));

		var lbl = svgNode('text', {
			x: cx.toFixed(1),
			y: 106,
			'font-size': 10,
			'text-anchor': 'middle',
			fill: i === 6 ? 'var(--mf-ink)' : 'var(--mf-muted)',
			'font-weight': i === 6 ? '600' : '400'
		});
		lbl.textContent = shortLabel;
		group.appendChild(lbl);

		// Full-column hit area so hovering anywhere over a day triggers the tooltip immediately
		var hit = svgNode('rect', {
			x: (X0 + slotW * i).toFixed(1),
			y: 0,
			width: slotW.toFixed(1),
			height: H,
			fill: 'transparent'
		});
		hit.addEventListener('mouseenter', function() {
			showDayTip(i, cx, dStr, shortLabel, rx, tx);
		});
		hit.addEventListener('click', function() {
			showDayTip(i, cx, dStr, shortLabel, rx, tx);
		});
		group.appendChild(hit);

		svg.appendChild(group);
	});

	svg.addEventListener('mouseleave', hideDayTip);

	if (!hasAny) {
		var note = svgNode('text', { x: W / 2, y: 48, 'font-size': 11, 'text-anchor': 'middle', fill: 'var(--mf-muted)' });
		note.textContent = '近 7 天按日统计已开启，随流量自动累积';
		svg.appendChild(note);
	}

	add(wrap, [svg, tip]);
	return wrap;
}

/* ============================================================================
 * 1. Real-time Connections Monitor Modal (iKuai-inspired)
 * ============================================================================ */
function createConnectionsModal(hostRoot, api, helpers) {
	var isOpen = false;
	var paused = false;
	var loading = false;
	var timer = null;
	var searchTimer = null;
	var state = { ip: '', proto: 'all', status: 'all', q: '' };

	var backdrop = el('div', 'mf-overlay-backdrop mf-modal-backdrop');
	backdrop.style.display = 'none';
	var modal = el('div', 'mf-modal');
	modal.setAttribute('role', 'dialog');
	modal.setAttribute('aria-modal', 'true');
	modal.setAttribute('aria-label', '实时连接监控');

	// Header
	var totalPill = el('span', 'mf-pill-muted', '共 — 条');
	var pauseBtn = el('button', 'mf-btn mf-btn-sm');
	pauseBtn.type = 'button';
	var refreshBtn = el('button', 'mf-btn mf-btn-sm');
	refreshBtn.type = 'button';
	add(refreshBtn, [helpers.icon('refresh', 'mf-btn-ico'), el('span', '', '刷新')]);
	var closeBtn = el('button', 'mf-icon-btn');
	closeBtn.type = 'button';
	closeBtn.setAttribute('aria-label', '关闭');
	closeBtn.appendChild(helpers.icon('close', 'mf-ico'));

	var header = add(el('div', 'mf-modal-head'), [
		add(el('div', 'mf-modal-title-wrap'), [
			helpers.icon('link', 'mf-card-ico'),
			el('h3', '', '实时连接监控'),
			totalPill
		]),
		add(el('div', 'mf-modal-actions'), [pauseBtn, refreshBtn, closeBtn])
	]);

	// 4 protocol summary mini-cards
	function makeSummaryBox(title) {
		var val = el('div', 'mf-cm-val', '—');
		var sub = el('div', 'mf-cm-sub', '');
		var box = add(el('div', 'mf-cm-box'), [el('div', 'mf-cm-label', title), val, sub]);
		return { box: box, val: val, sub: sub };
	}
	var tcpBox = makeSummaryBox('TCP 连接');
	var udpBox = makeSummaryBox('UDP 连接');
	var otherBox = makeSummaryBox('其他协议');
	var poolBox = makeSummaryBox('连接池占用');
	var poolFill = el('div', 'mf-bar-fill mf-bar-down');
	var poolBar = add(el('div', 'mf-bar-track mf-cm-bar'), [poolFill]);
	poolBox.box.insertBefore(poolBar, poolBox.sub);

	var summaryRow = add(el('div', 'mf-cm-summary'), [
		tcpBox.box, udpBox.box, otherBox.box, poolBox.box
	]);

	// Device ranking chips
	var devChipsWrap = el('div', 'mf-cm-devices');
	var devSection = add(el('div', 'mf-cm-dev-section'), [
		el('div', 'mf-cm-sec-label', '按终端聚合 · 点击筛选'),
		devChipsWrap
	]);

	// Filters & search bar
	var protoSeg = el('div', 'mf-seg');
	var protoBtns = {};
	[['all', '全部'], ['tcp', 'TCP'], ['udp', 'UDP']].forEach(function(item) {
		var b = el('button', 'mf-seg-btn' + (item[0] === 'all' ? ' is-active' : ''), item[1]);
		b.type = 'button';
		b.onclick = function() {
			state.proto = item[0];
			updateFilterButtons();
			fetchData();
		};
		protoBtns[item[0]] = b;
		protoSeg.appendChild(b);
	});

	var stateSeg = el('div', 'mf-seg');
	var stateBtns = {};
	[['all', '全部状态'], ['established', '已建立'], ['closing', '等待关闭']].forEach(function(item) {
		var b = el('button', 'mf-seg-btn' + (item[0] === 'all' ? ' is-active' : ''), item[1]);
		b.type = 'button';
		b.onclick = function() {
			state.status = item[0];
			updateFilterButtons();
			fetchData();
		};
		stateBtns[item[0]] = b;
		stateSeg.appendChild(b);
	});

	var searchInput = el('input', 'mf-cm-search-input');
	searchInput.type = 'search';
	searchInput.placeholder = '搜索设备名、IP 或端口…';
	searchInput.oninput = function() {
		state.q = searchInput.value.trim();
		clearTimeout(searchTimer);
		searchTimer = setTimeout(fetchData, 220);
	};
	var searchBox = add(el('div', 'mf-cm-search'), [
		helpers.icon('search', 'mf-cm-search-ico'),
		searchInput
	]);

	var toolbar = add(el('div', 'mf-cm-toolbar'), [
		add(el('div', 'mf-cm-filters'), [protoSeg, stateSeg]),
		searchBox
	]);

	// Connections table
	var table = el('table', 'mf-table mf-cm-table');
	var theadRow = el('tr');
	['协议', '来源终端', '目标地址', '状态', '超时', '流量'].forEach(function(t, idx) {
		theadRow.appendChild(el('th', idx >= 4 ? 'is-right' : '', t));
	});
	table.appendChild(add(el('thead'), [theadRow]));
	var tbody = el('tbody');
	table.appendChild(tbody);
	var tableWrap = add(el('div', 'mf-cm-table-wrap'), [table]);

	var footerNote = el('div', 'mf-cm-footer', '正在读取实时连接…');

	add(modal, [header, summaryRow, devSection, toolbar, tableWrap, footerNote]);
	backdrop.appendChild(modal);
	hostRoot.appendChild(backdrop);

	function updatePauseBtn() {
		pauseBtn.replaceChildren(
			helpers.icon(paused ? 'play' : 'pause', 'mf-btn-ico'),
			el('span', '', paused ? '继续刷新' : '暂停刷新')
		);
		pauseBtn.classList.toggle('is-paused', paused);
	}
	updatePauseBtn();

	function updateFilterButtons() {
		Object.keys(protoBtns).forEach(function(k) {
			protoBtns[k].classList.toggle('is-active', state.proto === k);
		});
		Object.keys(stateBtns).forEach(function(k) {
			stateBtns[k].classList.toggle('is-active', state.status === k);
		});
	}

	pauseBtn.onclick = function() {
		paused = !paused;
		updatePauseBtn();
		if (paused) {
			clearTimeout(timer);
		} else {
			fetchData();
		}
	};

	refreshBtn.onclick = function() {
		fetchData();
	};

	closeBtn.onclick = close;
	backdrop.onclick = function(ev) {
		if (ev.target === backdrop)
			close();
	};

	function renderData(data) {
		var sum = data.summary || {};
		var total = sum.total || 0;
		var max = sum.max || 0;
		setText(totalPill, '共 ' + total.toLocaleString() + ' 条');

		setText(tcpBox.val, (sum.tcp || 0).toLocaleString());
		setText(tcpBox.sub, '已建立 ' + (sum.tcp_established || 0) + ' · 等待关闭 ' + (sum.tcp_closing || 0));

		setText(udpBox.val, (sum.udp || 0).toLocaleString());
		setText(udpBox.sub, '活跃会话 ' + (sum.udp_assured || 0));

		setText(otherBox.val, (sum.other || 0).toLocaleString());
		setText(otherBox.sub, 'ICMP / 其他');

		var pct = max > 0 ? Math.min(100, (total / max) * 100) : 0;
		setText(poolBox.val, pct < 1 && pct > 0 ? pct.toFixed(1) + '%' : Math.round(pct) + '%');
		poolFill.style.width = Math.max(pct > 0 ? 2 : 0, pct).toFixed(1) + '%';
		setText(poolBox.sub, total.toLocaleString() + ' / ' + max.toLocaleString());

		// Render device chips
		var chips = [];
		var allChip = el('button', 'mf-cm-chip' + (!state.ip ? ' is-active' : ''));
		allChip.type = 'button';
		add(allChip, [
			helpers.icon('devices', 'mf-cm-chip-ico'),
			el('span', 'mf-cm-chip-name', '全部设备'),
			el('strong', 'mf-cm-chip-cnt', total.toLocaleString())
		]);
		allChip.onclick = function() {
			state.ip = '';
			fetchData();
		};
		chips.push(allChip);

		var devices = data.devices || [];
		var maxDevCnt = devices.length ? Math.max(1, devices[0].count) : 1;
		devices.slice(0, 14).forEach(function(d) {
			var targetKey = d.is_router ? '__router__' : (d.mac || d.ip);
			var active = state.ip && (
				state.ip === targetKey ||
				state.ip === d.ip ||
				(d.mac && state.ip.toLowerCase() === d.mac.toLowerCase())
			);
			var chip = el('button', 'mf-cm-chip' + (active ? ' is-active' : ''));
			chip.type = 'button';
			chip.title = d.name + ' (' + d.ip + ') · TCP ' + d.tcp + ' / UDP ' + d.udp;
			var icName = d.icon || (d.is_router ? 'router' : helpers.guessIcon(d.name));
			var barFill = el('span', 'mf-cm-chip-bar-fill');
			barFill.style.width = Math.max(8, Math.round((d.count / maxDevCnt) * 100)) + '%';
			add(chip, [
				add(el('span', 'mf-cm-chip-top'), [
					helpers.icon(icName, 'mf-cm-chip-ico'),
					el('span', 'mf-cm-chip-name', d.name),
					el('strong', 'mf-cm-chip-cnt', d.count + ' 条')
				]),
				add(el('span', 'mf-cm-chip-bar'), [barFill])
			]);
			chip.onclick = function() {
				state.ip = active ? '' : targetKey;
				fetchData();
			};
			chips.push(chip);
		});
		devChipsWrap.replaceChildren.apply(devChipsWrap, chips);

		// Render connection rows
		var entries = data.entries || [];
		if (!entries.length) {
			var emptyRow = el('tr', 'mf-cm-empty-row');
			var td = el('td', 'mf-note', '当前筛选条件下没有活跃连接');
			td.colSpan = 6;
			emptyRow.appendChild(td);
			tbody.replaceChildren(emptyRow);
		} else {
			var rows = entries.map(function(e) {
				var tr = el('tr');
				var protoCls = e.proto === 'tcp' ? 'info' : (e.proto === 'udp' ? 'ok' : 'muted');
				var protoTd = add(el('td'), [el('span', 'mf-badge-sm ' + protoCls, String(e.proto || '').toUpperCase())]);

				var srcAddr = e.src_ip + (e.src_port != null ? (':' + e.src_port) : '');
				var srcTd = add(el('td', 'mf-cm-src'), [
					el('strong', 'mf-cm-dev', e.device_name || e.src_ip),
					el('span', 'mf-cm-addr', srcAddr)
				]);

				var dstAddr = e.dst_ip + (e.dst_port != null ? (':' + e.dst_port) : '');
				var dstChildren = [el('span', 'mf-cm-addr-main', dstAddr)];
				if (e.service)
					dstChildren.push(el('span', 'mf-svc-tag', e.service));
				var dstTd = add(el('td', 'mf-cm-dst'), dstChildren);

				var st = formatStateLabel(e);
				var stateTd = add(el('td'), [el('span', 'mf-badge-sm ' + st.cls, st.text)]);

				var timeoutTd = el('td', 'is-right mf-cm-mono', e.timeout + 's');
				var bytesTd = el('td', 'is-right mf-cm-mono', e.bytes > 0 ? core.bytes(e.bytes) : '—');

				add(tr, [protoTd, srcTd, dstTd, stateTd, timeoutTd, bytesTd]);
				return tr;
			});
			tbody.replaceChildren.apply(tbody, rows);
		}

		var statusNote = paused ? '已暂停自动刷新' : '每 3 秒自动刷新';
		var countNote = data.matched > entries.length
			? ('匹配 ' + data.matched + ' 条，显示前 ' + entries.length + ' 条')
			: ('共显示 ' + entries.length + ' 条匹配连接');
		setText(footerNote, statusNote + ' · ' + countNote);
	}

	async function fetchData() {
		if (!isOpen || loading)
			return;
		loading = true;
		refreshBtn.classList.add('is-spinning');
		clearTimeout(timer);
		try {
			var res = await api.connections({
				ip: state.ip,
				proto: state.proto === 'all' ? '' : state.proto,
				state: state.status === 'all' ? '' : state.status,
				q: state.q,
				limit: 200
			});
			if (isOpen && res && res.summary)
				renderData(res);
		} catch (e) {
			if (isOpen)
				setText(footerNote, '读取连接失败：' + (e.message || e));
		} finally {
			loading = false;
			refreshBtn.classList.remove('is-spinning');
			if (isOpen && !paused)
				timer = setTimeout(fetchData, 3000);
		}
	}

	function open(initialIp) {
		state.ip = initialIp || '';
		state.proto = 'all';
		state.status = 'all';
		state.q = '';
		searchInput.value = '';
		paused = false;
		updatePauseBtn();
		updateFilterButtons();
		isOpen = true;
		backdrop.style.display = 'flex';
		requestAnimationFrame(function() {
			backdrop.classList.add('is-open');
		});
		fetchData();
	}

	function close() {
		if (!isOpen)
			return;
		isOpen = false;
		clearTimeout(timer);
		backdrop.classList.remove('is-open');
		setTimeout(function() {
			if (!isOpen)
				backdrop.style.display = 'none';
		}, 180);
	}

	return {
		open: open,
		close: close,
		isOpen: function() { return isOpen; }
	};
}

/* ============================================================================
 * 2. Device Detail Right Slide-Over Drawer (ASUS + Ruijie + Sunflower)
 * ============================================================================ */
function createDeviceDrawer(hostRoot, api, helpers, callbacks) {
	var isOpen = false;
	var currentMac = null;
	var currentData = null;
	var editOpen = false;
	var selectedIcon = 'auto';
	var saving = false;
	var staticOpen = false;
	var staticLoading = false;
	var staticSaving = false;
	var staticInfo = null;
	var chartMode = 'realtime'; // 'realtime' | 'daily'
	var lastDailySig = null;

	var backdrop = el('div', 'mf-overlay-backdrop mf-drawer-backdrop');
	backdrop.style.display = 'none';
	var drawer = el('aside', 'mf-drawer');
	drawer.setAttribute('role', 'dialog');
	drawer.setAttribute('aria-modal', 'true');
	drawer.setAttribute('aria-label', '终端详情');

	// Top bar
	var closeBtn = el('button', 'mf-icon-btn');
	closeBtn.type = 'button';
	closeBtn.setAttribute('aria-label', '关闭');
	closeBtn.appendChild(helpers.icon('close', 'mf-ico'));
	var topBar = add(el('div', 'mf-drawer-top'), [
		el('h3', '', '终端详情'),
		closeBtn
	]);

	// Scrollable body
	var body = el('div', 'mf-drawer-body');

	// Identity block
	var bigIconBox = el('div', 'mf-dr-big-ico');
	var nameEl = el('div', 'mf-dr-name', '—');
	var editBtn = el('button', 'mf-icon-btn mf-dr-edit-btn');
	editBtn.type = 'button';
	editBtn.title = '编辑名称、接入方式与图标';
	editBtn.setAttribute('aria-label', '编辑名称、接入方式与图标');
	editBtn.appendChild(helpers.icon('edit', 'mf-ico'));
	var statusBadge = el('span', 'mf-badge-sm ok', '活跃在线');

	var accessBadge = el('span', 'mf-badge-sm info', '');
	var durationBadge = el('span', 'mf-pill-muted', '');

	var ipChipText = el('span', '', '—');
	var ipChip = add(el('button', 'mf-copy-chip'), [
		el('span', 'mf-copy-k', 'IPv4'),
		ipChipText,
		helpers.icon('copy', 'mf-copy-ico'),
		el('span', 'mf-copy-done', '已复制')
	]);
	ipChip.type = 'button';
	ipChip.onclick = function() {
		if (currentData && currentData.client.ip)
			copyText(currentData.client.ip, ipChip);
	};

	var macChipText = el('span', '', '—');
	var macChip = add(el('button', 'mf-copy-chip'), [
		el('span', 'mf-copy-k', 'MAC'),
		macChipText,
		helpers.icon('copy', 'mf-copy-ico'),
		el('span', 'mf-copy-done', '已复制')
	]);
	macChip.type = 'button';
	macChip.onclick = function() {
		if (currentData && currentData.client.mac)
			copyText(currentData.client.mac, macChip);
	};

	var identityBlock = add(el('div', 'mf-dr-identity'), [
		add(el('div', 'mf-dr-id-row'), [
			bigIconBox,
			add(el('div', 'mf-dr-id-main'), [
				add(el('div', 'mf-dr-name-row'), [nameEl, editBtn, statusBadge]),
				add(el('div', 'mf-dr-sub-row'), [accessBadge, durationBadge])
			])
		]),
		add(el('div', 'mf-dr-copy-row'), [ipChip, macChip])
	]);

	// Inline Edit Name & Icon Panel
	var editNameInput = el('input', 'mf-dr-input');
	editNameInput.type = 'text';
	editNameInput.maxLength = 48;
	editNameInput.placeholder = '输入自定义名称（留空恢复默认）';

	var iconGrid = el('div', 'mf-icon-picker');
	var iconPickerBtns = {};
	ICON_CHOICES.forEach(function(choice) {
		var b = el('button', 'mf-icon-opt');
		b.type = 'button';
		var icKey = choice.key === 'auto' ? 'sparkles' : choice.key;
		add(b, [
			helpers.icon(icKey, 'mf-icon-opt-svg'),
			el('span', '', choice.label)
		]);
		b.onclick = function() {
			selectedIcon = choice.key;
			updateIconPickerSelection();
		};
		iconPickerBtns[choice.key] = b;
		iconGrid.appendChild(b);
	});

	var editAccessSelect = el('select', 'mf-dr-select');
	[
		['auto', '自动识别（默认）'],
		['wired', '有线'],
		['wifi', 'Wi-Fi（无线 AP / Mesh）'],
		['2.4g', 'Wi-Fi · 2.4 GHz'],
		['5g', 'Wi-Fi · 5 GHz']
	].forEach(function(pair) {
		var opt = el('option', '', pair[1]);
		opt.value = pair[0];
		editAccessSelect.appendChild(opt);
	});

	var editErrorEl = el('div', 'mf-dr-edit-err', '');
	editErrorEl.style.display = 'none';

	var cancelEditBtn = el('button', 'mf-btn mf-btn-sm', '取消');
	cancelEditBtn.type = 'button';
	cancelEditBtn.onclick = function() {
		toggleEdit(false);
	};

	var saveEditBtn = el('button', 'mf-btn mf-btn-sm mf-primary', '保存');
	saveEditBtn.type = 'button';
	saveEditBtn.onclick = saveDeviceCustomization;

	var editPanel = add(el('div', 'mf-dr-edit-panel'), [
		el('div', 'mf-dr-edit-label', '设备名称'),
		editNameInput,
		el('div', 'mf-dr-edit-label', '接入方式'),
		editAccessSelect,
		el('div', 'mf-dr-edit-label', '设备图标'),
		iconGrid,
		editErrorEl,
		add(el('div', 'mf-dr-edit-actions'), [cancelEditBtn, saveEditBtn])
	]);
	editPanel.style.display = 'none';

	editBtn.onclick = function() {
		toggleEdit(!editOpen);
	};

	// Section 1: Real-time traffic & 7-day history toggle
	var drDownVal = el('strong', 'mf-down', '—');
	var drUpVal = el('strong', 'mf-up', '—');
	var drRateBar = add(el('div', 'mf-dr-rate-bar'), [
		add(el('div', 'mf-dr-rate-item'), [el('span', 'mf-note', '↓ 当前下载'), drDownVal]),
		add(el('div', 'mf-dr-rate-item'), [el('span', 'mf-note', '↑ 当前上传'), drUpVal])
	]);
	var drChartWrap = el('div', 'mf-dr-chart-wrap');
	var drTotLabel1 = el('span', 'mf-note', '本月下载');
	var drTotLabel2 = el('span', 'mf-note', '本月上传');
	var drTotLabel3 = el('span', 'mf-note', '本月总计');
	var drTotDown = el('strong', '', '—');
	var drTotUp = el('strong', '', '—');
	var drTotAll = el('strong', '', '—');

	var tabRtBtn = el('button', 'mf-seg-btn is-active', '实时趋势');
	tabRtBtn.type = 'button';
	tabRtBtn.onclick = function() {
		chartMode = 'realtime';
		if (currentData) renderTrafficCard(currentData);
	};
	var tab7dBtn = el('button', 'mf-seg-btn', '近 7 天');
	tab7dBtn.type = 'button';
	tab7dBtn.onclick = function() {
		chartMode = 'daily';
		if (currentData) renderTrafficCard(currentData);
	};
	var trafficHead = add(el('div', 'mf-dr-sec-head'), [
		el('div', 'mf-dr-sec-title', '流量与统计'),
		add(el('div', 'mf-seg mf-seg-xs'), [tabRtBtn, tab7dBtn])
	]);

	var trafficSection = add(el('div', 'mf-dr-section'), [
		trafficHead,
		add(el('div', 'mf-dr-traffic-card'), [
			drRateBar,
			drChartWrap,
			add(el('div', 'mf-dr-totals'), [
				add(el('div', 'mf-dr-tot-col'), [drTotLabel1, drTotDown]),
				add(el('div', 'mf-dr-tot-col'), [drTotLabel2, drTotUp]),
				add(el('div', 'mf-dr-tot-col'), [drTotLabel3, drTotAll])
			])
		])
	]);

	// Section 2: Wireless / Connection Quality Grid (2x2 for Wi-Fi, 2x1 for Wired)
	var qualityTitle = el('div', 'mf-dr-sec-title', '连接质量');
	var qualityGrid = el('div', 'mf-dr-qgrid');
	var qualitySection = add(el('div', 'mf-dr-section'), [qualityTitle, qualityGrid]);

	// Section 3: Network info
	var ipv6Val = el('strong', 'mf-dr-kv-val', '—');
	var ipv6Row = add(el('div', 'mf-dr-kv'), [el('span', 'mf-note', 'IPv6 地址'), ipv6Val]);
	ipv6Row.onclick = function() {
		if (currentData && currentData.client.ipv6)
			copyText(currentData.client.ipv6, ipv6Row);
	};

	var allocVal = el('strong', 'mf-dr-kv-val', '—');
	var allocRow = add(el('div', 'mf-dr-kv'), [el('span', 'mf-note', '分配方式'), allocVal]);

	var origHostVal = el('strong', 'mf-dr-kv-val', '—');
	var origHostRow = add(el('div', 'mf-dr-kv'), [el('span', 'mf-note', '原始主机名'), origHostVal]);

	var netSection = add(el('div', 'mf-dr-section'), [
		el('div', 'mf-dr-sec-title', '网络信息'),
		add(el('div', 'mf-dr-kv-list'), [ipv6Row, allocRow, origHostRow])
	]);

	// Inline Static IP (& optional device-gateway) Assignment Panel
	var staticStatusBadge = el('span', 'mf-badge-sm muted', '动态分配');
	var staticExtLink = el('a', 'mf-dr-static-link', 'DHCP 设置 ›');
	staticExtLink.href = api.dhcpUrl || '/cgi-bin/luci/admin/network/dhcp';

	var staticHead = add(el('div', 'mf-dr-static-head'), [
		add(el('div', 'mf-dr-static-title'), [
			el('span', 'mf-dr-sec-title', '静态 IP 分配'),
			staticStatusBadge
		]),
		staticExtLink
	]);

	var staticLoadingEl = el('div', 'mf-note mf-dr-static-loading', '正在读取静态 IP 配置…');
	staticLoadingEl.style.display = 'none';

	var staticIpInput = el('input', 'mf-dr-input');
	staticIpInput.type = 'text';
	staticIpInput.inputMode = 'decimal';
	staticIpInput.placeholder = '例如 192.168.1.100';

	var staticNameInput = el('input', 'mf-dr-input');
	staticNameInput.type = 'text';
	staticNameInput.maxLength = 48;
	staticNameInput.placeholder = '可选，留空不修改';

	var staticGwSelect = el('select', 'mf-dr-select');
	var staticGwRow = add(el('div', 'mf-dr-field'), [
		el('label', 'mf-dr-edit-label', '指定网关'),
		staticGwSelect
	]);
	staticGwRow.style.display = 'none';

	var staticDnsSelect = el('select', 'mf-dr-select');
	[
		['inherit', '跟随默认'],
		['ali', '阿里 DNS (223.5.5.5 / 223.6.6.6)'],
		['tencent', '腾讯 DNS (119.29.29.29)'],
		['114', '114 DNS (114.114.114.114)'],
		['custom', '自定义 DNS']
	].forEach(function(pair) {
		var opt = el('option', '', pair[1]);
		opt.value = pair[0];
		staticDnsSelect.appendChild(opt);
	});
	var staticDnsRow = add(el('div', 'mf-dr-field'), [
		el('label', 'mf-dr-edit-label', '自定义 DNS'),
		staticDnsSelect
	]);
	staticDnsRow.style.display = 'none';

	var staticDnsInput = el('input', 'mf-dr-input');
	staticDnsInput.type = 'text';
	staticDnsInput.placeholder = '多个地址用空格或逗号分隔，如 223.5.5.5, 119.29.29.29';
	var staticDnsCustomRow = add(el('div', 'mf-dr-field'), [
		el('label', 'mf-dr-edit-label', 'DNS 服务器地址'),
		staticDnsInput
	]);
	staticDnsCustomRow.style.display = 'none';

	staticDnsSelect.onchange = function() {
		staticDnsCustomRow.style.display = (staticDnsSelect.value === 'custom') ? '' : 'none';
	};

	var staticFormBody = add(el('div', 'mf-dr-static-form'), [
		add(el('div', 'mf-dr-field'), [
			el('label', 'mf-dr-edit-label', '静态 IPv4 地址'),
			staticIpInput
		]),
		add(el('div', 'mf-dr-field'), [
			el('label', 'mf-dr-edit-label', '主机名（可选）'),
			staticNameInput
		]),
		staticGwRow,
		staticDnsRow,
		staticDnsCustomRow
	]);

	var staticMsgEl = el('div', 'mf-dr-static-msg', '');
	staticMsgEl.style.display = 'none';

	var unbindStaticBtn = el('button', 'mf-btn mf-btn-sm mf-btn-danger-soft', '取消静态绑定');
	unbindStaticBtn.type = 'button';
	unbindStaticBtn.style.display = 'none';
	unbindStaticBtn.onclick = function() {
		saveStaticIp('delete');
	};

	var closeStaticBtn = el('button', 'mf-btn mf-btn-sm', '收起');
	closeStaticBtn.type = 'button';
	closeStaticBtn.onclick = function() {
		toggleStaticPanel(false);
	};

	var saveStaticBtn = el('button', 'mf-btn mf-btn-sm mf-primary', '保存并生效');
	saveStaticBtn.type = 'button';
	saveStaticBtn.onclick = function() {
		saveStaticIp('save');
	};

	var staticActions = add(el('div', 'mf-dr-static-actions'), [
		unbindStaticBtn,
		add(el('div', 'mf-dr-static-actions-right'), [closeStaticBtn, saveStaticBtn])
	]);

	var staticIpPanel = add(el('div', 'mf-dr-edit-panel mf-dr-static-panel'), [
		staticHead,
		staticLoadingEl,
		staticFormBody,
		staticMsgEl,
		staticActions
	]);
	staticIpPanel.style.display = 'none';

	add(body, [identityBlock, editPanel, trafficSection, qualitySection, netSection, staticIpPanel]);

	// Sticky Footer
	var viewConnsText = el('span', '', '查看该设备连接');
	var viewConnsBtn = add(el('button', 'mf-btn mf-primary mf-dr-foot-btn'), [
		helpers.icon('link', 'mf-btn-ico'),
		viewConnsText
	]);
	viewConnsBtn.type = 'button';
	viewConnsBtn.onclick = function() {
		if (!currentData)
			return;
		var target = currentData.client.mac || currentData.client.ip;
		close();
		if (callbacks && callbacks.onViewConnections)
			callbacks.onViewConnections(target);
	};

	var staticIpBtn = add(el('button', 'mf-btn mf-dr-foot-btn'), [
		helpers.icon('settings', 'mf-btn-ico'),
		el('span', '', '静态 IP 分配')
	]);
	staticIpBtn.type = 'button';
	staticIpBtn.onclick = function() {
		if (api.staticIpGet && api.staticIpSave) {
			toggleStaticPanel(!staticOpen);
		} else {
			location.href = api.dhcpUrl || '/cgi-bin/luci/admin/network/dhcp';
		}
	};

	var footer = add(el('div', 'mf-drawer-foot'), [viewConnsBtn, staticIpBtn]);

	add(drawer, [topBar, body, footer]);
	backdrop.appendChild(drawer);
	hostRoot.appendChild(backdrop);

	closeBtn.onclick = close;
	backdrop.onclick = function(ev) {
		if (ev.target === backdrop)
			close();
	};

	function updateIconPickerSelection() {
		Object.keys(iconPickerBtns).forEach(function(k) {
			iconPickerBtns[k].classList.toggle('is-active', selectedIcon === k);
		});
	}

	function toggleEdit(show) {
		editOpen = !!show;
		if (editOpen && staticOpen)
			toggleStaticPanel(false);
		editPanel.style.display = editOpen ? '' : 'none';
		editBtn.classList.toggle('is-active', editOpen);
		editErrorEl.style.display = 'none';
		if (editOpen && currentData) {
			var c = currentData.client;
			editNameInput.value = c.custom_name || '';
			editNameInput.placeholder = '输入名称（留空恢复：' + (c.hostname || c.mac) + '）';
			editAccessSelect.value = c.custom_access || 'auto';
			selectedIcon = c.icon || 'auto';
			updateIconPickerSelection();
			setTimeout(function() { editNameInput.focus(); }, 50);
		}
	}

	function showStaticMsg(text, kind) {
		if (!text) {
			staticMsgEl.style.display = 'none';
			return;
		}
		staticMsgEl.className = 'mf-dr-static-msg ' + (kind || 'err');
		setText(staticMsgEl, text);
		staticMsgEl.style.display = '';
	}

	function looksLikeIpv4(s) {
		return typeof s === 'string' && /^(\d{1,3}\.){3}\d{1,3}$/.test(s.trim());
	}

	function looksLikeMac(s) {
		return typeof s === 'string' && /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/i.test(s.trim());
	}

	function applyStaticInfo(info) {
		staticInfo = info;
		var isDg = info && info.mode === 'device-gateway';
		var b = (info && info.binding) || {};
		var c = (currentData && currentData.client) || {};

		staticStatusBadge.className = 'mf-badge-sm ' + (b.bound ? 'ok' : 'muted');
		setText(staticStatusBadge, b.bound ? '已绑定' : '动态分配');

		if (isDg) {
			staticExtLink.href = api.deviceGatewayUrl || '/cgi-bin/luci/admin/network/device-gateway';
			setText(staticExtLink, '指定网关 ›');
		} else {
			staticExtLink.href = api.dhcpUrl || '/cgi-bin/luci/admin/network/dhcp';
			setText(staticExtLink, 'DHCP 设置 ›');
		}

		var defaultIp = b.ip || (looksLikeIpv4(c.ip) ? c.ip : '');
		staticIpInput.value = defaultIp;
		if (info && info.lan_ip) {
			var prefix = info.lan_ip.split('.').slice(0, 3).join('.');
			staticIpInput.placeholder = '例如 ' + prefix + '.100';
		}

		var defaultName = b.name || (c.name && !looksLikeMac(c.name) ? c.name : '') || (c.hostname && !looksLikeMac(c.hostname) ? c.hostname : '');
		staticNameInput.value = defaultName;

		if (isDg) {
			staticGwRow.style.display = '';
			staticDnsRow.style.display = '';
			var gwOpts = [el('option', '', '跟随主路由（不指定）')];
			gwOpts[0].value = 'inherit';
			(info.presets || []).forEach(function(p) {
				var o = el('option', '', p.label + ' (' + p.address + ')');
				o.value = p.id;
				gwOpts.push(o);
			});
			staticGwSelect.replaceChildren.apply(staticGwSelect, gwOpts);
			var targetGw = b.gateway_mode || 'inherit';
			staticGwSelect.value = targetGw;
			if (staticGwSelect.value !== targetGw)
				staticGwSelect.value = 'inherit';

			var targetDns = b.dns_mode || 'inherit';
			staticDnsSelect.value = targetDns;
			if (staticDnsSelect.value !== targetDns)
				staticDnsSelect.value = 'inherit';
			staticDnsInput.value = b.dns || '';
			staticDnsCustomRow.style.display = (staticDnsSelect.value === 'custom') ? '' : 'none';
		} else {
			staticGwRow.style.display = 'none';
			staticDnsRow.style.display = 'none';
			staticDnsCustomRow.style.display = 'none';
		}

		unbindStaticBtn.style.display = b.bound ? '' : 'none';
		if (isDg && info.dg_enabled === false) {
			showStaticMsg('「指定网关」插件当前处于全局停用状态，保存前请先前往指定网关页面启用。', 'warn');
		}
	}

	async function loadStaticIpInfo() {
		if (!currentData || staticLoading)
			return;
		var targetMac = currentData.client.mac;
		staticLoading = true;
		staticLoadingEl.style.display = '';
		staticFormBody.style.display = 'none';
		staticActions.style.display = 'none';
		showStaticMsg('');
		try {
			var info = await api.staticIpGet(targetMac);
			if (!staticOpen || !currentData || currentData.client.mac !== targetMac)
				return;
			if (!info || !info.ok)
				throw Error((info && info.error) || '读取静态 IP 配置失败');
			applyStaticInfo(info);
			staticLoadingEl.style.display = 'none';
			staticFormBody.style.display = '';
			staticActions.style.display = '';
			setTimeout(function() {
				if (staticOpen)
					staticIpPanel.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
			}, 40);
		} catch (e) {
			staticLoadingEl.style.display = 'none';
			staticFormBody.style.display = 'none';
			staticActions.style.display = 'none';
			showStaticMsg('读取失败：' + (e.message || e), 'err');
		} finally {
			staticLoading = false;
		}
	}

	function toggleStaticPanel(show) {
		staticOpen = !!show;
		if (staticOpen && editOpen)
			toggleEdit(false);
		staticIpPanel.style.display = staticOpen ? '' : 'none';
		staticIpBtn.classList.toggle('is-active', staticOpen);
		showStaticMsg('');
		if (staticOpen)
			loadStaticIpInfo();
	}

	async function saveStaticIp(action) {
		if (!currentData || staticSaving)
			return;
		var isDelete = action === 'delete';
		var ipVal = staticIpInput.value.trim();
		if (!isDelete && !looksLikeIpv4(ipVal)) {
			showStaticMsg('请输入有效的 IPv4 地址，例如 192.168.1.100', 'err');
			staticIpInput.focus();
			return;
		}
		var isDg = staticInfo && staticInfo.mode === 'device-gateway';
		var dnsMode = isDg ? staticDnsSelect.value : 'inherit';
		var dnsVal = (isDg && dnsMode === 'custom') ? staticDnsInput.value.trim() : '';
		if (!isDelete && isDg && dnsMode === 'custom' && !dnsVal) {
			showStaticMsg('自定义 DNS 不能为空，请填写至少一个 IPv4 地址', 'err');
			staticDnsInput.focus();
			return;
		}

		staticSaving = true;
		saveStaticBtn.disabled = true;
		unbindStaticBtn.disabled = true;
		closeStaticBtn.disabled = true;
		saveStaticBtn.textContent = isDelete ? '保存并生效' : '应用中…';
		unbindStaticBtn.textContent = isDelete ? '解绑中…' : '取消静态绑定';
		showStaticMsg('');
		try {
			var res = await api.staticIpSave({
				mac: currentData.client.mac,
				action: isDelete ? 'delete' : 'save',
				ip: ipVal,
				name: staticNameInput.value.trim(),
				gateway_mode: isDg ? staticGwSelect.value : 'inherit',
				dns_mode: dnsMode,
				dns: dnsVal
			});
			if (!res || !res.ok)
				throw Error((res && res.error) || '保存失败');
			var fresh = await api.staticIpGet(currentData.client.mac);
			if (fresh && fresh.ok)
				applyStaticInfo(fresh);
			showStaticMsg(res.message || (isDelete ? '已取消静态绑定' : '静态 IP 配置已生效'), 'ok');
			if (callbacks && callbacks.onSaved)
				callbacks.onSaved();
		} catch (e) {
			showStaticMsg((isDelete ? '解绑失败：' : '保存失败：') + (e.message || e), 'err');
		} finally {
			staticSaving = false;
			saveStaticBtn.disabled = false;
			unbindStaticBtn.disabled = false;
			closeStaticBtn.disabled = false;
			saveStaticBtn.textContent = '保存并生效';
			unbindStaticBtn.textContent = '取消静态绑定';
		}
	}

	[staticIpInput, staticNameInput, staticDnsInput].forEach(function(inp) {
		inp.addEventListener('keydown', function(ev) {
			if (ev.key === 'Enter') {
				ev.preventDefault();
				saveStaticIp('save');
			}
		});
	});

	async function saveDeviceCustomization() {
		if (!currentData || saving)
			return;
		saving = true;
		saveEditBtn.disabled = true;
		saveEditBtn.textContent = '保存中…';
		editErrorEl.style.display = 'none';
		try {
			var res = await api.deviceSave(
				currentData.client.mac,
				editNameInput.value.trim(),
				selectedIcon,
				editAccessSelect.value
			);
			if (!res || !res.ok)
				throw Error((res && res.error) || '保存失败');
			toggleEdit(false);
			if (callbacks && callbacks.onSaved)
				callbacks.onSaved();
		} catch (e) {
			setText(editErrorEl, '保存失败：' + (e.message || e));
			editErrorEl.style.display = '';
		} finally {
			saving = false;
			saveEditBtn.disabled = false;
			saveEditBtn.textContent = '保存';
		}
	}

	editNameInput.addEventListener('keydown', function(ev) {
		if (ev.key === 'Enter') {
			ev.preventDefault();
			saveDeviceCustomization();
		}
	});

	function makeQualityTile(label, mainNodes, subText, clickableFn) {
		var tile = el('div', 'mf-dr-qtile' + (clickableFn ? ' is-clickable' : ''));
		var mainWrap = add(el('div', 'mf-dr-qmain'), mainNodes);
		add(tile, [
			el('div', 'mf-dr-qlabel', label),
			mainWrap,
			el('div', 'mf-dr-qsub', subText || '')
		]);
		if (clickableFn)
			tile.onclick = clickableFn;
		return tile;
	}

	function renderTrafficCard(item) {
		tabRtBtn.classList.toggle('is-active', chartMode === 'realtime');
		tab7dBtn.classList.toggle('is-active', chartMode === 'daily');

		setText(drDownVal, core.rate(item.rx));
		setText(drUpVal, core.rate(item.tx));

		if (chartMode === 'daily') {
			drRateBar.style.display = 'none';
			var dates = item.dailyDates || [];
			var series = item.dailySeries || [];
			var sig = (item.client && item.client.mac ? item.client.mac : '') + '|' + JSON.stringify(dates) + '|' + JSON.stringify(series);
			if (lastDailySig !== sig) {
				lastDailySig = sig;
				drChartWrap.replaceChildren(createDailyBarChart(dates, series));
			}
			var sumRx = 0, sumTx = 0;
			series.forEach(function(p) {
				sumRx += (p[0] || 0);
				sumTx += (p[1] || 0);
			});
			setText(drTotLabel1, '7 天下载');
			setText(drTotLabel2, '7 天上传');
			setText(drTotLabel3, '7 天总计');
			setText(drTotDown, core.bytes(sumRx));
			setText(drTotUp, core.bytes(sumTx));
			setText(drTotAll, core.bytes(sumRx + sumTx));
		} else {
			lastDailySig = null;
			drRateBar.style.display = '';
			drChartWrap.replaceChildren(createMiniAreaChart(item.history));
			var pLabel = item.periodLabel || '本月';
			setText(drTotLabel1, pLabel + '下载');
			setText(drTotLabel2, pLabel + '上传');
			setText(drTotLabel3, pLabel + '总计');
			setText(drTotDown, item.t ? core.bytes(item.t.rx) : '—');
			setText(drTotUp, item.t ? core.bytes(item.t.tx) : '—');
			setText(drTotAll, item.t ? core.bytes(item.t.rx + item.t.tx) : '—');
		}
	}

	function render(item) {
		currentData = item;
		var c = item.client;
		var icKey = c.icon || helpers.guessIcon(c.name);
		bigIconBox.replaceChildren(helpers.icon(icKey, 'mf-dr-big-svg'));

		setText(nameEl, c.name);
		var isOffline = c.online === false || c.state === 'OFFLINE';
		var isReachable = !isOffline && (c.state === 'REACHABLE' || c.state === 'DELAY' || c.state === 'PROBE');
		statusBadge.className = 'mf-badge-sm ' + (isOffline ? 'muted' : (isReachable ? 'ok' : 'muted'));
		setText(statusBadge, isOffline ? '● 已离线' : (isReachable ? '● 活跃在线' : '● 休眠待机'));

		var w = c.wireless;
		if (isOffline) {
			accessBadge.className = 'mf-badge-sm muted';
			var lastAcc = (c.access && c.access !== '历史记录') ? c.access.replace(/^Wi-Fi\s*·\s*/i, 'Wi-Fi ') : '离线终端';
			setText(accessBadge, lastAcc);
			durationBadge.style.display = '';
			setText(durationBadge, '最后在线：' + formatLastSeenText(c.last_seen, item.nowSec));
		} else if (w) {
			accessBadge.className = 'mf-badge-sm info';
			var genLabel = w.wifi_gen ? (w.wifi_gen + ' · ') : 'Wi-Fi · ';
			setText(accessBadge, genLabel + w.band);
			if (w.connected_time != null) {
				durationBadge.style.display = '';
				setText(durationBadge, '已连接 ' + formatDuration(w.connected_time));
			} else {
				durationBadge.style.display = 'none';
			}
		} else if (c.custom_access && c.custom_access !== 'wired') {
			accessBadge.className = 'mf-badge-sm info';
			var custAccLabel = c.custom_access === '5g'
				? 'Wi-Fi · 5 GHz'
				: (c.custom_access === '2.4g' ? 'Wi-Fi · 2.4 GHz' : 'Wi-Fi 接入');
			setText(accessBadge, custAccLabel);
			durationBadge.style.display = 'none';
		} else {
			accessBadge.className = 'mf-badge-sm muted';
			setText(accessBadge, '有线接入');
			durationBadge.style.display = 'none';
		}

		setText(ipChipText, c.ip || '—');
		setText(macChipText, c.mac || '—');

		// Traffic & 7-day history
		renderTrafficCard(item);

		// Quality 2x2 grid
		var connsCount = c.conns != null ? c.conns : 0;
		var dhcpSub = c.dhcp_expires != null
			? ('DHCP 剩余 ' + formatDuration(c.dhcp_expires))
			: (c.dhcp_static ? '已配置静态绑定' : '无 DHCP 租约');
		var openConnsFn = function() {
			var target = c.mac || c.ip;
			close();
			if (callbacks && callbacks.onViewConnections)
				callbacks.onViewConnections(target);
		};

		var tiles = [];
		if (isOffline) {
			setText(qualityTitle, '离线状态');
			tiles.push(makeQualityTile('最后在线', [
				el('strong', 'mf-dr-qval', formatLastSeenText(c.last_seen, item.nowSec))
			], '上次接入：' + (c.access || '历史记录')));
			tiles.push(makeQualityTile('DHCP 状态', [
				el('strong', 'mf-dr-qval', c.dhcp_static ? '静态绑定' : (c.dhcp_expires != null ? '租约有效' : '无活跃租约'))
			], dhcpSub));
		} else if (w) {
			setText(qualityTitle, '无线连接质量');
			var sq = signalQuality(w.signal);
			tiles.push(makeQualityTile('信号强度', [
				createSignalBarsSvg(sq.bars, sq.cls),
				el('strong', 'mf-dr-qval', w.signal != null ? (w.signal + ' dBm') : '—'),
				el('span', 'mf-badge-sm ' + sq.cls, sq.text)
			], w.noise != null ? ('底噪 ' + w.noise + ' dBm') : '无线信号强度'));

			var specMain = w.wifi_gen || ('Wi-Fi ' + w.band);
			var specSubParts = [];
			if (w.mhz) specSubParts.push(w.mhz + ' MHz');
			if (w.nss) specSubParts.push(w.nss + '×' + w.nss + ' MIMO');
			if (!specSubParts.length) specSubParts.push(w.band);
			tiles.push(makeQualityTile('无线规格', [
				el('strong', 'mf-dr-qval', specMain)
			], specSubParts.join(' · ')));

			var rxStr = w.rx_rate != null ? ('↓ ' + Math.round(w.rx_rate) + ' Mbps') : '—';
			var txStr = w.tx_rate != null ? ('↑ ' + Math.round(w.tx_rate) + ' Mbps · 物理协商') : '物理协商速率';
			tiles.push(makeQualityTile('物理协商速率', [
				el('strong', 'mf-dr-qval', rxStr)
			], txStr));

			tiles.push(makeQualityTile('活跃连接', [
				el('strong', 'mf-dr-qval', connsCount + ' 条'),
				el('span', 'mf-dr-qlink', '查看明细 ›')
			], dhcpSub, openConnsFn));
		} else {
			setText(qualityTitle, '连接状态');
			tiles.push(makeQualityTile('接入方式', [
				helpers.icon('wired', 'mf-ico'),
				el('strong', 'mf-dr-qval', '有线接入')
			], '接口 ' + (c.device || 'br-lan')));

			tiles.push(makeQualityTile('活跃连接', [
				el('strong', 'mf-dr-qval', connsCount + ' 条'),
				el('span', 'mf-dr-qlink', '查看明细 ›')
			], dhcpSub, openConnsFn));
		}
		qualityGrid.replaceChildren.apply(qualityGrid, tiles);

		// Network info
		if (c.ipv6) {
			ipv6Row.style.display = '';
			setText(ipv6Val, c.ipv6);
			ipv6Row.title = '点击复制 IPv6 地址';
		} else {
			ipv6Row.style.display = 'none';
		}
		setText(allocVal, c.dhcp_static ? 'DHCP 静态绑定' : (c.dhcp_expires != null ? 'DHCP 动态分配' : '静态地址 / 未知'));
		if (c.custom_name && c.hostname && c.hostname !== c.custom_name) {
			origHostRow.style.display = '';
			setText(origHostVal, c.hostname);
		} else {
			origHostRow.style.display = 'none';
		}

		setText(viewConnsText, '查看该设备连接 (' + connsCount + ')');
	}

	function open(item) {
		currentMac = item.client.mac;
		lastDailySig = null;
		staticInfo = null;
		toggleEdit(false);
		toggleStaticPanel(false);
		render(item);
		isOpen = true;
		backdrop.style.display = 'flex';
		requestAnimationFrame(function() {
			backdrop.classList.add('is-open');
		});
		if (callbacks && callbacks.onChange)
			callbacks.onChange(currentMac);
	}

	function sync(list) {
		if (!isOpen || !currentMac)
			return;
		var found = (list || []).find(function(d) { return d.client.mac === currentMac; });
		if (found)
			render(found);
	}

	function close() {
		if (!isOpen)
			return;
		isOpen = false;
		currentMac = null;
		staticInfo = null;
		toggleEdit(false);
		toggleStaticPanel(false);
		backdrop.classList.remove('is-open');
		setTimeout(function() {
			if (!isOpen)
				backdrop.style.display = 'none';
		}, 200);
		if (callbacks && callbacks.onChange)
			callbacks.onChange(null);
	}

	return {
		open: open,
		sync: sync,
		close: close,
		isOpen: function() { return isOpen; },
		currentMac: function() { return currentMac; }
	};
}

return baseclass.extend({
	EXTRA_ICONS: EXTRA_ICONS,
	createConnectionsModal: createConnectionsModal,
	createDeviceDrawer: createDeviceDrawer
});
