// Run with Node.js. The test only reads the checked-in animation and player.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const read = file => fs.readFileSync(path.join(__dirname, '..', file));
const png = read('Animation/Preview.png');
assert.equal(png.subarray(0,8).toString('hex'), '89504e470d0a1a0a');
let declared = 0, frames = 0;
for (let offset=8; offset<png.length;) {
  const size=png.readUInt32BE(offset);
  const type=png.toString('ascii',offset+4,offset+8);
  assert(offset+12+size<=png.length);
  if (type==='acTL') {
    declared=png.readUInt32BE(offset+8);
    assert.equal(png.readUInt32BE(offset+12),0); // infinite loop
  } else if (type==='fcTL') {
    assert.equal(size,26);
    assert.equal(png.readUInt16BE(offset+28),1);
    assert.equal(png.readUInt16BE(offset+30),60);
    frames++;
  }
  offset+=12+size;
}
assert.equal(declared,434);
assert.equal(frames,declared);

// Start the actual browser player with reduced motion and a minimal DOM.
// This keeps it offline and avoids measuring the speed of the test machine.
const element = {
  style:{}, classList:{add(){},remove(){}},
  getContext:()=>null, getAttribute:()=>'', querySelector:()=>element,
  addEventListener(){},setAttribute(){}
};
const page=vm.createContext({
  document:{ ...element,documentElement:{lang:'en'},querySelectorAll:()=>[] },
  location:{hash:''}, matchMedia:()=>({matches:true,addEventListener(){}}),
  cancelAnimationFrame(){}
});
vm.runInContext(read('docs/motion.js').toString(),page);
const frameAt=vm.runInContext('frameAt',page);
for (const hz of [60,90,120,144]) {
  const indices=new Set();
  for(let n=0;n<hz*10;n++) {
    // Browsers round callback timestamps. Exercise both sides of a boundary.
    const ms=Math.round(n*10000/hz)/10 + (n%2 ? 0.15 : -0.15);
    indices.add(frameAt(ms));
  }
  assert.deepEqual([...indices],Array.from({length:600},(_,n)=>n));
}
assert.equal(frameAt(1500),90);
assert.equal(frameAt(900),54);
assert.equal(frameAt(600),36);
assert.equal(frameAt(450),27); // resume at the correct pose after a delayed tick
// Simulate interrupted gestures and make sure no route skips a pose.
const simulate=source=>vm.runInContext(source,page);
assert.equal(simulate('moving.count'),54);
assert.equal(simulate('transfer(rest(0),3).length'),57);
assert.equal(simulate('transfer(rest(3),0)[53].l'),3);
assert.equal(simulate('transfer(rest(3),0)[53].r'),0);
simulate(`
  for (const mask of [0,1,2,3]) {
    outside=mask;
    for (let i=0; i<=out; i++) {
      pose={sheet:moving,n:0,l:i,r:out-i};
      const close=route(closing);
      for (let n=1;n<close.length;n++) {
        const a=close[n-1], b=close[n];
        if (Math.abs(a.l-b.l)>1 || Math.abs(a.r-b.r)>1) throw Error('Skipped lift');
      }
      if (maskOf(close.at(-1))!==mask) throw Error('Wrong resting side');
    }
    for (let i=0;i<opening.count;i++) {
      pose=held(opening,i);
      const path=route(moving);
      if (path.length>1 && path[0].sheet===opening && path[1].sheet===opening &&
          path[1].n!==i+1) throw Error('Skipped opening');
    }
  }`);
console.log('434 APNG frames at 1/60 s and web playback on 60/90/120/144 Hz timelines OK');
