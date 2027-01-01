// The scenes further down. Each one shows one thing happening, and can be done again by hand.
import { $, $$, still, pct, gb, mac, card, paintCard, panel, paint, row, icon, put, water } from './skala.js';

/* One number, and the rest when you click */
{
  const box = $('.solo'), picks = $('.picks'), m = mac(); let which = 'battery', open = still.matches, touched = false;
  const draw = () => { if ($('.card', box)?.dataset.card != which) box.innerHTML = card(which, 'solo'); paintCard($('.card', box), m, open); $$('button', picks).forEach(b => b.setAttribute('aria-pressed', b.dataset.pick == which)); };
  box.onclick = e => { if (!e.target.closest('button')) return; touched = true; open = !open; draw(); };
  picks.onclick = e => { if (!e.target.dataset.pick) return; touched = true; which = e.target.dataset.pick; open = true; draw(); };
  const eye = new IntersectionObserver(([e]) => { if (!e.isIntersecting) return; eye.disconnect(); setTimeout(() => { if (!touched) { open = true; draw(); } }, 900); }, { threshold: .7 }); eye.observe(box.parentNode);
  draw();
}

/* Find the app that slows the Mac down, and quit it */
{
  const plate = $('.slow'), list = $('ul', plate), said = $('.state', plate), menu = $('.menu', plate), ask = $('.ask', plate), back = $('.back'), m = mac({ video: true });
  const gone = new Set(), helpers = { 'Video Editor': 6, Browser: 9, Mail: 2, Music: 2 }; let chosen = '', from;
  const draw = () => {
    if (gone.has('Video Editor')) m.doing.video = false;
    const [text, c] = m.status(); if (said.textContent != text) said.textContent = text; $('.dot', plate).style.setProperty('--c', `var(--${c})`); plate.classList.toggle('cool', c == 'ok');
    $('.total', plate).textContent = pct(m.now.cpu);
    const rows = m.apps('cpu').filter(r => !gone.has(r[0]) && !/Skala|WindowServer/.test(r[0]));
    rows.forEach((r, i) => { // The same button for the same app, so that the focus stays where it is.
      let li = $(`[data-app="${r[0]}"]`, list); if (!li) { li = document.createElement('li'); li.dataset.app = r[0]; li.innerHTML = '<button type="button" aria-haspopup="true"></button>'; }
      put(li.firstChild, row(r, 'cpu')); if (list.children[i] != li) list.insertBefore(li, list.children[i] || null);
    });
    $$('li', list).forEach(li => { if (!rows.some(r => r[0] == li.dataset.app)) li.remove(); });
    back.classList.toggle('away', !gone.size);
  };
  const close = () => { menu.hidden = ask.hidden = true; from?.isConnected && from.focus({ preventScroll: true }); };
  const pick = (e, li) => { chosen = li.dataset.app; from = $('button', li); ask.hidden = true; menu.hidden = false; menu.style.top = li.offsetTop + 34 + 'px'; $('button', menu).focus({ preventScroll: true }); };
  list.onclick = e => { const li = e.target.closest('li'); if (li) pick(e, li); };
  list.oncontextmenu = e => { const li = e.target.closest('li'); if (li) { e.preventDefault(); pick(e, li); } };
  const say = (title, text, buttons) => { ask.innerHTML = `<b>${title}</b><p>${text}</p>${buttons.map(b => `<button type="button" data-a="${b}">${b}</button>`).join('')}`; ask.hidden = false; $('button', ask).focus({ preventScroll: true }); };
  menu.onclick = () => { menu.hidden = true; const n = helpers[chosen]; say(`Quit ${chosen}?`, n ? `Quits the main app and its ${n - 1} helper process${n > 2 ? 'es' : ''}.` : 'This closes the app.', ['Quit', 'Force Quit', 'Cancel']); };
  ask.onclick = e => {
    const a = e.target.dataset.a; if (!a) return;
    if (a == 'Cancel') return close();
    gone.add(chosen); ask.hidden = true; settle(); back.focus({ preventScroll: true });
  };
  plate.onkeydown = e => { if (e.key == 'Escape') close(); };
  plate.addEventListener('pointerdown', e => { if (!e.target.closest('.menu, .ask, li')) menu.hidden = true; });
  back.onclick = () => { gone.clear(); m.doing.video = true; settle(); };
  let runs = 0; const settle = () => { clearInterval(runs); let n = 0; draw(); runs = setInterval(() => { m.step(.45); draw(); if (++n > 9) clearInterval(runs); }, still.matches ? 0 : 220); };
  draw();
}

