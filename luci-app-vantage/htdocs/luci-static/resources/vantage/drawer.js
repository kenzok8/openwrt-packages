'use strict';
'require baseclass';
'require dom';
'require vantage.fmt as fmt';
'require vantage.wifi as wifi';
'require vantage.names as names';
'require vantage.model as model';
'require vantage.insight as insight';
'require vantage.series as series';
'require vantage.kit as kit';

/* Slide-over details drawer for clients, wired hosts, offline devices, radios,
   ports, uplinks and the device itself; writes delegate to overview.js. */

var SVGNS = kit.SVGNS;
var COPIED_MS = kit.COPIED_MS;
var PORT_HOSTS = kit.PORT_HOSTS;
var NETS_SHOWN = kit.NETS_SHOWN;
var icon = kit.icon;
var svgRoot = kit.svgRoot;
var signalGlyph = kit.signalGlyph;
var sparkline = kit.sparkline;
var txt = kit.txt;
var avatar = kit.avatar;
var madeName = kit.madeName;
var bandBadge = kit.bandBadge;
var kv = kit.kv;
var alsoLine = kit.alsoLine;
var lineAddr = kit.lineAddr;
var lineKey = kit.lineKey;
var switchLines = kit.switchLines;
var bitsLabel = kit.bitsLabel;
var rateCeil = kit.rateCeil;
var reducedMotion = kit.reducedMotion;
var sens = kit.sens;
var sensFmt = kit.sensFmt;
var rateFinite = kit.rateFinite;
var lineBad = kit.lineBad;
var explainUnreliable = kit.explainUnreliable;
var shortUnreliable = kit.shortUnreliable;

