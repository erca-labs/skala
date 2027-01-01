// A sample of Skala that works. The rules for words and colours are the app's own: see MetricCards.swift and OverviewView.calmStatus.
export const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)];
export const still = matchMedia('(prefers-reduced-motion: reduce)');

export const pct = n => Math.round(n) + '%', gb = n => n.toFixed(1) + ' GB';
const time = h => Math.floor(h) + ':' + String(Math.floor(h % 1 * 60)).padStart(2, '0');
const rate = mb => mb >= 10 ? mb.toFixed(0) + ' MB/s' : mb >= 1 ? mb.toFixed(1) + ' MB/s' : mb * 1024 >= 1 ? (mb * 1024).toFixed(0) + ' KB/s' : '0 B/s';
const hue = n => n >= 90 ? 'var(--critical)' : n >= 75 ? 'var(--warn)' : 'var(--accent)';
const part = (w, c) => `<i style="--w:${w}%;--c:${c}"></i>`, pill = (text, c) => `<i style="--c:${c}">${text}</i>`;
const cells = (n, list) => `<div class="cells" style="--n:${n}">${list.map(([k, v, c]) => `<span>${c ? `<u style="--c:${c}"></u>` : ''}${k}<b>${v}</b></span>`).join('')}</div>`;
const curve = (list, top, h) => list.map((v, i) => (i ? 'L' : 'M') + (i / (list.length - 1) * 300).toFixed(1) + ' ' + (h - 2 - Math.min(1, v / top) * (h - 4)).toFixed(1)).join('');
const spark = (list, top, other) => `<svg class="spark" viewBox="0 0 300 28" preserveAspectRatio="none"><path d="${curve(list, top, 28)}L300 28L0 28Z" fill="var(--accent)" opacity=".14"/>${other ? `<path d="${curve(other, top, 28)}" fill="none" stroke="var(--warn)" stroke-width="1.2" vector-effect="non-scaling-stroke"/>` : ''}<path d="${curve(list, top, 28)}" fill="none" stroke="var(--accent)" stroke-width="1.5" vector-effect="non-scaling-stroke"/></svg>`;
const levels = { Normal: 'var(--accent)', Elevated: 'var(--warn)', Critical: 'var(--critical)', Nominal: 'var(--ok)', Warm: 'var(--warn)', High: 'var(--serious)' };
const jitter = { cpu: 1.2, down: .8, up: .1, read: 18, write: 9, temp: .7, gpu: 2.5, watts: .5, video: 1.5, tabs: .5 };

