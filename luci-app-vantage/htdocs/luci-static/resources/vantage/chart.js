'use strict';
'require baseclass';
'require dom';
'require vantage.fmt as fmt';
'require vantage.series as series';
'require vantage.kit as kit';

/* Throughput small-multiples chart: shared time axis (built once per span and
   fitted on layout/unfold/font load), SVG curves and interactive crosshair. */

var sampleMs = kit.sampleMs;
var WINDOW_MS = kit.WINDOW_MS;
var icon = kit.icon;
var svgRoot = kit.svgRoot;
var svgPath = kit.svgPath;
var fadeFill = kit.fadeFill;
var dirKey = kit.dirKey;
var dirArrow = kit.dirArrow;
var pos = kit.pos;
var txt = kit.txt;
var lineKey = kit.lineKey;
var gapMs = kit.gapMs;
var rateUnit = kit.rateUnit;
var bitsLabel = kit.bitsLabel;
var spanAgo = kit.spanAgo;
var spanShort = kit.spanShort;
var rateFinite = kit.rateFinite;
var lineBad = kit.lineBad;
var explainUnreliable = kit.explainUnreliable;
var shortUnreliable = kit.shortUnreliable;

var METHODS = {
	/* ------------------------------------------------------------ chart */

	buildChart: function() {
		var self = this, el = this.el;
		el.chartSub = E('span', { 'class': 'vt-chart-sub vt-tn' });
		el.chartRows = E('div', { 'class': 'vt-mults' });
		el.chartCursor = E('div', { 'class': 'vt-cursor', 'hidden': 'hidden' });
		el.chartTip = E('div', { 'class': 'vt-tip', 'hidden': 'hidden' });
		el.chartOver = E('div', { 'class': 'vt-mult-over', 'aria-hidden': 'true' }, [ el.chartCursor, el.chartTip ]);
		el.chartX = E('div', { 'class': 'vt-mult-x', 'aria-hidden': 'true' });
		var plot = E('div', { 'class': 'vt-mult-wrap', 'tabindex': '0', 'role': 'group',
			'aria-label': _('Throughput per link; arrow keys read the values over time') }, [ el.chartRows, el.chartOver, el.chartX ]);
		plot.addEventListener('pointermove', function(ev) { self.chartPointer(ev); });
		plot.addEventListener('pointerleave', function() { if (!self.ui.hover || self.ui.hover.t == null) self.chartHide(); });
		plot.addEventListener('keydown', function(ev) { self.chartKey(ev); });
		plot.addEventListener('blur', function() { self.chartHide(); });
		el.plot = plot;
		el.chartLive = E('p', { 'class': 'vt-sr', 'aria-live': 'polite' });
		return this.foldable('chart', E('section', { 'class': 'vt-tile vt-chart', 'aria-label': _('Throughput', 'vantage') }, [
			E('header', { 'class': 'vt-tile-head' }, [
				E('h3', { 'class': 'vt-tile-title' }, [ icon('pulse'), E('span', {}, [ _('Throughput', 'vantage') ]), el.chartSub ]),
				E('div', { 'class': 'vt-tile-extra' }, [
					E('span', { 'class': 'vt-legend vt-dir-legend' }, [
						E('span', { 'class': 'vt-legend-item' }, [ dirKey('dn'), E('span', {}, [ _('Download', 'vantage') ]) ]),
						E('span', { 'class': 'vt-legend-item' }, [ dirKey('up'), E('span', {}, [ _('Upload', 'vantage') ]) ])
					]),
					this.foldButton('chart', _('Show or hide the throughput chart'))
				])
			]),
			plot,
			el.chartLive
		]));
	},

	/* one small multiple per link: the uplink, the other lines to the
	   internet, then each radio, each with
	   its own y scale (a busy uplink would flatten an idle radio), on a
	   shared time axis and crosshair. Download (towards the clients) and
	   upload each keep their direction's colour; how they share the plot
	   is the viewer's chart style (series.chartGeom). Columns of a
	   history point [ t, rx, tx ]: the uplink receives what clients
	   download, a radio sends it. */
	chartSeries: function() {
		var m = this.m, st = this.st || {};
		function upRow(line, main) {
			var key = line ? lineKey(line) : 'uplink';
			var r = line ? (main ? st.uplinkRate : st.extraRates && st.extraRates[key]) : null;
			var bad = lineBad(line, st, main), badDn = (bad && bad.rx) || null, badUp = (bad && bad.tx) || null;
			var liveDn = !badDn && !!(r && rateFinite(r.rx)), liveUp = !badUp && !!(r && rateFinite(r.tx));
			return {
				key: key,
				label: line ? _('Uplink %s').format(line.dev) : _('Uplink', 'vantage'),
				dn: 1, up: 2,
				live: liveDn || liveUp,
				liveDn: liveDn, liveUp: liveUp,
				badDn: badDn, badUp: badUp
			};
		}
		var list = [ upRow(m.uplink, true) ];
		this.extraLines().forEach(function(x) { list.push(upRow(x, false)); });
		m.radios.forEach(function(r) {
			var live = !!(st.radioRates && st.radioRates[r.id]);
			list.push({ key: r.id, label: _('%s radio').format(r.bandLabel), dn: 2, up: 1,
				live: live, liveDn: live, liveUp: live, badDn: null, badUp: null });
		});
		return list;
	},

	paintChart: function() {
		if (this.hiddenChart) return;
		var el = this.el, net = this.st.hist.net, W = 600, H = 100, now = Date.now(), style = this.chartStyle;
		var list = this.chartSeries();
		/* sample times follow the device's clock (model.sampleClock) and
		   can run ahead of the browser's: the axis ends at the newest one */
		list.forEach(function(s) { var h = net[s.key]; if (h && h.length) now = Math.max(now, h[h.length - 1][0]); });

		/* always the full five minutes: while history collects, the lines
		   start part way across and the minute labels stay where they are
		   (a span that grew with the history moved them every poll, #71) */
		var dm = series.domain(list.map(function(s) { return net[s.key]; }), now, WINDOW_MS, WINDOW_MS);
		/* history keeps only samples newer than the window, so its oldest is
		   up to one poll short of five minutes: allow two polls, or the
		   subtitle flips to "collecting" with a full history */
		var step = sampleMs();
		dm.full = dm.age >= WINDOW_MS - 2 * step;
		function subtitle(n) {
			txt(el.chartSub, dm.full ? _('last 5 min')
				: n < 2 ? _('collecting · first samples') : _('collecting · %s of data').format(spanShort(dm.age)));
		}
		/* The title stays visible on a folded phone tile. Defer the SVGs
		   until the plot itself is shown, keeping the data in history. */
		if (this.chartFolded) {
			this.chartDue = true;
			subtitle(list.some(function(s) { return Math.max(series.stats(net[s.key], s.dn, dm.t0).n, series.stats(net[s.key], s.up, dm.t0).n) >= 2; }) ? 2 : 0);
			return;
		}
		this.chartDue = false;
		var ticks = [];
		for (var k = 1; k * 60000 < dm.span - 20000; k++) ticks.push(k);
		var rows = [], samples = 0;
		this.chartMeta = { t0: dm.t0, t1: dm.t1, rows: rows };

		dom.content(el.chartRows, list.map(function(s) {
			var d = (net[s.key] || []).filter(function(p) { return p[0] >= dm.t0 - step; });
			var sd = series.stats(d, s.dn, dm.t0), su = series.stats(d, s.up, dm.t0), sn = Math.max(sd.n, su.n);
			/* A recent point can predate a counter reset or source change.
			   Keep it on the curve and out of the live readout/markers. */
			var last = d.length ? d[d.length - 1] : null, near = !!(last && now - last[0] < 3 * step);
			var freshDn = !!(near && s.liveDn && rateFinite(last[s.dn]));
			var freshUp = !!(near && s.liveUp && rateFinite(last[s.up]));
			var bothBad = !!(s.badDn && s.badUp);
			var g = series.chartGeom(style, sd.peak, su.peak, rateUnit()), pk = fmt.rateParts(sd.peak, su.peak);
			samples = Math.max(samples, sn);

			var svg = svgRoot('vt-mult-svg', '0 0 ' + W + ' ' + H);
			svg.setAttribute('preserveAspectRatio', 'none');
			/* lines keep half a unit inside the box, or the edge ones get cut */
			var yAt = function(f) { return Math.max(0.5, Math.min(H - 0.5, f * H)).toFixed(1); };
			svg.appendChild(svgPath(g.grid.map(function(f) { return 'M0 ' + yAt(f) + 'H' + W; }).join(''), 'vt-chart-grid'));
			ticks.forEach(function(k) {
				var x = (1 - k * 60000 / dm.span) * W;
				svg.appendChild(svgPath('M' + x.toFixed(1) + ' 0V' + H, 'vt-chart-vgrid'));
			});
			var segD = series.trace(d, s.dn, dm.t0, dm.t1, W, H, gapMs(), g.dn.frac);
			var segU = series.trace(d, s.up, dm.t0, dm.t1, W, H, gapMs(), g.up.frac);
			[ [ segD, g.dn, '' ], [ segU, g.up, ' vt-dir-up' ] ].forEach(function(h) {
				var area = svgPath(series.curveArea(h[0], h[1].base * H), 'vt-series-area' + h[2]);
				area.setAttribute('fill', fadeFill(svg, h[1].flip, h[2].trim()));
				svg.appendChild(area);
				svg.appendChild(svgPath(series.curvePath(h[0]), 'vt-series-line' + h[2]));
			});
			svg.appendChild(svgPath(g.axis.map(function(f) { return 'M0 ' + yAt(f) + 'H' + W; }).join(''), 'vt-chart-mid'));

			function tailDot(segs, cls, on) {
				var tail = segs.length ? segs[segs.length - 1] : null, pt = tail && tail[tail.length - 1];
				return pt && on ? pos(E('span', { 'class': 'vt-sk-dot' + cls }), pt[0] / W * 100, pt[1] / H * 100) : '';
			}
			function scaleLabel(l) {
				var lab = E('span', { 'class': 'vt-mult-max vt-tn' + (l.below ? ' vt-mult-max-below' : '') },
					(l.dir ? [ dirArrow(l.dir), ' ' ] : []).concat([ bitsLabel(l.v) ]));
				lab.style.top = (l.at * 100).toFixed(1) + '%';
				return lab;
			}
			/* stretches without samples, so a gap reads as missing data */
			function gapBand(gp) {
				var b = E('span', { 'class': 'vt-mult-gap' }, gp[1] - gp[0] > .12 ? [ E('span', {}, [ _('no data', 'vantage') ]) ] : []);
				b.style.left = (gp[0] * 100).toFixed(2) + '%';
				b.style.width = ((gp[1] - gp[0]) * 100).toFixed(2) + '%';
				return b;
			}
			var dotD = E('span', { 'class': 'vt-mult-dot', 'hidden': 'hidden' }), dotU = E('span', { 'class': 'vt-mult-dot vt-dir-up', 'hidden': 'hidden' });
			rows.push({ s: s, d: d, g: g, dotD: dotD, dotU: dotU });
			return E('div', { 'class': 'vt-mult' }, [
				E('div', { 'class': 'vt-mult-head' }, [
					E('span', { 'class': 'vt-mult-name' }, [ s.label ]),
					E('span', { 'class': 'vt-mult-now', 'title': s.badDn ? _('Download', 'vantage') + ' · ' + explainUnreliable(s.badDn) : _('Download', 'vantage') }, [ dirKey('dn'),
						E('b', { 'class': 'vt-tn' }, [ dirArrow('dn'), ' ', s.badDn ? _('Unavailable') : freshDn ? fmt.bits(last[s.dn]) : fmt.DASH ]) ]),
					E('span', { 'class': 'vt-mult-now vt-mult-now-up', 'title': s.badUp ? _('Upload', 'vantage') + ' · ' + explainUnreliable(s.badUp) : _('Upload', 'vantage') }, [ dirKey('up'),
						E('b', { 'class': 'vt-tn' }, [ dirArrow('up'), ' ', s.badUp ? _('Unavailable') : freshUp ? fmt.bits(last[s.up]) : fmt.DASH ]) ]),
					E('span', { 'class': 'vt-mult-stats vt-tn' }, sn > 1 ? [
						/* each direction its own item, so they wrap in the narrow readout column */
						/* the shared unit on both, so a wrapped line keeps its own */
						E('span', {}, [ _('peak', 'vantage'), ' ', E('b', {}, [ dirArrow('dn'), ' ' + pk.dn ]), pk.unit ? ' ' + pk.unit : '' ]),
						E('span', {}, [ E('b', {}, [ dirArrow('up'), ' ' + pk.up ]), pk.unit ? ' ' + pk.unit : '' ])
					] : [ E('span', { 'title': bothBad ? explainUnreliable(s.badDn) : null }, [ bothBad ? shortUnreliable(s.badDn) : _('measuring…') ]) ])
				]),
				E('div', { 'class': 'vt-mult-plot vt-chart-' + style }, [
					svg
				].concat(sn ? g.labels.map(scaleLabel) : [], series.gaps(d, dm.t0, dm.t1, gapMs()).map(gapBand), [
					sn < 2 ? E('span', { 'class': 'vt-sk-note' }, [ bothBad ? shortUnreliable(s.badDn) : _('collecting…') ]) : '',
					tailDot(segD, '', freshDn),
					tailDot(segU, ' vt-dir-up', freshUp),
					dotD, dotU
				]))
			]);
		}));

		this.paintAxis(dm.span);

		subtitle(samples);
		if (this.ui.hover) this.scheduleHover();
	},

	/* build the shared time axis once per span; fitAxis() measures it on
	   layout, unfold and font load so polls never read layout */
	paintAxis: function(span) {
		if (this.chartAxis && this.chartAxis.span === span) return;
		var ticks = [];
		for (var k = 1; k * 60000 < span - 20000; k++) ticks.push(k);
		/* minute ticks get a label unless it would collide with the ends */
		var x0 = E('span', { 'class': 'vt-mx vt-mx-0' }, [ spanAgo(span) ]), x1 = E('span', { 'class': 'vt-mx vt-mx-1' }, [ _('now', 'vantage') ]);
		var xs = ticks.filter(function(k) {
			var f = 1 - k * 60000 / span;
			return f > 0.2 && f < 0.85;
		}).map(function(k) {
			var l = E('span', { 'class': 'vt-mx vt-mx-t' + (k % 2 ? ' vt-mx-odd' : '') }, [ _('−%d min').format(k) ]);
			l.style.left = ((1 - k * 60000 / span) * 100).toFixed(2) + '%';
			return l;
		});
		dom.content(this.el.chartX, [ x0 ].concat(xs, [ x1 ]));
		this.chartAxis = { span: span, x0: x0, xs: xs, x1: x1 };
		if (this.lay) this.scheduleAxis();
	},

	scheduleAxis: function() {
		if (this.axisRaf || !this.chartAxis || !window.requestAnimationFrame) return;
		var self = this;
		this.axisRaf = window.requestAnimationFrame(function() { self.axisRaf = null; self.fitAxis(); });
	},

	fitAxis: function() {
		var a = this.chartAxis;
		if (!a || this.chartFolded) return;
		this.fitTicks(a.x0, a.xs, a.x1);
		if (this.chartMeta && this.ui && this.ui.hover) {
			this.chartMeta.tipAt = null;
			this.scheduleHover();
		}
	},

	scheduleHover: function() {
		if (this.hoverRaf || !this.ui.hover) return;
		if (!window.requestAnimationFrame) { this.chartShow(this.ui.hover); return; }
		var self = this;
		this.hoverRaf = window.requestAnimationFrame(function() {
			self.hoverRaf = null;
			if (self.ui.hover) self.chartShow(self.ui.hover);
		});
	},

	chartPointer: function(ev) {
		this.ui.hover = { clientX: ev.clientX };
		this.scheduleHover();
	},

	/* the longest series gives the sample times the crosshair snaps to */
	chartRef: function() {
		var ref = [];
		(this.chartMeta ? this.chartMeta.rows : []).forEach(function(r) {
			var pts = r.d.filter(function(p) { return rateFinite(p[1]) || rateFinite(p[2]); });
			if (pts.length > ref.length) ref = pts;
		});
		return ref;
	},

	/* at: { x: 0..1 of the plot width } (pointer) or { t: sample time } (keys) */
	chartShow: function(at) {
		var meta = this.chartMeta, el = this.el;
		if (this.hoverRaf) { window.cancelAnimationFrame(this.hoverRaf); this.hoverRaf = null; }
		if (!meta) return;
		if (at.clientX != null) {
			var bounds = el.chartOver.getBoundingClientRect();
			if (!bounds.width || at.clientX < bounds.left - 6) { this.chartHide(); return; }
			at = { x: Math.max(0, Math.min(1, (at.clientX - bounds.left) / bounds.width)) };
		}
		var ref = this.chartRef(), span = meta.t1 - meta.t0;
		var t = at.t != null ? at.t : meta.t0 + at.x * span;
		var i = series.nearest(ref, t), step = sampleMs();
		if (i < 0 || ref[i][0] < meta.t0 - 1000 || (at.x != null && Math.abs(ref[i][0] - t) > 2 * step)) { this.chartHide(); return; }
		var tp = ref[i][0], x = (tp - meta.t0) / span * 100;
		this.ui.hover = at.t != null ? { t: tp } : at;
		/* Keep the tooltip nodes across samples and polls. The dots are
		   per paint, so only skip work within the same chart revision. */
		var tip = el.chartValues;
		if (!tip || tip.rows.length !== meta.rows.length) {
			tip = el.chartValues = { time: E('span'), age: E('span'), rows: [] };
			var content = [ E('div', { 'class': 'vt-tip-time vt-tn' }, [ tip.time, tip.age ]) ];
			meta.rows.forEach(function() {
				var fields = { label: E('div', { 'class': 'vt-tip-label' }), dn: E('b', { 'class': 'vt-tn' }), up: E('b', { 'class': 'vt-tn' }) };
				tip.rows.push(fields);
				content.push(E('div', { 'class': 'vt-tip-link' }, [
					fields.label,
					E('div', { 'class': 'vt-tip-row' }, [ dirKey('dn'), E('span', {}, [ _('Download', 'vantage') ]), fields.dn ]),
					E('div', { 'class': 'vt-tip-row' }, [ dirKey('up'), E('span', {}, [ _('Upload', 'vantage') ]), fields.up ])
				]));
			});
			dom.content(el.chartTip, content);
		}
		var age = fmt.ago(Date.now() - tp);
		if (at.x != null && !el.chartTip.hidden && meta.tipAt === tp && tip.age.textContent === age) return;
		meta.tipAt = tp;
		var stamp = new Date(tp).toLocaleTimeString();
		txt(tip.time, stamp);
		txt(tip.age, age);
		el.chartCursor.hidden = false;
		el.chartCursor.style.left = x.toFixed(2) + '%';
		var said = [];
		meta.rows.forEach(function(r, k) {
			var j = series.nearest(r.d, tp), p = (j >= 0 && Math.abs(r.d[j][0] - tp) < step) ? r.d[j] : null;
			var vd = p && rateFinite(p[r.s.dn]) ? p[r.s.dn] : null, vu = p && rateFinite(p[r.s.up]) ? p[r.s.up] : null;
			r.dotD.hidden = vd == null;
			r.dotU.hidden = vu == null;
			if (vd != null) pos(r.dotD, x, r.g.dn.frac(vd) * 100);
			if (vu != null) pos(r.dotU, x, r.g.up.frac(vu) * 100);
			var bd = vd != null ? fmt.bits(vd) : r.s.badDn ? _('Unavailable') : fmt.DASH;
			var bu = vu != null ? fmt.bits(vu) : r.s.badUp ? _('Unavailable') : fmt.DASH;
			if (at.t != null) said.push(r.s.label + ': ↓ ' + bd + ' ↑ ' + bu);
			txt(tip.rows[k].label, r.s.label);
			txt(tip.rows[k].dn, bd);
			txt(tip.rows[k].up, bu);
		});
		el.chartTip.hidden = false;
		/* beside the crosshair, on the side it fits; on a narrow chart it
		   may cover the readouts on the left but never leaves the tile */
		var ow = el.chartOver.clientWidth, tw = el.chartTip.offsetWidth, px = x / 100 * ow, gap = 12;
		var lx = px + gap + tw <= ow ? px + gap : px - gap - tw;
		lx = Math.max(-el.chartOver.offsetLeft, Math.min(ow - tw, lx));
		el.chartTip.style.left = lx.toFixed(0) + 'px';
		if (at.t != null) txt(el.chartLive, [ stamp ].concat(said).join('; '));
	},

	chartHide: function() {
		var el = this.el;
		if (this.hoverRaf) { window.cancelAnimationFrame(this.hoverRaf); this.hoverRaf = null; }
		this.ui.hover = null;
		el.chartCursor.hidden = true;
		el.chartTip.hidden = true;
		(this.chartMeta ? this.chartMeta.rows : []).forEach(function(r) { r.dotD.hidden = true; r.dotU.hidden = true; });
	},

	chartKey: function(ev) {
		var ref = this.chartRef(), meta = this.chartMeta;
		if (!ref.length || !meta) return;
		var cur = this.ui.hover && this.ui.hover.t != null ? series.nearest(ref, this.ui.hover.t) : -1, i = cur;
		if (ev.key === 'ArrowLeft') i = cur < 0 ? ref.length - 1 : Math.max(0, cur - 1);
		else if (ev.key === 'ArrowRight') i = cur < 0 ? ref.length - 1 : Math.min(ref.length - 1, cur + 1);
		else if (ev.key === 'Home') i = 0;
		else if (ev.key === 'End') i = ref.length - 1;
		else if (ev.key === 'Escape' && this.ui.hover) { ev.stopPropagation(); this.chartHide(); return; }
		else return;
		ev.preventDefault();
		while (i < ref.length - 1 && ref[i][0] < meta.t0) i++;
		this.chartShow({ t: ref[i][0] });
	},

	/* The time axis as laid out: a minute's label that runs into an end
	   label, or into the minute kept before it, is hidden; the ends stay.
	   The fractions it was picked by are for a chart of ordinary width in
	   English: a narrow chart, a longer word or larger text need the
	   measure. Labels the layout hides already have no width */
	fitTicks: function(first, ticks, last) {
		var box = function(n) { return n.getBoundingClientRect ? n.getBoundingClientRect() : null; };
		var a = box(first), z = box(last);
		if (!a || !z || (!a.width && !z.width)) return;
		var free = a.right + 4;
		var measured = ticks.map(function(n) { return { n: n, b: box(n) }; });
		measured.forEach(function(t) {
			if ((!t.b || !(t.b.width > 0)) && t.n.style.visibility) t.n.style.visibility = '';
		});
		measured
			.filter(function(t) { return t.b && t.b.width > 0; })
			.sort(function(p, q) { return p.b.left - q.b.left; })
			.forEach(function(t) {
				if (t.b.left < free || t.b.right > z.left - 4) t.n.style.visibility = 'hidden';
				else {
					if (t.n.style.visibility) t.n.style.visibility = '';
					free = t.b.right + 4;
				}
			});
	}
};

return baseclass.extend({
	methods: METHODS
});