var METHODS = {
	/* ----------------------------------------------------------- drawer */

	buildDrawer: function() {
		var self = this, el = this.el;
		el.drawerTitle = E('div', { 'class': 'vt-drawer-title', 'id': 'vt-drawer-title' });
		el.drawerBody = E('div', { 'class': 'vt-drawer-body' });
		el.drawerClose = E('button', { 'type': 'button', 'class': 'vt-drawer-close', 'aria-label': _('Close'), 'click': function() { self.closeDrawer(); } }, [ icon('close') ]);
		/* what a Copy button did, for a screen reader (copyLine) */
		el.drawerSay = E('span', { 'class': 'vt-sr', 'role': 'status' });
		el.drawer = E('aside', { 'class': 'vt-drawer', 'role': 'dialog', 'aria-modal': 'true', 'aria-labelledby': 'vt-drawer-title', 'hidden': 'hidden' }, [
			E('div', { 'class': 'vt-drawer-grip', 'aria-hidden': 'true' }),
			E('header', { 'class': 'vt-drawer-head' }, [ el.drawerTitle, el.drawerClose ]),
			el.drawerBody,
			el.drawerSay
		]);
		el.drawerBack = E('div', { 'class': 'vt-drawer-back', 'hidden': 'hidden', 'click': function() { self.closeDrawer(); } });
		return E('div', { 'class': 'vt-drawer-layer' }, [ el.drawerBack, el.drawer ]);
	},

	openDrawer: function(kind, id) {
		var el = this.el, switching = this.ui.drawer && !el.drawer.hidden;
		if (this.drawerHide) { window.clearTimeout(this.drawerHide); this.drawerHide = null; }
		/* the walk test reads only while it is shown */
		if (this.walkPause && (kind !== 'walk' || (this.ui.drawer && this.ui.drawer.id !== id))) this.walkPause();
		this.walkKey = null;
		this.ui.drawer = { kind: kind, id: id };
		this.ui.editing = null;
		/* Only a saved walk can change the label in the client drawer.
		   The walk module checks the session before offering Resume. */
		if (kind === 'client' && !this.walkNow) {
			var pending = this.ui.drawer, that = this;
			try {
				if (window.sessionStorage.getItem(kit.WALK_KEY)) this.loadWalk().then(function(ok) {
					if (ok && that.ui.drawer === pending) that.paintDrawer();
				});
			} catch (e) {}
		}
		/* the address names what is shown, also when the open drawer
		   moves on (from a radio to one of its clients) */
		try { history.replaceState(null, '', '#' + kind + ((kind === 'uplink' && !id) || kind === 'support' ? '' : '=' + encodeURIComponent(id))); } catch (e) {}
		if (switching) { this.paintDrawer(); this.paintClients(); return; }
		/* what gets the focus back (closeDrawer): the control that
		   opened this, or, once a poll has built another in its place,
		   its tile's control for the same client */
		var from = this.lastFocus = document.activeElement, tiles = this.tiles || {};
		this.lastFocusIn = Object.keys(tiles).map(function(t) { return tiles[t]; }).filter(function(t) { return !!from && t.contains(from); })[0] || null;
		this.lastFocusMac = kind === 'client' ? names.normMac(id) : null;
		el.drawer.hidden = false;
		el.drawerBack.hidden = false;
		this.paintDrawer();
		this.paintClients();
		var self = this;
		if (this.drawerFrame) { window.cancelAnimationFrame(this.drawerFrame); this.drawerFrame = null; }
		this.drawerFrame = window.requestAnimationFrame(function() {
			self.drawerFrame = null;
			if (!self.ui.drawer) return;
			el.root.classList.add('vt-drawer-open');
			el.drawerClose.focus();
		});
	},

	closeDrawer: function() {
		var el = this.el, self = this;
		if (el.drawer.hidden || !this.ui.drawer) return;
		if (this.drawerFrame) { window.cancelAnimationFrame(this.drawerFrame); this.drawerFrame = null; }
		if (this.walkPause) this.walkPause();
		this.ui.drawer = null;
		this.ui.editing = null;
		el.root.classList.remove('vt-drawer-open');
		this.drawerHide = window.setTimeout(function() {
			self.drawerHide = null;
			if (!self.ui.drawer) { el.drawer.hidden = true; el.drawerBack.hidden = true; }
		}, reducedMotion() ? 0 : 260);
		try { history.replaceState(null, '', location.pathname + location.search); } catch (e) {}
		this.paintClients();
		var back = this.lastFocus, mac = this.lastFocusMac;
		if (!(back && back.isConnected))
			back = (this.lastFocusIn && mac) ? Array.prototype.filter.call(this.lastFocusIn.querySelectorAll('[data-mac]'), function(n) { return !n.hidden && n.getAttribute('data-mac') === mac; })[0] : null;
		if (back) back.focus();
	},

	/* A deep link names an existing thing or nothing: a client (or the
	   walk test with it) by a station MAC, a radio this device reports, a line to the internet by
	   its interface (#uplink alone: the main one, whichever it is), a
	   port this device has or a wired host was learned on; the device
	   takes no id. Anything else is dropped from the address bar,
	   so a crafted link cannot put its own text in the drawer title. */
	openFromHash: function() {
		var hash = location.hash || '', m = /^#(client|walk|radio|uplink|device|support|port)=(.{1,128})$/.exec(hash), id = null;
		if (hash === '#uplink') { this.openDrawer('uplink', ''); return; }
		if (hash === '#support') { this.openDrawer('support', 'support'); return; }
		if (m) {
			try { id = decodeURIComponent(m[2]); } catch (e) { id = null; }
			if (id == null) { /* malformed escape */ }
			else if (m[1] === 'client' || m[1] === 'walk') id = names.normMac(id);
			else if (m[1] === 'radio') id = this.m && this.m.radios.some(function(r) { return r.id === id; }) ? id : null;
			else if (m[1] === 'uplink') id = ((this.m && this.m.uplinks) || []).some(function(x) { return x.iface === id; }) ? id : '';
			else if (m[1] === 'port') id = this.portKnown(id) ? id : null;
			else id = m[1];
		}
		if (id != null) { this.openDrawer(m[1], id); return; }
		if (/^#(client|walk|radio|uplink|device|support|port)=/.test(hash)) {
			try { history.replaceState(null, '', location.pathname + location.search); } catch (e) {}
		}
	},

	/* No dependency on the walk UI before first use. Multiple opens
	   share one request. A failed transfer leaves the dashboard usable. */
	loadWalk: function() {
		var self = this;
		if (this.paintWalk) return Promise.resolve(true);
		if (!this.walkLoad) this.walkLoad = Promise.resolve().then(function() {
			return L.require('vantage.walk');
		}).then(function(mod) {
			if (!mod || typeof mod.attach !== 'function') return false;
			mod.attach(self);
			return true;
		}).catch(function() { return false; }).finally(function() { self.walkLoad = null; });
		return this.walkLoad;
	},

	walkButton: function(c) {
		var self = this, w = this.walkNow && this.walkNow();
		return E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.openDrawer('walk', c.mac); } }, [
			icon('signal'), E('span', {}, [ w && !w.done && w.mac === c.mac ? _('Resume walk test') : _('Walk test') ]) ]);
	},

	openWalk: function(d) {
		if (this.paintWalk) return this.paintWalk();
		if (d.pending) return;
		d.pending = true;
		var self = this, el = this.el;
		dom.content(el.drawerTitle, [ E('span', { 'class': 'vt-drawer-name' }, [ _('Wi-Fi walk test') ]) ]);
		dom.content(el.drawerBody, [ E('p', { 'role': 'status' }, [ _('Loading…') ]) ]);
		this.loadWalk().then(function(ok) {
			if (self.ui.drawer !== d || el.drawer.hidden) return;
			if (ok) { self.paintDrawer(); return; }
			/* LuCI can keep a rejected module request until the page reloads. */
			dom.content(el.drawerBody, [
				E('p', { 'role': 'status' }, [ _('Could not load the walk test.') ]),
				E('div', { 'class': 'vt-dactions' }, [
					E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.openDrawer('client', d.id); } }, [ _('Back to the client') ]),
					E('button', { 'type': 'button', 'class': 'vt-btn', 'click': function() { window.location.reload(); } }, [ _('Reload page') ])
				])
			]);
		});
	},

	paintDrawer: function() {
		var d = this.ui.drawer, el = this.el;
		if (!d || !el.drawer || el.drawer.hidden) return;
		if (this.ui.editing) return;   /* do not replace a form being typed in */
		/* nor a text someone selected in the details, to copy by hand */
		var body = el.drawerBody, sel = body.contains && window.getSelection ? window.getSelection() : null;
		if (sel && !sel.isCollapsed && sel.anchorNode && body.contains(sel.anchorNode)) return;
		if (d.kind === 'walk') { this.openWalk(d); return; }
		var content;
		if (d.kind === 'client') content = this.drawerClient(d.id);
		else if (d.kind === 'radio') content = this.drawerRadio(d.id);
		else if (d.kind === 'uplink') content = this.drawerUplink(d.id);
		else if (d.kind === 'port') content = this.drawerPort(d.id);
		else if (d.kind === 'support') content = this.drawerSupport();
		else content = this.drawerDevice();
		/* a poll's rebuild takes the focus with the old controls: the one
		   in the same place (a Copy button say) has it again. A host's
		   row (data-mac) is that host's wherever the poll lists it now,
		   and no other host's when it is gone: Enter opens what it names */
		var focusable = function() { return body.querySelectorAll ? Array.prototype.slice.call(body.querySelectorAll('button, a[href], input, select')) : []; };
		var had = focusable(), at = had.indexOf(document.activeElement);
		var mac = at >= 0 && had[at].getAttribute ? had[at].getAttribute('data-mac') : null;
		dom.content(el.drawerTitle, content.title);
		dom.content(body, content.body);
		var now = focusable(), row = mac ? now.filter(function(n) { return n.getAttribute('data-mac') === mac; })[0] : null;
		if (mac) { if (row) row.focus(); }
		else if (at >= 0 && now.length === had.length) now[at].focus();
	},

	section: function(title, children, cls) {
		return E('section', { 'class': 'vt-dsec' + (cls ? ' ' + cls : '') }, [ E('h4', { 'class': 'vt-dsec-title' }, [ title ]) ].concat(children));
	},

	/* Copies `text`, the value shown in `node`. The async clipboard needs
	   a secure context, and LuCI is often served over plain HTTP: then
	   the value's own text is selected and execCommand('copy') takes it
	   (selecting plain text leaves the focus on the button). Where
	   neither works the text stays selected, to copy by hand.
	   -> Promise<boolean> */
	copyText: function(text, node) {
		var fallback = function() {
			var ok = false, sel = window.getSelection(), range = document.createRange();
			range.selectNodeContents(node);
			sel.removeAllRanges();
			sel.addRange(range);
			try { ok = document.execCommand('copy') === true; } catch (e) {}
			if (ok) sel.removeAllRanges();
			return ok;
		};
		if (window.isSecureContext && navigator.clipboard && typeof navigator.clipboard.writeText === 'function')
			return navigator.clipboard.writeText(text).then(function() { return true; }, fallback);
		return Promise.resolve(fallback());
	},

	/* A value of the details (a MAC, an address) with a Copy button on
	   its line; `tail` is shown after the value and not copied. The
	   button's name ends in the value, so it says what it copies; its
	   label reads "Copied" for a moment (COPIED_MS), and the drawer's
	   status line says so to a screen reader. The drawer is rebuilt on
	   every poll, so what was copied and when is the view's
	   (this.copied): a rebuilt button shows the same. */
	copyLine: function(text, tail) {
		var self = this, value = E('span', { 'class': 'vt-sens' }, [ text ]);
		var word = function(c) { return !c ? _('Copy') : c.ok ? _('Copied') : _('Not copied'); };
		var now = this.copied && this.copied.text === text && Date.now() - this.copied.at < COPIED_MS ? this.copied : null;
		var label = E('span', { 'class': 'vt-copy-label' }, [ word(now) ]);
		var btn = E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost vt-copy', 'click': function() {
			self.copyText(text, value).then(function(ok) {
				var mine = self.copied = { text: text, at: Date.now(), ok: ok }, say = self.el.drawerSay, body = self.el.drawerBody;
				txt(label, word(mine));
				/* a poll may have rebuilt the details between the click and
				   this answer: the button that is there now for this value
				   says it too */
				if (body) Array.prototype.forEach.call(body.querySelectorAll('.vt-copy'), function(b) {
					var parts = b.childNodes;
					if (parts.length === 2 && parts[1].textContent === ' ' + text) txt(parts[0], word(mine));
				});
				if (say) { txt(say, ''); window.setTimeout(function() { txt(say, word(mine)); }, 30); }
				window.setTimeout(function() {
					/* a later copy has its own timer; every button, also one
					   a poll has rebuilt since, reads Copy again */
					if (self.copied !== mine) return;
					self.copied = null;
					txt(label, word(null));
					if (body) Array.prototype.forEach.call(body.querySelectorAll('.vt-copy-label'), function(l) { txt(l, word(null)); });
				}, COPIED_MS);
			});
		} }, [ label, E('span', { 'class': 'vt-sr' }, [ ' ' + text ]) ]);
		return E('span', { 'class': 'vt-copyline' }, [ E('span', {}, [ value, tail || '' ]), btn ]);
	},

	/* an address with its Copy button; of "address/length" the address
	   is what is copied */
	addrLine: function(a) {
		var p = String(a).split('/');
		return this.copyLine(p[0], p.length > 1 ? '/' + p.slice(1).join('/') : '');
	},

	/* a client's drawer title: its name, where the name comes from and
	   its address; a name made up from the MAC shows the MAC instead */
	drawerWho: function(c) {
		var made = madeName(c);
		return [
			avatar(c),
			E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name vt-sens', 'id': 'vt-drawer-name' }, [ made ? c.plainName : c.name ]),
				E('div', { 'class': 'vt-drawer-sub' }, made ? [ E('span', { 'class': 'vt-mono vt-sens' }, [ c.macLabel ]) ] : [
					E('span', { 'class': 'vt-src vt-src-' + c.nameSource }, [ c.nameSourceLabel ]),
					E('span', { 'class': 'vt-mono vt-sens' }, [ c.secondary ])
				])
			])
		];
	},

	drawerClient: function(mac) {
		var self = this, st = this.st, c = null, gone = null;
		this.m.clients.forEach(function(x) { if (x.mac === mac) c = x; });
		/* on a cable now: that, not the Wi-Fi it left a moment ago */
		if (!c) (this.m.wiredHosts || []).forEach(function(x) { if (x.mac === mac) c = x; });
		/* Unnamed devices have no history. Keep just the open drawer's
		   source so a missing AP report cannot look like a departure. */
		var d = this.ui && this.ui.drawer, partial = this.m.clientsPartial;
		if (d && d.kind === 'client' && d.id === mac) {
			if (c) {
				var sample = c.ap && st.apSamples && st.apSamples[c.ap.id];
				d.lastAp = c.ap ? { ap: c.ap.id, at: sample ? sample.time : null, wired: typeof c.port === 'string' } : null;
			}
			else if (d.lastAp && !model.apObservedAfter(this.m.accessPoints, st.apSamples, d.lastAp)) partial = true;
		}
		if (!c) st.gone.forEach(function(g) { if (g.client.mac === mac) gone = g; });
		if (!c && gone) c = Object.assign({}, gone.client, { gone: true, goneAt: gone.at });
		if (c && typeof c.port === 'string') return this.drawerWired(c);
		if (!c) (this.m.offline || []).forEach(function(x) { if (x.mac === mac) c = x; });
		if (c && c.offline) return this.drawerOffline(c);
		if (!c) return {
			title: [ E('span', { 'class': 'vt-drawer-name' + (names.normMac(mac) ? ' vt-sens' : '') }, [ names.normMac(mac) ? fmt.mac(mac) : _('Unknown device', 'vantage') ]) ],
			body: [ E('div', { 'class': 'vt-empty' }, [ icon('wifi'),
				E('p', { 'class': 'vt-empty-title' }, [ partial ? _('Client list incomplete') : _('Not connected') ]),
				E('p', {}, [ partial ? _('Some devices may be missing') : _('This station is not associated right now.') ]) ]) ]
		};

		var r = c.gone ? null : st.staRates[c.mac], hist = st.clientHist[c.mac] || [];
		var exp = c.exp || insight.experience(c);
		/* #110: a weak station far away on purpose can be left out of the
		   warnings; shown while it is weak or set so, and then kept while
		   its details are open (a signal around the line would make the
		   row come and go under the pointer) */
		var quietOn = !!(this.quiet && this.quiet[c.mac]);
		if (quietOn || (c.signal != null && c.signal < insight.WEAK_DBM)) this.quietShown = c.mac;
		var quietRow = !c.gone && (quietOn || this.quietShown === c.mac) ? this.quietRow(c, quietOn) : '';
		/* a paired access point's station is in no warning here (isWeak) */
		if (c.ap) quietRow = '';
		var radio = this.m.radios.filter(function(x) { return x.id === c.radio; })[0];

		var title = this.drawerWho(c);

		var rename = this.el.renameBtn = this.canWrite ? E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.startRename(c); } }, [ icon('pencil'), E('span', {}, [ c.alias ? _('Rename', 'vantage') : _('Name this device') ]) ]) : '';
		var sigSeries = hist.map(function(p) { return [ p[0], p[1] ]; }).filter(function(p) { return isFinite(p[1]); });
		/* dBm as headroom above -95 dBm: -30 dBm at the top, the -75 dBm
		   weak-signal line dashed */
		var sigSpark = sparkline(sigSeries.map(function(p) { return [ p[0], Math.max(0, 95 - p[1]) ]; }), [ 1 ], 65, 'vt-spark-' + (c.band || 'x'),
			{ thresh: 95 + insight.WEAK_DBM, threshLabel: fmt.dbm(insight.WEAK_DBM) });
		var sigVals = sigSeries.map(function(p) { return -p[1]; });

		var body = [
			c.gone ? E('div', { 'class': 'vt-banner vt-banner-muted' }, [ icon('info'), E('span', {}, [ _('Disconnected %s; shown from the last sample.').format(fmt.ago(Date.now() - c.goneAt)) ]) ]) : ''
		].concat(c.ap && !c.gone ? [ E('div', { 'class': 'vt-banner vt-banner-muted' }, [ icon('info'), E('span', {}, [].concat(sensFmt(_('Connected to %s, a paired access point: signal, link rates and traffic as it reports them.'), [ sens(c.ap.name) ]))) ]) ] : [], [
			/* no link to the access point's own LuCI: its address is text only */
			E('div', { 'class': 'vt-dactions' }, [ rename, c.gone ? '' : this.walkButton(c), c.ap ? '' : this.pageLink(insight.PAGES.wireless, _('Wireless settings')) ]),
			this.el.renameSlot = E('div', { 'class': 'vt-rename-slot' }),
			quietRow,
			c.gone ? '' : E('div', { 'class': 'vt-expcard vt-expcard-' + exp.level }, [
				exp.score == null ? '' : E('div', { 'class': 'vt-ring vt-tn' }, [ this.ring(exp.score), E('span', { 'class': 'vt-ring-n' }, [ String(exp.score) ]) ]),
				E('div', { 'class': 'vt-expcard-text' }, [
					E('div', { 'class': 'vt-expcard-grade' }, [ exp.score == null ? exp.grade : _('%s experience').format(exp.grade) ]),
					E('div', { 'class': 'vt-expcard-reason' }, [ exp.reason ]),
					exp.factors.length > 1 ? E('ul', { 'class': 'vt-factors' }, exp.factors.filter(function(f) { return f.cost > 0; }).map(function(f) {
						return E('li', {}, [ E('span', { 'class': 'vt-tn' }, [ '−' + f.cost ]), E('span', {}, [ f.text ]) ]);
					})) : ''
				])
			]),
			E('div', { 'class': 'vt-dgrid' }, [
				E('div', { 'class': 'vt-dcard' }, [
					E('div', { 'class': 'vt-dcard-label' }, [ _('Signal') ]),
					E('div', { 'class': 'vt-dcard-value' }, [ c.gone ? fmt.DASH : fmt.dbm(c.signal) ]),
					E('div', { 'class': 'vt-dcard-sub' }, [ c.gone ? '' : c.level.word + (sigVals.length > 1 ? ' · ' + _('range %s … %s').format(fmt.dbm(Math.min.apply(null, sigVals)), fmt.dbm(Math.max.apply(null, sigVals))) : '') ]),
					sigSpark
				]),
				E('div', { 'class': 'vt-dcard' }, [
					E('div', { 'class': 'vt-dcard-label' }, [ _('Throughput', 'vantage') ]),
					E('div', { 'class': 'vt-dcard-value' }, [ r ? fmt.bits(r.tx + r.rx) : fmt.DASH ]),
					E('div', { 'class': 'vt-dcard-sub vt-tn' }, [ r ? '↓ ' + fmt.bits(r.tx) + ' · ↑ ' + fmt.bits(r.rx) : _('measuring') ]),
					sparkline(hist, [ 2, 3 ], 0, 'vt-spark-' + (c.band || 'x'), { min: 1000, scale: bitsLabel, ceil: rateCeil })
				])
			]),
			c.ap ? this.section(_('Link', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('To device'), c.tx ? c.tx.label : fmt.DASH),
				kv(_('From device'), c.rx ? c.rx.label : fmt.DASH),
				c.legacyOnRadio ? kv(_('Generation', 'vantage'), kit.observedLink(c)) : '',
				c.txPackets != null || c.txRetries != null || c.txFailed != null
					? kv(_('Frames to device'), _('%s sent · %s retries · %s failed').format(
						fmt.count(c.txPackets), fmt.count(c.txRetries), fmt.count(c.txFailed))) : ''
			]) ]) : this.section(_('Link', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('To device'), c.tx ? [ c.tx.label, c.tx.detail ? E('small', {}, [ c.tx.detail ]) : '' ] : fmt.DASH),
				kv(_('From device'), c.rx ? [ c.rx.label, c.rx.detail ? E('small', {}, [ c.rx.detail ]) : '' ] : fmt.DASH),
				kv(_('Generation', 'vantage'), c.gen ? [ c.gen, c.legacyOnRadio ? E('small', { 'class': 'vt-t-warn' }, [ _('older than the radio (%s)').format(radio && radio.gen || '') ]) : '' ] : fmt.DASH),
				kv(_('Capabilities', 'vantage'), [ c.wmm ? 'WMM' : null, c.mfp ? _('PMF') : null, c.caps && c.caps.rrm ? '802.11k' : null, c.caps && c.caps.mbo ? 'MBO' : null ].filter(Boolean).join(' · ') || fmt.DASH),
				kv(_('Noise / SNR'), c.noise != null && c.signal != null ? fmt.dbm(c.noise) + ' · ' + (c.signal - c.noise) + ' dB' : E('span', { 'class': 'vt-muted' }, [ _('not reported by the driver') ]))
			]) ]),
			this.section(_('Connection'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('Network'), [ sens(c.ssid), ' ', bandBadge(c.band) ]),
				/* a channel that is not known is a dash, as on the tiles, and
				   a width that is not known is left out: neither is made up */
				c.ap ? kv(_('Access point'), [ sens(c.ap.name), c.ap.addr ? E('small', { 'class': 'vt-sens' }, [ c.ap.addr ]) : '', alsoLine(c.ap) ]) :
					kv(_('Radio', 'vantage'), !radio ? (c.radios ? c.radios.join(', ') : c.radio) : radio.channel && radio.width ? _('%s · channel %d · %d MHz').format(radio.id, radio.channel, radio.width)
						: radio.id + ' · ' + (radio.channel ? _('channel %d').format(radio.channel) : fmt.DASH))
			].concat(c.ap && c.ap.bssid ? [ kv(_('BSSID'), [ sens(fmt.mac(c.ap.bssid)), c.ap.channel ? E('small', {}, [ _('channel %d').format(c.ap.channel) ]) : '' ]) ] : [],
				c.ap && c.ap.width ? [ kv(_('Channel width'), _('%s MHz').format(c.ap.width)) ] : [],
				c.ap && c.ap.txpower != null ? [ kv(_('Tx power'), _('%s dBm').format(c.ap.txpower)) ] : [],
				/* on the interface of one of the network's VLANs (#164) */
				c.vlanIf ? [ kv(_('Interface'), c.vlanIf) ] : [], [
				kv(_('Connected for'), c.gone ? fmt.DASH : fmt.duration(c.connected)),
				kv(_('Last activity', 'vantage'), c.inactive == null || c.gone ? fmt.DASH : fmt.ago(c.inactive)),
				kv(_('Seen since'), c.firstSeen ? (c.isNew ? _('%s (new this session)').format(new Date(c.firstSeen).toLocaleTimeString()) : _('before this page opened')) : fmt.DASH)
			])) ]),
			this.recentMovesSection(c, false),
			c.ap ? '' : this.section(_('Traffic'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('Downloaded', 'vantage'), fmt.bytes(c.txBytes)),
				kv(_('Uploaded', 'vantage'), fmt.bytes(c.rxBytes)),
				kv(_('Frames to device'), c.txPackets ? _('%s sent · %s retried · %s failed').format(fmt.count(c.txPackets), fmt.pct(c.txRetries / Math.max(1, c.txPackets) * 100, 1), fmt.pct(c.txFailed / Math.max(1, c.txPackets + c.txFailed) * 100, 1)) : fmt.DASH)
			]) ]),
			this.section(_('Identity', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('MAC address'), this.copyLine(c.macLabel), true),
				kv(_('Address type'), c.isPrivate ? _('Private Wi-Fi address (randomised by the device)') : (c.vendor ? _('Globally unique · %s').format(c.vendor) : _('Globally unique'))),
				kv(_('IP addresses'), c.ips && c.ips.length ? c.ips.map(this.addrLine, this) : E('span', { 'class': 'vt-muted' }, [ _('not known to this AP') ]), true),
				madeName(c) ? '' : kv(_('Name from'), this.sourceText(c)),
				c.wps && c.nameSource !== 'wps' ? kv(_('WPS device name'), sens(c.wps)) : ''
			]) ])
		]);
		return { title: title, body: body };
	},

	drawerWired: function(c) {
		var self = this, r = this.listRate(c), shared = c.shared ? this.st.devRates[c.port] : null;
		var theirs = this.theirs(c), ours = c.shared && !!r && !theirs;
		var counting = this.st.traffic;
		var title = this.drawerWho(c);
		var rename = this.el.renameBtn = this.canWrite ? E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.startRename(c); } }, [ icon('pencil'), E('span', {}, [ c.alias ? _('Rename', 'vantage') : _('Name this device') ]) ]) : '';
		var speed = c.speed ? model.speedLabel(c.speed) : fmt.DASH;
		var body = [
			/* a paired access point's host: no LuCI page of this device is
			   about it, and none of the access point's is linked (its
			   address is text only) */
			E('div', { 'class': 'vt-dactions' }, [ rename, c.ap ? '' : this.pageLink(insight.PAGES.network, _('Interfaces')) ]),
			this.el.renameSlot = E('div', { 'class': 'vt-rename-slot' }),
			c.ap ? this.section(_('Connection'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('Access point'), [ sens(c.ap.name), c.ap.addr ? E('small', { 'class': 'vt-sens' }, [ c.ap.addr ]) : '', alsoLine(c.ap) ]),
				kv(_('Port'), c.ap.port, true),
				kv(_('Link', 'vantage'), c.ap.speed ? model.speedLabel(c.ap.speed) : fmt.DASH),
				kv(_('Traffic'), r ? '↓ ' + fmt.bits(r.tx) + ' · ↑ ' + fmt.bits(r.rx) : E('span', { 'class': 'vt-muted' }, [ _('not reported') ]))
			]) ]) : this.section(_('Connection'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('Port'), typeof c.port === 'string' && c.port ? this.portRef(c.port) : c.port, true),
				kv(_('Link', 'vantage'), c.carrier === false ? _('down') : c.shared ? [ _('Shared by %d devices').format(c.peers),
					E('small', {}, [ c.switch ? _('behind %s, VLAN %d').format(c.switch.name, c.switch.vlan) : _('the port: %s').format(speed) ]) ]
					: c.switchPort ? [ speed, E('small', {}, [ _('switch port %s').format(c.switchPort) ]) ] : speed),
				c.switch ? kv(_('Switch ports'), switchLines(c.switch).map(function(l) { return E('div', {}, [ l ]); })) : '',
				kv(_('Traffic'), theirs ? [
					'↓ ' + fmt.bits(r.tx) + ' · ↑ ' + fmt.bits(r.rx),
					E('small', {}, [].concat(sensFmt(_('Counted by %s on its port %s'), [ sens(theirs.name), theirs.port ]))),
					shared ? E('small', {}, [ _('the port in total: %s').format('↓ ' + fmt.bits(shared.tx) + ' · ↑ ' + fmt.bits(shared.rx)) ]) : ''
				] : ours ? [
					'↓ ' + fmt.bits(r.tx) + ' · ↑ ' + fmt.bits(r.rx),
					E('small', {}, [ this.trafficEvery() ]),
					E('small', {}, [ _('Not counted: traffic with devices on the same network') ])
				].concat(this.trafficNotes().map(function(n) { return E('small', {}, [ n ]); }), [
					shared ? E('small', {}, [ _('the port in total: %s').format('↓ ' + fmt.bits(shared.tx) + ' · ↑ ' + fmt.bits(shared.rx)) ]) : ''
				]) : c.shared || (c.mixed && !r) ? [
					E('span', { 'class': 'vt-muted' }, [ _('Not counted per device on a shared port') ])
				].concat(counting && counting.acct === false ? [ E('small', {}, [ _('Connection accounting is off on this router: per-device traffic counts nothing') ]) ] : [], [
					shared ? E('small', {}, [ _('the port in total: %s').format('↓ ' + fmt.bits(shared.tx) + ' · ↑ ' + fmt.bits(shared.rx)) ]) : ''
				]) : r ?'↓ ' + fmt.bits(r.tx) + ' · ↑ ' + fmt.bits(r.rx) : _('measuring')),
				kv(_('Network'), [ c.network || c.bridge || fmt.DASH, c.vlan != null ? E('small', {}, [ _('VLAN %d').format(c.vlan) ]) : '' ]),
				kv(_('Last heard'), c.seen == null ? _('static entry') : fmt.ago(c.seen * 1000))
			].concat(c.behind ? [ kv(_('Access point'), [ sens(c.behind.name), E('small', {}, [ _('its port %s').format(c.behind.port) ]), alsoLine(c.behind) ]) ] : [])) ]),
			this.recentMovesSection(c, true),
			this.section(_('Identity', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('MAC address'), this.copyLine(c.macLabel), true),
				c.own ? kv(_('Access point'), [ sens(c.own.name), E('small', {}, [].concat(this.ownText(c.own, true))) ]) : '',
				kv(_('Address type'), c.isPrivate ? _('Private address (randomised by the device)') : (c.vendor ? _('Globally unique · %s').format(c.vendor) : _('Globally unique'))),
				kv(_('IP addresses'), c.ips && c.ips.length ? c.ips.map(this.addrLine, this) : E('span', { 'class': 'vt-muted' }, [ _('not known to this device') ]), true),
				madeName(c) ? '' : kv(_('Name from'), this.sourceText(c))
			]) ])
		];
		return { title: title, body: body };
	},

	/* a named device that is not connected: what is known of it, and its
	   name to change or remove as for one that is */
	drawerOffline: function(c) {
		var self = this;
		var rename = this.el.renameBtn = this.canWrite ? E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.startRename(c); } }, [ icon('pencil'), E('span', {}, [ _('Rename', 'vantage') ]) ]) : '';
		/* the vendor table comes only when a name needs it: here for these details */
		if (!c.isPrivate) this.loadOui();
		return { title: this.drawerWho(c), body: [
			E('div', { 'class': 'vt-banner vt-banner-muted' }, [ icon('info'), E('span', {}, [ _('Not connected right now. A wired device that stays quiet is forgotten after about five minutes.') ]) ]),
			E('div', { 'class': 'vt-dactions' }, [ rename ]),
			this.el.renameSlot = E('div', { 'class': 'vt-rename-slot' }),
			this.recentMovesSection(c, true),
			this.section(_('Identity', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
				kv(_('MAC address'), sens(c.macLabel), true),
				kv(_('Address type'), c.isPrivate ? _('Private address (randomised by the device)') : (c.vendor ? _('Globally unique · %s').format(c.vendor) : _('Globally unique'))),
				c.ips.length ? kv(_('Last address'), sens(c.ips.join('\n')), true) : '',
				c.lastSeen != null ? kv(_('Last seen'), [ fmt.ago(Date.now() - c.lastSeen), E('small', {}, [ new Date(c.lastSeen).toLocaleTimeString() ]) ]) : '',
				kv(_('Name from'), this.sourceText(c))
			]) ])
		] };
	},

	recentMovesSection: function(c, onlyWithMoves) {
		var info = this.m && this.m.apMoves;
		if (!info || !c || !c.mac) return '';
		var list = info.byMac[c.mac] || [], count5m = info.recent5m[c.mac] || 0, gaps = info.gaps || [];
		if (onlyWithMoves ? !list.length : ((this.m.accessPoints || []).length < 2 && !list.length)) return '';
		var entries = list.map(function(m) { return { kind: 'move', age: m.age, item: m }; });
		if (list.length || gaps.length) {
			gaps.forEach(function(g) { entries.push({ kind: 'gap', age: g.age, item: g }); });
		}
		entries.sort(function(a, b) { return a.age - b.age; });
		return this.section(_('Recent moves'), [
			E('p', { 'class': 'vt-dmove-note' }, [
				_('Inferred between paired access points over the last 30 minutes; this router’s own Wi-Fi is not included.')
			]),
			count5m >= model.AP_BOUNCE_MIN ? E('div', { 'class': 'vt-banner vt-banner-warn' }, [
				icon('warn'),
				E('span', {}, [ _('At least %d moves between paired access points in the last 5 minutes.').format(count5m) ])
			]) : '',
			entries.length ? E('ul', { 'class': 'vt-dmove-list' }, entries.map(function(e) {
				if (e.kind === 'gap') {
					return E('li', { 'class': 'vt-dmove-row vt-dmove-gap' }, [
						E('span', { 'class': 'vt-dmove-path vt-muted' }, [
							_('Paused for %s while no dashboard was open').format(fmt.duration(e.item.duration))
						]),
						E('span', { 'class': 'vt-dmove-age vt-tn' }, [ fmt.ago(e.item.age * 1000) ])
					]);
				}
				var m = e.item;
				return E('li', { 'class': 'vt-dmove-row' }, [
					E('span', { 'class': 'vt-dmove-path' }, [
						sens(m.fromName),
						E('span', { 'class': 'vt-muted', 'aria-hidden': 'true' }, [ ' → ' ]),
						sens(m.toName)
					]),
					m.band ? bandBadge(m.band) : '',
					E('span', { 'class': 'vt-dmove-age vt-tn' }, [ fmt.ago(m.age * 1000) ])
				]);
			})) : E('p', { 'class': 'vt-dmove-empty vt-muted' }, [ _('No moves recorded in the last 30 minutes.') ])
		], 'vt-dmoves');
	},

	sourceText: function(c) {
		switch (c.nameSource) {
		case 'alias': return _('Your name for this device');
		case 'dns': return _('Reverse DNS of its address');
		case 'mdns': return _('mDNS announcement');
		case 'dhcp': return _('DHCP hostname');
		case 'wps': return _('The name the device announces (WPS)');
		}
		return _('Nothing better known');
	},

	ring: function(score) {
		var s = svgRoot('vt-ring-svg', '0 0 36 36');
		var c = 2 * Math.PI * 15.5, f = Math.max(0, Math.min(100, score)) / 100 * c;
		var track = document.createElementNS(SVGNS, 'circle');
		track.setAttribute('cx', '18'); track.setAttribute('cy', '18'); track.setAttribute('r', '15.5');
		track.setAttribute('class', 'vt-ring-track');
		var arc = document.createElementNS(SVGNS, 'circle');
		arc.setAttribute('cx', '18'); arc.setAttribute('cy', '18'); arc.setAttribute('r', '15.5');
		arc.setAttribute('class', 'vt-ring-arc');
		arc.setAttribute('stroke-dasharray', f.toFixed(2) + ' ' + c.toFixed(2));
		s.appendChild(track);
		s.appendChild(arc);
		return s;
	},

	/* inline alias editor; Enter saves, Escape cancels, empty clears */
	startRename: function(c) {
		var self = this;
		this.nameForm({ editing: { mac: c.mac }, value: c.alias || '', icon: (this.aliases[c.mac] && this.aliases[c.mac].icon) || null, icons: names.ICONS,
			placeholder: _('e.g. Living room TV', 'vantage'), label: _('Device name', 'vantage'), group: _('Device type', 'vantage'),
			save: function(name, ic) { return self.saveAlias(c.mac, name, ic); } });
	},

	/* a port's name (#196), in the same form: what the port leads to, its
	   icon a station's or an access point's */
	startPortRename: function(dev) {
		var self = this, named = this.portName(dev);
		this.nameForm({ editing: { port: dev }, value: named ? named.name : '', icon: named ? named.icon : null, icons: names.PORT_ICONS,
			placeholder: _('e.g. Upstairs access point'), label: _('Port name'), group: _('What the port leads to'),
			save: function(name, ic) { return self.savePort(dev, name, ic); } });
	},

	/* The name form in the drawer's slot. o: editing (what ui.editing
	   holds while it is open), value and icon (the stored ones), icons
	   (to pick from), placeholder, label, group (the picks' name), save
	   (name, icon) -> Promise<true | false | error text> */
	nameForm: function(o) {
		var self = this, slot = this.el.renameSlot, chosen = { icon: o.icon };
		/* this editor, and no other one opened later (for another client,
		   or for this one again) */
		var me = this.ui.editing = o.editing;
		var err = E('p', { 'class': 'vt-form-err', 'role': 'alert', 'hidden': 'hidden' });
		var input = E('input', { 'type': 'text', 'class': 'vt-rename-input vt-sens', 'maxlength': String(names.NAME_MAX * 2), 'autocomplete': 'off',
			'placeholder': o.placeholder, 'aria-label': o.label });
		input.value = o.value;
		var labels = {
			ap: _('ap', 'vantage-icon'), phone: _('phone', 'vantage-icon'), laptop: _('laptop', 'vantage-icon'),
			tablet: _('tablet', 'vantage-icon'), desktop: _('desktop', 'vantage-icon'), tv: _('tv', 'vantage-icon'),
			speaker: _('speaker', 'vantage-icon'), printer: _('printer', 'vantage-icon'), camera: _('camera', 'vantage-icon'),
			console: _('console', 'vantage-icon'), watch: _('watch', 'vantage-icon'), iot: _('iot', 'vantage-icon'),
			router: _('router', 'vantage-icon'), device: _('device', 'vantage-icon'),
			nas: _('NAS'), vacuum: _('Robot vacuum'), humidifier: _('Humidifier'), printer3d: _('3D printer'),
			mediaserver: _('Media server'), homeassistant: _('Home Assistant'), fridge: _('Refrigerator'), oven: _('Oven'),
			netswitch: _('Network switch'), server: _('Rack server'), sbc: _('Single-board computer'),
			dish: _('Satellite dish'), cctv: _('Security camera'), doorbell: _('Video doorbell'),
			plug: _('Smart plug'), thermostat: _('Thermostat'), aircon: _('Air conditioner'),
			washer: _('Washing machine'), solar: _('Solar panel'), car: _('Car'),
			headphones: _('Headphones'), ereader: _('E-reader')
		};
		var iconName = E('span', { 'class': 'vt-icon-name' });
		function showIcon(id) {
			txt(iconName, id ? (labels[id] || id) : _('Automatic'));
		}
		showIcon(chosen.icon);
		var iconBtns = o.icons.map(function(ic) {
			var label = labels[ic] || ic;
			return E('button', { 'type': 'button', 'class': 'vt-icon-pick', 'data-icon': ic,
				'title': label, 'aria-label': label, 'aria-pressed': String(chosen.icon === ic),
				'mouseenter': function() { showIcon(ic); },
				'mouseleave': function() { showIcon(chosen.icon); },
				'focus': function() { showIcon(ic); },
				'blur': function() { showIcon(chosen.icon); },
				'click': function(ev) {
					chosen.icon = chosen.icon === ic ? null : ic;
					showIcon(chosen.icon);
					iconBtns.forEach(function(b) { b.setAttribute('aria-pressed', String(b.getAttribute('data-icon') === chosen.icon)); });
				} }, [ icon(ic) ]);
		});
		function save() {
			/* one save at a time: Enter does not pass the disabled button */
			if (saveBtn.disabled) return;
			var v = names.validateAlias(input.value);
			if (!v.ok) { txt(err, v.error); err.hidden = false; input.focus(); return; }
			saveBtn.disabled = true;
			o.save(v.value, chosen.icon).then(function(ok) {
				saveBtn.disabled = false;
				if (typeof ok === 'string') { txt(err, ok); err.hidden = false; return; }
				if (!ok) { txt(err, _('Could not save the name (no permission or the device refused it).')); err.hidden = false; return; }
				/* a save that finishes late: its name shows for its client
				   (the page is rebuilt), and an editor opened since keeps
				   its form (paintDrawer leaves an open one alone) */
				if (self.ui.editing === me) self.ui.editing = null;
				self.rerender();
			});
		}
		/* the details are painted anew: the keyboard goes back to their
		   control for the name (el.renameBtn, as they built it now) */
		function cancel() {
			self.ui.editing = null; dom.content(slot, []); self.paintDrawer();
			if (self.el.renameBtn) self.el.renameBtn.focus();
		}
		input.addEventListener('keydown', function(ev) {
			if (ev.key === 'Enter') { ev.preventDefault(); save(); }
		});
		var saveBtn = E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-primary', 'click': save }, [ _('Save') ]);
		/* Escape ends the form from any of its controls, the text field or
		   a button: left to the page (handleKey) it would close the details */
		dom.content(slot, [ E('div', { 'class': 'vt-rename', 'keydown': function(ev) {
			if (ev.key === 'Escape') { ev.preventDefault(); ev.stopPropagation(); cancel(); }
		} }, [
			E('label', { 'class': 'vt-rename-label' }, [ _('Name'), input ]),
			E('div', { 'class': 'vt-icon-caption' }, [ E('span', {}, [ _('Icon') ]), iconName ]),
			E('div', { 'class': 'vt-icon-picks', 'role': 'group', 'aria-label': o.group }, iconBtns),
			err,
			E('div', { 'class': 'vt-rename-actions' }, [
				saveBtn,
				E('button', { 'type': 'button', 'class': 'vt-btn', 'click': cancel }, [ _('Cancel') ]),
				o.value ? E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { input.value = ''; save(); } }, [ _('Remove name') ]) : '',
				E('span', { 'class': 'vt-hint' }, [ _('Stored on this device in /etc/config/vantage') ])
			])
		]) ]);
		input.focus();
	},

	/* #110: whether a station's weak signal stays out of the warnings; a
	   checkbox for a login that may name stations, else a line when set */
	quietRow: function(c, on) {
		var self = this, key = names.normMac(c.mac), busy = this.quietBusy || {}, said = this.quietSaid || {};
		if (!this.canWrite) return on ? E('p', { 'class': 'vt-quiet vt-muted' }, [ _('Its weak signal is left out of the warnings.') ]) : '';
		var box = E('input', { 'type': 'checkbox' });
		/* the drawer is rebuilt on every poll: what is under way and what
		   the last attempt said come from the view, not this row */
		box.checked = on;
		box.disabled = !!busy[key];
		box.addEventListener('change', function() { box.disabled = true; self.saveQuiet(c.mac, box.checked); });
		return E('label', { 'class': 'vt-quiet' }, [ box, E('span', {}, [ _('Don\'t warn about its signal') ]),
			E('span', { 'class': 'vt-quiet-err', 'role': 'status' }, [ said[key] || '' ]) ]);
	},

	drawerRadio: function(id) {
		var self = this, r = this.m.radios.filter(function(x) { return x.id === id; })[0];
		if (!r) return { title: [ E('span', { 'class': 'vt-drawer-name' }, [ _('Unknown radio') ]) ], body: [ E('p', { 'class': 'vt-empty-inline' }, [ _('This radio is not reported any more.') ]) ] };
		var rr = this.st.radioRates[r.id], ins = this.st.radioInsights[r.id] || { notes: [] };
		var clients = this.m.clients.filter(function(c) { return c.radio === r.id && !c.peer; });
		return {
			title: [ E('span', { 'class': 'vt-drawer-ico' }, [ icon('radio') ]), E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name' }, [ r.bandLabel + ' · ' + (r.gen || r.id) ]),
				E('div', { 'class': 'vt-drawer-sub vt-mono' }, [ r.id + (r.htmode ? ' · ' + r.htmode : '') ])
			]) ],
			body: [
				E('div', { 'class': 'vt-dactions' }, [ this.pageLink(insight.PAGES.wireless, _('Radio settings')) ]),
				E('div', { 'class': 'vt-dgrid' }, [
					E('div', { 'class': 'vt-dcard' }, [ E('div', { 'class': 'vt-dcard-label' }, [ _('Channel') ]), E('div', { 'class': 'vt-dcard-value' }, [ r.channel ? String(r.channel) : fmt.DASH ]), E('div', { 'class': 'vt-dcard-sub' }, [ [ r.width ? _('%s MHz').format(r.width) : null, r.freq ? fmt.mhz(r.freq) : null ].filter(Boolean).join(' · ') ]) ]),
					E('div', { 'class': 'vt-dcard' }, [ E('div', { 'class': 'vt-dcard-label' }, [ _('Traffic') ]), E('div', { 'class': 'vt-dcard-value' }, [ rr ? fmt.bits(rr.tx + rr.rx) : fmt.DASH ]), E('div', { 'class': 'vt-dcard-sub vt-tn' }, [ rr ? '↓ ' + fmt.bits(rr.tx) + ' · ↑ ' + fmt.bits(rr.rx) : '' ]), sparkline(this.st.hist.net[r.id] || [], [ 2, 1 ], 0, 'vt-spark-' + (r.band || 'x'), { min: 1000, scale: bitsLabel, ceil: rateCeil }) ])
				]),
				ins.notes.length ? E('ul', { 'class': 'vt-notes' }, ins.notes.map(function(n) { return E('li', { 'class': 'vt-note vt-note-' + n.level }, [ icon(n.level === 'warn' ? 'warn' : 'info', 'vt-ico-sm'), E('span', {}, [ n.text ]) ]); })) : '',
				this.section(_('Radio', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
					kv(_('Status'), r.disabled ? _('Disabled') : r.up ? _('Up', 'vantage') : _('Down', 'vantage')),
					kv(_('Mode'), [ r.htmode || fmt.DASH, r.hwmodes ? E('small', {}, [ r.hwmodes ]) : '' ]),
					kv(_('Centre frequency'), r.spectrum ? _('%d MHz (%d–%d MHz)').format(r.spectrum.centre, r.spectrum.lo, r.spectrum.hi) : fmt.DASH),
					kv(_('Tx power'), r.txpower != null ? _('%s dBm').format(r.txpower) + (r.txpowerCfg != null && r.txpowerCfg !== r.txpower ? ' ' + _('(configured %d dBm, limited by regulatory rules)').format(r.txpowerCfg) : '') : fmt.DASH),
					/* a placeholder from the driver says why there is none */
					r.noise != null ? kv(_('Noise floor'), fmt.dbm(r.noise))
						: r.noiseRaw != null ? kv(_('Noise floor'), E('span', { 'class': 'vt-muted' }, [ _('not reported (driver placeholder %s)').format(fmt.dbm(r.noiseRaw)) ])) : '',
					kv(_('Country'), r.country || fmt.DASH)
				]) ]),
				this.section(_('Clients on this radio'), clients.length ? [ E('div', { 'class': 'vt-dlist' }, clients.map(function(c) {
					return E('button', { 'type': 'button', 'class': 'vt-dlist-row', 'data-mac': c.mac, 'click': function() { self.openDrawer('client', c.mac); } }, [
						avatar(c, true), E('span', { 'class': 'vt-dlist-name vt-sens' }, [ c.name ]),
						E('span', { 'class': 'vt-signal' }, [ signalGlyph(c.level), E('span', { 'class': 'vt-tn' }, [ fmt.dbm(c.signal) ]) ])
					]);
				})) ] : [ E('p', { 'class': 'vt-empty-inline' }, [ _('No clients connected') ]) ])
			]
		};
	},

	/* A port (#196): what its cell of the Ports tile says, in full, the
	   wired hosts learned on it, and its name: what it leads to, set or
	   removed here by a login that may name things (startPortRename). id:
	   a port of the tile, or the device a wired host was learned on where
	   that is none of them (a swconfig VLAN's, a network's own port). The
	   name is the device's: a swconfig chip's port has none, its hosts
	   being its VLAN's device's. Where the hosts cannot be told apart by
	   port, none are listed */
	drawerPort: function(id) {
		var self = this, m = this.m, st = this.st;
		var p = (m.ports || []).filter(function(x) { return x.id === id; })[0] || null;
		var dev = p ? p.dev : id, key = p && p.sw ? null : id;
		/* a swconfig port that is the one port of several VLANs has the
		   hosts of each one's device */
		var devs = p ? p.devs : [ id ];
		var hosts = (m.wiredHosts || []).filter(function(c) { return !c.ap && devs.indexOf(c.port) >= 0; });
		/* the wired list filters by one device: a control for each with hosts */
		var listed = devs.filter(function(d) { return hosts.some(function(c) { return c.port === d; }); });
		var named = key ? this.portName(key) : null;
		var title = function(name, sub) {
			return [ E('span', { 'class': 'vt-drawer-ico' }, [ icon(named && named.icon ? named.icon : 'port') ]), E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name' }, [ name ]), E('div', { 'class': 'vt-drawer-sub vt-mono' }, [ sub ]) ]) ];
		};
		/* a device the poll does not report (portHere): said of this
		   port, whatever else is reported. Its name, kept in the config,
		   can be removed here by a login that may name things
		   (dropPortName), where the poll can tell that the port is away
		   (portAway): nothing else leads to it */
		var drop = this.portDrop && this.portDrop.dev === id ? this.portDrop : null;
		if (!p && !hosts.length && !this.portHere(id)) return { title: title(named ? named.name : id, named ? id : _('Port')), body: [
			E('p', { 'class': 'vt-empty-inline' }, [ _('This port is not reported right now.') ])
		].concat(drop && drop.said ? [ E('p', { 'class': 'vt-form-err', 'role': 'alert' }, [ drop.said ]) ] : [],
			named && this.canWrite && names.validPortDev(id) && this.portAway(id) ? [ E('div', { 'class': 'vt-rename-actions' }, [
				E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.dropPortName(id); } }, [ _('Remove name') ]),
				E('span', { 'class': 'vt-hint' }, [ _('Stored on this device in /etc/config/vantage') ])
			]) ] : []) };
		/* a line's device that is no port of the tile (a VLAN of a swconfig
		   switch, opened from its gateway's details) is the line's too */
		var up = p ? null : (m.uplinks || []).filter(function(u) { return u.dev === id || u.statsDev === id; })[0] || null;
		var line = p ? p.lines.length > 0 : !!up, c = p ? p.counters : null, counted = [];
		var r = p ? (p.link && !p.sw ? st.devRates[p.id] || null : null) : st.devRates[id] || null;
		if (c && (c.rxErrors || c.txErrors)) counted.push(_('Errors: %s in · %s out').format(fmt.count(c.rxErrors), fmt.count(c.txErrors)));
		if (c && (c.rxDropped || c.txDropped)) counted.push(_('Dropped: %s in · %s out').format(fmt.count(c.rxDropped), fmt.count(c.txDropped)));
		if (c && c.collisions) counted.push(_('Collisions: %s').format(fmt.count(c.collisions)));
		var rename = this.el.renameBtn = this.canWrite && key && names.validPortDev(key) ? E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.startPortRename(key); } },
			[ icon('pencil'), E('span', {}, [ named ? _('Rename', 'vantage') : _('Name this port') ]) ]) : '';
		/* luci.vantage wired listed no bridge's hosts (crowded): who is on
		   a bridge's port is not known. A network's own port has its
		   hosts from the neighbours, whatever the bridges hold */
		var crowded = !!(this.lastRaw && this.lastRaw.fdbCrowded) && !devs.some(function(d) { return (m.routedDevs || []).indexOf(d) >= 0; });
		/* PORT_HOSTS of its hosts, and the way to the rest: the Clients
		   tile's wired list, or here where the layout hides that tile
		   (kept open in ui.drawer, so until the drawer shows another) */
		var tile = this.el.clients, away = !!tile && !tile.getClientRects().length, open = this.ui && this.ui.drawer;
		var more = open && open.all && open.kind === 'port' && open.id === id ? 0 : Math.max(0, hosts.length - PORT_HOSTS);
		var ways = away ? (more ? [ E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() {
			if (!self.ui.drawer) return;
			self.ui.drawer.all = true;
			self.paintDrawer();
			var row = self.el.drawerBody.querySelectorAll('.vt-dlist-row')[PORT_HOSTS];
			if (row) row.focus();
		} }, [ _('+%d more').format(more) ]) ] : []) : listed.map(function(d) {
			return E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.closeDrawer(); self.showWired(d); } }, [ _('Show the devices on %s').format(d) ]);
		}).concat(more ? [ E('span', { 'class': 'vt-hint' }, [ _('+%d more').format(more) ]) ] : []);
		return {
			title: title(named ? named.name : p ? p.name : id, p && p.sw ? _('Port %s of %s').format(p.sw.num, p.sw.name) : named ? id : _('Port')),
			body: [
				E('div', { 'class': 'vt-dactions' }, [ rename, this.pageLink(insight.PAGES.network, _('Interfaces')) ]),
				this.el.renameSlot = E('div', { 'class': 'vt-rename-slot' }),
				this.section(_('Connection'), [ E('dl', { 'class': 'vt-kvs' }, [
					p ? kv(_('Link', 'vantage'), p.link === null ? fmt.DASH : !p.link ? _('No link') : p.speed ? model.speedLabel(p.speed) : _('link up')) : '',
					/* as the cell counts: ↓ to the devices on the port; on a line's port, from the internet */
					p && p.sw ? '' : kv(_('Traffic'), r ? (line ? '↓ ' + fmt.bits(r.rx) + ' · ↑ ' + fmt.bits(r.tx) : '↓ ' + fmt.bits(r.tx) + ' · ↑ ' + fmt.bits(r.rx)) : fmt.DASH),
					line ? kv(_('Uplink', 'vantage'), p ? p.lines.join(', ') : up.iface) : ''
				]) ]),
				counted.length ? this.section(_('Counters since boot'), counted.map(function(t) { return E('p', { 'class': 'vt-dline vt-tn' }, [ t ]); })) : '',
				dev ? this.section(_('Devices on this port'), hosts.length ? [ E('div', { 'class': 'vt-dlist' }, hosts.slice(0, hosts.length - more).map(function(h) {
					return E('button', { 'type': 'button', 'class': 'vt-dlist-row', 'data-mac': h.mac, 'click': function() { self.openDrawer('client', h.mac); } }, [ avatar(h, true), E('span', { 'class': 'vt-dlist-name vt-sens' }, [ h.name ]) ]);
				})), ways.length ? E('div', { 'class': 'vt-dactions' }, ways) : '' ] : crowded ? [
					E('p', { 'class': 'vt-empty-inline' }, [ _('Too many devices to list') ]),
					E('p', { 'class': 'vt-empty-inline' }, [ _('The bridges have learned so many addresses that listing them here would strain this device.') ])
				] : [ E('p', { 'class': 'vt-empty-inline' }, [ _('No devices heard on this port') ]) ]) : ''
			]
		};
	},

	/* the main line (id ''), whichever interface it is, or one line by
	   its interface: still that one after a failover makes it the main
	   line, and said to be down when it is no line any more (never
	   another interface under its name) */
	drawerUplink: function(id) {
		var self = this, m = this.m, st = this.st, lines = m.uplinks || [];
		var up = id ? lines.filter(function(x) { return x.iface === id; })[0] : m.uplink;
		var main = !!(up && up === m.uplink), key = up ? lineKey(up) : null;
		var r = main ? st.uplinkRate : (up && st.extraChips && st.extraChips[key] ? st.extraChips[key].rate : model.lineRate(up, st.devRates));
		var hist = key ? st.hist.net[key] : null, several = lines.length > 1;
		var bad = lineBad(up, st, main), badRx = bad && bad.rx, badTx = bad && bad.tx;
		var families = up && up.families || [];
		var gates = families.length > 1 ? families.map(function(f) { return f.gateway; }).filter(Boolean) : up && up.gateway ? [ up.gateway ] : [];
		var metrics = families.length > 1 ? families.map(function(f) {
			return (f.family === 6 ? _('IPv6') : _('IPv4')) + ' ' + f.metric;
		}).join(' · ') : up && up.metric != null ? String(up.metric) : fmt.DASH;
		var tunR = up && up.tunnel ? st.devRates[up.tunnel.dev] || null : null;
		function errors(n) { return fmt.N_(n, '%s error', '%s errors').format(fmt.count(n)); }
		if (id && !up) return {
			title: [ E('span', { 'class': 'vt-drawer-ico' }, [ icon('globe') ]), E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name' }, [ _('Uplink · %s').format(id) ])
			]) ],
			body: [
				E('div', { 'class': 'vt-dactions' }, [ this.pageLink(insight.PAGES.network, _('Interfaces')) ]),
				E('p', { 'class': 'vt-empty-inline' }, [ _('This line is down or has no default route now.') ])
			]
		};
		if (!up) return { title: [ E('span', { 'class': 'vt-drawer-name' }, [ _('Uplink', 'vantage') ]) ], body: [ E('p', { 'class': 'vt-empty-inline' }, [ _('No interface with a route is up.') ]) ] };
		var s = up.stats || {};
		/* a router behind another NAT (model.lineNat): said here, plain,
		   and in no health check: it is how the line is, not a fault */
		var nat = model.lineNat(up);
		var natText = nat === 'private' ? sensFmt(_('This line has a private address (%s): another router, or the provider, translates addresses in front of this one (double NAT). Port forwards can be reached from the internet only where that one passes them on.'), [ sens(lineAddr(up)) ])
			: nat === 'shared' ? sensFmt(_('This line has a shared address (%s): the provider translates addresses for many customers (carrier-grade NAT). Port forwards cannot be reached from the internet over IPv4.'), [ sens(lineAddr(up)) ]) : null;
		var viaParent = !!(up.vlanParent && up.statsDev === up.vlanParent);
		var countDev = viaParent ? up.statsDev : up.dev;
		var notes = [];
		if (badRx || badTx) notes.push([ explainUnreliable(badRx || badTx) ]);
		if (natText) notes.push([].concat(natText));
		return {
			title: [ E('span', { 'class': 'vt-drawer-ico' }, [ icon('globe') ]), E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name' }, [ _('Uplink · %s').format(up.iface) ]),
				E('div', { 'class': 'vt-drawer-sub vt-mono' }, [ up.l3dev + (up.dev !== up.l3dev ? ' → ' + up.dev : (viaParent && up.statsDev !== up.l3dev ? ' → ' + up.statsDev : '')) ])
			]) ],
			body: [
				E('div', { 'class': 'vt-dactions' }, [ this.pageLink(insight.PAGES.network, _('Interfaces')), this.pageLink(insight.PAGES.realtime, _('Realtime graphs')) ]),
				E('div', { 'class': 'vt-dgrid' }, [
					E('div', { 'class': 'vt-dcard' }, [ E('div', { 'class': 'vt-dcard-label' }, [ _('From network') ]), E('div', { 'class': 'vt-dcard-value' }, [ badRx ? _('Unavailable') : (r && rateFinite(r.rx) ? fmt.bits(r.rx) : fmt.DASH) ]), E('div', { 'class': 'vt-dcard-sub' }, [ badRx ? shortUnreliable(badRx) : _('received on %s').format(countDev) ]) ]),
					E('div', { 'class': 'vt-dcard' }, [ E('div', { 'class': 'vt-dcard-label' }, [ _('To network') ]), E('div', { 'class': 'vt-dcard-value' }, [ badTx ? _('Unavailable') : (r && rateFinite(r.tx) ? fmt.bits(r.tx) : fmt.DASH) ]), E('div', { 'class': 'vt-dcard-sub' }, [ badTx ? shortUnreliable(badTx) : _('sent on %s').format(countDev) ]) ])
				]),
				E('div', { 'class': 'vt-dspark' }, [ sparkline(hist || [], [ 1, 2 ], 0, 'vt-spark-up', { min: 1000, scale: bitsLabel, ceil: rateCeil }) ]),
				notes.length ? E('ul', { 'class': 'vt-notes' }, notes.map(function(n) {
					return E('li', { 'class': 'vt-note vt-note-info' }, [ icon('info', 'vt-ico-sm'), E('span', {}, n) ]);
				})) : '',
				this.section(_('Link', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, [
					kv(_('Carrier'), up.carrier === false ? _('No link') : _('Up', 'vantage')),
					kv(_('Speed', 'vantage'), model.speedLabel(up.portLink ? up.portLink.speed : up.speed)),
					kv(_('Protocol'), up.proto || fmt.DASH),
					kv(_('Interface up for'), up.uptime != null ? fmt.duration(up.uptime) : fmt.DASH),
					/* a full-tunnel VPN over this line: ordinary traffic goes through it */
					up.tunnel ? kv(_('Tunnel'), up.tunnel.iface + (up.tunnel.proto ? ' · ' + up.tunnel.proto : '')) : '',
					up.tunnel ? kv(_('In the tunnel'), tunR ? '↓ ' + fmt.bits(tunR.rx) + ' · ↑ ' + fmt.bits(tunR.tx) : fmt.DASH) : '',
					m.proxies && m.proxies.length ? kv(_('Proxies'), m.proxies.map(function(p) {
						var state = p.running ? _('running', 'vantage') : _('stopped', 'vantage');
						var link = p.page ? self.pageLink(p.page, p.name) : '';
						return E('div', { 'class': 'vt-dproxy' }, [ link || E('span', {}, [ p.name ]), ' ', E('small', {}, [ state ]) ]);
					})) : ''
				]) ]),
				this.uplinkProviderSection(up, m.uplinkProvider),
				this.section(_('Addresses'), [ E('dl', { 'class': 'vt-kvs' }, [
					kv(_('IPv4'), up.ipv4.length ? up.ipv4.map(this.addrLine, this) : fmt.DASH, true),
					kv(_('IPv6'), up.ipv6.length ? up.ipv6.map(this.addrLine, this) : fmt.DASH, true),
					/* the prefix the provider delegated, where there is one */
					up.prefix6 && up.prefix6.length ? kv(_('IPv6 prefix'), sens(up.prefix6.join('\n')), true) : '',
					gates.length || !up.configuredGateway ? kv(_('Gateway'), gates.length ? gates.map(this.addrLine, this) : fmt.DASH, true) : '',
					up.configuredGateway ? kv(_('Configured gateway'), this.addrLine(up.configuredGateway), true) : '',
					several ? kv(_('Route metric'), metrics, true) : '',
					up.configuredMetric != null ? kv(_('Configured metric'), String(up.configuredMetric), true) : '',
					kv(_('DNS'), up.dns.length ? up.dns.map(this.addrLine, this) : fmt.DASH, true)
				]) ]),
				this.section(_('Counters since boot'), [ E('dl', { 'class': 'vt-kvs' }, [
					kv(_('Received', 'vantage'), fmt.bytes(s.rx_bytes) + ' · ' + errors(+s.rx_errors || 0)),
					kv(_('Sent', 'vantage'), fmt.bytes(s.tx_bytes) + ' · ' + errors(+s.tx_errors || 0)),
					kv(_('Dropped', 'vantage'), _('%s in · %s out').format(fmt.count(+s.rx_dropped || 0), fmt.count(+s.tx_dropped || 0)))
				]) ])
			]
		};
	},

	uplinkProviderSection: function(up, prov) {
		var ann = prov && up && prov.byIface ? prov.byIface[up.iface] : null;
		if (!ann || (!ann.role && ann.share4 == null && ann.share6 == null && !ann.health && !ann.note)) return '';
		function pct(v) { return fmt.pct(v, v % 1 ? 1 : 0); }
		var role = ann.role === 'primary' ? _('Primary', 'vantage')
			: ann.role === 'overflow' ? _('Overflow', 'vantage')
			: ann.role === 'standby' ? _('Standby', 'vantage') : null;
		var healthWord = ann.health === 'ok' ? _('Healthy', 'vantage')
			: ann.health === 'warn' ? _('Degraded', 'vantage')
			: ann.health === 'err' ? _('Failed', 'vantage') : null;
		var shareVal = ann.share4 != null && ann.share6 != null
			? (ann.share4 === ann.share6 ? _('%s of new connections').format(pct(ann.share4))
				: [ _('%s of new IPv4 connections').format(pct(ann.share4)), E('small', {}, [ _('%s of new IPv6 connections').format(pct(ann.share6)) ]) ])
			: ann.share4 != null ? _('%s of new IPv4 connections').format(pct(ann.share4))
			: ann.share6 != null ? _('%s of new IPv6 connections').format(pct(ann.share6)) : null;
		var source = _('%s (%s)').format(_(prov.title), prov.id);
		return this.section(_('Load balancing'), [ E('dl', { 'class': 'vt-kvs' }, [
			role || healthWord ? kv(_('Role'), ann.health
				? E('span', { 'class': 'vt-up-prov-line' }, [
					E('span', { 'class': 'vt-up-prov-dot vt-up-prov-' + ann.health }),
					E('span', {}, [ role || healthWord ])
				]) : role) : '',
			shareVal ? kv(_('Connection share'), shareVal) : '',
			ann.note ? kv(_('Status'), _(ann.note)) : '',
			kv(_('Source'), _('Reported by %s').format(source))
		]) ]);
	},

	drawerDevice: function() {
		var self = this, d = this.m.device, cpu = this.cpuShown(), temps = this.st.temps || [];
		return {
			title: [ E('span', { 'class': 'vt-drawer-ico' }, [ icon('ap') ]), E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name' }, [ d.model ]),
				E('div', { 'class': 'vt-drawer-sub vt-sens' }, [ d.hostname || '' ])
			]) ],
			body: [
				E('div', { 'class': 'vt-dactions' }, [
					this.pageLink([ 'admin', 'system', 'system' ], _('System settings')),
					this.pageLink(insight.PAGES.processes, _('Processes')),
					E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.openDrawer('support', 'support'); } }, [ icon('info'), E('span', {}, [ _('Support summary') ]) ])
				]),
				this.section(_('Device'), [ E('dl', { 'class': 'vt-kvs' }, [
					kv(_('Model'), d.model),
					kv(_('Platform', 'vantage'), [ d.target || fmt.DASH, d.system ? E('small', {}, [ d.system ]) : '' ]),
					kv(_('Firmware', 'vantage'), d.firmware || fmt.DASH),
					this.builtRow(d.built),
					kv(_('Kernel'), d.kernel || fmt.DASH),
					kv(_('Uptime'), d.uptime != null ? fmt.duration(d.uptime) : fmt.DASH),
					kv(_('Local time'), d.localtime != null ? new Date(d.localtime * 1000).toISOString().replace('T', ' ').replace(/\.\d+Z$/, '') : fmt.DASH, true)
				].concat(this.crashRows())) ]),
				this.deviceNets(),
				this.section(_('Load'), [ E('dl', { 'class': 'vt-kvs' }, [
					kv(_('CPU', 'vantage'), cpu ? fmt.N_(cpu.cores.length || 1, '%s over %d core', '%s over %d cores').format(fmt.pct(cpu.pct), cpu.cores.length || 1) : fmt.DASH),
					kv(_('Load average', 'vantage'), d.load.map(fmt.load).join(' · ')),
					kv(_('Memory in use'), d.memory ? _('%s of %s').format(fmt.bytes(d.memory.used), fmt.bytes(d.memory.total)) : fmt.DASH)
				]) ]),
				/* every sensor, the hottest first: the System tile names
				   the CPU's and keeps the others in a tooltip */
				temps.length ? this.section(_('Temperature'), [ E('dl', { 'class': 'vt-kvs' }, temps.map(function(t) {
					return kv(t.name || _('Sensor'), fmt.celsius(t.celsius));
				})) ], 'vt-dsec-temps') : ''
			]
		};
	},

	/* the last crash the kernel kept (luci.vantage crash): when, what and
	   where; a device without pstore says so; none without an answer */
	crashRows: function() {
		var c = this.st.crash, last = c && c.last;
		if (!c) return [];
		if (!last) return [ kv(_('Last crash'), c.pstore ? _('None') : _('Not kept on this device')) ];
		return [
			kv(_('Last crash'), insight.crashWhen(last), true),
			kv(_('Cause'), insight.crashKind(last.kind) + (last.reason ? ' · ' + last.reason : '')),
			kv(_('In', 'vantage'), last.fn ? last.fn + (last.module ? ' [' + last.module + ']' : '') : fmt.DASH, true)
		];
	},

	/* Local plain-text support summary built only from what the dashboard
	   already holds in memory. Never includes addresses, MACs, SSIDs, names,
	   arbitrary error strings or provider text; permission-hidden data is
	   labelled "unavailable". */
	supportSummary: function() {
		var m = this.m || {}, d = m.device || {}, st = this.st || {};
		function ver(v, max) {
			if (typeof v !== 'string') return 'unavailable';
			var s = fmt.safeText(v.replace(/\s+/g, ' ').trim(), max);
			return s || 'unavailable';
		}
		var vantageVer = typeof this.version === 'string' && /^\d{1,4}(\.\d{1,4}){1,3}$/.test(this.version) ? this.version : 'unavailable';
		var low = kit.lowPower(), fast = kit.fastRates();
		var chart = series.CHART_STYLES.indexOf(this.chartStyle) >= 0 ? this.chartStyle : series.CHART_STYLES[0];
		var pathForm = this.pathForm === 'compact' ? 'compact' : 'full';
		var tier = this.lay && /^(wide|mid|narrow)$/.test(this.lay.tier) ? this.lay.tier : 'unavailable';

		var aps = m.accessPoints || [], apsOk = aps.filter(function(a) { return a && a.state === 'ok'; }).length;
		var radios = m.radios || [], radiosUp = radios.filter(function(r) { return r && r.up; }).length;
		var ssids = m.ssids || [];
		var clients = m.clients || [], localWifi = 0, apWifi = 0;
		clients.forEach(function(c) { if (c && c.ap) apWifi++; else if (c) localWifi++; });
		var wired = m.wiredHosts || [], localWired = 0, apWired = 0;
		wired.forEach(function(c) { if (c && c.ap) apWired++; else if (c) localWired++; });
		var ups = m.uplinks || [], tunnels = ups.filter(function(u) { return u && u.tunnel; }).length;
		var ports = m.ports || [], portsUp = ports.filter(function(p) { return p && p.link === true; }).length;
		var wgList = Array.isArray(st.wg) ? st.wg : [], wgPeers = 0;
		wgList.forEach(function(t) { wgPeers += (t && Array.isArray(t.peers) ? t.peers.length : 0); });
		var extraShown = Array.isArray(m.extra) ? m.extra.length : 0;
		var extraPermitted = Array.isArray(this.tileAll) ? this.tileAll.length : null;
		var crowded = !!(this.lastRaw && this.lastRaw.fdbCrowded);

		var trafficCap = st.traffic && st.traffic.acct === false ? 'accounting-off'
			: st.traffic ? 'active'
			: (st.trafficSeen > 0 || this.trafficCall || this.trafficNext) ? 'available' : 'unavailable';
		var apsCap = this.collectorPerm !== true ? 'unavailable' : aps.length ? 'active' : 'none';
		var wgCap = this.wgAnswered ? 'active' : 'unavailable';
		var upnpCap = this.upnpAnswered ? 'active' : (this.upnpAsks === true && !this.upnpOff) ? 'available' : 'unavailable';
		var statusCap = this.statusRead !== true ? 'unavailable' : this.connections ? 'active' : 'available';
		var switchCap = this.hwGot ? 'active' : this.hwOff ? 'none' : this.hwAnswered ? 'available' : 'pending';
		var providerCap = extraPermitted == null ? 'unavailable' : extraShown + ' active of ' + extraPermitted + ' permitted';
		var pstoreCap = !st.crash ? 'unavailable' : st.crash.pstore ? 'available' : 'none';

		var wifiCount = m.wifiMissing && !localWifi ? 'unavailable'
			: localWifi + (this.collectorPerm === true && apWifi ? ' local, ' + apWifi + ' via APs' : '') + (m.wifiMissing ? ' (partial)' : '');
		var wiredCount = crowded ? 'crowded'
			: m.wiredPartial && !localWired ? 'unavailable'
			: localWired + (this.collectorPerm === true && apWired ? ' local, ' + apWired + ' via APs' : '') + (m.wiredPartial ? ' (partial)' : '');
		var apsCount = this.collectorPerm !== true ? 'unavailable'
			: !aps.length ? '0' : apsOk + ' of ' + aps.length + ' reporting';
		var wgCount = !this.wgAnswered ? 'unavailable' : wgList.length + ' tunnels, ' + wgPeers + ' peers';
		var upnpCount = !this.upnpAnswered ? 'unavailable'
			: st.upnp && Array.isArray(st.upnp.maps) ? st.upnp.maps.length + ' maps' : 'unavailable';
		var connCount = this.statusRead !== true ? 'unavailable'
			: this.connections && this.connections.max > 0 ? this.connections.count + ' of ' + this.connections.max : 'unavailable';

		return [
			'Vantage: ' + vantageVer,
			'Firmware: ' + ver(d.firmware, 80),
			'Kernel: ' + ver(d.kernel, 48),
			'Target: ' + ver(d.target, 48),
			'Theme: ' + (kit.vantageTheme() ? 'vantage' : 'other'),
			'',
			'Sampling:',
			'- Power mode: ' + (low ? 'low-power' : 'standard'),
			'- Client rates: ' + (fast ? (low ? '2s (paused by low-power)' : '2s') : '5s'),
			'- Speed units: ' + kit.speedUnits(),
			'- Network path: ' + pathForm,
			'- Chart style: ' + chart,
			'- Unfocused motion: ' + (kit.movesUnfocused() ? 'moving' : 'still'),
			'- Layout tier: ' + tier,
			'',
			'Capabilities:',
			'- Device naming: ' + (this.canWrite === true ? 'available' : 'unavailable'),
			'- Reverse DNS: ' + (st.rdnsOff === false ? 'available' : 'unavailable'),
			'- Per-device traffic: ' + trafficCap,
			'- Paired access points: ' + apsCap,
			'- WireGuard: ' + wgCap,
			'- UPnP: ' + upnpCap,
			'- Status counters: ' + statusCap,
			'- Switch counters: ' + switchCap,
			'- Provider tiles: ' + providerCap,
			'- mDNS: ' + (st.mdnsOff === false ? 'available' : 'unavailable'),
			'- Kernel pstore: ' + pstoreCap,
			'',
			'Counts:',
			'- Role: ' + (m.wired ? 'wired-only' : 'wireless'),
			'- Uplinks: ' + ups.length + (tunnels ? ' (' + tunnels + ' full-tunnel)' : ''),
			'- Networks: ' + (m.networks || []).length,
			'- Radios: ' + (m.wifiMissing && !radios.length ? 'unavailable' : radios.length + ' (' + radiosUp + ' up)'),
			'- SSIDs: ' + (m.wifiMissing && !ssids.length ? 'unavailable' : ssids.length),
			'- Wi-Fi clients: ' + wifiCount,
			'- Wired devices: ' + wiredCount,
			'- Ports: ' + ports.length + ' (' + portsUp + ' up)',
			'- Paired APs: ' + apsCount,
			'- WireGuard: ' + wgCount,
			'- UPnP: ' + upnpCount,
			'- Active connections: ' + connCount,
			'- Provider tiles: ' + (extraPermitted == null ? 'unavailable' : extraShown + ' of ' + extraPermitted),
			'- Thermal zones: ' + (st.temps ? st.temps.length : 0)
		].join('\n');
	},

	drawerSupport: function() {
		var self = this, summary = this.supportSummary();
		var pre = E('pre', { 'class': 'vt-support-pre vt-mono', 'tabindex': '0' }, [ summary ]);
		var now = this.copied && this.copied.kind === 'support' && Date.now() - this.copied.at < COPIED_MS ? this.copied : null;
		var word = function(c) { return !c ? _('Copy summary') : c.ok ? _('Copied') : _('Not copied'); };
		var label = E('span', { 'class': 'vt-support-copy-label' }, [ word(now) ]);
		var copyBtn = E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-primary vt-support-copy', 'click': function() {
			var current = self.supportSummary();
			txt(pre, current);
			self.copyText(current, pre).then(function(ok) {
				var mine = self.copied = { kind: 'support', text: current, at: Date.now(), ok: ok }, say = self.el.drawerSay, body = self.el.drawerBody;
				txt(label, word(mine));
				if (body) Array.prototype.forEach.call(body.querySelectorAll('.vt-support-copy-label'), function(l) { txt(l, word(mine)); });
				if (say) { txt(say, ''); window.setTimeout(function() { txt(say, word(mine)); }, 30); }
				window.setTimeout(function() {
					if (self.copied !== mine) return;
					self.copied = null;
					txt(label, word(null));
					if (body) Array.prototype.forEach.call(body.querySelectorAll('.vt-support-copy-label'), function(l) { txt(l, word(null)); });
				}, COPIED_MS);
			});
		} }, [ label ]);
		return {
			title: [ E('span', { 'class': 'vt-drawer-ico' }, [ icon('info') ]), E('div', { 'class': 'vt-drawer-titles' }, [
				E('div', { 'class': 'vt-drawer-name' }, [ _('Support summary') ]),
				E('div', { 'class': 'vt-drawer-sub' }, [ _('Local diagnostics for bug reports') ])
			]) ],
			body: [
				E('div', { 'class': 'vt-banner vt-banner-muted' }, [ icon('info'), E('span', {}, [ _('Built locally from what this page already knows. Excludes addresses, SSIDs, names, error details and provider text; data hidden by permissions is marked unavailable.') ]) ]),
				E('div', { 'class': 'vt-dactions' }, [
					copyBtn,
					E('button', { 'type': 'button', 'class': 'vt-btn vt-btn-ghost', 'click': function() { self.openDrawer('device', 'device'); } }, [ _('Device details') ])
				]),
				this.section(_('Preview'), [ pre ])
			]
		};
	},

	/* this device's own networks, each with the addresses it has there
	   (#213): the path's node has room for one. Those that are up or
	   hold an address, a line to the internet among them
	   (model.addrNets): an access point's LAN is its line */
	deviceNets: function() {
		var self = this, nets = (this.m.addrNets || []).filter(function(n) { return n && (n.up || (n.addrs || []).length); });
		if (!nets.length) return '';
		return this.section(_('Networks', 'vantage'), [ E('dl', { 'class': 'vt-kvs' }, nets.slice(0, NETS_SHOWN).map(function(n) {
			return kv([ n.name, n.dev && n.dev !== n.name ? E('small', {}, [ n.dev ]) : '' ], (n.addrs || []).length ? n.addrs.map(function(a) { return self.addrLine(a.addr); }) : n.up ? fmt.DASH : _('down'), true);
		})), nets.length > NETS_SHOWN ? E('span', { 'class': 'vt-hint' }, [ _('+%d more').format(nets.length - NETS_SHOWN) ]) : '' ], 'vt-dsec-nets');
	}
};

return baseclass.extend({
	methods: METHODS
});