/* A sample Mac, and what Skala says about it */
export function mac(doing = {}) {
  const now = { cpu: 8, app: 5.4, wired: 2.6, packed: 1.6, down: 0, up: 0, read: 0, write: .03, temp: 55, gpu: 9, watts: 11.5, video: 0, tabs: 0 };
  const past = { cpu: [], down: [], up: [], gpu: [], disk: [] };
  const wanted = () => {
    const { video, tabs } = doing, both = video && tabs;
    return { cpu: both ? 94 : video ? 88 : tabs ? 24 : 8, app: 5.4 + !!video + !!tabs * 2.9, wired: 2.6 + !!video * .3, packed: 1.6 + !!tabs * 1.5,
      down: tabs ? 6.4 : 0, up: tabs ? .3 : 0, read: video ? 140 : 0, write: video ? 62 : .03, temp: both ? 91 : video ? 84 : tabs ? 62 : 55, gpu: video ? 58 : tabs ? 16 : 9, watts: both ? 61 : video ? 52 : tabs ? 18 : 11.5, video: video ? 71 : 0, tabs: tabs ? 13 : 1.6 };
  };
  function step(ease) {
    const goal = wanted();
    for (const k in now) now[k] += (goal[k] - now[k]) * ease + (goal[k] ? (Math.random() * 2 - 1) * (jitter[k] || 0) * Math.min(1, goal[k] / 4) : 0);
    now.cpu = Math.min(99, Math.max(3, now.cpu)); now.down = Math.max(0, now.down); now.up = Math.max(0, now.up);
    for (const [k, v] of [['cpu', now.cpu], ['down', now.down], ['up', now.up], ['gpu', now.gpu], ['disk', now.read]]) { past[k].push(v); if (past[k].length > 40) past[k].shift(); }
  }
  for (let i = 0; i < 40; i++) step(.4);

  const memory = () => { const used = now.app + now.wired + now.packed; return { used, level: used >= 14.8 ? 'Critical' : used >= 13.2 ? 'Elevated' : 'Normal' }; };
  const heat = () => now.temp >= 88 ? 'High' : now.temp >= 76 ? 'Warm' : 'Nominal';
  const cards = {
    cpu: () => {
      const sys = Math.min(now.cpu * .38, 12), c = hue(now.cpu), busy = now.cpu > 60;
      return { v: `<span style="color:${now.cpu >= 75 ? c : 'inherit'}">${pct(now.cpu)}</span>`, bar: part(now.cpu, c), more: () =>
        `<div class="cores">${[1.9, .5, 1.6, .6, 1.4, .5, 1.1, .8, 1, .7, .9, 1].map((x, i) => { const n = Math.max(1, Math.min(100, now.cpu * x * (busy ? .5 : 1) + (busy ? now.cpu * .5 : 0))); return `<span><i style="--h:${n}%;--c:${hue(n)}"></i>${i + 1}</span>`; }).join('')}</div>` +
        cells(3, [['Cores', '6P / 12T'], ['User / Sys', `${pct(now.cpu - sys)} / ${pct(sys)}`], ['Load Avg', `${(now.cpu * .12 + .6).toFixed(1)} · 1.7 · 1.7`]]) };
    },
    memory: o => {
      const { used, level } = memory(), c = levels[level], free = 16 - used, cached = Math.min(free * .8, 4.1);
      return { v: (level == 'Normal' ? '' : pill(level, c)) + `<span style="color:${level == 'Normal' || o ? 'inherit' : c}">${gb(used)}${o ? ' / 16 GB' : ''}</span>`,
        bar: o ? part(now.app / .16, 'var(--app)') + part(now.wired / .16, 'var(--wired)') + part(now.packed / .16, 'var(--packed)') + part(cached / .16, 'var(--cached)') : part(used / .16, c),
        more: () => cells(3, [['App', gb(now.app), 'var(--app)'], ['Wired', gb(now.wired), 'var(--wired)'], ['Compressed', gb(now.packed), 'var(--packed)'], ['Cached', gb(cached), 'var(--cached)'], ['Swap Used', doing.tabs ? '1.2 GB / 2 GB' : 'None'], ['Free', gb(free)]]) };
    },
    network: o => ({ v: o ? `<b>↓</b><span>${rate(now.down)}</span><b style="color:var(--warn)">↑</b><span>${rate(now.up)}</span>` : now.down * 1024 < 1 ? '<em>Idle</em>' : `<b>↓</b><span>${rate(now.down)}</span>`,
      more: () => spark(past.down, 8, past.up) + cells(3, [['Interface', 'Wi-Fi'], ['Local IP', '192.168.1.20'], ['Session', '↓412 MB']]) }),
    disk: o => ({ v: o ? '431 GB / 994 GB' : '563 GB free', bar: part(43, 'var(--accent)'),
      more: () => spark(past.disk, 200) + cells(3, [['Volume', 'Macintosh HD'], ['Read', rate(now.read), 'var(--accent)'], ['Write', rate(now.write), 'var(--packed)']]) }),
    battery: () => { const fill = Math.max(12, 72 - now.watts); return { v: doing.plug ? `<small>Charging · ${time(22 / fill)}</small><span style="color:var(--ok)">78%</span>` : `<small>${time(76 / now.watts)} left</small><span>78%</span>`, bar: part(78, doing.plug ? 'var(--ok)' : 'var(--accent)'),
      more: () => cells(4, [['Power', (doing.plug ? fill : now.watts).toFixed(1) + ' W'], ['Cycles', '184'], ['Health', '91%'], ['Temp', '32°C']]) }; },
    thermal: () => ({ v: (heat() == 'Nominal' ? '' : pill(heat(), levels[heat()])) + `<span>${Math.round(now.temp)}°C</span>`,
      more: () => spark(past.gpu, 100) + cells(3, [['GPU', pct(now.gpu)], ['State', heat()], ['CPU Temp', Math.round(now.temp) + '°C']]) }),
  };
  const status = () => { const { level } = memory(), h = heat();
    return level == 'Critical' ? ['Under heavy load', 'critical'] : h == 'High' || now.cpu >= 85 ? ['Working hard', 'serious'] : h == 'Warm' || level == 'Elevated' ? ['Running warm', 'warn'] : ['Running smoothly', 'ok']; };
  const apps = sort => [['Video Editor', now.video, doing.video ? 1.9 : 0, '#c98512'], ['Browser', now.tabs, doing.tabs ? 4.8 : 1.3, '#2466e0'], ['WindowServer', 1.4 + now.cpu * .02, .4, '#6b7280'], ['Music', .8, .3, '#c73355'], ['Mail', .3, .4, '#2a8ad0'], ['Finder', .2, .1, '#3b7dd8'], ['Notes', .05, .1, '#c98a1a'], ['Skala', .02, .02, '#1b55c4']]
    .filter(r => r[2]).sort((a, b) => sort == 'memory' ? b[2] - a[2] : b[1] - a[1]);
  return { now, doing, step, memory, cards, status, apps };
}

