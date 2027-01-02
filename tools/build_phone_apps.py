#!/usr/bin/env python3
"""VicePlus — Single-Source-of-Truth 5-App 1:1 Original Sunshine Phone Suite Builder.

Generates ALL FIVE VicePlus 3D Phone Apps from ONE exact shared Sunshine Garages UI template:
  1. `sunshine`         — Garages, Storage Lots & Stored Vehicles (1:1 Original Garages layout!)
  2. `leonida-realty`   — Homes, Mansions, Walk-In Hotels/Motels & Yard Enclosures (with direct Buy!)
  3. `leonida-motors`   — Cars, Trucks, Motorcycles & Buyable/Sleepable RVs
  4. `leonida-marine`   — Boats, PWCs, Superyachts & Marinas/Docks
  5. `leonida-aviation` — Private Jets, Prop/Seaplanes & Helicopters

Every single app uses the EXACT SAME original Sunshine CSS, header bar, sunset stripe, balance pill,
warm-alabaster doodle background, section rhythm (My Owned Items -> My Lots/Facilities -> Directory),
listing photo cards, hero/facts detail view, and bottom confirmation sheet!
"""
from __future__ import annotations

import json
import math
import pathlib
import shutil
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[1]
APPS_DIR = ROOT / "src" / "phone" / "apps"

# Exact 1:1 Original Sunshine Garages CSS (verbatim palette, typography, geometry, doodle wallpaper)
SUNSHINE_CSS = r"""  /* VicePlus Unified Phone Suite — Exact 1:1 Original Sunshine Garages Phone Grammar */
  :root {
    --bg: #E4E1DC; --card: #FAF9F6; --line: #C4C0B8; --ink: #161520; --muted: #4E4B57;
    --navy: #1E1B3A; --navy-2: #2A2650; --sun: #FFB627; --orange: #F47B20; --pink: #E0457B; --teal: #1AA88C;
    --focus: #F47B20; --radius: 14px;
    --font: "Segoe UI Variable Display", "Segoe UI", system-ui, sans-serif;
    color-scheme: light;
  }
  *, *::before, *::after { box-sizing: border-box; }
  html, body { margin: 0; height: auto; min-height: 100%; background: var(--bg); color: var(--ink);
    font: 400 15px/1.3 var(--font); -webkit-font-smoothing: antialiased; overflow-x: hidden; overflow-y: visible;
    scrollbar-width: none; user-select: none; }
  html::-webkit-scrollbar { display: none; }
  body {
    background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='120' height='120' fill='none' stroke='%23000' stroke-opacity='.035' stroke-width='2'%3E%3Ccircle cx='28' cy='30' r='9'/%3E%3Cpath d='M28 14v-6M28 52v-6M12 30H6M50 30h-6M17 19l-4-4M43 45l-4-4M17 41l-4 4M43 15l-4 4'/%3E%3Cpath d='M86 112V80M86 80c-8-8-20-6-24-2M86 80c8-8 20-6 24-2M86 80c-4-10-14-14-20-12M86 80c4-10 14-14 20-12'/%3E%3C/svg%3E");
  }
  [hidden] { display: none !important; }
  html { scroll-padding-top: 76px; scroll-padding-bottom: 14px; }
  button, [tabindex] { scroll-margin-top: 76px; scroll-margin-bottom: 14px; }
  button { all: unset; box-sizing: border-box; cursor: pointer; display: block; width: 100%; }
  svg.i { width: 22px; height: 22px; display: block; fill: currentColor; flex: none; }

  /* ---- header bar (identical across all 5 apps) ---- */
  .bar { position: sticky; top: 0; z-index: 5; background: var(--navy); color: #fff; }
  .bar-in { height: 54px; display: flex; align-items: center; gap: 10px; padding: 0 14px; }
  .bar .logo { width: 30px; height: 30px; flex: none; display: grid; place-items: center; }
  .bar .word { flex: 1; min-width: 0; }
  .bar .name { font-size: 20px; font-weight: 800; letter-spacing: -0.01em; line-height: 22px; }
  .bar .sub { font-size: 10px; font-weight: 600; letter-spacing: 0.18em; text-transform: uppercase; opacity: .7; }
  .bar .title { flex: 1; font-size: 18px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .pill { background: linear-gradient(90deg, #120F2A, #3A2F7A); border: 1px solid rgba(255,255,255,.18);
    border-radius: 99px; padding: 4px 12px; font-size: 14px; font-weight: 700; font-variant-numeric: tabular-nums; }
  .stripe { height: 9px; background: linear-gradient(var(--sun) 0 3px, var(--orange) 3px 6px, var(--pink) 6px 9px); }

  main { padding: 6px 12px 18px; }
  .section { font-size: 17px; font-weight: 700; margin: 14px 4px 8px; display: flex; align-items: center; gap: 6px; }
  .section .count { font-weight: 500; color: var(--muted); font-size: 14px; }
  .stack { display: flex; flex-direction: column; gap: 8px; }

  /* ---- rows (vehicles, properties, lots, directory entries) ---- */
  .row { position: relative; display: flex; align-items: center; gap: 12px; min-height: 64px; padding: 10px 14px 10px 10px;
    background: var(--card); border: 1.5px solid var(--line); border-radius: var(--radius); overflow: hidden; }
  .row .ic { width: 42px; height: 42px; border-radius: 50%; display: grid; place-items: center; flex: none;
    background: #E3E1DC; color: var(--navy); }
  .row .ic.sun { background: linear-gradient(160deg, var(--sun), var(--orange)); color: #fff; }
  .row .ic.teal { background: var(--teal); color: #fff; }
  .row .ic.navy { background: var(--navy); color: var(--sun); }
  .row .ic.pink { background: var(--pink); color: #fff; }
  .row .tx { flex: 1; min-width: 0; }
  .row .t { font-size: 16px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .row .d { font-size: 13.5px; font-weight: 500; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; margin-top: 1px; }
  .row .chev { color: var(--muted); flex: none; }
  .row .chev svg { width: 18px; height: 18px; }
  .row.static { border-style: dashed; background: transparent; cursor: default; }

  .chip { flex: none; font-size: 12px; font-weight: 700; padding: 3px 9px; border-radius: 99px; color: #fff; background: var(--muted); }
  .chip.parked, .chip.owned { background: var(--teal); }
  .chip.out, .chip.active { background: var(--orange); }
  .chip.with_you, .chip.price { background: var(--navy); }
  .chip.pink { background: var(--pink); }

  .pk-focus { outline: 3px solid var(--focus); outline-offset: 1px; }
  .row.pk-focus, .card.pk-focus, .listing.pk-focus, .btn.pk-focus { border-color: transparent; }

  /* ---- listings & lot cards (exact 1:1 Sunshine listing cards) ---- */
  .card { background: var(--card); border: 1.5px solid var(--line); border-radius: var(--radius); overflow: hidden; }
  .card .body, .listing .body { padding: 12px 14px 14px; }
  .card .big, .listing .big { font-size: 20px; font-weight: 800; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .card .line, .listing .line { display: flex; align-items: center; gap: 8px; font-size: 14.5px; color: #45434C; margin-top: 6px; }
  .card .line svg, .listing .line svg { width: 18px; height: 18px; color: #5B5864; }
  .listing { display: block; background: var(--card); border: 1.5px solid var(--line); border-radius: var(--radius); overflow: hidden; }
  .listing .pic { width: 100%; height: 128px; object-fit: cover; display: block; background: linear-gradient(150deg, #1E1B3A, #3D2B63); }
  .art { height: 118px; position: relative; overflow: hidden;
    background: linear-gradient(#FFCF6B 0%, #F79A55 38%, #E7698A 62%, #6E5C8F 62.5%, #4A4752 63%, #3C3A43 100%); }
  .art .s { position: absolute; left: 50%; top: 26px; width: 64px; height: 64px; margin-left: -32px; border-radius: 50%;
    background: linear-gradient(#FFE39A, #FFB627); box-shadow: 0 0 30px rgba(255, 200, 80, .7); }
  .art .ground { position: absolute; left: 0; right: 0; bottom: 0; height: 44px;
    background: repeating-linear-gradient(100deg, transparent 0 46px, rgba(255,255,255,.85) 46px 49px); opacity: .55; }
  .banner { text-align: center; font-weight: 800; font-size: 14.5px; padding: 4px 0; color: #10302A; background: var(--teal); }
  .banner.sale { background: var(--sun); color: #3A2400; }
  .price { font-size: 21px; font-weight: 800; color: var(--pink); font-variant-numeric: tabular-nums; margin-top: 4px; }
  .owned-tag { font-size: 20px; font-weight: 800; color: var(--pink); margin-top: 4px; }
  .blurb { font-size: 13.5px; color: var(--muted); margin-top: 4px; }

  .spaces { display: flex; gap: 5px; margin-top: 6px; }
  .spaces span { flex: 1; height: 7px; border-radius: 4px; background: #D9D6D0; }
  .spaces span.on { background: var(--teal); }

  /* ---- detail pages ---- */
  .hero { border-radius: var(--radius); overflow: hidden; position: relative; height: 150px; display: grid; place-items: center;
    background: radial-gradient(circle at 50% 110%, #8EF0D7, #22BFA0 45%, #167A79 80%, #1E1B3A); color: #fff; }
  .hero.sunset { background: radial-gradient(circle at 50% 110%, #FFC75A, #F47B20 45%, #8C3E7A 80%, #2A2350); }
  .hero svg { width: 92px; height: 92px; filter: drop-shadow(0 6px 10px rgba(0,0,0,.35)); }
  .hero-img { width: 100%; height: 168px; object-fit: cover; border-radius: var(--radius); display: block; background: linear-gradient(150deg, #1E1B3A, #3D2B63); }
  .h1 { font-size: 24px; font-weight: 800; margin: 12px 4px 0; line-height: 1.15; }
  .h1 + .d { margin: 2px 4px 0; color: var(--muted); font-size: 14px; }
  .facts { margin-top: 12px; }
  .facts .line { display: flex; gap: 10px; align-items: center; padding: 10px 4px; border-top: 1px solid var(--line); font-size: 15px; }
  .facts .line:last-child { border-bottom: 1px solid var(--line); }
  .facts svg { width: 20px; height: 20px; color: #5B5864; }
  .facts .v { margin-left: auto; font-weight: 700; text-align: right; }
  .fine { font-size: 12.5px; line-height: 17px; color: var(--muted); margin: 10px 4px 0; }
  .gap { height: 12px; }

  .btn { text-align: center; font-weight: 700; font-size: 16px; padding: 12px 14px; border-radius: 99px; background: var(--navy); color: #fff; }
  .btn.ghost { background: transparent; color: var(--ink); border: 1.5px solid var(--line); }
  .btn.danger { background: transparent; color: #C62D3A; border: 1.5px solid #E3B3B8; }
  .btn.small { font-size: 14px; padding: 9px 12px; }
  .pair { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }

  .closed { text-align: center; padding: 60px 20px; }
  .closed svg { width: 84px; height: 84px; margin: 0 auto 12px; display: block; opacity: .9; }
  .closed .h1 { margin: 0; }
  .closed .d { color: var(--muted); margin-top: 6px; }

  /* ---- confirm sheet ---- */
  dialog.sheet { margin: auto 0 0; width: 100%; max-width: none; border: 0; padding: 18px 16px 16px;
    border-radius: 20px 20px 0 0; background: var(--card); color: var(--ink); box-shadow: 0 -10px 30px rgba(0,0,0,.25); }
  dialog.sheet::backdrop { background: rgba(15, 12, 35, .55); }
  .sheet .k { font-size: 12px; font-weight: 700; letter-spacing: .12em; text-transform: uppercase; color: var(--orange); }
  .sheet .t { font-size: 21px; font-weight: 800; margin-top: 2px; }
  .sheet .d { font-size: 14px; color: var(--muted); margin-top: 6px; }
  .sheet .amount { font-size: 30px; font-weight: 800; margin-top: 10px; font-variant-numeric: tabular-nums; }
  .sheet .bal { font-size: 13px; color: var(--muted); }
  .sheet .pair { margin-top: 14px; }

  .toast { position: fixed; left: 12px; right: 12px; bottom: 14px; z-index: 9; background: var(--navy); color: #fff;
    border-radius: 14px; padding: 11px 14px; font-size: 14px; font-weight: 600; box-shadow: 0 8px 24px rgba(0,0,0,.3); }
  .toast.bad { background: #8E1F2C; }
  .about { text-align: center; font-size: 12px; color: var(--muted); margin-top: 18px; }"""

