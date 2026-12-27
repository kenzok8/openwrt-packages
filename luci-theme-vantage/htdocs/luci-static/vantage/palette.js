/* Vantage theme - Color palettes and custom theme overrides.

   Loaded in the head right after vantage.css (on both logged-in pages and
   the login page), so predefined palettes and custom color overrides take
   effect before first paint with zero flash.

   Custom colors are stored as a compact space-separated list of validated
   `[d.|l.]<role>:<rrggbb>` entries (or `-` for none), where bare roles
   auto-adapt across dark and light modes and `d.` / `l.` override a single
   mode. Every derived fill, ink, text, border and soft tint is computed
   from numeric sRGB/HSL math and applied via literal setProperty() calls
   with rgb()/rgba() values so WCAG AA contrast (>= 4.5:1) holds everywhere.

   window.vantagePalette:
     PALETTES, ROLES, SWATCHES, PRESETS
     validPalette(id), validColors(spec)
     parse(spec), serialize(map)
     derive(paletteId, map, dark)
     apply(opts)
     syncMeta()
*/
(function (w, d) {
	'use strict';

	var PALETTES = [ 'vantage', 'oled', 'nord', 'catppuccin', 'tokyo', 'gruvbox', 'rosepine', 'solarized' ];
	var ROLES = [ 'accent', 'ok', 'warn', 'err', 'info', 'surface' ];
	var SWATCHES = [ 'c8f031', '38bdf8', '3b82f6', 'a855f7', 'f43f5e', 'f97316', 'eab308', '10b981' ];
	var TOKEN_RE = /^([dl]\.)?(accent|ok|warn|err|info|surface):([0-9a-f]{6})$/;
	var HEX_RE = /^#?([0-9a-f]{6})$/i;

	/* Mirror of the base tokens in vantage.css for each predefined palette:
	   used for Appearance preview chips and as the canvas reference when
	   deriving contrast-safe custom accent/status colors on top of a preset. */
	var PRESETS = {
		vantage: {
			light: { bg: 'e9ecef', s1: 'f8f9fa', s2: 'ffffff', s3: 'eef0f3', accent: 'c8f031', ok: '0b7f6c', warn: '9a5b00', err: 'c42b2b', info: '1c64c4' },
			dark:  { bg: '0d0e10', s1: '15171a', s2: '1b1d21', s3: '22252a', accent: 'c8f031', ok: '2dd4bf', warn: 'f5b84a', err: 'ff6b6b', info: '6cb4ff' }
		},
		oled: {
			light: { bg: 'f2f4f7', s1: 'ffffff', s2: 'ffffff', s3: 'eaedf2', accent: '0374b3', ok: '0a7f64', warn: '9a5800', err: 'c62828', info: '1d5ec4' },
			dark:  { bg: '000000', s1: '0b0c0f', s2: '121419', s3: '1a1d24', accent: '38bdf8', ok: '2dd4bf', warn: 'f5b84a', err: 'ff6b6b', info: '6cb4ff' }
		},
		nord: {
			light: { bg: 'e5e9f0', s1: 'f4f6f9', s2: 'ffffff', s3: 'e5e9f0', accent: '2e6f95', ok: '3b7a48', warn: '945d00', err: 'b93746', info: '2d5fa3' },
			dark:  { bg: '242933', s1: '2e3440', s2: '353c4a', s3: '3b4252', accent: '88c0d0', ok: 'a3be8c', warn: 'ebcb8b', err: 'f29099', info: '8fb4dc' }
		},
		catppuccin: {
			light: { bg: 'e6e9ef', s1: 'f5f7fb', s2: 'ffffff', s3: 'e6e9ef', accent: '7c3aed', ok: '2d7d2e', warn: '9a5b00', err: 'c61c3d', info: '1e5fd6' },
			dark:  { bg: '11111b', s1: '1e1e2e', s2: '262639', s3: '313244', accent: 'cba6f7', ok: 'a6e3a1', warn: 'f9e2af', err: 'f38ba8', info: '89b4fa' }
		},
		tokyo: {
			light: { bg: 'e1e2e8', s1: 'f2f3f7', s2: 'ffffff', s3: 'e1e2e8', accent: '2e58c7', ok: '2a7866', warn: '8f5d00', err: 'c02b47', info: '0f6c9c' },
			dark:  { bg: '13141c', s1: '1a1b26', s2: '222433', s3: '292e42', accent: '7aa2f7', ok: '73daca', warn: 'e0af68', err: 'f7768e', info: '7dcfff' }
		},
		gruvbox: {
			light: { bg: 'ece0c0', s1: 'f9f2dd', s2: 'fffbee', s3: 'e9dbb6', accent: '985d00', ok: '3b7341', warn: '9e4c00', err: 'b8251a', info: '1f6478' },
			dark:  { bg: '1d2021', s1: '282828', s2: '32302f', s3: '3c3836', accent: 'fabd2f', ok: 'a6cc7a', warn: 'fe9642', err: 'fb7365', info: '8ec0b8' }
		},
		rosepine: {
			light: { bg: 'f2e9e1', s1: 'faf4ed', s2: 'fffaf3', s3: 'ece2d8', accent: 'a94162', ok: '24737e', warn: '995c0c', err: 'ba2c52', info: '6a4aa6' },
			dark:  { bg: '14121f', s1: '1f1d2e', s2: '26233a', s3: '2f2b45', accent: 'ebbcba', ok: '9ccfd8', warn: 'f6c177', err: 'f07c9c', info: 'c4a7e7' }
		},
		solarized: {
			light: { bg: 'eee8d5', s1: 'fdf6e3', s2: 'fffdf4', s3: 'ebe4cf', accent: '15756e', ok: '4f6f00', warn: '8e6200', err: 'c42e28', info: '1f64b0' },
			dark:  { bg: '00222b', s1: '073642', s2: '0d414f', s3: '144d5c', accent: '42cfc4', ok: '9ed147', warn: 'eab839', err: 'f68580', info: '6db5fa' }
		}
	};

	function clamp(v, lo, hi) { return v < lo ? lo : v > hi ? hi : v; }

	function hexToRgb(h) {
		var m = HEX_RE.exec(String(h || ''));
		if (!m) return null;
		var n = parseInt(m[1], 16);
		return [ (n >> 16) & 255, (n >> 8) & 255, n & 255 ];
	}

	function rgbToHex(c) {
		var n = ((clamp(Math.round(c[0]), 0, 255) << 16) | (clamp(Math.round(c[1]), 0, 255) << 8) | clamp(Math.round(c[2]), 0, 255));
		var s = n.toString(16);
		while (s.length < 6) s = '0' + s;
		return s;
	}

	function rgbToHsl(c) {
		var r = c[0] / 255, g = c[1] / 255, b = c[2] / 255;
		var hi = Math.max(r, g, b), lo = Math.min(r, g, b), d = hi - lo;
		var l = (hi + lo) / 2, h = 0, s = 0;
		if (d > 0) {
			s = l > 0.5 ? d / (2 - hi - lo) : d / (hi + lo);
			if (hi === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
			else if (hi === g) h = ((b - r) / d + 2) / 6;
			else h = ((r - g) / d + 4) / 6;
		}
		return [ h, s, l ];
	}

	function hue2rgb(p, q, t) {
		if (t < 0) t += 1;
		if (t > 1) t -= 1;
		if (t < 1 / 6) return p + (q - p) * 6 * t;
		if (t < 1 / 2) return q;
		if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
		return p;
	}

	function hslToRgb(h, s, l) {
		h = ((h % 1) + 1) % 1;
		s = clamp(s, 0, 1);
		l = clamp(l, 0, 1);
		if (s === 0) {
			var g = Math.round(l * 255);
			return [ g, g, g ];
		}
		var q = l < 0.5 ? l * (1 + s) : l + s - l * s;
		var p = 2 * l - q;
		return [
			Math.round(hue2rgb(p, q, h + 1 / 3) * 255),
			Math.round(hue2rgb(p, q, h) * 255),
			Math.round(hue2rgb(p, q, h - 1 / 3) * 255)
		];
	}

	function lum(c) {
		var r = c[0] / 255, g = c[1] / 255, b = c[2] / 255;
		r = r <= 0.03928 ? r / 12.92 : Math.pow((r + 0.055) / 1.055, 2.4);
		g = g <= 0.03928 ? g / 12.92 : Math.pow((g + 0.055) / 1.055, 2.4);
		b = b <= 0.03928 ? b / 12.92 : Math.pow((b + 0.055) / 1.055, 2.4);
		return 0.2126 * r + 0.7152 * g + 0.0722 * b;
	}

	function ratio(a, b) {
		var x = lum(a), y = lum(b);
		return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
	}

	function blend(fg, bg, alpha) {
		var inv = 1 - alpha;
		return [
			Math.round(fg[0] * alpha + bg[0] * inv),
			Math.round(fg[1] * alpha + bg[1] * inv),
			Math.round(fg[2] * alpha + bg[2] * inv)
		];
	}

	function minRatio(c, bgs) {
		var m = 21;
		for (var i = 0; i < bgs.length; i++) {
			var r = ratio(c, bgs[i]);
			if (r < m) m = r;
		}
		return m;
	}

	/* Shift lightness toward light (lighten=true) or dark (lighten=false)
	   preserving hue and saturation until contrast >= target against every
	   background in bgs. Falls back toward white/black if saturation caps
	   luminance short of target. */
	function ensureContrast(base, bgs, lighten, target) {
		if (minRatio(base, bgs) >= target) return base;
		var hsl = rgbToHsl(base), h = hsl[0], s = hsl[1], l0 = hsl[2];
		var lo = lighten ? l0 : 0, hi = lighten ? 1 : l0;
		var best = hslToRgb(h, s, lighten ? 1 : 0);
		if (minRatio(best, bgs) >= target) {
			for (var i = 0; i < 18; i++) {
				var mid = (lo + hi) / 2;
				var cand = hslToRgb(h, s, mid);
				if (minRatio(cand, bgs) >= target) {
					best = cand;
					if (lighten) hi = mid; else lo = mid;
				} else {
					if (lighten) lo = mid; else hi = mid;
				}
			}
			return best;
		}
		var pole = lighten ? [ 255, 255, 255 ] : [ 0, 0, 0 ];
		return minRatio(pole, bgs) > minRatio(best, bgs) ? pole : best;
	}

	function bestInk(fill) {
		var hsl = rgbToHsl(fill);
		var darkInk = hslToRgb(hsl[0], Math.min(hsl[1], 0.45), 0.06);
		var white = [ 255, 255, 255 ];
		var rd = ratio(darkInk, fill), rw = ratio(white, fill);
		if (rd >= rw) return rd >= 4.5 ? darkInk : [ 0, 0, 0 ];
		return white;
	}

	function hoverFor(fill, ink, dark) {
		var hsl = rgbToHsl(fill);
		var step = dark ? 0.06 : -0.06;
		var cand = hslToRgb(hsl[0], hsl[1], clamp(hsl[2] + step, 0.03, 0.97));
		if (ratio(ink, cand) >= 4.5) return cand;
		var alt = hslToRgb(hsl[0], hsl[1], clamp(hsl[2] - step, 0.03, 0.97));
		return ratio(ink, alt) >= 4.5 ? alt : fill;
	}

	function validPalette(id) {
		return typeof id === 'string' && PALETTES.indexOf(id) >= 0;
	}

	function validColors(spec) {
		if (typeof spec !== 'string' || !spec.length) return false;
		if (spec === '-') return true;
		var parts = spec.split(' ');
		if (parts.length > 18) return false;
		var seen = {};
		for (var i = 0; i < parts.length; i++) {
			var m = TOKEN_RE.exec(parts[i]);
			if (!m) return false;
			var key = (m[1] || '') + m[2];
			if (seen[key]) return false;
			seen[key] = true;
		}
		return true;
	}

	function parse(spec) {
		var out = {};
		if (!validColors(spec) || spec === '-') return out;
		var parts = spec.split(' ');
		for (var i = 0; i < parts.length; i++) {
			var m = TOKEN_RE.exec(parts[i]);
			if (m) out[(m[1] || '') + m[2]] = m[3];
		}
		return out;
	}

	function serialize(map) {
		if (!map || typeof map !== 'object') return '-';
		var out = [], prefixes = [ '', 'd.', 'l.' ];
		for (var p = 0; p < prefixes.length; p++) {
			for (var r = 0; r < ROLES.length; r++) {
				var key = prefixes[p] + ROLES[r];
				var raw = map[key];
				if (typeof raw !== 'string') continue;
				var m = HEX_RE.exec(raw);
				if (m) out.push(key + ':' + m[1].toLowerCase());
			}
		}
		return out.length ? out.join(' ') : '-';
	}

	function pickRole(map, role, dark) {
		var modeKey = (dark ? 'd.' : 'l.') + role;
		if (map[modeKey]) return { rgb: hexToRgb(map[modeKey]), auto: false };
		if (map[role]) return { rgb: hexToRgb(map[role]), auto: true };
		return null;
	}

	function deriveSurface(pick, dark) {
		var hsl = rgbToHsl(pick.rgb), h = hsl[0], s = hsl[1], l = hsl[2];
		var bg, rail, s1, s2, s3, s4, line, line2, isBgDark;
		if (pick.auto) {
			isBgDark = dark;
			var sUse = Math.min(s, dark ? 0.36 : 0.22);
			var lBg = dark
				? (l <= 0.35 ? clamp(l, 0, 0.14) : 0.07)
				: (l >= 0.65 ? clamp(l, 0.88, 0.96) : 0.93);
			bg = hslToRgb(h, sUse, lBg);
			if (dark) {
				rail = hslToRgb(h, sUse, lBg + 0.02);
				s1 = hslToRgb(h, sUse, lBg + 0.035);
				s2 = hslToRgb(h, sUse, lBg + 0.065);
				s3 = hslToRgb(h, sUse, lBg + 0.10);
				s4 = hslToRgb(h, sUse, lBg + 0.14);
				line = hslToRgb(h, Math.min(sUse, 0.28), lBg + 0.115);
				line2 = hslToRgb(h, Math.min(sUse, 0.28), lBg + 0.18);
			} else {
				rail = hslToRgb(h, sUse, Math.min(0.985, lBg + 0.03));
				s1 = hslToRgb(h, sUse, Math.min(0.99, lBg + 0.045));
				s2 = hslToRgb(h, Math.min(sUse, 0.12), Math.min(1, lBg + 0.07));
				s3 = hslToRgb(h, sUse, Math.max(0.76, lBg - 0.035));
				s4 = hslToRgb(h, sUse, Math.max(0.68, lBg - 0.08));
				line = hslToRgb(h, Math.min(sUse, 0.22), Math.max(0.62, lBg - 0.11));
				line2 = hslToRgb(h, Math.min(sUse, 0.22), Math.max(0.52, lBg - 0.18));
			}
		} else {
			bg = pick.rgb;
			isBgDark = lum(bg) < 0.18;
			var sp = Math.min(s, isBgDark ? 0.45 : 0.3);
			if (isBgDark) {
				rail = hslToRgb(h, sp, Math.min(0.32, l + 0.02));
				s1 = hslToRgb(h, sp, Math.min(0.34, l + 0.035));
				s2 = hslToRgb(h, sp, Math.min(0.38, l + 0.065));
				s3 = hslToRgb(h, sp, Math.min(0.42, l + 0.10));
				s4 = hslToRgb(h, sp, Math.min(0.46, l + 0.14));
				line = hslToRgb(h, Math.min(sp, 0.3), Math.min(0.45, l + 0.115));
				line2 = hslToRgb(h, Math.min(sp, 0.3), Math.min(0.52, l + 0.18));
			} else {
				rail = hslToRgb(h, sp, Math.min(0.985, l + 0.025));
				s1 = hslToRgb(h, sp, Math.min(0.99, l + 0.04));
				s2 = hslToRgb(h, Math.min(sp, 0.14), Math.min(1, l + 0.06));
				s3 = hslToRgb(h, sp, Math.max(0.55, l - 0.04));
				s4 = hslToRgb(h, sp, Math.max(0.48, l - 0.085));
				line = hslToRgb(h, Math.min(sp, 0.24), Math.max(0.42, l - 0.11));
				line2 = hslToRgb(h, Math.min(sp, 0.24), Math.max(0.35, l - 0.18));
			}
		}
		var textLight = lum(s1) < 0.18;
		var sText = Math.min(s, 0.12);
		var bgs = [ bg, s1, s2, s3 ];
		var text = ensureContrast(hslToRgb(h, sText, textLight ? 0.93 : 0.10), bgs, textLight, 7.0);
		var text2 = ensureContrast(hslToRgb(h, sText, textLight ? 0.74 : 0.30), bgs, textLight, 5.2);
		var text3 = ensureContrast(hslToRgb(h, sText, textLight ? 0.60 : 0.40), [ bg, s1, s2 ], textLight, 4.6);
		return {
			bg: bg, rail: rail, s1: s1, s2: s2, s3: s3, s4: s4,
			line: line, line2: line2, text: text, text2: text2, text3: text3,
			isBgDark: textLight
		};
	}

	function deriveAccent(pick, canvas, dark) {
		var isDark = canvas.isBgDark;
		var fill = pick.rgb;
		if (pick.auto) {
			/* Keep extreme picks visible as button/switch fills against the canvas */
			if (isDark && lum(fill) < 0.05) fill = ensureContrast(fill, [ canvas.s1, canvas.s2 ], true, 3.0);
			else if (!isDark && lum(fill) > 0.88) fill = ensureContrast(fill, [ canvas.s1, canvas.s2 ], false, 2.2);
		}
		var ink = bestInk(fill);
		var hover = hoverFor(fill, ink, isDark);
		var softAlpha = isDark ? 0.12 : 0.13;
		var hoverRow = blend(canvas.s3, canvas.s1, 0.55);
		var softCard = blend(fill, canvas.s1, softAlpha);
		var softHover = blend(fill, hoverRow, softAlpha);
		var text = ensureContrast(fill, [ canvas.s1, canvas.s2, canvas.s3, softCard, softHover ], isDark, 4.6);
		var vInk = bestInk(text);
		var line = isDark ? text : ensureContrast(fill, [ canvas.s2 ], false, 2.8);
		var chart1 = ensureContrast(fill, [ canvas.s1 ], isDark, 3.2);
		return {
			accent: fill, accentHover: hover, accentInk: ink,
			accentText: text, accentSoftRgb: fill, accentSoftA: softAlpha,
			accentLineRgb: line, accentLineA: isDark ? 0.55 : 1,
			focus: text, vAccent: text, vAccentInk: vInk, chart1: chart1
		};
	}

	function deriveStatus(pick, canvas, needInk) {
		var isDark = canvas.isBgDark;
		var fill = pick.rgb;
		if (pick.auto) {
			fill = ensureContrast(fill, [ canvas.s1 ], isDark, 3.0);
		}
		var softAlpha = 0.12;
		var hoverRow = blend(canvas.s3, canvas.s1, 0.55);
		var softCard = blend(fill, canvas.s1, softAlpha);
		var softHover = blend(fill, hoverRow, softAlpha);
		var text = ensureContrast(fill, [ canvas.s1, canvas.s2, canvas.s3, softCard, softHover ], isDark, 4.6);
		var out = { fill: fill, text: text, softRgb: fill, softA: softAlpha };
		if (needInk) out.ink = bestInk(fill);
		return out;
	}

	function derive(paletteId, map, dark) {
		var pid = validPalette(paletteId) ? paletteId : 'vantage';
		var base = PRESETS[pid][dark ? 'dark' : 'light'];
		var out = {};
		var surfPick = pickRole(map || {}, 'surface', dark);
		var canvas;
		if (surfPick && surfPick.rgb) {
			canvas = deriveSurface(surfPick, dark);
			out.surface = canvas;
		} else {
			var s1 = hexToRgb(base.s1);
			canvas = {
				bg: hexToRgb(base.bg),
				s1: s1,
				s2: hexToRgb(base.s2),
				s3: hexToRgb(base.s3),
				isBgDark: lum(s1) < 0.18
			};
		}
		var flipped = !!out.surface && canvas.isBgDark !== dark;
		var accentPick = pickRole(map || {}, 'accent', dark) || (flipped ? { rgb: hexToRgb(base.accent), auto: true } : null);
		if (accentPick && accentPick.rgb) out.accent = deriveAccent(accentPick, canvas, dark);
		var okPick = pickRole(map || {}, 'ok', dark) || (flipped ? { rgb: hexToRgb(base.ok), auto: true } : null);
		if (okPick && okPick.rgb) out.ok = deriveStatus(okPick, canvas, false);
		var warnPick = pickRole(map || {}, 'warn', dark) || (flipped ? { rgb: hexToRgb(base.warn), auto: true } : null);
		if (warnPick && warnPick.rgb) out.warn = deriveStatus(warnPick, canvas, true);
		var errPick = pickRole(map || {}, 'err', dark) || (flipped ? { rgb: hexToRgb(base.err), auto: true } : null);
		if (errPick && errPick.rgb) out.err = deriveStatus(errPick, canvas, true);
		var infoPick = pickRole(map || {}, 'info', dark) || (flipped ? { rgb: hexToRgb(base.info), auto: true } : null);
		if (infoPick && infoPick.rgb) out.info = deriveStatus(infoPick, canvas, true);
		return { palette: pid, dark: dark, bgHex: '#' + rgbToHex(canvas.bg), tokens: out };
	}

	function rgb(c) { return 'rgb(' + (c[0] | 0) + ', ' + (c[1] | 0) + ', ' + (c[2] | 0) + ')'; }
	function rgba(c, a) { return 'rgba(' + (c[0] | 0) + ', ' + (c[1] | 0) + ', ' + (c[2] | 0) + ', ' + (a * 1) + ')'; }

	function storageGet(k) { try { return w.localStorage.getItem(k); } catch (e) { return null; } }

	function readPref(r, name, own, before, check, fallback) {
		var save = r.getAttribute('data-vt-look-save');
		var router = r.getAttribute('data-vt-look-' + name);
		var list = [ save === 'yes' ? null : storageGet(own), router, storageGet(before) ];
		for (var i = 0; i < list.length; i++) if (check(list[i])) return list[i];
		return fallback;
	}

	function applyTokens(r, t) {
		var sf = t.surface;
		if (sf) {
			r.style.setProperty('--bg', rgb(sf.bg));
			r.style.setProperty('--bg-rail', rgb(sf.rail));
			r.style.setProperty('--s1', rgb(sf.s1));
			r.style.setProperty('--s2', rgb(sf.s2));
			r.style.setProperty('--s3', rgb(sf.s3));
			r.style.setProperty('--s4', rgb(sf.s4));
			r.style.setProperty('--line', rgb(sf.line));
			r.style.setProperty('--line-2', rgb(sf.line2));
			r.style.setProperty('--text', rgb(sf.text));
			r.style.setProperty('--text-2', rgb(sf.text2));
			r.style.setProperty('--text-3', rgb(sf.text3));
			r.style.setProperty('--seg-bg', sf.isBgDark ? 'var(--bg)' : 'var(--s3)');
			r.style.setProperty('--seg-on', sf.isBgDark ? 'var(--s3)' : 'var(--s2)');
		} else {
			r.style.removeProperty('--bg');
			r.style.removeProperty('--bg-rail');
			r.style.removeProperty('--s1');
			r.style.removeProperty('--s2');
			r.style.removeProperty('--s3');
			r.style.removeProperty('--s4');
			r.style.removeProperty('--line');
			r.style.removeProperty('--line-2');
			r.style.removeProperty('--text');
			r.style.removeProperty('--text-2');
			r.style.removeProperty('--text-3');
			r.style.removeProperty('--seg-bg');
			r.style.removeProperty('--seg-on');
		}
		var ac = t.accent;
		if (ac) {
			r.style.setProperty('--accent', rgb(ac.accent));
			r.style.setProperty('--accent-hover', rgb(ac.accentHover));
			r.style.setProperty('--accent-ink', rgb(ac.accentInk));
			r.style.setProperty('--accent-text', rgb(ac.accentText));
			r.style.setProperty('--accent-soft', rgba(ac.accentSoftRgb, ac.accentSoftA));
			r.style.setProperty('--accent-line', ac.accentLineA < 1 ? rgba(ac.accentLineRgb, ac.accentLineA) : rgb(ac.accentLineRgb));
			r.style.setProperty('--focus', rgb(ac.focus));
			r.style.setProperty('--v-accent', rgb(ac.vAccent));
			r.style.setProperty('--v-accent-ink', rgb(ac.vAccentInk));
			r.style.setProperty('--v-chart-1', rgb(ac.chart1));
		} else {
			r.style.removeProperty('--accent');
			r.style.removeProperty('--accent-hover');
			r.style.removeProperty('--accent-ink');
			r.style.removeProperty('--accent-text');
			r.style.removeProperty('--accent-soft');
			r.style.removeProperty('--accent-line');
			r.style.removeProperty('--focus');
			r.style.removeProperty('--v-accent');
			r.style.removeProperty('--v-accent-ink');
			r.style.removeProperty('--v-chart-1');
		}
		var ok = t.ok;
		if (ok) {
			r.style.setProperty('--ok', rgb(ok.fill));
			r.style.setProperty('--ok-text', rgb(ok.text));
			r.style.setProperty('--ok-soft', rgba(ok.softRgb, ok.softA));
		} else {
			r.style.removeProperty('--ok');
			r.style.removeProperty('--ok-text');
			r.style.removeProperty('--ok-soft');
		}
		var wn = t.warn;
		if (wn) {
			r.style.setProperty('--warn', rgb(wn.fill));
			r.style.setProperty('--warn-text', rgb(wn.text));
			r.style.setProperty('--warn-soft', rgba(wn.softRgb, wn.softA));
			r.style.setProperty('--warn-ink', rgb(wn.ink));
		} else {
			r.style.removeProperty('--warn');
			r.style.removeProperty('--warn-text');
			r.style.removeProperty('--warn-soft');
			r.style.removeProperty('--warn-ink');
		}
		var er = t.err;
		if (er) {
			r.style.setProperty('--err', rgb(er.fill));
			r.style.setProperty('--err-text', rgb(er.text));
			r.style.setProperty('--err-soft', rgba(er.softRgb, er.softA));
			r.style.setProperty('--err-ink', rgb(er.ink));
		} else {
			r.style.removeProperty('--err');
			r.style.removeProperty('--err-text');
			r.style.removeProperty('--err-soft');
			r.style.removeProperty('--err-ink');
		}
		var nf = t.info;
		if (nf) {
			r.style.setProperty('--info', rgb(nf.fill));
			r.style.setProperty('--info-text', rgb(nf.text));
			r.style.setProperty('--info-soft', rgba(nf.softRgb, nf.softA));
			r.style.setProperty('--info-ink', rgb(nf.ink));
		} else {
			r.style.removeProperty('--info');
			r.style.removeProperty('--info-text');
			r.style.removeProperty('--info-soft');
			r.style.removeProperty('--info-ink');
		}
	}

	function syncMeta(bgHex) {
		var m = d.querySelector('meta[name="theme-color"]');
		if (!m) return;
		var bg = bgHex;
		if (!bg && w.getComputedStyle) bg = w.getComputedStyle(d.documentElement).getPropertyValue('--bg').trim();
		if (bg && m.getAttribute('content') !== bg) m.setAttribute('content', bg);
	}

	function apply(opts) {
		var r = d.documentElement;
		var pid = opts && validPalette(opts.palette) ? opts.palette
			: readPref(r, 'palette', 'vantage.palette.own', 'vantage.palette', validPalette, 'vantage');
		var spec = opts && validColors(opts.colors) ? opts.colors
			: readPref(r, 'colors', 'vantage.colors.own', 'vantage.colors', validColors, '-');
		var dark = r.getAttribute('data-darkmode') === 'true';
		if (pid === 'vantage') r.removeAttribute('data-vt-palette');
		else r.setAttribute('data-vt-palette', pid);
		var out = derive(pid, parse(spec), dark);
		applyTokens(r, out.tokens);
		syncMeta(out.bgHex);
		return out;
	}

	w.vantagePalette = {
		PALETTES: PALETTES,
		ROLES: ROLES,
		SWATCHES: SWATCHES,
		PRESETS: PRESETS,
		validPalette: validPalette,
		validColors: validColors,
		parse: parse,
		serialize: serialize,
		hexToRgb: hexToRgb,
		rgbToHex: rgbToHex,
		ratio: ratio,
		blend: blend,
		derive: derive,
		apply: apply,
		syncMeta: syncMeta
	};

	apply();

	/* Follow OS dark/light switches when Theme is Auto (on login page too). */
	if (w.matchMedia) {
		var mq = w.matchMedia('(prefers-color-scheme: dark)');
		var onMode = function () {
			var r = d.documentElement;
			if (r.getAttribute('data-theme') !== 'auto') return;
			r.setAttribute('data-darkmode', mq.matches ? 'true' : 'false');
			apply();
		};
		if (mq.addEventListener) mq.addEventListener('change', onMode);
	}
})(window, document);