/* Skala's window */
const names = { cpu: 'CPU', memory: 'Memory', network: 'Network', disk: 'Disk', battery: 'Battery', thermal: 'Thermal' };
export const icon = i => `<svg aria-hidden="true"><use href="#${i}"/></svg>`;
export const card = (k, id) => `<div class="card" data-card="${k}"><button type="button" aria-expanded="false" aria-controls="${id}-${k}"><span class="line">${icon(k)}${names[k]}<span class="v"></span>${icon('more')}</span>${/network|thermal/.test(k) ? '' : '<span class="bar"></span>'}</button><div class="more" id="${id}-${k}" hidden></div></div>`;
export const row = ([name, n, mem, colour], sort) => `<i style="--c:${colour}">${name[0]}</i>${name}<b class="${sort == 'cpu' && n >= 35 ? 'hot' : ''}">${sort == 'cpu' ? n >= .5 ? pct(n) : n >= .15 ? '&lt;1%' : '0%' : mem >= 1 ? gb(mem).replace(/\.\d/, '') : (mem * 1000).toFixed(0) + ' MB'}</b>`;
export const panel = id => `<div class="top"><div class="name"><span class="dot"></span>MacBook Pro</div><div class="state"></div>
  <button class="pause" type="button"></button><div class="tools" aria-hidden="true">${['again', 'window', 'sliders'].map(icon).join('')}</div>
  <div class="tabs" role="group" aria-label="Show"><button type="button" data-tab="cards">Overview</button><button type="button" data-tab="apps">Processes</button></div></div>
  <div class="cards">${Object.keys(names).map(k => card(k, id)).join('')}</div>
  <div class="apps" hidden><div class="sort" role="group" aria-label="Sort by"><button type="button" data-sort="cpu">CPU</button><button type="button" data-sort="memory">Memory</button></div><ul></ul></div>
  <div class="foot" aria-hidden="true"><span>Activity Monitor</span><span>Quit</span></div>`;

export const put = (el, html) => { if (el.was !== html) el.innerHTML = el.was = html; };
function bars(el, html) { // Moves the bars that are there, so that they glide.
  const next = html.match(/style="[^"]*"/g).map(s => s.slice(7, -1));
  if (el.children.length != next.length) el.innerHTML = html; else next.forEach((s, i) => el.children[i].style.cssText = s);
}
export function paintCard(el, m, o) {
  const r = m.cards[el.dataset.card](o), more = $('.more', el);
  put($('.v', el), r.v); if (r.bar) bars($('.bar', el), r.bar);
  $('button', el).setAttribute('aria-expanded', o); more.hidden = !o; if (o) put(more, r.more());
}
export function paint(root, m, { open = new Set(), paused = false, tab = 'cards', sort = 'cpu' } = {}) {
  $$('.card', root).forEach(el => paintCard(el, m, open.has(el.dataset.card)));
  const [text, c] = paused ? ['Paused', 'warn'] : m.status(), said = $('.state', root), pause = $('.pause', root);
  if (said.textContent != text) said.textContent = text;
  $('.dot', root).style.setProperty('--c', `var(--${c})`);
  put(pause, paused ? '<svg viewBox="0 0 12 12"><path d="M2.5 1 11 6 2.5 11Z"/></svg>' : '<svg viewBox="0 0 12 12"><rect x="1.5" y="1" width="3.2" height="10" rx="1"/><rect x="7.3" y="1" width="3.2" height="10" rx="1"/></svg>');
  pause.setAttribute('aria-label', paused ? 'Resume' : 'Pause');
  put($('ul', root), m.apps(sort).map(r => `<li>${row(r, sort)}</li>`).join(''));
  $$('[data-tab]', root).forEach(b => b.setAttribute('aria-pressed', b.dataset.tab == tab)); $$('[data-sort]', root).forEach(b => b.setAttribute('aria-pressed', b.dataset.sort == sort));
  $('.cards', root).hidden = tab != 'cards'; $('.apps', root).hidden = tab != 'apps';
}

/* The scale. It hangs from the top of its box, from 0 to 100, and one mark is the reading. */
export function rule(svg, value, { label = '', full = false } = {}) {
  const w = svg.clientWidth, small = w < 700, each = small ? 2 : 1, big = !!label, tall = (big ? 1 : .72) * (small ? .8 : 1);
  const inner = full ? w : Math.min(1116, w - 2 * Math.max(20, w * .05)), left = (w - inner) / 2, at = v => left + v / 100 * inner, out = full ? 0 : Math.ceil(left / inner * 100 / each) * each;
  if (inner < 100) return; // No room, as when the page is being laid out.
  let on = '', off = '', nums = '';
  for (let v = -out; v <= 100 + out; v += each) {
    const d = `M${at(v).toFixed(1)} 0v${((v % 10 ? v % 5 ? 14 : 22 : 34) * tall).toFixed(1)}`; v < 0 || v > 100 ? off += d : on += d;
    if (big && v % (small ? 20 : 10) == 0 && v >= 0 && v <= 100 && Math.abs(v - value) > (small ? 7 : 3)) nums += `<text x="${at(v).toFixed(1)}" y="${34 * tall + 20}">${v}</text>`;
  }
  const x = at(value).toFixed(1), flip = value > 80, end = big ? small ? 84 : 112 : 34 * tall + 14;
  svg.innerHTML = `<path class="off" d="${off}"/><path d="${on}"/>${nums}<path class="reading" d="M${x} 0V${end}"/>` + (big ? `<text class="value" x="${+x + (flip ? -14 : 14)}" y="${end}" text-anchor="${flip ? 'end' : 'start'}">${Math.round(value)}%<tspan dx="8">${label}</tspan></text>` : '');
}
