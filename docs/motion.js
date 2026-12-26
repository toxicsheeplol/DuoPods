'use strict';

const $ = selector => document.querySelector(selector);
const installation = $('#installation');
document.querySelectorAll('a[href="#installation"]').forEach(link => {
  link.addEventListener('click', () => { installation.open = true; });
});
if (location.hash === '#installation') installation.open = true;

const clip = $('#clip');
const context = clip.getContext('2d');
const poster = $('#still');
const poses = $('#poses');
const container = $('.popup');
const preview = $('.preview');
const closeCard = $('.close');
const replay = $('.replay');
const lift = $('.lift');
const arrow = lift.querySelector('path');
const up = arrow.getAttribute('d');
const down = 'M10 2v10m-4-4 4 4 4-4M3 11v3.5a3 3 0 0 0 3 3h8a3 3 0 0 0 3-3V11';
const buttons = [...document.querySelectorAll('.pod')];
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const german = document.documentElement.lang === 'de';
const strings = german ? {
  open:'Case öffnen', close:'Case schließen', out:'Herausnehmen', back:'Zurücklegen',
  remove:['Linken AirPod herausnehmen', 'Rechten AirPod herausnehmen'],
  insert:['Linken AirPod zurücklegen', 'Rechten AirPod zurücklegen']
} : {
  open:'Open case', close:'Close case', out:'Take out both', back:'Put both back',
  remove:['Take out left AirPod', 'Take out right AirPod'],
  insert:['Put left AirPod back', 'Put right AirPod back']
};
const opening = { file:'case-sequence', columns:10, count:90, width:300 };
const closing = { file:'case-close', columns:6, count:36, width:300 };
const moving = { file:'case-lift', columns:6, count:48, width:600 };
const apart = { file:'case-apart', columns:6, count:36, width:600 };
const fps = 60;
const out = moving.count-1;
let request, pose;
let version = 0;
let expanded = true;
let outside = 0;
const staticOnly = () => !context || reduced.matches || navigator.connection?.saveData || document.hidden;

function load(sheet) {
  if (sheet.ready) return sheet.ready;
  const image = new Image();
  sheet.image = image;
  image.decoding='async';
  sheet.ready = new Promise(resolve => {
    image.onload = async () => {
      if (image.naturalWidth!==sheet.columns*sheet.width ||
          image.naturalHeight!==sheet.count/sheet.columns*300) return resolve(false);
      // Start the clock only after the compressed sheet is ready for drawing.
      try {
        await image.decode();
        if (typeof createImageBitmap==='function') {
          // A prepared bitmap avoids decoding a large sheet on the first tick.
          try {sheet.image=await createImageBitmap(image);} catch { /* use the decoded image */ }
        }
        resolve(true);
      } catch {resolve(false);}
    };
    image.onerror = () => resolve(false);
  });
  image.src = 'assets/' + sheet.file + '.webp';
  return sheet.ready;
}

// Browser timestamps can straddle the exact frame boundary by a fraction
// of a millisecond. Leave a quarter frame of tolerance while still sampling
// the same 60 poses per second on 60, 90, 120 and 144 Hz displays.
function frameAt(elapsedMs) {
  return Math.floor(elapsedMs*fps/1000+0.25);
}

// Coordinates stay in the same 600 x 300 space throughout. A half-frame
// follows its own timeline, so either pod can reverse in mid-air.
function held(sheet, n, mask = 0) {
  return {sheet, n, l:mask&1 ? out : 0, r:mask&2 ? out : 0};
}
const rest = mask => held(moving,0,mask);
const maskOf = p => (p.l===out ? 1 : 0) | (p.r===out ? 2 : 0);
const unseated = p => (p?.l>0 ? 1 : 0) | (p?.r>0 ? 2 : 0);
function source(p, side) {
  const pos = side ? p.r : p.l;
  if (p.sheet === moving) return [moving,pos];
  return [pos===out ? apart : p.sheet,p.n];
}

function transfer(start, mask, fast = false) {
  const path = [];
  if (start.sheet === opening) {
    for (let i=start.n; i<89; i+=3) path.push(held(opening,i));
  } else if (start.sheet === closing) {
    for (let i=start.n; i>0; i-=2) path.push(held(closing,i,maskOf(start)));
  }
  const end = rest(mask);
  const together = start.l===start.r && end.l===end.r && (start.l===0 || start.l===out) && start.l!==end.l;
  const lag = together && !fast ? 3 : 0;
  function progress(a,b,t) {
    const d = Math.max(0,t)*(fast ? 2 : 1);
    return a<b ? Math.min(b,a+d) : Math.max(b,a-d);
  }
  for (let t=0; t<=out+lag; t++) {
    const l=progress(start.l,end.l,t-(end.l===0 ? lag : 0));
    const r=progress(start.r,end.r,t-(end.r===out ? lag : 0));
    path.push({sheet:moving,n:0,l,r});
    if (l===end.l && r===end.r) break;
  }
  return path;
}

