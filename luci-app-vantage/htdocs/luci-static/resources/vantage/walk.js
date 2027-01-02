'use strict';
'require baseclass';
'require dom';
'require vantage.fmt as fmt';
'require vantage.wifi as wifi';
'require vantage.names as names';
'require vantage.model as model';
'require vantage.insight as insight';
'require vantage.kit as kit';

/* The Wi-Fi walk test (#306): one client's signal, band and access point
   while someone carries it from room to room, from what the dashboard
   reads anyway. The samples stay in this tab. First the walk itself,
   functions of plain data (tests/walk.test.js); then its view in the
   details drawer (METHODS). */

var icon = kit.icon;
var svgRoot = kit.svgRoot;
var svgPath = kit.svgPath;
var txt = kit.txt;
var bandBadge = kit.bandBadge;
var sens = kit.sens;
var lowPower = kit.lowPower;

/* an unfinished walk, for a phone that reloads the tab (login.js of the
   theme drops it with the dashboard's history) */
var KEY = kit.WALK_KEY;
/* what a walk holds at most: 2 h 46 min at a sample every 5 s, 66 min at
   one every 2 s. A full one stops by itself */
var MAX_SAMPLES = 2000;
var MAX_GAPS = 300;
var MAX_MARKS = 200;
var MAX_ROOMS = 24;
var MAX_SRCS = 64;
var ROOM_LEN = 32;
/* no reading for longer than this is a gap: three polls of this router's
   own radios; while a Low-power router's page was idle since the last
   reading (polled every 30 s on the first tick after that,
   kit.LOW_IDLE_POLL_MS), one idle poll and two ticks, so a poll a tick
   late is none. Three reports of an access point (the collector fetches
   one every 10 s at most; on a Low-power router it is asked every 30 s) */
function localGap(idle) { return idle ? kit.LOW_IDLE_POLL_MS + 2 * kit.POLL_S * 1000 : 3 * kit.sampleMs(); }
var AP_GAP_MS = 35 * 1000;
var AP_GAP_LOW_MS = 95 * 1000;
/* a report's time is its answer's less its age in whole seconds, so the
   same one seems to move by a second or two; two are 10 s apart */
var SAME_REPORT_MS = 5 * 1000;
/* two associations that began this close together: which is the later one
   is not known */
var OVERLAP_MS = 3 * 1000;
/* two readings of this router's lists are 2 s apart at least, less what
   a browser's timers drift by */
var STEP_MS = kit.FAST_S * 1000;
var JITTER_MS = 250;
var BANDS = [ '2g', '5g', '6g', '60g' ];
/* and null, where the band is not known */
var KINDS = BANDS.concat(null);
/* the bands with a line colour of their own (app.css), others in grey */
var LINED = [ '2g', '5g', '6g' ];
function kind(band) { var i = BANDS.indexOf(band); return i < 0 ? BANDS.length : i; }
/* why there is no reading: not read or no report, the client on none of
   the lists, two lists that both may hold it, the tab hidden, the walk
   paused or the page loaded again */
var WHY = [ 'missing', 'gone', 'overlap', 'hidden', 'paused' ];
var TOP_DBM = -30, LOW_DBM = -95;

function finite(v) { return typeof v === 'number' && isFinite(v); }
function whole(v, lo, hi) { return finite(v) && v % 1 === 0 && v >= lo && v <= hi; }
function record(v) { return !!v && typeof v === 'object' && !Array.isArray(v); }

/* A walk: { v, sid, mac, at (when it began, ms), seen (its last event),
   from (a reading older than this is not taken), fast, running,
   on (the access point the last full poll found the client on, '' for
   this router, null before one did), began (when that association began,
   ms, null where not known), rooms: [ name ], marks: [ [ ms, room ] ], srcs: [ { ap (its id, '' for
   this router), name, band, channel, ssid } ], samples: [ [ ms, dBm, src ] ],
   gaps: [ [ from, to, why ] ], open: [ from, why ] or null }. The times in
   the lists are from `at` on */
function create(mac, sid, now) {
	return { v: 1, sid: sid, mac: mac, at: now, seen: 0, from: 0, fast: false, running: true, on: null, began: null, rooms: [], marks: [], srcs: [], samples: [], gaps: [], open: null };
}

function full(w) {
	return w.samples.length >= MAX_SAMPLES || w.gaps.length >= MAX_GAPS || w.marks.length >= MAX_MARKS ||
		w.rooms.length >= MAX_ROOMS || w.srcs.length >= MAX_SRCS;
}

/* a full walk ends at t, whichever limit it reached */
function capped(w, t) { if (full(w)) stop(w, w.at + t); }

function lastSample(w) { return w.samples[w.samples.length - 1] || null; }

/* the last reading's access point ('' for this router), null before one */
function lastAp(w) { var l = lastSample(w); return l ? w.srcs[l[2]].ap : null; }

/* no reading for longer than limit by t, since the last one or the resume */
function stale(w, t, limit) { var l = lastSample(w); return t - Math.max(w.from, l ? l[0] : 0) > limit; }

/* the closed gaps and the open one up to now */
function allGaps(w) { return w.open && w.seen > w.open[0] ? w.gaps.concat([ [ w.open[0], w.seen, w.open[1] ] ]) : w.gaps; }

/* the times at which a gap ended: what follows is not joined to before */
function gapEnds(w) {
	var out = Object.create(null);
	w.gaps.forEach(function(g) { out[g[1]] = true; });
	return out;
}

