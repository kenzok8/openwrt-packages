#!/usr/bin/env node
// Generates packages/maofan-screen/src/assets.h with 4-bit anti-aliased
// SF Pro Display / PingFang SC glyphs (with tabular digits), MaoFan Cat logo,
// and crisp action icons for Cloud-Fan V7 1.47" (172x320) V6 UI.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import os from 'node:os';

const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');
const OUT_H = path.join(ROOT, 'src', 'assets.h');
const CAT_SVG_PATH = path.resolve(ROOT, '../luci-theme-maofan/htdocs/luci-static/maofan/cat-logo.svg');

const catSvg = fs.readFileSync(CAT_SVG_PATH, 'utf8');
const pathMatch = catSvg.match(/d="([^"]+)"/);
if (!pathMatch) throw new Error('Cannot extract cat-logo.svg path');
const CAT_D = pathMatch[1];

const ASCII = Array.from({ length: 95 }, (_, i) => String.fromCharCode(32 + i)).join('');
const SYMS = '↑↓·°—‹›';
const CN = '实时流量上传下载今日台在线网络状态公内无有未连接检测中离线动态拨号静态无线中继蜂窝共享活跃拥塞控制加速硬件软件开启内存存储云帆月日周一二三四五六正常断开亮度息屏设备详情暂页轻点查看扫码相机或微信顶栏返回配置主峰值趋势现';

function uniqueSorted(str) {
  return [...new Set([...str])].sort((a, b) => a.codePointAt(0) - b.codePointAt(0));
}