SHARED_SVGS = r"""  const SVG = {
    logo: '<svg viewBox="0 0 32 32" class="i" style="width:100%;height:100%"><defs><linearGradient id="sg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFD36A"/><stop offset=".55" stop-color="#F47B20"/><stop offset="1" stop-color="#E0457B"/></linearGradient></defs><circle cx="16" cy="16" r="15" fill="url(#sg)"/><path d="M1 18h30v2H1zM2 22.5h28v2H2zM4.5 27h23v2h-23z" fill="#1E1B3A"/></svg>',
    car: '<svg viewBox="0 0 24 24" class="i"><path d="M6.6 5.2A2.5 2.5 0 0 1 8.9 3.7h6.2a2.5 2.5 0 0 1 2.3 1.5L19 9h.6a1.4 1.4 0 0 1 0 2.8H21v6.2a1 1 0 0 1-1 1h-1.6a1 1 0 0 1-1-1V17H6.6v1a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-6.2h1.4a1.4 1.4 0 0 1 0-2.8H5zM8.6 6l-1.3 3.4h9.4L15.4 6zM6.8 12.3a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3zm10.4 0a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3z"/></svg>',
    boat: '<svg viewBox="0 0 24 24" class="i"><path d="M11 2.5h1.6l6.2 9.3H12.6v1.4H11zM9.6 6.4v5.4H5.3zM2.5 14.6h19l-2.6 4.2a2 2 0 0 1-1.7.9H6.8a2 2 0 0 1-1.7-.9zM3 21.2c1.5 0 2.2-.8 4.5-.8s3 .8 4.5.8 2.2-.8 4.5-.8 3 .8 4.5.8v1.3c-1.5 0-2.2-.8-4.5-.8s-3 .8-4.5.8-2.2-.8-4.5-.8-3 .8-4.5.8z"/></svg>',
    plane: '<svg viewBox="0 0 24 24" class="i"><path d="M12 2c.9 0 1.5 1 1.5 2.2v5.2l8 4.6v2.1l-8-2.4v4.4l2.2 1.7v1.7L12 20.6l-3.7.9v-1.7l2.2-1.7v-4.4l-8 2.4V14l8-4.6V4.2C10.5 3 11.1 2 12 2z"/></svg>',
    heli: '<svg viewBox="0 0 24 24" class="i"><path d="M3 3.5h18v1.6h-8.2V7H14c3.3 0 6 2.4 6 5.4 0 2.2-1.5 3.6-3.6 3.6H17v1.8h3v1.7H7.5v-1.7h2.9V16H9.5c-.8 0-1.5-.3-2-.9L5.6 13H2V9.5h1.6L5 11.2h1.7C7.5 8.7 9.7 7 12.2 7h-1V5.1H3zm12 5.6V12h3.4a4.5 4.5 0 0 0-3.4-2.9zM12.1 16v1.8h3.2V16z"/></svg>',
    bike: '<svg viewBox="0 0 24 24" class="i"><path d="M9 3h6v2h-2.1v2.3l1.9 1.2V7h3v2.6l-3.6 1.4.8 1.3V20a2 2 0 0 1-4 0v-3h-.2v3a2 2 0 0 1-4 0v-7.7l.8-1.3L3.9 9.6V7h3v1.5l1.9-1.2V5H9zM10 13.5h4V11h-4z"/></svg>',
    rv: '<svg viewBox="0 0 24 24" class="i"><path d="M3 6a2 2 0 0 1 2-2h11.5a2 2 0 0 1 1.8 1.1L20 8.5V16a1.5 1.5 0 0 1-1.5 1.5H18a2.5 2.5 0 0 1-5 0H9a2.5 2.5 0 0 1-5 0H3V6zm3 1.5v3h4.5v-3H6zm6.5 0v3H17l-1.1-3h-3.4zM6.5 16a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2zm9 0a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2z"/></svg>',
    home: '<svg viewBox="0 0 24 24" class="i"><path d="M10 20v-6h4v6h5v-8h3L12 3 2 12h3v8z"/></svg>',
    bed: '<svg viewBox="0 0 24 24" class="i"><path d="M7 13c1.66 0 3-1.34 3-3S8.66 7 7 7s-3 1.34-3 3 1.34 3 3 3zm12-6h-8v7H3V5H1v15h2v-3h18v3h2v-9c0-2.21-1.79-4-4-4z"/></svg>',
    paw: '<svg viewBox="0 0 24 24" class="i"><path d="M4.5 9.5a2.5 2.5 0 1 1 5 0 2.5 2.5 0 0 1-5 0zm10 0a2.5 2.5 0 1 1 5 0 2.5 2.5 0 0 1-5 0zM9 5a2 2 0 1 1 6 0 2 2 0 0 1-6 0zm-3 11c0-2.5 3-4.5 6-4.5s6 2 6 4.5c0 1.6-1.5 3-3 3H9c-1.5 0-3-1.4-3-3z"/></svg>',
    pin: '<svg viewBox="0 0 24 24" class="i"><path d="M12 2a7 7 0 0 1 7 7c0 5.2-7 13-7 13S5 14.2 5 9a7 7 0 0 1 7-7zm0 4.2a2.8 2.8 0 1 0 0 5.6 2.8 2.8 0 0 0 0-5.6z"/></svg>',
    store: '<svg viewBox="0 0 24 24" class="i"><path d="M4 4h16l1.5 5a3 3 0 0 1-5 2.2 3 3 0 0 1-4.5 0 3 3 0 0 1-4.5 0A3 3 0 0 1 2.5 9zM4 13.2a4.8 4.8 0 0 0 2.5.3V20h4v-4h3v4h4v-6.5a4.8 4.8 0 0 0 2.5-.3V22H4z"/></svg>',
    info: '<svg viewBox="0 0 24 24" class="i"><path d="M12 2a10 10 0 1 1 0 20 10 10 0 0 1 0-20zm-1.3 8v8h2.6v-8zm1.3-4.3a1.6 1.6 0 1 0 0 3.2 1.6 1.6 0 0 0 0-3.2z"/></svg>',
    dot: '<svg viewBox="0 0 24 24" class="i"><circle cx="12" cy="12" r="5"/></svg>',
    chev: '<svg viewBox="0 0 24 24" class="i"><path d="M8.6 4.6 10 3.2 18.8 12 10 20.8l-1.4-1.4 7.4-7.4z"/></svg>',
  };"""