/* from here on there is no reading, until the next one */
function miss(w, t, why) {
	var last = lastSample(w);
	if (w.open) {
		/* the first reason stands, but for one that says more */
		if (why === 'paused' || (why === 'hidden' && w.open[1] !== 'paused')) w.open[1] = why;
	}
	else w.open = [ last ? last[0] : 0, why ];
	w.seen = Math.max(w.seen, t);
}

function stop(w, now) {
	if (!w.running) return;
	w.running = false;
	miss(w, now - w.at, 'paused');
}

/* on again: what was read before now is not taken, so the gap ends with a
   fresh reading */
function resume(w, now) {
	if (full(w)) return;
	if (now < w.at + w.seen) now = w.at + w.seen;   /* a clock stepped back */
	w.running = true;
	w.on = w.began = null;
	w.from = now - w.at;
	miss(w, w.from, 'paused');
}

function sameSrc(a, b) { return a.ap === b.ap && a.name === b.name && a.band === b.band && a.channel === b.channel && a.ssid === b.ssid; }

/* the same reading again: a report still there, or this router's lists
   read again within the 2 s step */
function repeat(w, t, src) {
	var last = lastSample(w);
	if (!last) return false;
	if (t <= last[0]) return true;
	/* only against a reading of the same list: a report's time may fall
	   just before this router's next read */
	return lastAp(w) === src.ap && t - last[0] < (src.ap ? SAME_REPORT_MS : STEP_MS - JITTER_MS);
}

/* a reading: { at (ms), signal, src }. Taken once, in order, and not from
   before the walk (or its resume); limit: what is a gap since the last */
function take(w, r, limit) {
	var t = Math.round(r.at - w.at), i;
	if (!w.running || full(w) || t < w.from || !whole(r.signal, -120, -1) || repeat(w, t, r.src)) return false;
	if (!w.open && stale(w, t, limit)) miss(w, t, 'missing');
	if (w.open) {
		if (t > w.open[0]) w.gaps.push([ w.open[0], t, w.open[1] ]);
		w.open = null;
	}
	for (i = 0; i < w.srcs.length && !sameSrc(w.srcs[i], r.src); i++);
	if (i === w.srcs.length) w.srcs.push(r.src);
	w.samples.push([ t, r.signal, i ]);
	w.seen = Math.max(w.seen, t);
	capped(w, w.seen);
	return true;
}

/* "I am in this room now" */
function mark(w, name, now) {
	name = fmt.safeText(String(name || '').trim(), ROOM_LEN);
	if (!name || !w.running || full(w)) return false;
	var i = w.rooms.indexOf(name), t = Math.max(w.seen, now - w.at), last = w.marks[w.marks.length - 1];
	if (i < 0) {
		i = w.rooms.push(name) - 1;
	}
	if (last && last[1] === i) return false;
	w.marks.push([ t, i ]);
	w.seen = t;
	capped(w, t);
	return true;
}

/* Which of the lists that hold the client has it now? An access point can
   list a station for minutes after it left, so the association that began
   last wins: began is when (ms), null where the list does not say. Two
   that can't be told apart: null, rather than a guess */
function pick(cands) {
	var best = null, close;
	if (cands.length < 2) return cands[0] || null;
	if (cands.every(function(c) { return c.began != null; })) {
		cands.forEach(function(c) { if (!best || c.began > best.began) best = c; });
		close = cands.filter(function(c) { return best.began - c.began < OVERLAP_MS; });
	}
	else close = cands;
	if (close.length < 2) return best;
	/* this router's own lists, read together: the links of one Wi-Fi 7
	   association, so the stronger one */
	if (close.some(function(c) { return c.src.ap; })) return null;
	return close.reduce(function(a, b) { return b.signal > a.signal ? b : a; });
}

/* the client on this router's own lists: assoc, { ifname: iwinfo's
   stations }, read at `at`; m: the model, which knows the interfaces */
function localCands(mac, m, assoc, at) {
	var out = [], nets = Object.create(null);
	((m && m.ssids) || []).forEach(function(s) {
		if (!s.ifname) return;
		nets[s.ifname] = s;
		(s.vlans || []).forEach(function(v) { nets[v] = s; });
	});
	Object.keys(assoc || {}).forEach(function(ifn) {
		var net = nets[ifn];
		if (!net || !Array.isArray(assoc[ifn])) return;
		assoc[ifn].forEach(function(s) {
			if (!s || names.normMac(s.mac) !== mac) return;
			/* an MLO network's client is on no one radio (#425) */
			var radio = net.mlo ? null : m.radios.filter(function(r) { return r.id === net.radio; })[0];
			out.push({ at: at, began: finite(s.connected_time) ? at - s.connected_time * 1000 : null, signal: s.signal,
				src: { ap: '', name: '', band: net.mlo ? null : net.band || null, channel: (radio && radio.channel) || null, ssid: net.ssid || '' } });
		});
	});
	return out;
}

/* and on the paired access points' reports: aps as model.collectorAps
   checked them, got at `at` */
function apCands(mac, aps, at) {
	var out = [];
	(aps || []).forEach(function(a) {
		if (a.state !== 'ok' || a.age == null) return;
		a.sta.forEach(function(s) {
			if (s.mac !== mac) return;
			var n = a.nodes.filter(function(x) { return x.id === s.node; })[0], t = at - a.age * 1000;
			out.push({ at: t, began: s.connected != null ? t - s.connected * 1000 : null, signal: s.signal,
				src: { ap: a.id, name: a.name, band: n.band || null, channel: n.channel || null, ssid: n.ssid || '' } });
		});
	});
	return out;
}

