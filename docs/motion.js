'use strict';

const links = document.querySelectorAll('a[href="#installation"]');
const installation = document.querySelector('#installation');
links.forEach(link => link.addEventListener('click', () => { installation.open = true; }));
if (location.hash === '#installation') installation.open = true;

const clip = document.querySelector('#clip');
const context = clip.getContext('2d');
const poster = document.querySelector('#still');
const container = document.querySelector('.popup');
const preview = document.querySelector('.preview');
const closeCard = document.querySelector('.close');
const replay = document.querySelector('.replay');
const caption = document.querySelector('.replay span');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const opening = { file:'case-sequence', columns:10, count:90 };
const closing = { file:'case-close', columns:6, count:36 };
let request, pose;
let version = 0;
let expanded = true;

function load(sheet) {
  if (sheet.ready) return sheet.ready;
  const image = new Image();
  sheet.image = image;
  sheet.ready = new Promise(resolve => {
    image.onload = () => resolve(image.naturalWidth === sheet.columns*300 &&
      image.naturalHeight === sheet.count/sheet.columns*300);
    image.onerror = () => resolve(false);
  });
  image.src = 'assets/' + sheet.file + '.webp';
  return sheet.ready;
}

// Use the same hinge poses as both native apps, even if a click reverses
// the previous action halfway through the lift or the descent.
function route(target, previous) {
  const { sheet, n } = previous || { sheet:target, n:0 };
  const path = [];
  if (sheet === target) {
    for (let i=n; i<target.count; i++) path.push({ sheet, n:i });
  } else if (target === opening) {
    if (n === closing.count-1) return route(opening);
    for (let i=n; i>=0; i--) path.push({ sheet, n:i });
  } else if (n <= 50) {
    const steps = Math.min(n, closing.count-1);
    path.push(previous);
    for (let i=1; i<=steps; i++) path.push({ sheet, n:n-Math.round(i*n/steps) });
  } else {
    const remaining = opening.count-1-n;
    const steps = Math.ceil(remaining/2);
    for (let i=0; i<steps; i++) path.push({ sheet, n:n+Math.round(i*remaining/steps) });
    path.push(...route(closing));
  }
  return path;
}

function draw(frame) {
  const { sheet, n } = frame;
  context.clearRect(0, 0, 300, 300);
  context.drawImage(sheet.image, (n%sheet.columns)*300, Math.floor(n/sheet.columns)*300,
    300, 300, 0, 0, 300, 300);
  clip.hidden = false;
  poster.hidden = true;
  pose = frame;
}

function settle() {
  version++;
  cancelAnimationFrame(request);
  if (expanded) {
    clip.hidden = true;
    poster.hidden = false;
    pose = { sheet:opening, n:opening.count-1 };
  } else {
    container.classList.add('closed');
    preview.classList.add('idle');
    pose = undefined;
  }
}

async function play(open) {
  const current = ++version;
  cancelAnimationFrame(request);
  expanded = open;
  if (open) {
    container.classList.remove('closed');
    preview.classList.remove('idle');
  } else if (document.activeElement === closeCard) {
    replay.focus({ preventScroll:true });
  }
  container.inert = !open;
  caption.textContent = open ? 'Case schließen' : 'Case öffnen';
  replay.setAttribute('aria-expanded', String(open));
  if (!context || reduced.matches || navigator.connection?.saveData || document.hidden) {
    settle();
    return;
  }
  const path = route(open ? opening : closing, pose);
  const sheets = new Set(path.map(frame => frame.sheet));
  const loaded = await Promise.all([...sheets].map(load));
  if (current !== version) return;
  if (loaded.includes(false)) { settle(); return; }
  let began;
  function tick(timestamp) {
    if (current !== version) return;
    if (began === undefined) began = timestamp;
    const n = Math.floor((timestamp-began)*0.06);
    const frame = path[Math.min(n, path.length-1)];
    if (pose !== frame) draw(frame);
    if (n >= path.length) { settle(); return; }
    request = requestAnimationFrame(tick);
  }
  request = requestAnimationFrame(tick);
}

closeCard.hidden = replay.hidden = false;
document.querySelector('.no-js').hidden = true;
closeCard.addEventListener('click', () => play(false));
replay.addEventListener('click', () => play(!expanded));
preview.addEventListener('click', event => {
  if (event.target === preview && preview.classList.contains('idle')) play(true);
});
reduced.addEventListener('change', settle);
document.addEventListener('visibilitychange', () => { if (document.hidden) settle(); });
play(true);
if (context && !reduced.matches && !navigator.connection?.saveData) load(closing);
