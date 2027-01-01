// The scenes further down. Each one shows one thing happening, and can be done again by hand.
import { $, $$, still, pct, mac, panel, paint, row, icon, put, rule } from './skala.js';

/* Find the app that slows the Mac down, and quit it */
{
  const plate = $('.slow'), list = $('ul', plate), said = $('.state', plate), menu = $('.menu', plate), ask = $('.ask', plate), back = $('.back'), scale = $('.rule', plate), m = mac({ video: true });
  const gone = new Set(), helpers = { 'Video Editor': 6, Browser: 9, Mail: 2, Music: 2 }; let chosen = '', from;
  const draw = () => {
    if (gone.has('Video Editor')) m.doing.video = false;
    const [text, c] = m.status(); if (said.textContent != text) said.textContent = text; $('.dot', plate).style.setProperty('--c', `var(--${c})`);
    $('.total', plate).textContent = pct(m.now.cpu); rule(scale, m.now.cpu, { full: true });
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
  const sizer = new ResizeObserver(draw); sizer.observe(plate);
}

/* Light and dark, a colour, and what is in the menu bar */
{
  const plate = $('.yours'), m = mac(), shown = new Set(['cpu', 'memory']);
  const colours = { Blue: ['#2466e0', '#5299fc'], Mint: ['#0f8f69', '#33c799'], Amber: ['#c27508', '#f2a833'], Rose: ['#c73354', '#f26b85'], Indigo: ['#5252d1', '#8080fa'], Graphite: ['#262626', '#e6e6e7'] };
  const values = { cpu: () => icon('cpu') + pct(m.now.cpu), memory: () => icon('memory') + pct(m.memory().used / .16), network: () => '<span class="rates"><span>↓ 0K</span><span>↑ 0K</span></span>', disk: () => icon('disk') + '43%', battery: () => icon('battery') + '78%', thermal: () => icon('thermal') + Math.round(m.now.temp) + '°C' };
  const sides = $$('.side', plate).map((el, i) => { el.innerHTML = `<div class="field"><svg class="rule"></svg></div><div class="strip"></div><div class="panel">${panel('side' + i)}</div>`; return el; });
  const draw = () => { const bar = Object.keys(values).filter(k => shown.has(k)).map(k => `<span>${values[k]()}</span>`).join('') || icon('mark'); sides.forEach(el => { paint($('.panel', el), m); put($('.strip', el), `<div>${bar}</div>`); }); };
  const swatches = $('.swatches'); swatches.innerHTML = Object.entries(colours).map(([n, [a, b]], i) => `<button type="button" aria-pressed="${!i}" aria-label="${n}" title="${n}" style="--c:light-dark(${a},${b})"></button>`).join('');
  swatches.onclick = e => { const b = e.target.closest('button'); if (!b) return; const [x, y] = colours[b.title]; plate.style.setProperty('--accent', `light-dark(${x},${y})`); plate.style.setProperty('--deep', x); $$('button', swatches).forEach(o => o.setAttribute('aria-pressed', o == b)); };
  $('.shown').onclick = e => { const k = e.target.dataset.show; if (!k) return; shown.has(k) ? shown.delete(k) : shown.add(k); e.target.setAttribute('aria-pressed', shown.has(k)); draw(); };
  const cut = $('#cut'); cut.oninput = () => { stop = true; plate.style.setProperty('--cut', cut.value + '%'); scale(); };
  let stop = false; const sway = new IntersectionObserver(([e]) => { if (!e.isIntersecting) return; sway.disconnect(); if (still.matches) return; const t0 = performance.now();
    requestAnimationFrame(function go(t) { if (stop) return; const x = Math.min(1, (t - t0) / 2400), at = 50 + Math.sin(x * Math.PI * 2) * 22 * (1 - x * .3); cut.value = at; plate.style.setProperty('--cut', at + '%'); scale(); if (x < 1) requestAnimationFrame(go); }); }, { threshold: .5 }); sway.observe(plate);
  const scale = () => sides.forEach(el => rule($('.rule', el), +cut.value, { full: true })); const sizer = new ResizeObserver(scale); sizer.observe(plate);
  draw();
}

/* The same scale at the end, full */
{ const scale = $('.get .rule'), sizer = new ResizeObserver(() => rule(scale, 100)); sizer.observe(scale); }