/* One poll: o.local and o.aps are the two lists above, o.missing says that
   a list could not be read, o.now when, o.low the Low-power router */
function note(w, o) {
	var t = o.now - w.at;
	/* hidden (from is ahead) or stopped: nothing of now */
	if (!w.running || t < w.from) return false;
	var all = o.local.concat(o.aps), got = pick(all), was = lastAp(w);
	/* A move can be newer than the last plotted association even if its
	   first report was too old to plot. Keep that evidence across gaps. */
	var previous = w.on != null ? w.on : was;
	/* this router's list failed and the client was on it: an access
	   point that still lists it says nothing of now */
	if (got && got.src.ap && o.localMissing && previous === '') {
		got = null;
		all = [];
	}
	/* the list it was on is gone or holds it no more, and this one has an
	   older association: left from before, no move */
	if (got && previous !== null && got.src.ap !== previous &&
	    (got.began != null && w.began != null ? w.began - got.began >= OVERLAP_MS : o.missing)) {
		got = null;
		all = [];
	}
	if (!got) {
		miss(w, t, all.length ? 'overlap' : o.missing ? 'missing' : 'gone');
		return false;
	}
	/* where the client is follows from the lists alone, whatever the
	   last reading's time: the 2 s lane reads none but this router's */
	if (got.began != null || got.src.ap !== previous) w.began = got.began;
	w.on = got.src.ap;
	var limit = got.src.ap || was ? (o.low ? AP_GAP_LOW_MS : AP_GAP_MS) : localGap(o.idle);
	if (take(w, got, limit)) return true;
	/* a bad signal; or it moved, and the report that says so was made
	   before the last reading here (this router listed it still): when it
	   moved is not known, so a gap until the next report. Else a report
	   seen before, a gap only once it is old */
	if (!whole(got.signal, -120, -1) || (was !== null && was !== got.src.ap) || (!w.open && stale(w, t, limit))) miss(w, t, 'missing');
	w.seen = Math.max(w.seen, t);
	return false;
}

function median(v) {
	v = v.slice().sort(function(a, b) { return a - b; });
	var n = v.length, i = n >> 1;
	return n % 2 ? v[i] : Math.round((v[i - 1] + v[i]) / 2);
}

/* the room of each sample: the last one marked by then, or -1. Both
   lists rise in time, so one pass */
function roomsOf(w) {
	var k = 0, at = -1;
	return w.samples.map(function(s) {
		while (k < w.marks.length && w.marks[k][0] <= s[0]) at = w.marks[k++][1];
		return at;
	});
}

/* -> { rooms: [ { name, n, bands: [ { band, n, median, weakest } ], aps:
   [ name ], moves, no5 } ] in the order first marked, moves: [ { t, from,
   to, gap } ] }. An AP's name is '' for this router. A change of access
   point across a gap is one, but in no room: where it was is not known.
   no5: read on 2.4 GHz alone, which is what was observed and no more */
function summary(w) {
	var rooms = w.rooms.map(function(name) { return { name: name, n: 0, read: KINDS.map(function() { return []; }), aps: [], moves: 0 }; }), moves = [];
	var ended = gapEnds(w), where = roomsOf(w);
	w.samples.forEach(function(s, i) {
		var src = w.srcs[s[2]], r = where[i] >= 0 ? rooms[where[i]] : null, p = i ? w.srcs[w.samples[i - 1][2]] : null;
		if (p && p.ap !== src.ap) {
			moves.push({ t: s[0], from: p.name, to: src.name, gap: !!ended[s[0]] });
			if (r && !ended[s[0]]) r.moves++;
		}
		if (!r) return;
		r.n++;
		r.read[kind(src.band)].push(s[1]);
		if (r.aps.indexOf(src.name) < 0) r.aps.push(src.name);
	});
	return { moves: moves, rooms: rooms.map(function(r) {
		var bands = KINDS.map(function(b, i) {
			var v = r.read[i];
			return v.length ? { band: b, n: v.length, median: median(v), weakest: Math.min.apply(null, v) } : null;
		}).filter(Boolean);
		return { name: r.name, n: r.n, aps: r.aps, moves: r.moves, no5: bands.length === 1 && bands[0].band === '2g', bands: bands };
	}) };
}

/* the runs of samples without a gap or a change of band between them, to draw */
function runs(w) {
	var out = [], ended = gapEnds(w), was = null;
	w.samples.forEach(function(s) {
		var b = w.srcs[s[2]].band, r = out[out.length - 1];
		if (!r || ended[s[0]]) out.push({ band: b, pts: [ s ] });
		else if (r.band !== b) out.push({ band: b, pts: [ was, s ] });
		else r.pts.push(s);
		was = s;
	});
	return out;
}

/* what Export writes. Without `ids` nothing that names the client or the
   network: no MAC and no SSID */