function route(target) {
  if (target===moving) return transfer(pose || rest(0),outside);
  const path=[];
  if (target===opening) {
    if (!pose) {
      if (outside) return Array.from({length:36},(_,i) => held(closing,35-i,outside));
      return Array.from({length:90},(_,i) => held(opening,i));
    }
    if (pose.sheet===moving || maskOf(pose)!==outside) return transfer(pose,outside);
    if (pose.sheet===closing) {
      for (let i=pose.n; i>=0; i--) path.push(held(closing,i,outside));
    } else {
      for (let i=pose.n; i<90; i++) path.push(held(opening,i));
    }
    return path;
  }
  const start = pose || rest(outside);
  if (start.sheet===moving || maskOf(start)!==outside) {
    if (start.l!==rest(outside).l || start.r!==rest(outside).r) path.push(...transfer(start,outside,true));
  } else if (start.sheet===opening) {
    if (start.n<=50) {
      const steps=Math.min(start.n,35);
      path.push(start);
      for (let i=1;i<=steps;i++) path.push(held(opening,start.n-Math.round(i*start.n/steps)));
      return path;
    }
    const count=89-start.n, steps=Math.ceil(count/2);
    for(let i=0;i<steps;i++) path.push(held(opening,start.n+Math.round(i*count/steps)));
  }
  const first = start.sheet===closing && maskOf(start)===outside ? start.n : 0;
  for (let i=first;i<36;i++) path.push(held(closing,i,outside));
  return path;
}

function draw(frame) {
  context.clearRect(0,0,600,300);
  for (const side of [0,1]) {
    const [sheet,n] = source(frame,side);
    const half=sheet.width/2;
    const x=(n%sheet.columns)*sheet.width+side*half;
    const y=Math.floor(n/sheet.columns)*300;
    context.drawImage(sheet.image,x,y,half,300,side?300:300-half,0,half,300);
  }
  clip.hidden=false;
  poster.hidden=poses.hidden=true;
  pose=frame;
}

function controls(waiting = 0) {
  container.inert=!expanded;
  lift.hidden=!expanded;
  $('.replay span').textContent=expanded ? strings.close : strings.open;
  replay.setAttribute('aria-expanded',String(expanded));
  $('.lift span').textContent=outside===3 ? strings.back : strings.out;
  $('.hint').hidden=!expanded;
  arrow.setAttribute('d',outside===3 ? down : up);
  buttons.forEach((button,i) => {
    const removed=Boolean(outside & (1<<i));
    const bolt=button.querySelector('.bolt');
    const label=(removed?strings.insert:strings.remove)[i];
    button.title=label;
    const charging=!removed && !(waiting & (1<<i));
    const level=button.querySelector('b').textContent.trim();
    const status=charging ? ', '+bolt.getAttribute('aria-label') : '';
    button.setAttribute('aria-label',label+', '+level+status);
    button.disabled=!expanded;
    bolt.toggleAttribute('hidden',!charging);
  });
}

function settle() {
  version++;
  cancelAnimationFrame(request);
  controls();
  if (expanded) {
    clip.hidden=true;
    poster.hidden=outside!==0;
    poses.hidden=outside===0;
    poses.style.transform='translateY('+(-(outside-1)*100/3)+'%)';
    pose=rest(outside);
  } else {
    container.classList.add('closed');
    preview.classList.add('idle');
    pose=undefined;
  }
}

async function play(target, mask=outside) {
  const current=++version;
  cancelAnimationFrame(request);
  expanded=target!==closing;
  const previous=outside;
  outside=mask;
  if (expanded) {
    container.classList.remove('closed');
    preview.classList.remove('idle');
  } else if (container.contains(document.activeElement)) {
    replay.focus({preventScroll:true});
  }
  controls(previous|unseated(pose));
  if (staticOnly()) {settle();return;}
  const path=route(target);
  const sheets=new Set();
  for (const frame of path) {
    sheets.add(source(frame,0)[0]);
    sheets.add(source(frame,1)[0]);
  }
  const loaded=await Promise.all([...sheets].map(load));
  if (current!==version) return;
  if (loaded.includes(false)) {settle();return;}
  let began, staleTicks=0;
  function tick(timestamp) {
    if (current!==version) return;
    if (began===undefined) {
      // Loading an image can leave an old vsync timestamp in the queue.
      // Start on a fresh tick instead of skipping the first part of a lift.
      if (performance.now()-timestamp>500/fps && staleTicks++<3) {
        request=requestAnimationFrame(tick);
        return;
      }
      began=timestamp;
    }
    const n=frameAt(timestamp-began);
    const frame=path[Math.min(n,path.length-1)];
    if (unseated(pose) & ~unseated(frame)) controls(unseated(frame));
    if (pose!==frame) draw(frame);
    if (n>=path.length) {settle();return;}
    request=requestAnimationFrame(tick);
  }
  request=requestAnimationFrame(tick);
}

closeCard.hidden=replay.hidden=false;
$('.no-js').hidden=true;
closeCard.addEventListener('click',()=>play(closing));
replay.addEventListener('click',()=>play(expanded?closing:opening));
lift.addEventListener('click',()=>{if (expanded) play(moving,outside===3?0:3);});
buttons.forEach(b=>b.addEventListener('click',()=>{if (expanded) play(moving,outside^Number(b.dataset.side));}));
preview.addEventListener('click',e=>{
  if (e.target===preview && preview.classList.contains('idle')) play(opening);
});
reduced.addEventListener('change',settle);
document.addEventListener('visibilitychange',()=>{if (document.hidden) settle();});
play(opening);