/* Light and dark, a colour, and what is in the menu bar */
{
  const plate = $('.yours'), m = mac(), shown = new Set(['cpu', 'memory']);
  const colours = { Blue: ['#2466e0', '#5299fc'], Mint: ['#0f8f69', '#33c799'], Amber: ['#c27508', '#f2a833'], Rose: ['#c73354', '#f26b85'], Indigo: ['#5252d1', '#8080fa'], Graphite: ['#262626', '#e6e6e7'] };
  const values = { cpu: () => icon('cpu') + pct(m.now.cpu), memory: () => icon('memory') + pct(m.memory().used / .16), network: () => '<span class="rates"><span>↓ 0K</span><span>↑ 0K</span></span>', disk: () => icon('disk') + '43%', battery: () => icon('battery') + '78%', thermal: () => icon('thermal') + Math.round(m.now.temp) + '°C' };
  const sides = $$('.side', plate).map((el, i) => { el.innerHTML = `<svg class="sea"><path/><path/><path/><path/></svg><div class="strip"></div><div class="panel">${panel('side' + i)}</div>`; return el; });
  const draw = () => { const bar = Object.keys(values).filter(k => shown.has(k)).map(k => `<span>${values[k]()}</span>`).join('') || icon('pulse'); sides.forEach(el => { paint($('.panel', el), m); put($('.strip', el), `<div>${bar}</div>`); }); };
  const swatches = $('.swatches'); swatches.innerHTML = Object.entries(colours).map(([n, [a, b]], i) => `<button type="button" aria-pressed="${!i}" aria-label="${n}" title="${n}" style="--c:light-dark(${a},${b})"></button>`).join('');
  swatches.onclick = e => { const b = e.target.closest('button'); if (!b) return; const [x, y] = colours[b.title]; plate.style.setProperty('--accent', `light-dark(${x},${y})`); $$('button', swatches).forEach(o => o.setAttribute('aria-pressed', o == b)); };
  $('.shown').onclick = e => { const k = e.target.dataset.show; if (!k) return; shown.has(k) ? shown.delete(k) : shown.add(k); e.target.setAttribute('aria-pressed', shown.has(k)); draw(); };
  const cut = $('#cut'); cut.oninput = () => { stop = true; plate.style.setProperty('--cut', cut.value + '%'); };
  let stop = false; const sway = new IntersectionObserver(([e]) => { if (!e.isIntersecting) return; sway.disconnect(); if (still.matches) return; const t0 = performance.now();
    requestAnimationFrame(function go(t) { if (stop) return; const x = Math.min(1, (t - t0) / 2400), at = 50 + Math.sin(x * Math.PI * 2) * 22 * (1 - x * .3); cut.value = at; plate.style.setProperty('--cut', at + '%'); if (x < 1) requestAnimationFrame(go); }); }, { threshold: .5 }); sway.observe(plate);
  const sizer = new ResizeObserver(() => sides.forEach(el => water($('.sea', el), 2, .1))); sizer.observe(plate);
  draw();
}

/* A question for an assistant. The words are the app's (DiagnosticPromptBuilder.swift), the numbers are samples. */
{
  const m = mac({ video: true }), goals = {
    'Explain CPU & RAM': `Analyze the macOS system snapshot below and explain in plain, calm language:
1. What is currently taking up the most CPU and memory, and why those processes typically behave that way.
2. Whether memory pressure, swap usage, thermal state, and load average look normal or concerning for this hardware.
3. Which 1–3 items (if any) are worth closing or restarting first, and which system processes I should leave alone.
Keep the explanation concise and practical.`,
    'Find Optimizations': `Review the macOS system snapshot below and suggest concrete, safe performance optimizations tailored to this machine:
1. Quick wins I can do right now (rank by expected impact on CPU, RAM, battery, or heat).
2. Background/startup habits or browser/app settings likely causing overhead based on the top processes.
3. Any hardware or maintenance notes (disk free space, battery health/cycles, swap, thermals).
Label each suggestion with risk level (Safe / Caution) and avoid speculative kernel/plist hacks.`,
    'Health Check': `Give me a concise overall health check for this Mac based on the snapshot below.
Cover CPU/load, memory pressure and swap, disk space, battery health/power draw, network state, and thermals.
Start with a one-line verdict (Healthy / Worth Watching / Needs Attention), then flag only what actually stands out.` };
  const { used } = m.memory(), data = `

---

## System Snapshot
- **Host / Model:** MacBook Pro (MacBookPro16,1)
- **Uptime:** 5h 7m

### CPU
- **Usage:** ${pct(m.now.cpu)} total
- **CPU Temperature:** ${Math.round(m.now.temp)}°C

### Memory
- **Used / Total:** ${gb(used)} / 16 GB (${pct(used / .16)})
- **Pressure:** Normal
- **Swap:** None

### Storage
- **Capacity:** 431 GB used / 994 GB total (563 GB free, 43% used)

### Battery & Power
- **Charge:** 78% — On battery (${Math.round(76 / m.now.watts * 60)} min remaining)
- **Details:** Power ${m.now.watts.toFixed(1)} W, Cycles 184, Health 91%

### Network
- **Status:** Interface en0, Connected
- **Throughput:** Down 0 B/s, Up 0 B/s

### Top Apps & Processes by CPU
${m.apps('cpu').slice(0, 5).map(r => `- ${r[0]}: ${r[1].toFixed(1)}% total (${(r[1] * 12).toFixed(1)}% per-core)`).join('\n')}
`;
  const tabs = $('.goals'), text = $('.letter pre'), copy = $('.copy'); let goal = Object.keys(goals)[0], wait;
  tabs.innerHTML = Object.keys(goals).map(g => `<button type="button">${g.replace('&', '&amp;')}</button>`).join('');
  const draw = () => { text.textContent = goals[goal] + data; text.scrollTop = 0; $$('button', tabs).forEach(b => b.setAttribute('aria-pressed', b.textContent == goal)); };
  tabs.onclick = e => { if (e.target.tagName == 'BUTTON') { goal = e.target.textContent; draw(); } };
  copy.onclick = async () => { let ok = true; try { await navigator.clipboard.writeText(text.textContent); } catch { ok = false; getSelection().selectAllChildren(text); } copy.textContent = ok ? 'Copied' : 'Press ⌘C'; clearTimeout(wait); wait = setTimeout(() => copy.textContent = 'Copy Prompt', 1800); };
  draw();
}

/* The same water at the end, at rest */
{ const sea = $('.get .sea'), sizer = new ResizeObserver(() => water(sea, 3.4, .1)); sizer.observe(sea); }