function exported(w, ids, name) {
	var sum = summary(w), where = roomsOf(w), sec = function(t) { return Math.round(t / 100) / 10; };
	var apOut = function(n) { return n || 'router'; };
	var out = { format: 'vantage-walk', v: 1, started: new Date(w.at).toISOString(), seconds: sec(w.seen),
		rooms: sum.rooms.map(function(r) { return { name: r.name, samples: r.n, bands: r.bands, accessPoints: r.aps.map(apOut), moves: r.moves, only24GHzObserved: r.no5 }; }),
		marks: w.marks.map(function(m) { return { t: sec(m[0]), room: w.rooms[m[1]] }; }),
		moves: sum.moves.map(function(m) { return { t: sec(m.t), from: apOut(m.from), to: apOut(m.to), duringGap: m.gap }; }),
		gaps: allGaps(w).map(function(g) { return { from: sec(g[0]), to: sec(g[1]), why: g[2] }; }),
		samples: w.samples.map(function(s, i) {
			var src = w.srcs[s[2]], x = { t: sec(s[0]), signal: s[1], band: src.band, channel: src.channel, accessPoint: apOut(src.name), room: where[i] >= 0 ? w.rooms[where[i]] : null };
			if (ids) x.ssid = src.ssid;
			return x;
		}) };
	if (ids) out.client = { mac: w.mac, name: name || null };
	return out;
}

/* A stored walk is input: of this form, in bounds and this login's, or
   null. It comes back paused; the gap began with its last event */
function parse(text, sid) {
	var w = null;
	try { w = JSON.parse(text); } catch (e) { return null; }
	var text1 = function(v, max) { return typeof v === 'string' && v === fmt.safeText(v, max); };
	var time = function(v) { return whole(v, 0, 1e9); };
	var rising = function(list) { return list.every(function(x, i) { return !i || x[0] >= list[i - 1][0]; }); };
	if (!record(w) || w.v !== 1 || !sid || w.sid !== sid || names.normMac(w.mac) !== w.mac || !whole(w.at, 1, 1e14) || !time(w.seen)) return null;
	if (![ [ w.rooms, MAX_ROOMS ], [ w.marks, MAX_MARKS ], [ w.srcs, MAX_SRCS ], [ w.samples, MAX_SAMPLES ], [ w.gaps, MAX_GAPS ] ].every(function(x) { return Array.isArray(x[0]) && x[0].length <= x[1]; })) return null;
	if (!w.rooms.every(function(r, i) { return text1(r, ROOM_LEN) && r && w.rooms.indexOf(r) === i; })) return null;
	if (!w.srcs.every(function(s) {
		return record(s) && text1(s.ap, 64) && text1(s.name, 64) && text1(s.ssid, 32) && (s.band === null || BANDS.indexOf(s.band) >= 0) && (s.channel === null || whole(s.channel, 1, 255));
	})) return null;
	if (!w.marks.every(function(m) { return Array.isArray(m) && time(m[0]) && whole(m[1], 0, w.rooms.length - 1); }) || !rising(w.marks)) return null;
	if (!w.samples.every(function(s) { return Array.isArray(s) && time(s[0]) && whole(s[1], -120, -1) && whole(s[2], 0, w.srcs.length - 1); }) || !rising(w.samples)) return null;
	if (!w.gaps.every(function(g) { return Array.isArray(g) && time(g[0]) && time(g[1]) && g[1] > g[0] && WHY.indexOf(g[2]) >= 0; }) || !rising(w.gaps)) return null;
	if (w.open !== null && !(Array.isArray(w.open) && time(w.open[0]) && WHY.indexOf(w.open[1]) >= 0)) return null;
	var out = create(w.mac, sid, w.at);
	[ 'seen', 'rooms', 'marks', 'srcs', 'samples', 'gaps', 'open' ].forEach(function(k) { out[k] = w[k]; });
	out.fast = w.fast === true;
	stop(out, out.at + out.seen);
	return out;
}

function owner() { return String(L.env.sessionid || '').slice(-8); }

function forget() { try { window.sessionStorage.removeItem(KEY); } catch (e) {} }

/* no storage (or a full one): the walk is in memory alone */
function keep(w) { try { window.sessionStorage.setItem(KEY, JSON.stringify(w)); } catch (e) { forget(); } }

function stored() {
	var v = null, w = null;
	try { v = window.sessionStorage.getItem(KEY); } catch (e) { return null; }
	if (typeof v === 'string') w = parse(v, owner());
	if (v != null && !w) forget();
	return w;
}

function whyText(why) {
	switch (why) {
	case 'gone': return _('The client was not connected');
	case 'overlap': return _('Two access points listed the client');
	case 'hidden': return _('This tab was in the background');
	case 'paused': return _('The walk was interrupted');
	}
	return _('No fresh report');
}

function apName(name) { return name ? sens(name) : _('This router', 'vantage'); }