SHARED_HELPERS = r"""  const svgEl = (n) => { const t = document.createElement('template'); t.innerHTML = SVG[n] || ''; return t.content.firstChild; };
  const hydrate = (root) => { for (const el of root.querySelectorAll('[data-svg]')) if (!el.firstChild) el.appendChild(svgEl(el.dataset.svg)); };
  const $ = (id) => document.getElementById(id);
  const dollars = (n) => '$' + Number(n || 0).toLocaleString('en-US');
  const priceStr = (n) => (Number(n || 0) === 0 ? 'Free' : dollars(n));
  const show = (el, on) => { if (el && el.hidden === !!on) el.hidden = !on; };
  const setText = (el, t) => { if (!el) return; t = t == null ? '' : String(t); if (el.textContent !== t) el.textContent = t; };
  const list = (x) => Array.isArray(x) ? x : (x && typeof x === 'object' ? Object.values(x) : []);
  function distStr(st, x, y) {
    if (!st || st.px == null || st.py == null || x == null || y == null) return '—';
    const m = Math.hypot(x - st.px, y - st.py);
    const mi = m / 1609.344;
    return mi < 0.1 ? `${Math.round((m * 3.28084) / 10) * 10} ft` : `${mi.toFixed(mi < 10 ? 1 : 0)} mi`;
  }
  function makeRow(icon, cls, title, desc, onPress, chipText, chipCls) {
    const el = document.createElement(onPress ? 'button' : 'div');
    el.className = 'row' + (onPress ? '' : ' static');
    el.innerHTML = `<span class="ic ${cls || ''}"><span data-svg="${icon}"></span></span><div class="tx"><div class="t"></div><div class="d"></div></div>${chipText ? `<span class="chip ${chipCls || ''}"></span>` : (onPress ? '<span class="chev" data-svg="chev"></span>' : '')}`;
    setText(el.querySelector('.t'), title);
    setText(el.querySelector('.d'), desc || '');
    if (chipText) setText(el.querySelector('.chip'), chipText);
    if (onPress) el.addEventListener('click', onPress);
    hydrate(el);
    return el;
  }
  function spacesHtml(used, total) {
    const n = Math.max(1, Math.min(12, total || 1));
    return '<div class="spaces">' + Array.from({ length: n }, (_, i) => `<span class="${i < (used || 0) ? 'on' : ''}"></span>`).join('') + '</div>';
  }
  function addFact(box, label, val) {
    const l = document.createElement('div'); l.className = 'line';
    l.append(label);
    const v = document.createElement('span'); v.className = 'v'; v.textContent = val;
    l.append(v); box.append(l);
  }
  function makeBtn(label, cls, fn) {
    const b = document.createElement('button');
    b.className = 'btn' + (cls ? ' ' + cls : '');
    b.textContent = label;
    b.addEventListener('click', fn);
    return b;
  }
  function route() {
    const h = (location.hash || '#home').slice(1);
    const [name, id] = h.split('/');
    return { name: name || 'home', id: id || '' };
  }
  const go = (to) => { location.hash = '#' + to; };
  addEventListener('phone-back', (e) => {
    if (document.querySelector('dialog[open]') || route().name !== 'home') return;
    e.preventDefault();
    phone.close();
  });
  let focused = null, sheetDone = null, toastT = null;
  document.addEventListener('focusin', (e) => {
    if (focused) focused.classList.remove('pk-focus');
    focused = e.target;
    if (focused && focused.classList) focused.classList.add('pk-focus');
  });
  function focusFirst(screen) {
    const b = screen && screen.querySelector('button:not([hidden]):not([disabled])');
    if (b) b.focus();
  }
  const L12 = {
    cancel: { en:'Cancel', fr:'Annuler', de:'Abbrechen', it:'Annulla', es:'Cancelar', pt:'Cancelar', pl:'Anuluj', ru:'Отмена', ko:'취소', ja:'キャンセル', zh:'取消', tr:'İptal' },
    confirm:{ en:'Confirm', fr:'Confirmer', de:'Bestätigen', it:'Conferma', es:'Confirmar', pt:'Confirmar', pl:'Potwierdź', ru:'Подтвердить', ko:'확인', ja:'確認', zh:'确认', tr:'Onayla' },
    after:  { en:'after', fr:'après', de:'danach', it:'dopo', es:'después', pt:'após', pl:'po', ru:'после', ko:'잔액', ja:'残高', zh:'余额', tr:'sonra' },
    low:    { en:'not enough', fr:'solde insuffisant', de:'nicht genug', it:'fondi insufficienti', es:'fondos insuficientes', pt:'saldo insuficiente', pl:'za mało środków', ru:'недостаточно', ko:'잔액 부족', ja:'残高不足', zh:'余额不足', tr:'yetersiz bakiye' },
  };
  const tr = (k) => { const lg = (last && last.lang) || 'en'; return (L12[k] && (L12[k][lg] || L12[k].en)) || k; };
  function confirmSheet({ k, t, d, amount, yes, danger }) {
    setText($('sh-k'), k); setText($('sh-t'), t); setText($('sh-d'), d || '');
    setText($('sh-amount'), amount != null ? priceStr(amount) : ''); show($('sh-amount'), amount != null);
    const bal = last ? (last.bank || 0) : 0;
    setText($('sh-bal'), amount != null ? (bal >= amount ? `BuckMe ${dollars(bal)} · ${tr('after')} ${dollars(bal - amount)}` : `BuckMe ${dollars(bal)} · ${tr('low')}`) : '');
    setText($('sh-no'), tr('cancel'));
    setText($('sh-yes'), yes || tr('confirm'));
    $('sh-yes').style.background = danger ? '#C62D3A' : '';
    return new Promise((resolve) => {
      const btn = danger ? $('sh-no') : $('sh-yes');
      sheetDone = (ok) => { sheetDone = null; btn.removeAttribute('autofocus'); $('sheet').close(); resolve(ok); };
      btn.setAttribute('autofocus', '');
      $('sheet').showModal();
    });
  }
  $('sh-yes').addEventListener('click', () => sheetDone && sheetDone(true));
  $('sh-no').addEventListener('click', () => sheetDone && sheetDone(false));
  $('sheet').addEventListener('close', () => sheetDone && sheetDone(false));
  function toast(text, bad) {
    setText($('toast'), text); $('toast').classList.toggle('bad', !!bad); show($('toast'), true);
    clearTimeout(toastT); toastT = setTimeout(() => show($('toast'), false), 3200);
  }
  async function call(fn, ...args) { return phone.call(fn, ...args); }
  // Smooth right-stick scroll (exact Sunshine speed & easing)
  const STICK_PX_S = 700;
  let stickWant = 0, stickNow = 0, stickAt = 0, stickRaf = 0, stickLast = 0;
  function stickFrame(t) {
    const dt = Math.min(0.05, (t - (stickLast || t)) / 1000); stickLast = t;
    if (performance.now() - stickAt > 300) stickWant = 0;
    stickNow += (stickWant - stickNow) * Math.min(1, dt * 12);
    if (Math.abs(stickNow) < 0.01 && stickWant === 0) { stickNow = 0; stickRaf = 0; stickLast = 0; return; }
    scrollBy(0, stickNow * STICK_PX_S * dt);
    stickRaf = requestAnimationFrame(stickFrame);
  }
  phone.on('leonida.stick', (v) => {
    if (typeof v !== 'number') return;
    stickWant = Math.max(-1, Math.min(1, v)); stickAt = performance.now();
    if (!stickRaf) stickRaf = requestAnimationFrame(stickFrame);
  });"""