const FONTS = [
  { name: 'font_68', size: 68, weight: 800, tabular: true, family: '"SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted('0123456789') },
  { name: 'font_40', size: 40, weight: 800, tabular: false, family: '"SF Pro Display", "PingFang SC", -apple-system, sans-serif', chars: uniqueSorted('0123456789NAT公网离线检测中未') },
  { name: 'font_38', size: 38, weight: 800, tabular: true, family: '"SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted('0123456789.-') },
  { name: 'font_30', size: 30, weight: 800, tabular: true, family: '"SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted('0123456789.-') },
  { name: 'font_24', size: 24, weight: 800, tabular: true, family: '"SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted('0123456789.-') },
  { name: 'font_18', size: 18, weight: 700, tabular: true, family: '"SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted('0123456789°.-') },
  { name: 'font_14', size: 14, weight: 600, tabular: true, family: '"PingFang SC", "SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted(ASCII + SYMS + CN) },
  { name: 'font_13', size: 13, weight: 500, tabular: true, family: '"PingFang SC", "SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted(ASCII + SYMS + CN) },
  { name: 'font_11', size: 11, weight: 500, tabular: true, family: '"PingFang SC", "SF Pro Display", -apple-system, sans-serif', chars: uniqueSorted(ASCII + '↑↓·' + '上传下载有线峰值今日暂无流量现在') },
];

// Crisp bottom action & top-right QR icons rasterized onto 4-bit AA alpha bitmaps
const WIRE_ICONS = [
  {
    name: 'icon_sun', w: 15, h: 15, vb: 16,
    strokes: [
      { circle: [8, 8, 2.7], sw: 1.45 },
      { d: 'M8 1.6v1.8M8 12.6v1.8M1.6 8h1.8M12.6 8h1.8M3.5 3.5l1.3 1.3M11.2 11.2l1.3 1.3M12.5 3.5l-1.3 1.3M4.8 11.2l-1.3 1.3', sw: 1.4 },
    ]
  },
  {
    name: 'icon_moon', w: 15, h: 15, vb: 16,
    fillPaths: [
      'M12.8 9.9A5.4 5.4 0 1 1 6.1 3.2a4.3 4.3 0 0 0 6.7 6.7Z',
    ]
  },
  {
    name: 'icon_qr', w: 16, h: 16, vb: 16,
    strokes: [
      { rrect: [1.6, 1.6, 4.8, 4.8, 0.9], sw: 1.4 },
      { rrect: [9.6, 1.6, 4.8, 4.8, 0.9], sw: 1.4 },
      { rrect: [1.6, 9.6, 4.8, 4.8, 0.9], sw: 1.4 },
    ],
    fillPaths: [
      'M9.2 9.2h2.2v2.2H9.2zM12.4 9.2H14.6v2.2h-2.2zM12.4 12.4H14.6v2.2h-2.2zM9.2 12.4h2.2v2.2H9.2z',
    ]
  }
];

const html = `<!doctype html><html><head><meta charset="utf-8"></head><body><pre id="out"></pre><script>
const FONTS = ${JSON.stringify(FONTS)};
const CAT_D = ${JSON.stringify(CAT_D)};
const WIRE_ICONS = ${JSON.stringify(WIRE_ICONS)};

function pack4(alphaArr) {
  const bytes = [];
  for (let i = 0; i < alphaArr.length; i += 2) {
    const a = alphaArr[i] & 0x0f;
    const b = (i + 1 < alphaArr.length) ? (alphaArr[i + 1] & 0x0f) : 0;
    bytes.push((a << 4) | b);
  }
  return bytes;
}

function renderFonts() {
  const c = document.createElement('canvas');
  c.width = 160; c.height = 160;
  const ctx = c.getContext('2d', { willReadFrequently: true });
  const results = [];

  for (const f of FONTS) {
    ctx.font = f.weight + ' ' + f.size + 'px ' + f.family;
    ctx.textBaseline = 'alphabetic';
    const baseY = 120;
    const baseX = 28;
    const glyphs = [];
    const bitmapBytes = [];
    let ascent = Math.round(f.size * 0.85);
    let descent = Math.round(f.size * 0.2);

    for (const ch of f.chars) {
      const cp = ch.codePointAt(0);
      ctx.clearRect(0, 0, c.width, c.height);
      ctx.font = f.weight + ' ' + f.size + 'px ' + f.family;
      ctx.fillStyle = '#ffffff';
      const m = ctx.measureText(ch);
      const adv = Math.max(1, Math.round(m.width));
      ctx.fillText(ch, baseX, baseY);

      const img = ctx.getImageData(0, 0, c.width, c.height).data;
      let minX = c.width, minY = c.height, maxX = -1, maxY = -1;
      for (let y = 0; y < c.height; y++) {
        for (let x = 0; x < c.width; x++) {
          const a = img[(y * c.width + x) * 4 + 3];
          if (a >= 12) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      if (maxX < minX) {
        glyphs.push({ cp, w: 0, h: 0, ox: 0, oy: 0, adv, off: 0 });
      } else {
        const w = maxX - minX + 1;
        const h = maxY - minY + 1;
        const ox = minX - baseX;
        const oy = minY - baseY;
        const raw = [];
        for (let y = minY; y <= maxY; y++) {
          for (let x = minX; x <= maxX; x++) {
            const a = img[(y * c.width + x) * 4 + 3];
            raw.push(Math.min(15, Math.round(a / 17)));
          }
        }
        const off = bitmapBytes.length;
        const packed = pack4(raw);
        for (const b of packed) bitmapBytes.push(b);
        glyphs.push({ cp, w, h, ox, oy, adv, off });
      }
    }

    // Enforce tabular-nums (uniform digit advance) so live values never jitter horizontally
    if (f.tabular) {
      const digits = glyphs.filter(g => g.cp >= 0x30 && g.cp <= 0x39);
      if (digits.length > 0) {
        const maxAdv = Math.max(...digits.map(g => g.adv));
        for (const g of digits) {
          const delta = maxAdv - g.adv;
          if (delta > 0) {
            g.ox += Math.round(delta / 2);
            g.adv = maxAdv;
          }
        }
      }
    }

    results.push({ name: f.name, size: f.size, ascent, descent, glyphs, data: bitmapBytes });
  }
  return results;
}

function rasterizeCanvas(c) {
  const ctx = c.getContext('2d', { willReadFrequently: true });
  const img = ctx.getImageData(0, 0, c.width, c.height).data;
  const raw = [];
  for (let i = 0; i < c.width * c.height; i++) {
    raw.push(Math.min(15, Math.round(img[i * 4 + 3] / 17)));
  }
  return pack4(raw);
}

function renderIcons() {
  const results = [];
  // 1. Authentic MaoFan Cat Logo (16x18 for Page 3 top-left header)
  {
    const w = 16, h = 18;
    const c = document.createElement('canvas');
    c.width = w; c.height = h;
    const ctx = c.getContext('2d', { willReadFrequently: true });
    ctx.scale(w / 166.0, h / 184.0);
    ctx.fillStyle = '#ffffff';
    ctx.fill(new Path2D(CAT_D), 'evenodd');
    results.push({ name: 'icon_cat_hdr', w, h, data: rasterizeCanvas(c) });
  }
  // 2. Crisp action icons
  for (const ic of WIRE_ICONS) {
    const c = document.createElement('canvas');
    c.width = ic.w; c.height = ic.h;
    const ctx = c.getContext('2d', { willReadFrequently: true });
    ctx.scale(ic.w / ic.vb, ic.h / ic.vb);
    ctx.strokeStyle = '#ffffff';
    ctx.fillStyle = '#ffffff';
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (const s of (ic.strokes || [])) {
      ctx.lineWidth = s.sw;
      if (s.d) {
        ctx.stroke(new Path2D(s.d));
      } else if (s.circle) {
        ctx.beginPath();
        ctx.arc(s.circle[0], s.circle[1], s.circle[2], 0, Math.PI * 2);
        ctx.stroke();
      } else if (s.rrect) {
        ctx.beginPath();
        ctx.roundRect(s.rrect[0], s.rrect[1], s.rrect[2], s.rrect[3], s.rrect[4]);
        ctx.stroke();
      }
    }
    for (const d of (ic.fillPaths || [])) {
      ctx.fill(new Path2D(d));
    }
    for (const fl of (ic.fills || [])) {
      ctx.beginPath();
      ctx.arc(fl.cx, fl.cy, fl.r, 0, Math.PI * 2);
      ctx.fill();
    }
    results.push({ name: ic.name, w: ic.w, h: ic.h, data: rasterizeCanvas(c) });
  }
  return results;
}

const payload = { fonts: renderFonts(), icons: renderIcons() };
document.getElementById('out').textContent = JSON.stringify(payload);
</script></body></html>`;

const tmpHtml = path.join(os.tmpdir(), 'maofan_gen_assets.html');
fs.writeFileSync(tmpHtml, html, 'utf8');
const dom = execFileSync(CHROME, [
  '--headless=new', '--disable-gpu', '--dump-dom', `file://${tmpHtml}`
], { maxBuffer: 64 * 1024 * 1024 }).toString('utf8');
fs.unlinkSync(tmpHtml);

const m = dom.match(/<pre id="out">([\s\S]*?)<\/pre>/);
if (!m) throw new Error('Failed to extract rendered glyph JSON from Chrome DOM');
const payload = JSON.parse(m[1].replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>'));

function formatByteArray(arr) {
  const lines = [];
  for (let i = 0; i < arr.length; i += 20) {
    lines.push('    ' + arr.slice(i, i + 20).map(b => '0x' + b.toString(16).padStart(2, '0')).join(','));
  }
  return lines.join(',\n');
}

let out = `/* Auto-generated by scripts/gen-assets.mjs - DO NOT EDIT MANUALLY */\n`;
out += `#ifndef MAOFAN_SCREEN_ASSETS_H\n#define MAOFAN_SCREEN_ASSETS_H\n#include <stdint.h>\n\n`;
out += `typedef struct {\n    uint32_t cp;\n    uint8_t w, h;\n    int8_t ox, oy;\n    uint8_t adv;\n    uint32_t off;\n} mf_glyph_t;\n\n`;
out += `typedef struct {\n    uint8_t size;\n    uint8_t ascent;\n    uint16_t count;\n    const mf_glyph_t *glyphs;\n    const uint8_t *data;\n} mf_font_t;\n\n`;
out += `typedef struct {\n    uint8_t w, h;\n    const uint8_t *data;\n} mf_icon_t;\n\n`;

let totalBytes = 0;
for (const ic of payload.icons) {
  totalBytes += ic.data.length;
  out += `static const uint8_t ${ic.name}_data[${ic.data.length}] = {\n${formatByteArray(ic.data)}\n};\n`;
  out += `static const mf_icon_t ${ic.name} = { ${ic.w}, ${ic.h}, ${ic.name}_data };\n\n`;
}

for (const f of payload.fonts) {
  totalBytes += f.data.length;
  out += `static const uint8_t ${f.name}_data[${f.data.length}] = {\n${formatByteArray(f.data)}\n};\n`;
  out += `static const mf_glyph_t ${f.name}_glyphs[${f.glyphs.length}] = {\n`;
  for (const g of f.glyphs) {
    out += `    { 0x${g.cp.toString(16)}, ${g.w}, ${g.h}, ${g.ox}, ${g.oy}, ${g.adv}, ${g.off} },\n`;
  }
  out += `};\n`;
  out += `static const mf_font_t ${f.name} = { ${f.size}, ${f.ascent}, ${f.glyphs.length}, ${f.name}_glyphs, ${f.name}_data };\n\n`;
}

out += `#endif\n`;
fs.mkdirSync(path.dirname(OUT_H), { recursive: true });
fs.writeFileSync(OUT_H, out, 'utf8');
console.log(`Generated ${OUT_H} (${payload.fonts.length} fonts, ${payload.icons.length} icons, raw bitmap bytes: ${(totalBytes/1024).toFixed(1)} KB)`);