var METHODS = {
	/* this tab's walk, if any: the one at hand, else one left by a reload */
	walkNow: function() {
		if (this.walk === undefined) this.walk = stored();
		return this.walk;
	},

	/* a poll's replies (ingest), or null for one the router did not answer */
	walkPoll: function(raw) {
		var w = this.walk;
		if (!w || !w.running || !this.m) return;
		if (!raw) {
			var t = Date.now() - w.at;
			if (stale(w, t, this.walkOnAp() ? (lowPower() ? AP_GAP_LOW_MS : AP_GAP_MS) : localGap(this.walkIdle(w)))) { miss(w, t, 'missing'); keep(w); }
			if (this.walkShown()) this.paintWalk();
			return;
		}
		var since = w.at + w.from;
		if (raw.started < since) return;
		var current = raw.collector && raw.collectorAsked >= since;
		var aps = current ? model.collectorAps(raw.collector) : [];
		var took = note(w, { now: Date.now(), low: lowPower(), idle: this.walkIdle(w), localMissing: !!raw.wifiMissing,
			missing: !!raw.wifiMissing || aps.some(function(a) { return a.state !== 'ok' || a.incomplete; }) || (!current && this.walkOnAp()),
			local: localCands(w.mac, this.m, raw.assoc, raw.started), aps: apCands(w.mac, aps, raw.collectorAt) });
		if (took || w.open) keep(w);
	},

	/* on an access point, by the last reading or by the last full poll */
	walkOnAp: function() {
		var w = this.walk;
		return !!(w && (w.on || lastAp(w)));
	},

	/* the page was idle (Low-power, no input) at some time since the last
	   reading: the view's idle(), or its last end (idleEnd) after it */
	walkIdle: function(w) {
		var l = lastSample(w);
		return typeof this.idle === 'function' && (this.idle() || (this.idleEnd || 0) - w.at > (l ? l[0] : w.from));
	},

	/* readings every 2 s: only where asked for, for a client on this
	   router's own radios, and never on a Low-power router */
	walkMayFast: function() { return !lowPower() && !this.walkOnAp(); },

	/* the interfaces to read every 2 s, [] for none */
	walkWants: function() {
		var w = this.walk, out = [];
		/* Only the full poll can end a gap. */
		if (!w || !w.running || !w.fast || w.open || document.hidden || !w.samples.length || !this.walkMayFast()) return out;
		var c = this.walkClient(w.mac), target = c && !c.ap && (c.vlanIf || c.ifname);
		((this.m && this.m.ssids) || []).forEach(function(s) {
			if (s.up && s.ifname && out.indexOf(s.ifname) < 0) out.push.apply(out, [ s.ifname ].concat(s.vlans || []));
		});
		var at = out.indexOf(target);
		if (at > 0) out.unshift(out.splice(at, 1)[0]);
		return out;
	},

	/* and their answer (replies[i] for ifs[i], asked at `at`): a reading
	   where exactly one of them lists the client; what it means when none
	   does is the full poll's to say */
	walkFast: function(ifs, replies, at) {
		var w = this.walk, assoc = Object.create(null);
		ifs.forEach(function(n, i) { assoc[n] = replies[i]; });
		var c = w ? localCands(w.mac, this.m, assoc, at) : [];
		if (c.length !== 1 || !this.walkMayFast() || w.open || !take(w, c[0], localGap(false))) return;
		keep(w);
		if (this.walkShown()) this.paintWalk();
	},

	walkShown: function() { return !!(this.ui && this.ui.drawer && this.ui.drawer.kind === 'walk' && !this.el.drawer.hidden); },

	/* the tab hidden or left, or shown again; no poll runs meanwhile */
	walkHidden: function(hidden) {
		var w = this.walk;
		if (!w || !w.running) return;
		var t = Math.max(w.seen, Date.now() - w.at);
		/* nothing is taken while hidden (from is ahead of every reading),
		   also a reply to a call made before; shown again, the gap ends
		   with a reading asked since */
		if (hidden) { miss(w, t, 'hidden'); w.from = Infinity; }
		else w.from = t;
		keep(w);
		if (!hidden && this.walkShown()) this.paintWalk();
	},

	/* the view closed: no reading without someone looking */
	walkPause: function() {
		var w = this.walk;
		if (!w || !w.running) return;
		stop(w, Date.now());
		keep(w);
	},

	/* start, resume, finish or discard, then show it */
	walkDo: function(what, mac) {
		var w = this.walk, now = Date.now();
		/* the export's opt-in is this walk's: a new one or none starts unchecked */
		if (what === 'start' || what === 'discard') this.walkIds = false;
		if (what === 'start') { this.walk = create(mac, owner(), now); keep(this.walk); }
		else if (what === 'resume') { resume(w, now); keep(w); }
		else if (what === 'pause') this.walkPause();
		else {
			/* an end is no interruption */
			if (what === 'finish') { w.running = false; w.done = true; }
			else this.walk = null;
			forget();
		}
		this.walkKey = null;
		this.paintWalk();
		/* the control that was used is gone */
		var first = this.el.drawerBody.querySelector ? this.el.drawerBody.querySelector('button') : null;
		if (first) first.focus();
		if ((what === 'start' || what === 'resume') && this.refresh) this.refresh();
	},

	walkMark: function(name) {
		var w = this.walk;
		if (!w || !mark(w, name, Date.now())) return false;
		keep(w);
		txt(this.el.drawerSay, _('Now in %s').format(name));
		this.paintWalk();
		return true;
	},

	walkExport: function() {
		var w = this.walk, c = this.walkClient(w.mac);
		var text = JSON.stringify(exported(w, this.walkIds === true, c ? c.name : null), null, 1);
		var url = URL.createObjectURL(new Blob([ text ], { type: 'application/json' })), a = E('a', { 'download': 'vantage-walk-' + new Date(w.at).toISOString().slice(0, 16).replace(':', '') + '.json', 'hidden': 'hidden', 'href': url });
		this.el.drawer.appendChild(a);
		a.click();
		a.remove();
		window.setTimeout(function() { URL.revokeObjectURL(url); }, 10000);
	},

	walkClient: function(mac) {
		var m = this.m || {};
		return (m.clients || []).concat(m.wiredHosts || [], m.offline || []).filter(function(c) { return c.mac === mac; })[0] || null;
	},

	/* The frame (its buttons and the room field) is built anew only when
	   the walk's phase or its rooms change, so that a poll never takes a
	   button from under a finger or a text being typed; what is read is
	   painted in its places (walkLive) */
	paintWalk: function() {
		var self = this, el = this.el, d = this.ui.drawer, w = this.walkNow(), mac = d.id;
		var other = !!w && w.mac !== mac && !w.done;
		if (w && w.mac !== mac && w.done) w = null;
		var phase = other ? 'other' : !w ? 'idle' : w.done ? 'done' : w.running ? 'running' : full(w) ? 'full' : 'paused';
		var c = this.walkClient(mac), key = [ mac, phase, w ? w.rooms.join('\n') : '' ].join('\n');
		var button = function(label, cls, click) { return E('button', { 'type': 'button', 'class': 'vt-btn' + (cls ? ' ' + cls : ''), 'click': click }, [ label ]); };
		var act = function(what, label, cls) { return button(label, cls, function() { self.walkDo(what, mac); }); };
		var banner = function(text) { return E('div', { 'class': 'vt-banner vt-banner-muted' }, [ icon('info'), E('span', {}, [ text ]) ]); };
		if (this.walkKey !== key || !el.walk || !el.drawerBody.contains(el.walk.root)) {
			this.walkKey = key;
			el.walk = { rooms: [] };
			dom.content(el.drawerTitle, [
				E('span', { 'class': 'vt-drawer-ico' }, [ icon('signal') ]),
				E('div', { 'class': 'vt-drawer-titles' }, [ E('div', { 'class': 'vt-drawer-name' }, [ _('Wi-Fi walk test') ]), E('div', { 'class': 'vt-drawer-sub' }, [ sens(c ? c.name : fmt.mac(mac)) ]) ])
			]);
			var parts = [ E('div', { 'class': 'vt-dactions' }, [ button(_('Back to the client'), 'vt-btn-ghost', function() { self.openDrawer('client', mac); }) ]) ];
			if (phase === 'other') {
				var theirs = this.walkClient(w.mac);
				parts.push(E('p', {}, [].concat(kit.sensFmt(_('A walk test with %s is not finished.'), [ sens(theirs ? theirs.name : fmt.mac(w.mac)) ]))),
					E('div', { 'class': 'vt-walk-acts' }, [
						button(_('Go to it'), 'vt-btn-primary', function() { self.openDrawer('walk', w.mac); }),
						act('discard', _('Discard it')) ]));
			}
			else if (phase === 'idle') {
				parts.push(E('p', {}, [ _('Carry this client through your home with this page open on it. Tap a room as you enter it and stay for about half a minute.') ]),
					E('p', { 'class': 'vt-hint' }, [ _('Keep the screen on: while it is off there are no readings. A paired access point reports about every 10 seconds.') ]),
					lowPower() ? E('p', { 'class': 'vt-hint' }, [ _('With Low-power router on, this router\'s own Wi-Fi is read every 10 seconds, every 30 seconds after five minutes without a tap, and paired access points are asked every 30 seconds.') ]) : '',
					E('div', { 'class': 'vt-walk-acts' }, [ act('start', _('Start the walk'), 'vt-btn-primary') ]));
			}
			else {
				if (phase === 'paused') parts.push(banner(_('This walk was interrupted. Resuming shows the time in between as a gap.')));
				if (phase === 'full') parts.push(banner(_('This walk is as long as it can get. Finish it to keep the results.')));
				/* the first action of each phase is its main one */
				var acts = { paused: [ [ 'resume', _('Resume', 'vantage') ], [ 'finish', _('Finish') ] ], full: [ [ 'finish', _('Finish') ] ], done: [ [ 'start', _('New walk') ] ] }[phase];
				if (phase === 'running') parts.push(el.walk.now = E('div', { 'class': 'vt-walk-now' }), this.walkRooms(w));
				else parts.push(E('div', { 'class': 'vt-walk-acts' }, acts.map(function(a, i) { return act(a[0], a[1], i ? '' : 'vt-btn-primary'); }).concat(act('discard', _('Discard')))));
				parts.push(this.section(_('Timeline'), [ el.walk.line = E('div', { 'class': 'vt-walk-line' }) ]),
					this.section(_('Rooms'), [ el.walk.sum = E('div', { 'class': 'vt-walk-sum' }) ]));
				if (phase === 'running') parts.push(E('div', { 'class': 'vt-walk-acts' }, [ act('finish', _('Finish'), 'vt-btn-primary'), act('pause', _('Pause', 'vantage')) ]), this.walkFastBox(w));
				else parts.push(this.walkExportBox(phase));
			}
			el.walk.root = E('div', { 'class': 'vt-walk' }, parts);
			dom.content(el.drawerBody, [ el.walk.root ]);
		}
		if (!other && w) this.walkLive(w);
	},

	walkRooms: function(w) {
		/* the usual rooms first, always in their places, then the others
		   in the order added: a tap never moves a button */
		var self = this, list = [ _('Living room'), _('Kitchen'), _('Bedroom'), _('Bathroom'), _('Office'), _('Hallway') ].filter(function(n) {
			return w.rooms.indexOf(n) >= 0 || w.rooms.length < MAX_ROOMS;
		});
		w.rooms.forEach(function(n) { if (list.indexOf(n) < 0) list.push(n); });
		var input = E('input', { 'type': 'text', 'class': 'vt-rename-input', 'maxlength': String(ROOM_LEN), 'autocomplete': 'off', 'aria-label': _('Another room'), 'placeholder': _('Another room') });
		this.el.walk.rooms = list.map(function(n) {
			var b = E('button', { 'type': 'button', 'class': 'vt-btn vt-walk-room', 'aria-pressed': 'false', 'click': function() { self.walkMark(n); } }, [ n ]);
			return { name: n, node: b };
		});
		return E('div', { 'class': 'vt-walk-pick vt-rename' }, [
			E('div', { 'class': 'vt-walk-rooms', 'role': 'group', 'aria-label': _('Which room are you in?') }, this.el.walk.rooms.map(function(r) { return r.node; })),
			E('form', { 'class': 'vt-walk-add', 'submit': function(ev) { ev.preventDefault(); if (self.walkMark(input.value)) input.value = ''; } }, [
				input, E('button', { 'type': 'submit', 'class': 'vt-btn' }, [ _('Add') ]) ])
		]);
	},

	walkFastBox: function(w) {
		var self = this;
		var box = E('input', { 'type': 'checkbox', 'change': function() { w.fast = box.checked; keep(w); self.walkLive(w); } });
		box.checked = w.fast;
		this.el.walk.fast = { box: box, note: E('span', { 'class': 'vt-hint' }) };
		return E('label', { 'class': 'vt-walk-check' }, [ box, E('span', {}, [ _('Read every 2 seconds instead of 5'), ' ', this.el.walk.fast.note ]) ]);
	},

	walkExportBox: function(phase) {
		var self = this, box = E('input', { 'type': 'checkbox', 'change': function() { self.walkIds = box.checked; } });
		box.checked = this.walkIds === true;
		return E('div', { 'class': 'vt-walk-export' }, [
			E('label', { 'class': 'vt-walk-check' }, [ box, E('span', {}, [ _('Include the client\'s name and MAC address and the Wi-Fi names') ]) ]),
			E('button', { 'type': 'button', 'class': 'vt-btn', 'click': function() { self.walkExport(); } }, [ _('Export as JSON') ]),
			phase === 'done' ? E('p', { 'class': 'vt-hint' }, [ _('The results stay until you leave this page.') ]) : ''
		]);
	},

	walkLive: function(w) {
		var el = this.el.walk, last = lastSample(w), src = last ? w.srcs[last[2]] : null, now = Date.now() - w.at;
		var here = w.marks.length ? w.marks[w.marks.length - 1][1] : -1;
		if (el.now) {
			dom.content(el.now, !last || w.open ? [
				E('strong', {}, [ fmt.DASH ]), E('span', {}, [ last || w.seen > localGap(this.walkIdle(w)) ? whyText(w.open ? w.open[1] : 'missing') : '' ]), E('span', { 'class': 'vt-hint' }, [ _('Waiting for a fresh reading') ])
			] : [ E('strong', { 'class': 'vt-tn' }, [ fmt.dbm(last[1]) ]), bandBadge(src.band), E('span', {}, [ apName(src.name) ]), E('span', { 'class': 'vt-hint vt-tn' }, [ fmt.ago(Math.max(0, now - last[0])) ]) ]);
		}
		el.rooms.forEach(function(r) { r.node.setAttribute('aria-pressed', here >= 0 && w.rooms[here] === r.name ? 'true' : 'false'); });
		if (el.fast) {
			var may = this.walkMayFast();
			el.fast.box.disabled = !may;
			txt(el.fast.note, may ? '' : lowPower() ? _('Not on a Low-power router, which reads every 10 seconds') : _('Only for clients on this router\'s own Wi-Fi'));
		}
		/* the rooms change only with a reading, a gap or a mark; the
		   timeline's scale moves on with every poll */
		var key = [ w.samples.length, w.gaps.length, w.marks.length ].join();
		if (el.sumKey !== key) {
			el.sumKey = key;
			el.sumOf = summary(w);
			dom.content(el.sum, this.walkSum(w, el.sumOf));
		}
		/* Even a paused walk shares the dashboard's paint loop. */
		var lineKey = [ key, w.seen, w.open ].join();
		if (el.lineKey !== lineKey) {
			dom.content(el.line, this.walkLine(w, el.sumOf));
			el.lineKey = lineKey;
		}
	},

	/* signal over time, a line in its band's colour; a gap is a grey field
	   with no line in it, a change of access point an upright mark */
	walkLine: function(w, sum) {
		var end = Math.max(w.seen, 30000), H = 40, s = svgRoot('vt-walk-svg', '0 0 100 ' + H), marks = [];
		var x = function(t) { return Math.max(0, Math.min(100, t / end * 100)); };
		var y = function(v) { return Math.max(0, Math.min(H, (TOP_DBM - v) / (TOP_DBM - LOW_DBM) * H)); };
		var gaps = allGaps(w);
		s.setAttribute('preserveAspectRatio', 'none');
		/* one path each for all gaps and all changes: hundreds of them at most */
		if (gaps.length) s.appendChild(svgPath(gaps.map(function(g) { return 'M' + x(g[0]).toFixed(2) + ' 0H' + x(g[1]).toFixed(2) + 'V' + H + 'H' + x(g[0]).toFixed(2) + 'Z'; }).join(''), 'vt-walk-gap'));
		s.appendChild(svgPath('M0 ' + y(insight.WEAK_DBM).toFixed(2) + 'H100', 'vt-spark-thresh'));
		if (sum.moves.length) s.appendChild(svgPath(sum.moves.map(function(m) { return 'M' + x(m.t).toFixed(2) + ' 0V' + H; }).join(''), 'vt-walk-move'));
		runs(w).forEach(function(r) {
			var p = r.pts.map(function(q) { return x(q[0]).toFixed(2) + ' ' + y(q[1]).toFixed(2); });
			s.appendChild(svgPath('M' + p.join('L') + (p.length < 2 ? 'h.01' : ''), 'vt-walk-run vt-spark-' + (LINED.indexOf(r.band) >= 0 ? r.band : 'x')));
		});
		w.marks.forEach(function(m, i) {
			var to = i + 1 < w.marks.length ? w.marks[i + 1][0] : end, n = E('span', { 'class': 'vt-walk-at', 'title': w.rooms[m[1]] }, [ w.rooms[m[1]] ]);
			n.style.left = x(m[0]).toFixed(2) + '%';
			n.style.width = (x(to) - x(m[0])).toFixed(2) + '%';
			marks.push(n);
		});
		return [
			E('div', { 'class': 'vt-walk-plot', 'role': 'img', 'aria-label': [
				fmt.N_(w.samples.length, '%d reading', '%d readings').format(w.samples.length),
				fmt.N_(gaps.length, '%d gap', '%d gaps').format(gaps.length),
				fmt.N_(sum.moves.length, '%d change of access point', '%d changes of access point').format(sum.moves.length) ].join(', ') }, [ s ]),
			E('div', { 'class': 'vt-walk-ats', 'aria-hidden': 'true' }, marks),
			E('div', { 'class': 'vt-walk-foot vt-tn' }, [ E('span', {}, [ _('Weak below %s').format(fmt.dbm(insight.WEAK_DBM)) ]), E('span', {}, [ fmt.duration(w.seen / 1000) ]) ]),
			gaps.length ? E('p', { 'class': 'vt-hint' }, [ _('Grey: no reading. %s.').format(gaps.map(function(g) { return whyText(g[2]); }).filter(function(t, i, l) { return l.indexOf(t) === i; }).join('. ')) ]) : ''
		];
	},

	walkSum: function(w, sum) {
		var lost = sum.moves.filter(function(m) { return m.gap; }).length;
		if (!sum.rooms.length) return [ E('p', { 'class': 'vt-hint' }, [ _('No room marked yet.') ]) ];
		return sum.rooms.map(function(r) {
			var aps = [];
			r.aps.forEach(function(n, i) { if (i) aps.push(', '); aps.push(apName(n)); });
			return E('div', { 'class': 'vt-walk-sumroom' }, [
				E('h5', {}, [ r.name ]),
				r.n ? '' : E('p', { 'class': 'vt-hint' }, [ _('No reading here') ])
			].concat(r.bands.map(function(b) {
				var level = wifi.signal(b.median);
				return E('div', { 'class': 'vt-walk-band' }, [ bandBadge(b.band), E('span', { 'class': 'vt-tn' }, [ _('median %s, weakest %s').format(fmt.dbm(b.median), fmt.dbm(b.weakest)) ]),
					E('span', { 'class': 'vt-hint' }, [ level.word ]) ]);
			}), [
				r.no5 ? E('p', { 'class': 'vt-hint' }, [ _('5 GHz not observed here') ]) : '',
				r.n ? E('p', { 'class': 'vt-hint' }, [ fmt.N_(r.n, '%d reading', '%d readings').format(r.n), ' · ' ].concat(aps, r.moves ? [ ' · ', fmt.N_(r.moves, '%d change of access point', '%d changes of access point').format(r.moves) ] : [])) : ''
			]));
		}).concat(lost ? [ E('p', { 'class': 'vt-hint' }, [ fmt.N_(lost, '%d change of access point during a gap, in no room', '%d changes of access point during gaps, in no room').format(lost) ]) ] : []);
	}
};

