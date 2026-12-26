'use strict';

const links = document.querySelectorAll('a[href="#installation"]');
const installation = document.querySelector('#installation');
links.forEach(link => link.addEventListener('click', () => { installation.open = true; }));
if (location.hash === '#installation') installation.open = true;

const sheet = new Image();
const clip = document.querySelector('#clip');
const context = clip.getContext('2d');
const poster = document.querySelector('#still');
const container = document.querySelector('.popup');
const closeCard = document.querySelector('.close');
const replay = document.querySelector('.replay');
const caption = document.querySelector('.replay span');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
let request, began, last;

function showPoster() {
  cancelAnimationFrame(request);
  clip.hidden = true;
  poster.hidden = false;
}

function tick(timestamp) {
  if (began === undefined) began = timestamp;
  const n = Math.floor((timestamp - began) * 0.06);
  if (n >= 90 || container.inert) {
    showPoster();
    return;
  }
  if (n !== last) {
    context.clearRect(0, 0, 300, 300);
    context.drawImage(sheet, (n % 10)*300, Math.floor(n / 10)*300, 300, 300, 0, 0, 300, 300);
    clip.hidden = false;
    poster.hidden = true;
    last = n;
  }
  request = requestAnimationFrame(tick);
}

function play() {
  cancelAnimationFrame(request);
  container.classList.remove('closed');
  container.inert = false;
  caption.textContent = 'Animation wiederholen';
  if (!context || !sheet.naturalWidth) return;
  began = last = undefined;
  request = requestAnimationFrame(tick);
}

function load(automatic) {
  if (sheet.naturalWidth) { play(); return; }
  sheet.onload = () => {
    if (sheet.naturalWidth !== 3000 || sheet.naturalHeight !== 2700) return;
    if (!automatic || (!reduced.matches && !container.inert && !document.hidden)) play();
  };
  sheet.onerror = () => {
    showPoster();
    replay.hidden = true;
    closeCard.hidden = true;
    container.classList.remove('closed');
    container.inert = false;
    document.querySelector('.no-js').hidden = false;
  };
  sheet.src = 'assets/case-sequence.webp';
}

if (context) {
  closeCard.hidden = false;
  replay.hidden = false;
  document.querySelector('.no-js').hidden = true;
  closeCard.addEventListener('click', () => {
    cancelAnimationFrame(request);
    container.classList.add('closed');
    caption.textContent = 'Pop-up öffnen';
    replay.focus({ preventScroll:true });
    container.inert = true;
  });
  replay.addEventListener('click', () => load(false));
  reduced.addEventListener('change', showPoster);
  document.addEventListener('visibilitychange', () => { if (document.hidden) showPoster(); });
  if (!reduced.matches && !navigator.connection?.saveData) load(true);
  else caption.textContent = 'Animation abspielen';
}