def wrap_page(title: str, sub: str, main_html: str, body_js: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<style>
{SUNSHINE_CSS}
</style>
</head>
<body>

<header class="bar">
  <div class="bar-in">
    <span class="logo" data-svg="logo"></span>
    <div class="word" id="bar-word"><div class="name">{title}</div><div class="sub">{sub}</div></div>
    <div class="title" id="bar-title" hidden></div>
    <span class="pill" id="bank" hidden></span>
  </div>
  <div class="stripe"></div>
</header>

<main>
{main_html}
</main>

<dialog class="sheet" id="sheet">
  <div class="k" id="sh-k"></div>
  <div class="t" id="sh-t"></div>
  <div class="d" id="sh-d"></div>
  <div class="amount" id="sh-amount"></div>
  <div class="bal" id="sh-bal"></div>
  <div class="pair">
    <button class="btn ghost" id="sh-no">Cancel</button>
    <button class="btn" id="sh-yes">Confirm</button>
  </div>
</dialog>
<div class="toast" id="toast" hidden></div>

<script>
{SHARED_SVGS}
{SHARED_HELPERS}
{body_js}
  hydrate(document);
</script>
</body>
</html>
"""


def build_sunshine() -> str:
    main = r"""  <section class="screen closed" id="s-closed" hidden>
    <span data-svg="logo"></span>
    <div class="h1">We're closed</div>
    <div class="d">Load into Leonida free roam to manage garages and stored vehicles.</div>
  </section>

  <section class="screen" id="s-home" hidden>
    <div class="section">My Vehicles <span class="count" id="veh-count"></span></div>
    <div class="stack" id="veh-box"></div>
    <div class="row static" id="veh-empty"><span class="ic"><span data-svg="car"></span></span>
      <div class="tx"><div class="t">No vehicles on file</div><div class="d">Order from Motors, Marine, or Aviation — or park at your lot.</div></div></div>

    <div class="section">My Lots <span class="count" id="lot-count"></span></div>
    <div class="stack" id="lot-box"></div>
    <div class="row static" id="lot-empty"><span class="ic"><span data-svg="pin"></span></span>
      <div class="tx"><div class="t">You don't own a lot yet</div><div class="d">Browse Lots for Sale below.</div></div></div>

    <div class="section">Sunshine</div>
    <div class="stack">
      <button class="row" id="to-market"><span class="ic sun"><span data-svg="store"></span></span>
        <div class="tx"><div class="t">Lots for Sale</div><div class="d" id="market-d">Garages, marinas &amp; hangars across Leonida</div></div>
        <span class="chev" data-svg="chev"></span></button>
      <button class="row" id="to-vg" hidden><span class="ic teal"><span data-svg="car"></span></span>
        <div class="tx"><div class="t">Mega-Lots &amp; Marinas</div><div class="d" id="vg-d">Connected parking towers &amp; boat docks</div></div>
        <span class="chev" data-svg="chev"></span></button>
      <button class="row" id="to-about"><span class="ic"><span data-svg="info"></span></span>
        <div class="tx"><div class="t">About</div><div class="d">Sunshine Storage &amp; Registry</div></div>
        <span class="chev" data-svg="chev"></span></button>
    </div>
    <div class="about">Sunshine Storage &amp; Registry · VicePlus</div>
  </section>

  <section class="screen" id="s-market" hidden>
    <div class="gap" style="height:8px"></div>
    <div class="stack" id="listings"></div>
  </section>

  <section class="screen" id="s-lot" hidden>
    <div class="gap" style="height:8px"></div>
    <div class="card">
      <img class="pic" id="lot-img" alt="" style="width:100%;height:132px;object-fit:cover;display:block">
      <div class="banner" id="lot-banner">Owned</div>
      <div class="body">
        <div class="big" id="lot-name"></div>
        <div class="blurb" id="lot-blurb"></div>
        <div class="line"><span data-svg="car"></span><span id="lot-spaces"></span></div>
        <div class="line"><span data-svg="pin"></span><span id="lot-where"></span></div>
        <div class="spaces" id="lot-bar"></div>
      </div>
    </div>
    <div class="gap"></div>
    <div class="stack" id="lot-acts"></div>
    <div class="section" id="lot-cars-k">Spaces</div>
    <div class="stack" id="lot-cars"></div>
  </section>

  <section class="screen" id="s-car" hidden>
    <div class="gap" style="height:8px"></div>
    <div class="hero" id="car-hero"><span id="car-hero-ic"></span></div>
    <div class="h1" id="car-title"></div>
    <div class="d" id="car-cat"></div>
    <div class="facts" id="car-facts"></div>
    <div class="fine" id="car-hint"></div>
    <div class="gap"></div>
    <div class="stack" id="car-acts"></div>
  </section>

  <section class="screen" id="s-vg" hidden>
    <div class="gap" style="height:8px"></div>
    <div class="stack" id="vg-sections"></div>
  </section>

  <section class="screen" id="s-about" hidden>
    <div class="section">About</div>
    <div class="fine" style="margin-top:0">Sunshine Storage &amp; Registry manages all owned garages, collector bays, boat marinas, and private hangars across Leonida. Browse residences in Realty, and order vehicles in Motors, Marine, or Aviation.</div>
  </section>"""

    js = r"""  let last = null, lastSig = '';
  let vgData = { sections: [] }, vgActiveMod = '', vgBusy = false, vgRevision = 0;

  function unpack(s) {
    if (!s) return null;
    if (s.packed) {
      for (const k of ['props', 'facilities', 'hotels', 'enclosures', 'fleet']) {
        const v = s[k];
        if (typeof v === 'string') s[k] = JSON.parse(v);
        else if (v && typeof v === 'object') s[k] = JSON.parse(list(v).join(''));
      }
    }
    s.facilities = list(s.facilities);
    s.fleet = list(s.fleet);
    return s;
  }
  const vIcon = (v) => v.kind === 'boat' ? 'boat' : v.kind === 'heli' ? 'heli' : v.kind === 'plane' ? 'plane' : v.rv ? 'rv' : 'car';

  async function pressGarage(sec, rw) {
    if (vgBusy || !rw.key) return;
    vgBusy = true; ++vgRevision;
    try {
      const question = String(rw.ask || '');
      if (question && !await confirmSheet({ k: sec.title || sec.mod, t: rw.label, d: question, danger: true })) return;
      if (route().name !== 'vg') return;
      const next = await call('ssr.vg_press', sec.mod, rw.index, rw.key, sec.page, rw.label || '', question);
      if (next && route().name === 'vg') { vgData = next; render(true); }
    } catch (e) { toast(String(e), true); } finally { vgBusy = false; }
  }

  function render(force) {
    const s = last, r = route();
    const vgCount = list(vgData && vgData.sections).length;
    const sig = !s ? 'closed' : `${r.name}/${r.id}|${s.bank}|${s.fleet.length}|${s.facilities.filter(x=>x.owned).length}|${vgActiveMod}|${vgCount}`;
    if (!force && sig === lastSig) return;
    lastSig = sig;

    for (const sc of document.querySelectorAll('.screen')) show(sc, false);
    if (!s) { show($('bank'), false); show($('bar-word'), true); show($('bar-title'), false); show($('s-closed'), true); return; }

    setText($('bank'), dollars(s.bank)); show($('bank'), true);
    const isHome = r.name === 'home';
    show($('bar-word'), isHome); show($('bar-title'), !isHome);

    const ownedLots = s.facilities.filter(f => f.owned);
    const forSaleCount = s.facilities.filter(f => !f.owned).length;
    setText($('veh-count'), s.fleet.length ? String(s.fleet.length) : '');
    setText($('lot-count'), ownedLots.length ? String(ownedLots.length) : '');
    setText($('market-d'), forSaleCount ? `${forSaleCount} storage lots available` : 'All Leonida storage lots owned');
    show($('to-vg'), vgCount > 0);
    if (vgCount > 0) setText($('vg-d'), `${vgCount} connected garage & marina module${vgCount === 1 ? '' : 's'}`);

    if (isHome) {
      show($('s-home'), true);
      const vb = $('veh-box'); vb.textContent = '';
      show($('veh-empty'), s.fleet.length === 0);
      for (const v of s.fleet) {
        vb.append(makeRow(vIcon(v), v.rv ? 'teal' : 'navy', v.name, `${v.fac_name} · ${v.slot_label}`,
          () => go('car/' + encodeURIComponent(v.uid)), v.rv ? 'Sleeper RV' : 'Parked', 'parked'));
      }
      const lb = $('lot-box'); lb.textContent = '';
      show($('lot-empty'), ownedLots.length === 0);
      for (const f of ownedLots) {
        const el = makeRow('pin', 'pink', f.name, `${f.area} · ${f.used} of ${f.slots} slots used`,
          () => go('lot/' + encodeURIComponent(f.id)));
        el.querySelector('.tx').insertAdjacentHTML('beforeend', spacesHtml(f.used, f.slots));
        lb.append(el);
      }
      focusFirst($('s-home'));
      return;
    }

    if (r.name === 'market') {
      show($('s-market'), true); setText($('bar-title'), 'Lots for Sale');
      const box = $('listings'); box.textContent = '';
      for (const f of s.facilities) {
        const b = document.createElement('button'); b.className = 'listing';
        b.innerHTML = `<img class="pic" src="pics/realty_${f.tile}.jpg" alt="" onerror="this.style.display='none'"><div class="banner ${f.owned ? '' : 'sale'}">${f.owned ? 'Owned' : 'For Sale'}</div><div class="body"><div class="big"></div><div class="price"></div><div class="blurb"></div><div class="line"><span data-svg="car"></span><span>${f.used}/${f.slots} slots · ${f.kind_label}</span></div><div class="line"><span data-svg="pin"></span><span>${f.area} · ${distStr(s, f.x, f.y)}</span></div>${spacesHtml(f.used, f.slots)}</div>`;
        setText(b.querySelector('.big'), f.name);
        setText(b.querySelector('.price'), f.owned ? 'Owned' : priceStr(f.price));
        setText(b.querySelector('.blurb'), f.desc || '');
        hydrate(b);
        b.addEventListener('click', () => go('lot/' + encodeURIComponent(f.id)));
        box.append(b);
      }
      focusFirst($('s-market'));
      return;
    }

    if (r.name === 'lot') {
      const f = s.facilities.find(x => x.id === decodeURIComponent(r.id));
      if (!f) { go('home'); return; }
      show($('s-lot'), true); setText($('bar-title'), f.name);
      $('lot-img').src = `pics/realty_${f.tile}.jpg`;
      $('lot-banner').className = 'banner' + (f.owned ? '' : ' sale');
      setText($('lot-banner'), f.owned ? 'Owned' : 'For Sale');
      setText($('lot-name'), f.name);
      setText($('lot-blurb'), f.desc || '');
      setText($('lot-spaces'), `${f.used} of ${f.slots} slots used · ${f.kind_label}`);
      setText($('lot-where'), `${f.area} · ${distStr(s, f.x, f.y)}`);
      $('lot-bar').innerHTML = Array.from({ length: Math.min(12, f.slots || 1) }, (_, i) => `<span class="${i < f.used ? 'on' : ''}"></span>`).join('');
      const acts = $('lot-acts'); acts.textContent = '';
      if (!f.owned) {
        acts.append(makeBtn(`Buy · ${priceStr(f.price)}`, '', async () => {
          const ok = await confirmSheet({ k: 'Buy Property', t: f.name, d: `${f.slots} storage slots in ${f.area}.`, amount: f.price, yes: 'Buy' });
          if (!ok) return;
          try { last = unpack(await call('realty.buy_facility', f.id)); toast(`You own ${f.name}.`); render(true); } catch (e) { toast(String(e), true); }
        }));
      }
      acts.append(makeBtn('Set GPS', f.owned ? '' : 'ghost', async () => {
        try { last = unpack(await call('realty.gps_coord', f.x, f.y)); toast(`${f.name} pinned on GPS.`); } catch (e) { toast(String(e), true); }
      }));
      show($('lot-cars-k'), f.owned); show($('lot-cars'), f.owned);
      const lc = $('lot-cars'); lc.textContent = '';
      if (f.owned) {
        const parked = s.fleet.filter(v => v.fac_id === f.id);
        for (let i = 1; i <= f.slots; i++) {
          const v = parked.find(x => x.slot_idx === i);
          if (v) lc.append(makeRow(vIcon(v), 'navy', v.name, v.slot_label, () => go('car/' + encodeURIComponent(v.uid)), 'Parked', 'parked'));
          else lc.append(makeRow('dot', '', 'Empty', `Slot ${i} · free`, null));
        }
      }
      focusFirst($('s-lot'));
      return;
    }

    if (r.name === 'car') {
      const v = s.fleet.find(x => x.uid === decodeURIComponent(r.id));
      if (!v) { go('home'); return; }
      show($('s-car'), true); setText($('bar-title'), v.name);
      $('car-hero-ic').innerHTML = SVG[vIcon(v)] || SVG.car;
      setText($('car-title'), v.name);
      setText($('car-cat'), `${v.maker || 'Leonida'} · ${v.class_label || v.kind}`);
      const facts = $('car-facts'); facts.textContent = '';
      addFact(facts, 'Status', 'Parked');
      addFact(facts, 'Kept at', `${v.fac_name} · ${v.slot_label}`);
      addFact(facts, 'Distance', distStr(s, v.x, v.y));
      addFact(facts, 'Purchase value', dollars(v.paid || 0));
      setText($('car-hint'), v.rv ? 'Walk to the cabin side door to sleep or stash gear inside this RV.' : 'Waiting on its assigned space. Drive or sail it away whenever you like.');
      const acts = $('car-acts'); acts.textContent = '';
      acts.append(makeBtn('Set GPS to Vehicle', '', async () => {
        try { last = unpack(await call('realty.gps_vehicle', v.uid)); toast(`GPS pinned to ${v.name}.`); } catch (e) { toast(String(e), true); }
      }));
      acts.append(makeBtn('Move to Another Lot', 'ghost', async () => {
        try { last = unpack(await call('realty.move_vehicle', v.uid)); toast(`Relocated ${v.name}.`); render(true); } catch (e) { toast(String(e), true); }
      }));
      const refund = Math.round((v.paid || 0) * 0.6);
      acts.append(makeBtn(`Sell Vehicle · ${dollars(refund)}`, 'danger', async () => {
        const ok = await confirmSheet({ k: 'Sell Vehicle', t: `Sell ${v.name}?`, d: `Credits ${dollars(refund)} (60%) to BuckMe.`, amount: null, yes: 'Sell', danger: true });
        if (!ok) return;
        try { last = unpack(await call('realty.sell_vehicle', v.uid)); toast(`Sold ${v.name}.`); go('home'); } catch (e) { toast(String(e), true); }
      }));
      focusFirst($('s-car'));
      return;
    }

    if (r.name === 'vg') {
      show($('s-vg'), true);
      const secs = list(vgData && vgData.sections);
      const cur = vgActiveMod ? secs.find(x => x.mod === vgActiveMod) : null;
      setText($('bar-title'), cur ? (cur.title || cur.mod) : 'Mega-Lots & Marinas');
      const box = $('vg-sections'); box.textContent = '';
      if (!cur) {
        for (const sec of secs) {
          box.append(makeRow(sec.mod.toLowerCase().includes('boat') ? 'boat' : 'car', 'teal', sec.title || sec.mod,
            sec.subtitle || `${list(sec.rows).length} options`, () => {
              vgActiveMod = sec.mod;
              if (sec.pages) pressGarage(sec, { key: 'open', index: 0 }); else render(true);
            }));
        }
      } else {
        box.append(makeBtn(cur.back ? 'Back a level' : 'All Modules', 'ghost small', () => {
          if (cur.back) pressGarage(cur, { key: 'back', index: 0 }); else { vgActiveMod = ''; render(true); }
        }));
        for (const rw of list(cur.rows)) {
          const lbl = typeof rw === 'string' ? rw : (rw.label || rw.text || rw.name || 'Option');
          const val = typeof rw === 'object' && rw.value != null ? String(rw.value) : '';
          const desc = typeof rw === 'object' && rw.help ? String(rw.help) : '';
          box.append(makeRow(cur.mod.toLowerCase().includes('boat') ? 'boat' : 'car', '', lbl, desc || val,
            rw.key ? () => pressGarage(cur, rw) : null, val || '', 'with_you'));
        }
      }
      focusFirst($('s-vg'));
      return;
    }

    if (r.name === 'about') { show($('s-about'), true); setText($('bar-title'), 'About'); return; }
  }

  $('to-market').addEventListener('click', () => go('market'));
  $('to-vg').addEventListener('click', () => { go('vg'); refreshVg(); });
  $('to-about').addEventListener('click', () => go('about'));
  addEventListener('hashchange', () => { if (route().name !== 'vg') vgActiveMod = ''; else refreshVg(); render(true); scrollTo(0, 0); });

  async function refreshVg() {
    if (vgBusy) return;
    const rev = ++vgRevision;
    try {
      if (route().name !== 'vg') {
        const sum = await call('ssr.vg_state', 'summary');
        if (sum && rev === vgRevision && route().name !== 'vg') {
          const n = Number(sum.count || 0);
          vgData = { sections: Array.from({ length: n }, (_, i) => ({ mod: 'm' + i, title: 'Module', rows: [] })) };
          render(true);
        }
        return;
      }
      const d = await call('ssr.vg_state');
      if (d && rev === vgRevision) { vgData = d; render(true); }
    } catch (_) {}
  }
  async function poll() {
    try { last = unpack(await call('realty.status')); render(false); } catch (_) { last = null; render(false); }
  }
  setInterval(poll, 1600);
  setTimeout(refreshVg, 500);
  poll();"""
    return wrap_page("Sunshine", "Storage &amp; Registry", main, js)


def build_realty() -> str:
    main = r"""  <section class="screen closed" id="s-closed" hidden>
    <span data-svg="logo"></span>
    <div class="h1">We're closed</div>
    <div class="d">Load into Leonida free roam to browse homes, hotels &amp; enclosures.</div>
  </section>

  <section class="screen" id="s-home" hidden>
    <div class="section">My Properties <span class="count" id="prop-count"></span></div>
    <div class="stack" id="prop-box"></div>
    <div class="row static" id="prop-empty"><span class="ic"><span data-svg="home"></span></span>
      <div class="tx"><div class="t">No properties owned yet</div><div class="d">Browse Homes &amp; Mansions for Sale below.</div></div></div>

    <div class="section" id="stays-hdr">Active Stays &amp; Enclosures</div>
    <div class="stack" id="stays-box"></div>
    <div class="row static" id="stays-empty"><span class="ic"><span data-svg="bed"></span></span>
      <div class="tx"><div class="t">No active stays or habitats</div><div class="d">Book a walk-in suite or build a yard enclosure below.</div></div></div>

    <div class="section">Realty</div>
    <div class="stack">
      <button class="row" id="to-homes"><span class="ic sun"><span data-svg="home"></span></span>
        <div class="tx"><div class="t">Homes &amp; Mansions for Sale</div><div class="d" id="homes-d">Walk-in residences with multi-bay garages</div></div>
        <span class="chev" data-svg="chev"></span></button>
      <button class="row" id="to-hotels"><span class="ic pink"><span data-svg="bed"></span></span>
        <div class="tx"><div class="t">Walk-In Hotels &amp; Motels</div><div class="d" id="hotels-d">Book real suites with beds &amp; minibars</div></div>
        <span class="chev" data-svg="chev"></span></button>
      <button class="row" id="to-enc"><span class="ic navy"><span data-svg="paw"></span></span>
        <div class="tx"><div class="t">Yard Animal Enclosures</div><div class="d" id="enc-d">Habitats for panthers, tigers, gators &amp; horses</div></div>
        <span class="chev" data-svg="chev"></span></button>
      <button class="row" id="to-broker"><span class="ic teal"><span data-svg="pin"></span></span>
        <div class="tx"><div class="t">Vice Premier Realty Office</div><div class="d">Pin GPS to Victoria Sterling's luxury brokerage</div></div>
        <span class="chev" data-svg="chev"></span></button>
    </div>
    <div class="about">Leonida Realty · Homes, Stays &amp; Enclosures</div>
  </section>

  <section class="screen" id="s-list" hidden>
    <div class="gap" style="height:8px"></div>
    <div class="stack" id="list-box"></div>
  </section>

  <section class="screen" id="s-detail" hidden>
    <div class="gap" style="height:8px"></div>
    <img class="hero-img" id="det-img" alt="" hidden>
    <div class="h1" id="det-title"></div>
    <div class="d" id="det-sub"></div>
    <div class="facts" id="det-facts"></div>
    <div class="fine" id="det-desc"></div>
    <div class="gap"></div>
    <div class="stack" id="det-acts"></div>
  </section>"""

    js = r"""  let last = null, lastSig = '';
  function unpack(s) {
    if (!s) return null;
    if (s.packed) {
      for (const k of ['props', 'facilities', 'hotels', 'enclosures', 'fleet']) {
        const v = s[k];
        if (typeof v === 'string') s[k] = JSON.parse(v);
        else if (v && typeof v === 'object') s[k] = JSON.parse(list(v).join(''));
      }
    }
    s.props = list(s.props); s.hotels = list(s.hotels); s.enclosures = list(s.enclosures);
    return s;
  }

  function render(force) {
    const s = last, r = route();
    const sig = !s ? 'closed' : `${r.name}/${r.id}|${s.bank}|${s.props.filter(x=>x.owned).length}|${s.hotels.reduce((a,b)=>a+(b.nights||0),0)}|${s.enclosures.filter(x=>x.built).length}`;
    if (!force && sig === lastSig) return;
    lastSig = sig;

    for (const sc of document.querySelectorAll('.screen')) show(sc, false);
    if (!s) { show($('bank'), false); show($('bar-word'), true); show($('bar-title'), false); show($('s-closed'), true); return; }

    setText($('bank'), dollars(s.bank)); show($('bank'), true);
    const isHome = r.name === 'home';
    show($('bar-word'), isHome); show($('bar-title'), !isHome);

    const ownedP = s.props.filter(x => x.owned);
    const activeH = s.hotels.filter(x => (x.nights || 0) > 0);
    const builtE = s.enclosures.filter(x => x.built);
    setText($('prop-count'), ownedP.length ? String(ownedP.length) : '');
    setText($('homes-d'), `${s.props.length} residences (${ownedP.length} owned) · buy directly in-app`);
    setText($('hotels-d'), activeH.length ? `${activeH.length} active booking(s)` : `${s.hotels.length} walk-in hotels & motels`);
    setText($('enc-d'), `${builtE.length}/${s.enclosures.length} yard habitats built`);

    if (isHome) {
      show($('s-home'), true);
      const pb = $('prop-box'); pb.textContent = '';
      show($('prop-empty'), ownedP.length === 0);
      for (const p of ownedP) {
        pb.append(makeRow('home', p.is_main ? 'sun' : 'teal', p.name,
          `${p.area} · ${p.garage_spots || 1} Garage Spot${(p.garage_spots || 1) > 1 ? 's' : ''}`,
          () => go('prop/' + encodeURIComponent(p.id)), p.is_main ? 'Main' : 'Owned', 'owned'));
      }
      const sb = $('stays-box'); sb.textContent = '';
      const hasAny = activeH.length > 0 || builtE.length > 0;
      show($('stays-empty'), !hasAny);
      for (const h of activeH) {
        sb.append(makeRow('bed', 'pink', h.name, `${h.area} · ${h.amenities}`,
          () => go('hotel/' + encodeURIComponent(h.id)), `${h.nights} Night${h.nights > 1 ? 's' : ''}`, 'active'));
      }
      for (const e of builtE) {
        sb.append(makeRow('paw', 'navy', e.name, e.desc, () => go('enc'), 'Built', 'owned'));
      }
      focusFirst($('s-home'));
      return;
    }

    if (r.name === 'homes' || r.name === 'hotels' || r.name === 'enc') {
      show($('s-list'), true);
      const box = $('list-box'); box.textContent = '';
      if (r.name === 'homes') {
        setText($('bar-title'), 'Homes & Mansions');
        for (const p of s.props) {
          const b = document.createElement('button'); b.className = 'listing';
          const badge = p.is_main ? 'Main Safehouse' : (p.owned ? 'Owned' : 'For Sale');
          b.innerHTML = `<img class="pic" src="pics/realty_${p.tile}.jpg" alt="" onerror="this.style.display='none'"><div class="banner ${p.owned ? '' : 'sale'}">${badge}</div><div class="body"><div class="big"></div><div class="price"></div><div class="blurb"></div><div class="line"><span data-svg="car"></span><span>${p.garage_spots || 1} Garage Spot${(p.garage_spots || 1) > 1 ? 's' : ''}${p.has_yard ? ' · Private Yard' : ''}</span></div><div class="line"><span data-svg="pin"></span><span>${p.area} · ${distStr(s, p.x, p.y)}</span></div></div>`;
          setText(b.querySelector('.big'), p.name);
          setText(b.querySelector('.price'), p.owned ? 'Owned' : dollars(p.price));
          setText(b.querySelector('.blurb'), p.kind_label || '');
          hydrate(b);
          b.addEventListener('click', () => go('prop/' + encodeURIComponent(p.id)));
          box.append(b);
        }
      } else if (r.name === 'hotels') {
        setText($('bar-title'), 'Walk-In Hotels & Motels');
        for (const h of s.hotels) {
          box.append(makeRow('bed', 'pink', h.name, `${h.area} · ${h.amenities}`,
            () => go('hotel/' + encodeURIComponent(h.id)),
            h.nights > 0 ? `${h.nights} Night${h.nights > 1 ? 's' : ''}` : `${dollars(h.rate)}/nt`,
            h.nights > 0 ? 'owned' : 'price'));
        }
      } else if (r.name === 'enc') {
        setText($('bar-title'), 'Yard Animal Enclosures');
        for (const e of s.enclosures) {
          box.append(makeRow('paw', 'navy', e.name, e.desc, async () => {
            if (e.built) { toast(`${e.name} is already built.`); return; }
            const ok = await confirmSheet({ k: 'Yard Construction', t: `Build ${e.name}?`, d: e.desc, amount: e.price, yes: 'Pay & Build' });
            if (!ok) return;
            try { last = unpack(await call('realty.build_enclosure', e.id)); toast(`${e.name} scheduled for construction!`); render(true); } catch (err) { toast(String(err), true); }
          }, e.built ? 'Built' : dollars(e.price), e.built ? 'owned' : 'price'));
        }
      }
      focusFirst($('s-list'));
      return;
    }

    if (r.name === 'prop' || r.name === 'hotel') {
      show($('s-detail'), true);
      const img = $('det-img'), facts = $('det-facts'), acts = $('det-acts');
      facts.textContent = ''; acts.textContent = '';
      if (r.name === 'prop') {
        const p = s.props.find(x => x.id === decodeURIComponent(r.id));
        if (!p) { go('homes'); return; }
        setText($('bar-title'), p.name);
        img.src = `pics/realty_${p.tile}.jpg`; show(img, true);
        setText($('det-title'), p.name);
        setText($('det-sub'), `${p.area} · ${p.kind_label}`);
        addFact(facts, 'Price', p.owned ? 'Owned' : dollars(p.price));
        addFact(facts, 'Garage spots', `${p.garage_spots || 1} bay${(p.garage_spots || 1) > 1 ? 's' : ''}`);
        addFact(facts, 'Distance', distStr(s, p.x, p.y));
        addFact(facts, 'Yard / Enclosures', p.has_yard ? 'Eligible for animal habitats' : 'Interior residence');
        if (p.is_main) addFact(facts, 'Status', 'Primary Safehouse');
        setText($('det-desc'), p.desc || '');
        if (!p.owned) {
          acts.append(makeBtn(`Buy Property · ${dollars(p.price)}`, '', async () => {
            const ok = await confirmSheet({ k: 'Leonida Realty', t: `Buy ${p.name}?`, d: `Unlocks walk-in interior and ${p.garage_spots || 1} garage bay(s) in ${p.area}.`, amount: p.price, yes: 'Pay & Close Deed' });
            if (!ok) return;
            try { last = unpack(await call('realty.buy_property', p.id)); toast(`Purchased ${p.name}! GPS pinned.`); render(true); } catch (err) { toast(String(err), true); }
          }));
        } else if (!p.is_main) {
          acts.append(makeBtn('Set as Main Safehouse', '', async () => {
            try { last = unpack(await call('realty.set_main_safehouse', p.id)); toast(`${p.name} is now your Main Safehouse.`); render(true); } catch (err) { toast(String(err), true); }
          }));
        }
        acts.append(makeBtn('Set GPS to Property', p.owned && p.is_main ? '' : 'ghost', async () => {
          try { last = unpack(await call('realty.gps_coord', p.x, p.y)); toast(`GPS pinned to ${p.name}.`); } catch (err) { toast(String(err), true); }
        }));
      } else {
        const h = s.hotels.find(x => x.id === decodeURIComponent(r.id));
        if (!h) { go('hotels'); return; }
        setText($('bar-title'), h.name); show(img, false);
        setText($('det-title'), h.name);
        setText($('det-sub'), `${h.area} · Front Desk: ${h.npc_name}`);
        addFact(facts, 'Nightly rate', dollars(h.rate));
        addFact(facts, 'Amenities', h.amenities);
        addFact(facts, 'Current stay', h.nights > 0 ? `${h.nights} night(s) booked` : 'No active booking');
        setText($('det-desc'), 'Book remotely or walk in to check in at the front desk.');
        acts.append(makeBtn(`Book 1 Night · ${dollars(h.rate)}`, '', async () => {
          const ok = await confirmSheet({ k: h.name, t: 'Book 1 Night?', d: h.amenities, amount: h.rate, yes: 'Pay & Book' });
          if (!ok) return;
          try { last = unpack(await call('realty.book_hotel', h.id, 1)); toast(`Booked 1 night at ${h.name}.`); render(true); } catch (err) { toast(String(err), true); }
        }));
        const wk = Math.round(h.rate * 7 * 0.85);
        acts.append(makeBtn(`Book 7 Nights (15% Off) · ${dollars(wk)}`, 'ghost', async () => {
          const ok = await confirmSheet({ k: h.name, t: 'Book 7 Nights?', d: 'Includes 15% extended stay discount.', amount: wk, yes: 'Pay & Book' });
          if (!ok) return;
          try { last = unpack(await call('realty.book_hotel', h.id, 7)); toast(`Booked 7 nights at ${h.name}.`); render(true); } catch (err) { toast(String(err), true); }
        }));
        if (h.nights > 0) {
          acts.append(makeBtn('Check Out Early', 'danger', async () => {
            try { last = unpack(await call('realty.checkout_hotel', h.id)); toast(`Checked out of ${h.name}.`); render(true); } catch (err) { toast(String(err), true); }
          }));
        }
        acts.append(makeBtn('Set GPS to Front Desk', 'ghost', async () => {
          try { last = unpack(await call('realty.gps_coord', h.x, h.y)); toast(`GPS pinned to ${h.name}.`); } catch (err) { toast(String(err), true); }
        }));
      }
      focusFirst($('s-detail'));
    }
  }

  $('to-homes').addEventListener('click', () => go('homes'));
  $('to-hotels').addEventListener('click', () => go('hotels'));
  $('to-enc').addEventListener('click', () => go('enc'));
  $('to-broker').addEventListener('click', async () => {
    try { await call('realty.gps_coord', 240.0, -340.0); toast('GPS pinned to Vice Premier Realty.'); } catch (e) { toast(String(e), true); }
  });
  addEventListener('hashchange', () => { render(true); scrollTo(0, 0); });
  async function poll() {
    try { last = unpack(await call('realty.status')); render(false); } catch (_) { last = null; render(false); }
  }
  setInterval(poll, 1600);
  poll();"""
    return wrap_page("Realty", "Properties &amp; Stays", main, js)


def build_vehicle_domain(
    domain: str, title: str, sub: str,
    fleet_hdr: str, fleet_empty_t: str, fleet_empty_d: str,
    fac_hdr: str, fac_empty_t: str, fac_empty_d: str,
    icon_name: str, categories: list[tuple[str, str, str, str, str]],
    brokers_title: str, brokers_sub: str,
    with_vg_marinas: bool = False,
) -> str:
    cat_buttons = "\n".join(
        f'      <button class="row" id="to-{cid}"><span class="ic {cls}"><span data-svg="{ic}"></span></span>'
        f'<div class="tx"><div class="t">{cname}</div><div class="d">{cdesc}</div></div>'
        f'<span class="chev" data-svg="chev"></span></button>'
        for cid, cname, cdesc, cls, ic in categories
    )
    marina_btn = (
        '\n      <button class="row" id="to-marinas"><span class="ic pink"><span data-svg="boat"></span></span>'
        '<div class="tx"><div class="t">Marinas &amp; Docks</div><div class="d" id="marinas-d">Manage connected boat docks &amp; fuel</div></div>'
        '<span class="chev" data-svg="chev"></span></button>'
    ) if with_vg_marinas else ""
    marina_screen = (
        '\n  <section class="screen" id="s-marinas" hidden>\n    <div class="gap" style="height:8px"></div>\n    <div class="stack" id="vg-sections"></div>\n  </section>'
    ) if with_vg_marinas else ""

    main = f"""  <section class="screen closed" id="s-closed" hidden>
    <span data-svg="logo"></span>
    <div class="h1">We're closed</div>
    <div class="d">Load into Leonida free roam to browse {title}.</div>
  </section>

  <section class="screen" id="s-home" hidden>
    <div class="section">{fleet_hdr} <span class="count" id="fleet-count"></span></div>
    <div class="stack" id="fleet-box"></div>
    <div class="row static" id="fleet-empty"><span class="ic"><span data-svg="{icon_name}"></span></span>
      <div class="tx"><div class="t">{fleet_empty_t}</div><div class="d">{fleet_empty_d}</div></div></div>

    <div class="section">{fac_hdr} <span class="count" id="fac-count"></span></div>
    <div class="stack" id="fac-box"></div>
    <div class="row static" id="fac-empty"><span class="ic"><span data-svg="pin"></span></span>
      <div class="tx"><div class="t">{fac_empty_t}</div><div class="d">{fac_empty_d}</div></div></div>

    <div class="section">{title}</div>
    <div class="stack">
{cat_buttons}{marina_btn}
      <button class="row" id="to-dealers"><span class="ic"><span data-svg="pin"></span></span>
        <div class="tx"><div class="t">{brokers_title}</div><div class="d">{brokers_sub}</div></div>
        <span class="chev" data-svg="chev"></span></button>
    </div>
    <div class="about">Leonida {title} · {sub}</div>
  </section>

  <section class="screen" id="s-list" hidden>
    <div class="gap" style="height:8px"></div>
    <div class="stack" id="list-box"></div>
  </section>

  <section class="screen" id="s-detail" hidden>
    <div class="gap" style="height:8px"></div>
    <img class="hero-img" id="det-img" alt="">
    <div class="h1" id="det-title"></div>
    <div class="d" id="det-sub"></div>
    <div class="facts" id="det-facts"></div>
    <div class="fine" id="det-desc"></div>
    <div class="gap"></div>
    <div class="stack" id="det-acts"></div>
  </section>{marina_screen}"""

    cat_map_js = json.dumps({cid: cname for cid, cname, _, _, _ in categories})
    cat_binds_js = "\n".join(f"  $('to-{cid}').addEventListener('click', () => {{ go('cat/{cid}'); loadCatalog('{cid}'); }});" for cid, *_ in categories)

    vg_js = r"""
  let vgData = { sections: [] }, vgActiveMod = '', vgBusy = false, vgRevision = 0;
  async function pressGarage(sec, rw) {
    if (vgBusy || !rw.key) return;
    vgBusy = true; ++vgRevision;
    try {
      const question = String(rw.ask || '');
      if (question && !await confirmSheet({ k: sec.title || sec.mod, t: rw.label, d: question, danger: true })) return;
      if (route().name !== 'marinas') return;
      const next = await call('marine.vg_press', sec.mod, rw.index, rw.key, sec.page, rw.label || '', question);
      if (next && route().name === 'marinas') { vgData = next; render(true); }
    } catch (e) { toast(String(e), true); } finally { vgBusy = false; }
  }
  async function refreshMarinas() {
    if (vgBusy) return;
    const rev = ++vgRevision;
    try {
      const d = await call('marine.vg_state');
      if (d && rev === vgRevision) { vgData = d; render(true); }
    } catch (_) {}
  }
  $('to-marinas').addEventListener('click', () => { go('marinas'); refreshMarinas(); });
""" if with_vg_marinas else ""

    vg_render_js = r"""
    if (r.name === 'marinas') {
      show($('s-marinas'), true);
      const secs = list(vgData && vgData.sections);
      const box = $('vg-sections'); box.textContent = '';
      setText($('bar-title'), secs.length === 1 ? (secs[0].title || 'Marinas & Docks') : 'Marinas & Docks');
      const cur = secs.length === 1 ? secs[0] : (vgActiveMod ? secs.find(x => x.mod === vgActiveMod) : null);
      if (!cur) {
        if (!secs.length) box.append(makeRow('boat', '', 'No dock modules active', 'Buy a marina in Sunshine or load into free roam.', null));
        for (const sec of secs) {
          box.append(makeRow('boat', 'teal', sec.title || sec.mod, sec.subtitle || `${list(sec.rows).length} options`, () => {
            vgActiveMod = sec.mod;
            if (sec.pages) pressGarage(sec, { key: 'open', index: 0 }); else render(true);
          }));
        }
      } else {
        if (secs.length > 1 || cur.back) {
          box.append(makeBtn(cur.back ? 'Back a level' : 'All Docks', 'ghost small', () => {
            if (cur.back) pressGarage(cur, { key: 'back', index: 0 }); else { vgActiveMod = ''; render(true); }
          }));
        }
        for (const rw of list(cur.rows)) {
          const lbl = typeof rw === 'string' ? rw : (rw.label || rw.text || rw.name || 'Option');
          const val = typeof rw === 'object' && rw.value != null ? String(rw.value) : '';
          const desc = typeof rw === 'object' && rw.help ? String(rw.help) : '';
          box.append(makeRow('boat', '', lbl, desc || val, rw.key ? () => pressGarage(cur, rw) : null, val || '', 'with_you'));
        }
      }
      focusFirst($('s-marinas'));
      return;
    }
""" if with_vg_marinas else ""

    js = f"""  const DOMAIN = '{domain}';
  const DEFAULT_ICON = '{icon_name}';
  const TITLES = {cat_map_js};
  let last = null, lastSig = '', catData = {{}}, detData = null;

  function unpackPieces(p) {{
    if (typeof p === 'string') return JSON.parse(p);
    if (p && typeof p === 'object') return JSON.parse(list(p).join(''));
    return [];
  }}
  function unpackStatus(s) {{
    if (!s) return null;
    if (s.packed) {{
      for (const k of ['fleet', 'facilities', 'showrooms']) {{
        const v = s[k];
        if (typeof v === 'string') s[k] = JSON.parse(v);
        else if (v && typeof v === 'object') s[k] = JSON.parse(list(v).join(''));
      }}
    }}
    s.fleet = list(s.fleet); s.facilities = list(s.facilities); s.showrooms = list(s.showrooms);
    return s;
  }}
  function vIcon(v) {{
    if (v.kind === 'boat') return 'boat';
    if (v.kind === 'heli') return 'heli';
    if (v.kind === 'plane') return 'plane';
    if (v.rv) return 'rv';
    if (v.cat === 'moto') return 'bike';
    return DEFAULT_ICON;
  }}
  async function loadCatalog(g) {{
    try {{ catData[g] = list(unpackPieces(await call(DOMAIN + '.catalog', g))); render(true); }} catch (e) {{ toast(String(e), true); }}
  }}
  async function loadDetail(id) {{
    try {{ const res = await call(DOMAIN + '.detail', id); detData = res && res.packed ? unpackPieces(res.data) : res; render(true); }} catch (e) {{ toast(String(e), true); }}
  }}
{vg_js}
  function render(force) {{
    const s = last, r = route();
    const vgLen = typeof vgData !== 'undefined' ? list(vgData && vgData.sections).length : 0;
    const sig = !s ? 'closed' : `${{r.name}}/${{r.id}}|${{s.bank}}|${{s.fleet.length}}|${{s.facilities.length}}|${{detData ? detData.id : ''}}|${{vgLen}}`;
    if (!force && sig === lastSig) return;
    lastSig = sig;

    for (const sc of document.querySelectorAll('.screen')) show(sc, false);
    if (!s) {{ show($('bank'), false); show($('bar-word'), true); show($('bar-title'), false); show($('s-closed'), true); return; }}

    setText($('bank'), dollars(s.bank)); show($('bank'), true);
    const isHome = r.name === 'home';
    show($('bar-word'), isHome); show($('bar-title'), !isHome);

    setText($('fleet-count'), s.fleet.length ? String(s.fleet.length) : '');
    setText($('fac-count'), s.facilities.length ? String(s.facilities.length) : '');

    if (isHome) {{
      show($('s-home'), true);
      const fb = $('fleet-box'); fb.textContent = '';
      show($('fleet-empty'), s.fleet.length === 0);
      for (const v of s.fleet) {{
        fb.append(makeRow(vIcon(v), v.rv || v.cabin_sleep ? 'teal' : 'navy', v.name, `${{v.fac_name}} · ${{v.slot_label}}`,
          () => go('owned/' + encodeURIComponent(v.uid)), v.rv ? 'Sleeper RV' : (v.cabin_sleep ? 'Cabin' : 'Parked'), 'parked'));
      }}
      const lb = $('fac-box'); lb.textContent = '';
      show($('fac-empty'), s.facilities.length === 0);
      for (const f of s.facilities) {{
        const el = makeRow('pin', 'pink', f.name, `${{f.area}} · ${{f.used}} of ${{f.slots}} slots used`, async () => {{
          try {{ last = unpackStatus(await call(DOMAIN + '.gps_coord', f.x, f.y)); toast(`${{f.name}} pinned on GPS.`); }} catch (e) {{ toast(String(e), true); }}
        }});
        el.querySelector('.tx').insertAdjacentHTML('beforeend', spacesHtml(f.used, f.slots));
        lb.append(el);
      }}
      focusFirst($('s-home'));
      return;
    }}
{vg_render_js}
    if (r.name === 'cat') {{
      show($('s-list'), true); setText($('bar-title'), TITLES[r.id] || '{title}');
      const box = $('list-box'); box.textContent = '';
      const items = catData[r.id];
      if (!items) {{ box.append(makeRow(DEFAULT_ICON, '', 'Loading catalog…', 'Fetching listings from Leonida.', null)); return; }}
      for (const v of items) {{
        const b = document.createElement('button'); b.className = 'listing';
        const tag = v.owned ? 'Owned' : (v.rv ? 'Sleeper RV · For Sale' : (v.cabin_sleep ? 'Sleeper Cabin · For Sale' : 'For Sale'));
        const spec = [v.maker, v.class_label, v.top_str].filter(Boolean).join(' · ');
        b.innerHTML = `<img class="pic" src="pics/${{v.atlas}}_${{v.tile}}.jpg" alt="" onerror="this.style.display='none'"><div class="banner ${{v.owned ? '' : 'sale'}}">${{tag}}</div><div class="body"><div class="big"></div><div class="price"></div><div class="blurb"></div></div>`;
        setText(b.querySelector('.big'), v.name);
        setText(b.querySelector('.price'), dollars(v.price));
        setText(b.querySelector('.blurb'), spec);
        b.addEventListener('click', () => {{ detData = null; go('item/' + encodeURIComponent(v.id)); loadDetail(v.id); }});
        box.append(b);
      }}
      focusFirst($('s-list'));
      return;
    }}

    if (r.name === 'dealers') {{
      show($('s-list'), true); setText($('bar-title'), '{brokers_title}');
      const box = $('list-box'); box.textContent = '';
      for (const sr of s.showrooms) {{
        box.append(makeRow('pin', 'sun', sr.name, `${{sr.sub}} · ${{distStr(s, sr.x, sr.y)}}`, async () => {{
          try {{ last = unpackStatus(await call(DOMAIN + '.gps_coord', sr.x, sr.y)); toast(`GPS pinned to ${{sr.name}}.`); }} catch (e) {{ toast(String(e), true); }}
        }}));
      }}
      focusFirst($('s-list'));
      return;
    }}

    if (r.name === 'item') {{
      show($('s-detail'), true);
      const d = detData, img = $('det-img'), facts = $('det-facts'), acts = $('det-acts');
      facts.textContent = ''; acts.textContent = '';
      if (!d) {{ setText($('bar-title'), 'Loading…'); show(img, false); setText($('det-title'), 'Loading…'); return; }}
      setText($('bar-title'), d.name);
      img.src = `pics/${{d.atlas}}_${{d.tile}}.jpg`; show(img, true);
      setText($('det-title'), d.name);
      setText($('det-sub'), `${{d.maker}} · ${{d.class_label}}`);
      addFact(facts, 'Price', dollars(d.price));
      if (d.top_str) addFact(facts, 'Top speed', d.top_str);
      if (d.seats) addFact(facts, 'Seats', String(d.seats));
      if (d.len_ft) addFact(facts, 'Length', `${{d.len_ft}} ft`);
      if (d.span_ft) addFact(facts, 'Wingspan', `${{d.span_ft}} ft`);
      if (d.rv || d.cabin_sleep) addFact(facts, 'Interior', 'Walk-in Sleeper Bed & Storage');
      setText($('det-desc'), d.desc || '');
      const free = list(d.free_slots);
      if (free.length === 0) {{
        acts.append(makeRow('pin', '', 'No free storage space', d.hint || 'Buy a compatible storage lot in Sunshine first.', null));
      }} else {{
        for (const sl of free) {{
          acts.append(makeBtn(`Order to ${{sl.fac_name}} · ${{dollars(d.price)}}`, '', async () => {{
            const ok = await confirmSheet({{ k: 'Leonida {title}', t: `Buy ${{d.name}}?`, d: `Delivered to ${{sl.fac_name}} (${{sl.slot_label}}).`, amount: d.price, yes: 'Pay & Order' }});
            if (!ok) return;
            try {{ last = unpackStatus(await call(DOMAIN + '.buy', d.id, sl.fac_id, sl.slot_idx)); toast(`${{d.name}} delivered! GPS pinned.`); go('home'); }} catch (e) {{ toast(String(e), true); }}
          }}));
        }}
      }}
      focusFirst($('s-detail'));
      return;
    }}

    if (r.name === 'owned') {{
      const v = s.fleet.find(x => x.uid === decodeURIComponent(r.id));
      if (!v) {{ go('home'); return; }}
      show($('s-detail'), true); setText($('bar-title'), v.name);
      const img = $('det-img'), facts = $('det-facts'), acts = $('det-acts');
      facts.textContent = ''; acts.textContent = '';
      img.src = `pics/${{v.atlas}}_${{v.tile}}.jpg`; show(img, true);
      setText($('det-title'), v.name);
      setText($('det-sub'), `${{v.fac_name}} · ${{v.slot_label}}`);
      addFact(facts, 'Status', 'Parked');
      addFact(facts, 'Storage', `${{v.fac_name}} · ${{v.slot_label}}`);
      addFact(facts, 'Value', dollars(v.paid || 0));
      if (v.rv || v.cabin_sleep) addFact(facts, 'Sleeper Cabin', 'Available');
      setText($('det-desc'), v.rv ? 'Approach the side cabin door to sleep or store gear inside.' : 'Ready at its assigned storage slot.');
      acts.append(makeBtn('Set GPS to Vehicle', '', async () => {{
        try {{ last = unpackStatus(await call(DOMAIN + '.gps_vehicle', v.uid)); toast(`GPS pinned to ${{v.name}}.`); }} catch (e) {{ toast(String(e), true); }}
      }}));
      acts.append(makeBtn('Move Storage Slot', 'ghost', async () => {{
        try {{ last = unpackStatus(await call(DOMAIN + '.move', v.uid)); toast(`Relocated ${{v.name}}.`); render(true); }} catch (e) {{ toast(String(e), true); }}
      }}));
      const refund = Math.round((v.paid || 0) * 0.6);
      acts.append(makeBtn(`Sell Vehicle · ${{dollars(refund)}}`, 'danger', async () => {{
        const ok = await confirmSheet({{ k: 'Sell Vehicle', t: `Sell ${{v.name}}?`, d: `Credits ${{dollars(refund)}} (60%) to BuckMe.`, amount: null, yes: 'Sell', danger: true }});
        if (!ok) return;
        try {{ last = unpackStatus(await call(DOMAIN + '.sell', v.uid)); toast(`Sold ${{v.name}}.`); go('home'); }} catch (e) {{ toast(String(e), true); }}
      }}));
      focusFirst($('s-detail'));
    }}
  }}

{cat_binds_js}
  $('to-dealers').addEventListener('click', () => go('dealers'));
  addEventListener('hashchange', () => {{
    const rn = route().name;
    if (rn === 'cat' && route().id && !catData[route().id]) loadCatalog(route().id);
    if (rn === 'item' && route().id && (!detData || detData.id !== decodeURIComponent(route().id))) loadDetail(decodeURIComponent(route().id));
    render(true); scrollTo(0, 0);
  }});
  async function poll() {{
    try {{ last = unpackStatus(await call(DOMAIN + '.status')); render(false); }} catch (_) {{ last = null; render(false); }}
  }}
  setInterval(poll, 1600);
  if (route().name === 'marinas' && typeof refreshMarinas === 'function') refreshMarinas();
  poll();"""
    return wrap_page(title, sub, main, js)


def generate_realty_icon(out_path: pathlib.Path) -> None:
    """Generate 256x256 RGBA Realty app icon matching Sunshine/Motors/Marine/Aviation 1:1!"""
    sz = 512  # Render at 2x and downsample cleanly with LANCZOS for crisp anti-aliasing
    img = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    dr = ImageDraw.Draw(img)
    cx, cy = sz // 2, sz // 2
    # Identical #1A182E outer disc (radius 252 -> 126 at 256px)
    dr.ellipse((4, 4, sz - 4, sz - 4), fill=(26, 24, 46, 255))

    # Inner sliced warm emerald-gold sunset disc (radius 182 -> 91 at 256px)
    r_in = 182
    grad = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
    gdr = ImageDraw.Draw(grad)
    top_c = (46, 214, 174)   # Vice Emerald-Teal sky
    mid_c = (255, 190, 62)   # Warm Sunset Gold
    bot_c = (240, 114, 52)   # Coral Amber horizon
    for y in range(cy - r_in, cy + r_in):
        t = (y - (cy - r_in)) / float(2 * r_in)
        if t < 0.55:
            u = t / 0.55
            c = tuple(int(top_c[k] + (mid_c[k] - top_c[k]) * u) for k in range(3))
        else:
            u = (t - 0.55) / 0.45
            c = tuple(int(mid_c[k] + (bot_c[k] - mid_c[k]) * u) for k in range(3))
        gdr.line([(0, y), (sz, y)], fill=(*c, 255))
    # Signature retro-Vice-City horizontal dark slice stripes in bottom half (matching Motors/Marine/Aviation!)
    for sy0, sy1 in [(cy + 38, cy + 54), (cy + 86, cy + 104), (cy + 136, cy + 158)]:
        gdr.rectangle((0, sy0, sz, sy1), fill=(26, 24, 46, 255))
    mask = Image.new("L", (sz, sz), 0)
    ImageDraw.Draw(mask).ellipse((cx - r_in, cy - r_in, cx + r_in, cy + r_in), fill=255)
    img.paste(grad, (0, 0), mask)

    # Crisp white luxury Art Deco villa silhouette with navy outline & gold doorway
    navy = (26, 24, 46, 255)
    white = (250, 248, 242, 255)
    gold = (255, 198, 72, 255)
    # Pitched roof + main house facade + side wing
    roof = [(cx, 128), (cx + 126, 224), (cx + 100, 224), (cx + 100, 326), (cx - 100, 326), (cx - 100, 224), (cx - 126, 224)]
    dr.polygon(roof, fill=white, outline=navy)
    # Thicken clean dark border around villa
    for i in range(len(roof)):
        dr.line([roof[i], roof[(i + 1) % len(roof)]], fill=navy, width=9)
    # Center arched luxury doorway & flanking illuminated windows
    dr.rounded_rectangle((cx - 26, 244, cx + 26, 324), radius=16, fill=navy)
    dr.rounded_rectangle((cx - 18, 252, cx + 18, 324), radius=12, fill=gold)
    dr.rectangle((cx - 76, 238, cx - 44, 274), fill=navy)
    dr.rectangle((cx + 44, 238, cx + 76, 274), fill=navy)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.resize((256, 256), Image.Resampling.LANCZOS).save(out_path)


def main() -> None:
    # 1. Sunshine (Garages & Stored Vehicles ONLY — 1:1 original Garages layout!)
    (APPS_DIR / "sunshine" / "index.html").write_text(build_sunshine(), encoding="utf-8")

    # 2. Realty (Properties: Homes, Mansions, Walk-In Hotels & Yard Enclosures — 1:1 Sunshine UI!)
    realty_dir = APPS_DIR / "leonida-realty"
    realty_pics = realty_dir / "pics"
    realty_pics.mkdir(parents=True, exist_ok=True)
    (realty_dir / "app.json").write_text(
        json.dumps({"label": "Realty", "entry": "index.html", "icon": "icon.png"}, indent=2) + "\n",
        encoding="utf-8",
    )
    generate_realty_icon(realty_dir / "icon.png")
    for jpg in (APPS_DIR / "sunshine" / "pics").glob("realty_*.jpg"):
        shutil.copy2(jpg, realty_pics / jpg.name)
    (realty_dir / "index.html").write_text(build_realty(), encoding="utf-8")

    # 3. Motors (Cars, Trucks, Bikes & Buyable/Sleepable RVs — 1:1 Sunshine UI!)
    (APPS_DIR / "leonida-motors" / "index.html").write_text(
        build_vehicle_domain(
            "motors", "Motors", "Cars · Bikes · RVs",
            "My Cars &amp; RVs", "No cars or RVs on file", "Order from a showroom category below.",
            "My Garages", "No land garages owned yet", "Purchase a garage lot in Sunshine.",
            "car",
            [
                ("luxury", "Exotics &amp; Grand Tourers", "Hypercars, supercars &amp; collector classics", "pink", "car"),
                ("street", "Muscle &amp; Street Cars", "Everyday sports coupes, trucks &amp; muscle", "sun", "car"),
                ("bikes",  "Motorcycles &amp; Track", "Superbikes, choppers &amp; off-road dirt bikes", "navy", "bike"),
                ("rvs",    "RVs &amp; Campers", "Buyable mobile homes with sleeper beds", "teal", "rv"),
            ],
            "Showrooms", "Pin GPS to visit Leonida auto dealers in person",
        ),
        encoding="utf-8",
    )

    # 4. Marine (Boats, PWCs & Superyachts — 1:1 Sunshine UI!)
    (APPS_DIR / "leonida-marine" / "index.html").write_text(
        build_vehicle_domain(
            "marine", "Marine", "Boats · PWCs · Yachts",
            "My Vessels", "No moored vessels yet", "Order a boat or yacht below.",
            "My Marinas", "No marinas owned yet", "Purchase boat slips in Sunshine.",
            "boat",
            [
                ("small",  "Jet Skis &amp; Small Craft", "Kayaks, airboats, PWCs &amp; RIBs", "teal", "boat"),
                ("sport",  "Speedboats &amp; Sportfishers", "Offshore consoles, racers &amp; cruisers", "sun", "boat"),
                ("yachts", "Cruisers &amp; Superyachts", "Day yachts, catamarans &amp; sleeper superyachts", "navy", "boat"),
            ],
            "Marina Brokers", "Pin GPS to Vice Dock &amp; Key Lento Boatworks",
            with_vg_marinas=True,
        ),
        encoding="utf-8",
    )

    # 5. Aviation (Private Jets, Prop/Seaplanes & Helicopters — 1:1 Sunshine UI!)
    (APPS_DIR / "leonida-aviation" / "index.html").write_text(
        build_vehicle_domain(
            "aviation", "Aviation", "Planes · Helicopters",
            "My Aircraft", "No hangared aircraft yet", "Order a plane or helicopter below.",
            "My Hangars", "No hangars or helipads owned yet", "Purchase airfield storage in Sunshine.",
            "plane",
            [
                ("jets", "Private Jets", "Executive turbofans at VCIA", "sun", "plane"),
                ("prop", "Prop &amp; Seaplanes", "Bush planes, stunt planes &amp; twin turboprops", "teal", "plane"),
                ("heli", "Helicopters", "Scout, utility &amp; VIP luxury rotorcraft", "navy", "heli"),
            ],
            "Airfield Brokers", "Pin GPS to VCIA &amp; Southpoint Airfield",
        ),
        encoding="utf-8",
    )

    print("Generated all 5 1:1 Sunshine-grammar VicePlus 3D Phone Apps + leonida-realty icon & photos!")


if __name__ == "__main__":
    main()
