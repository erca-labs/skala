// The first screen: a Mac's desktop, with Skala in the menu bar.
import { $, $$, still, pct, mac, panel, paint, icon, put, rule } from './skala.js';

const desk = $('.desk'), skala = $('.skala'), item = $('.item'), scale = $('.desk .rule');
const m = mac({ video: false, tabs: false, plug: false }), { now, doing } = m;
const view = { open: new Set(), paused: false, tab: 'cards', sort: 'cpu' };
let isOpen = true, seen = true, hurry = 0, timer;

skala.innerHTML = panel('desk');
const list = $('.cards', skala); $('.state', skala).setAttribute('role', 'status');
function draw() {
  paint(skala, m, view);
  put(item, icon('cpu') + pct(now.cpu) + icon('memory') + pct(m.memory().used / .16));
}
function fit() { let h = 24 - 6; for (const el of list.children) h += el.offsetHeight + 6; list.style.height = h + 'px'; }
function show() { skala.classList.toggle('away', !isOpen); item.setAttribute('aria-expanded', isOpen); }

/* The mark glides to where the number is, and then the page is still. */
let at = now.cpu, before = 0, frame = 0;
const mark = () => rule(scale, at, { label: 'CPU' });
function roll(t) {
  const dt = Math.min(.05, (t - before) / 1000 || .016); before = t;
  at += (now.cpu - at) * Math.min(1, dt * 5); mark();
  frame = seen && !document.hidden && Math.abs(now.cpu - at) > .05 ? requestAnimationFrame(roll) : 0;
}
function stir() {
  if (still.matches) { at = now.cpu; mark(); return; }
  if (!frame) { before = performance.now(); frame = requestAnimationFrame(roll); }
}

item.onclick = () => { isOpen = !isOpen; show(); };
$('.dock').onclick = e => {
  const b = e.target.closest('button'); if (!b) return;
  doing[b.dataset.do] = !doing[b.dataset.do]; b.setAttribute('aria-pressed', doing[b.dataset.do]);
  view.paused = false; isOpen = true; show(); stir(); hurry = 6; clearTimeout(timer); tick();
};
list.onclick = e => {
  const el = e.target.closest('.card > button')?.parentNode; if (!el) return;
  const k = el.dataset.card, o = view.open; o.has(k) ? o.delete(k) : o.add(k); draw(); fit();
  if (o.has(k)) requestAnimationFrame(() => { const end = el.offsetTop - list.offsetTop + el.offsetHeight + 12 - Math.min(list.scrollHeight, parseFloat(getComputedStyle(list).maxHeight)); if (end > list.scrollTop) list.scrollTo({ top: end, behavior: still.matches ? 'auto' : 'smooth' }); });
};
$('.tabs', skala).onclick = e => { if (e.target.dataset.tab) { view.tab = e.target.dataset.tab; draw(); if (view.tab == 'cards') fit(); } };
$('.sort', skala).onclick = e => { if (e.target.dataset.sort) { view.sort = e.target.dataset.sort; draw(); } };
$('.pause', skala).onclick = () => { view.paused = !view.paused; draw(); stir(); };
/* The download starts by itself. macOS stops the app the first time, so say so while it is on its way. */
$$('.download').forEach(b => b.onclick = () => { b.nextElementSibling.innerHTML = 'Your Mac will stop it the first time. <a href="#open">Here is how to open it</a>'; $('#open').open = true; });

/* Every two seconds, like the app. Not at all when nobody is looking. */
function tick() {
  if (seen && !document.hidden) {
    if (!view.paused) m.step(hurry ? .42 : .6);
    draw(); stir();
  }
  if (hurry) hurry--;
  timer = setTimeout(tick, hurry && !still.matches ? 260 : 2000);
}
const clock = () => $('time').textContent = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
clock(); setInterval(clock, 15000);
const watcher = new IntersectionObserver(([e]) => { seen = e.isIntersecting; if (seen) stir(); }); watcher.observe(desk);
const sizer = new ResizeObserver(() => { mark(); fit(); }); sizer.observe(scale);
document.addEventListener('visibilitychange', () => { if (!document.hidden) stir(); });
draw(); show(); fit(); mark(); timer = setTimeout(tick, 2000);
