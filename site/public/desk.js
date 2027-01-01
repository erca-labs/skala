// The first screen: a Mac's desktop, with Skala in the menu bar.
import { $, $$, still, pct, mac, panel, paint, icon, put, water } from './skala.js';

const desk = $('.desk'), skala = $('.skala'), item = $('.item'), sea = $('.desk .sea');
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

/* As busy as the Mac, and at rest when nothing happens, so that this page is quiet too. */
let load = .08, phase = 2, speed = 2.6, before = 0, frame = 0;
function roll(at) {
  const dt = Math.min(.05, (at - before) / 1000 || .016); before = at;
  load += (now.cpu / 100 - load) * dt * 2.2; speed += ((now.cpu > 60 && !view.paused ? 1.1 : 0) - speed) * dt * 1.1; phase += speed * dt;
  water(sea, phase, load);
  frame = seen && !document.hidden && (speed > .03 || Math.abs(now.cpu / 100 - load) > .03) ? requestAnimationFrame(roll) : 0;
}
function stir(push = 0) {
  if (still.matches) { load = now.cpu / 100; water(sea, phase, load); return; }
  speed = Math.max(speed, push); if (!frame) { before = performance.now(); frame = requestAnimationFrame(roll); }
}

item.onclick = () => { isOpen = !isOpen; show(); const mark = $('.menubar .mark'); mark.classList.remove('beat'); void mark.offsetWidth; mark.classList.add('beat'); };
$('.dock').onclick = e => {
  const b = e.target.closest('button'); if (!b) return;
  doing[b.dataset.do] = !doing[b.dataset.do]; b.setAttribute('aria-pressed', doing[b.dataset.do]);
  b.classList.remove('hop'); void b.offsetWidth; b.classList.add('hop');
  view.paused = false; isOpen = true; show(); stir(1.2); hurry = 6; clearTimeout(timer); tick();
};
list.onclick = e => {
  const el = e.target.closest('.card > button')?.parentNode; if (!el) return;
  const k = el.dataset.card, o = view.open; o.has(k) ? o.delete(k) : o.add(k); draw(); fit();
  if (o.has(k)) requestAnimationFrame(() => { const end = el.offsetTop - list.offsetTop + el.offsetHeight + 12 - Math.min(list.scrollHeight, parseFloat(getComputedStyle(list).maxHeight)); if (end > list.scrollTop) list.scrollTo({ top: end, behavior: still.matches ? 'auto' : 'smooth' }); });
};
$('.tabs', skala).onclick = e => { if (e.target.dataset.tab) { view.tab = e.target.dataset.tab; draw(); if (view.tab == 'cards') fit(); } };
$('.sort', skala).onclick = e => { if (e.target.dataset.sort) { view.sort = e.target.dataset.sort; draw(); } };
$('.pause', skala).onclick = () => { view.paused = !view.paused; draw(); stir(); };
$$('.download').forEach(b => b.onclick = () => b.nextElementSibling.textContent = 'Not released yet. The download starts here on launch day.'); // Become links to the .dmg at launch.

/* Every two seconds, like the app. Not at all when nobody is looking. */
function tick() {
  if (seen && !document.hidden) {
    if (!view.paused) m.step(hurry ? .42 : .6);
    draw(); if (now.cpu > 60 || hurry) stir();
  }
  if (hurry) hurry--;
  timer = setTimeout(tick, hurry && !still.matches ? 260 : 2000);
}
const clock = () => $('time').textContent = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
clock(); setInterval(clock, 15000);
const watcher = new IntersectionObserver(([e]) => { seen = e.isIntersecting; if (seen) stir(); }); watcher.observe(desk);
const sizer = new ResizeObserver(() => { water(sea, phase, load); fit(); }); sizer.observe(sea);
document.addEventListener('visibilitychange', () => { if (!document.hidden) stir(); });
draw(); show(); fit(); stir(); timer = setTimeout(tick, 2000);