return baseclass.extend({
	KEY: KEY,
	MAX_SAMPLES: MAX_SAMPLES,
	MAX_ROOMS: MAX_ROOMS,
	MAX_MARKS: MAX_MARKS,
	create: create,
	resume: resume,
	stop: stop,
	take: take,
	mark: mark,
	pick: pick,
	note: note,
	localCands: localCands,
	apCands: apCands,
	summary: summary,
	runs: runs,
	exported: exported,
	parse: parse,
	full: full,
	/* Only install the walk's known methods on the requesting view.
	   The module contract test checks this list against METHODS. */
	attach: function(view) {
		Object.assign(view, {
			walkNow: METHODS.walkNow, walkPoll: METHODS.walkPoll, walkOnAp: METHODS.walkOnAp,
			walkIdle: METHODS.walkIdle, walkMayFast: METHODS.walkMayFast, walkWants: METHODS.walkWants,
			walkFast: METHODS.walkFast, walkShown: METHODS.walkShown, walkHidden: METHODS.walkHidden,
			walkPause: METHODS.walkPause, walkDo: METHODS.walkDo, walkMark: METHODS.walkMark,
			walkExport: METHODS.walkExport, walkClient: METHODS.walkClient, paintWalk: METHODS.paintWalk,
			walkRooms: METHODS.walkRooms, walkFastBox: METHODS.walkFastBox, walkExportBox: METHODS.walkExportBox,
			walkLive: METHODS.walkLive, walkLine: METHODS.walkLine, walkSum: METHODS.walkSum
		});
	},
	methods: METHODS
});
