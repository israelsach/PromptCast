'use strict';

const names = {slack:'Slack',whatsapp:'WhatsApp',notes:'Notes',claude:'Claude',codex:'Codex'};
const hero = byId('playground'), desk = hero.querySelector('.desktop');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const narrow = matchMedia('(max-width: 800px)');
const setText = (id, value) => { byId(id).textContent = value; };
const icon = (id, name) => byId(id).setAttribute('href','#'+name);
const pointer = desk.querySelector('.pointer');
const scenario = byId('scenario');
const picker = byId('picker');
const actions = () => [...picker.querySelectorAll('[data-run]')];
let direct = false, selected = 0, job = null, lastAction = null;
const initial = ['lead','ending','problem'].map(id=>byId(id).textContent);

function renderDraft(i) {
  const data = examples[i];
  desk.dataset.app = data.app;
  icon('app-icon',data.app);
  setText('app-name',names[data.app]);
  setText('channel',data.channel);
  setText('sender',data.sender);
  setText('message',data.message);
  byId('report').hidden = !data.report;
  setText('snippet',data.selection);
  desk.classList.remove('answered');
  byId('draft').scrollTop = 0;
}

// Each row is one real action in this example, including the two interruptions.
const fullDetour = [
  ['slack','⌘ C','Copy the question in Slack.',2900],
  ['codex','⌘ ⇥','Wrong window. That’s the code.',1800],
  ['claude','⌘ ⇥','Find Claude. Start a new chat.',1650],
  ['claude','⌘ V','Paste the question and ask.',2200],
  ['whatsapp','⌘ ⇥','A message about last night’s dinner.',1950],
  ['claude','⌘ ⇥','Back to Claude. Where’s the answer?',1550],
  ['claude','⌘ C','Copy the answer.',1500],
  ['notes','⌘ ⇥','Was that draft in Notes?',1750],
  ['slack','⌘ ⇥','Find the Slack thread again.',1500],
  ['slack','⌘ V','Finally, paste the answer.',0]
];
// On a phone the same window slides between Slack and Claude.
const phoneDetour = [
  ['slack','⌘ C','Copy the question from Slack.',2650],
  ['claude','⌘ ⇥','Leave Slack and find Claude.',1450],
  ['claude','⌘ V','Paste the question and ask.',2150],
  ['claude','⌘ C','Copy the answer.',1750],
  ['slack','⌘ ⇥','Find the draft again.',1550],
  ['slack','⌘ V','Paste the answer back in Slack.',0]
];
let detour = narrow.matches ? phoneDetour : fullDetour;
let phase = 0, clock = null;
let autoplay = !reduced.matches;
let pendingBeat = null;

// The unattended tour uses the ordinary picker and replacement. Only the tour
// advances between modes. A visitor's first interaction retires it for this page.
function scheduleBeat(delay, next) {
  clearTimeout(clock);
  pendingBeat = {delay, next};
  clock = document.hidden ? null : setTimeout(()=>{
    clock = pendingBeat = null;
    next();
  },delay);
}
document.addEventListener('visibilitychange',()=>{
  if (document.hidden) {
    clearTimeout(clock);
    clock = null;
    if (flight) flight.pause();
  } else if (pendingBeat) {
    scheduleBeat(pendingBeat.delay,pendingBeat.next);
    if (flight) flight.play();
  }
});
function showShortcut() {
  mode(true);
  choose(0);
  scheduleBeat(1750,()=>run('claude',true));
}
function takeOver(event) {
  if (!autoplay) return;
  autoplay = false;
  if (!direct) {
    // The playback button needs to see whether the walkthrough was playing.
    if (!event?.target.closest?.('#playback')) playback(false);
    return;
  }
  playback(false);
  hero.classList.remove('tour');
  byId('pause-tour').hidden = true;
  byId('hint').hidden = false;
  if (job) {
    clearTimeout(job);
    job = null;
    openPicker(false);
  }
}
document.addEventListener('click',takeOver,true);
scenario.addEventListener('pointerdown',takeOver);
scenario.addEventListener('change',takeOver);
document.addEventListener('keydown',e=>{
  if (['Tab','Enter',' ','Escape','ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(e.key)) takeOver(e);
},true);

const switcher = byId('switcher');
for (const app of ['slack','whatsapp','notes','codex','claude']) {
  const tile = document.createElement('span');
  tile.dataset.tile = app;
  tile.innerHTML = '<svg><use href="#'+app+'"/></svg>';
  switcher.append(tile);
}
function positionPointer() {
  if (direct || reduced.matches || pointer.hidden) return;
  const [app,keys] = detour[phase];
  const target = keys === '⌘ ⇥' ? switcher.querySelector('[data-tile="'+app+'"]')
    : app === 'slack' ? byId('snippet') : byId(phase===3 ? 'pasted' : 'answer-line');
  const box = target.getBoundingClientRect(), stage = pointer.parentElement.getBoundingClientRect();
  const x = Math.min(stage.width-95,box.left + box.width*.63 - stage.left);
  const y = box.top + box.height*.7 - stage.top;
  pointer.style.transform = 'translate('+x+'px,'+y+'px)';
}
const parcel = byId('parcel');
let flight;
function clearFlight() {
  if (flight) flight.cancel();
  flight = null;
  parcel.hidden = true;
}
function carrySelection(back) {
  const area = parcel.parentElement.getBoundingClientRect();
  const center = anchor=>{
    const box=anchor.getBoundingClientRect();
    return [box.left+box.width/2-area.left,box.top+box.height/2-area.top];
  };
  const draft = center(byId('snippet'));
  const assistant = center(desk.querySelector('.claude'));
  const [start,end] = back ? [assistant,draft] : [draft,assistant];
  const middle = center(switcher);
  middle[1] += back ? 88 : -88;
  const point = ([x,y],scale) => 'translate('+x+'px,'+y+'px) translate(-50%,-50%) scale('+scale+')';
  parcel.hidden = false;
  parcel.classList.toggle('back',back);
  parcel.textContent = (back ? examples[0].claude : examples[0].selection).slice(0,32)+'…';
  flight = parcel.animate([
    {transform:point(start,.6),opacity:0},
    {transform:point(middle,1),opacity:1,offset:.38},
    {transform:point(middle,1),opacity:1,offset:.59},
    {transform:point(end,.7),opacity:0}
  ],{duration:1440,easing:'ease-in-out',fill:'both'});
}
function playback(playing) {
  clearTimeout(clock);
  clock = pendingBeat = null;
  if (!playing && flight) flight.pause();
  const done = phase === detour.length-1;
  const toggle = byId('playback');
  toggle.setAttribute('aria-label',playing ? 'Pause walkthrough' : done ? 'Replay walkthrough' : 'Play walkthrough');
  toggle.querySelector('use').setAttribute('href',playing ? '#pause' : done ? '#restore' : '#play');
  byId('next').disabled = done;
  hero.classList.toggle('paused',!playing);
  if (playing) {
    if (done) scheduleBeat(1650,showShortcut);
    else scheduleBeat(detour[phase][3],()=>step(phase+1));
  }
}
function step(i, play = true) {
  clearFlight();
  phase = i;
  const [app,keys,caption,duration] = detour[i];
  const past = detour.slice(0,i+1);
  const switches = past.filter(row=>row[1]==='⌘ ⇥').length;
  const copies = past.filter(row=>row[1]==='⌘ C').length;
  setText('counter',switches+(switches===1?' switch':' switches')+'  ·  '+copies+(copies===1?' copy':' copies'));
  setText('key',keys);
  setText('beat',caption);
  desk.dataset.focus = app;
  desk.dataset.return = String(copies===2);
  desk.classList.toggle('ping',!narrow.matches && i===3);
  desk.classList.toggle('answered',!duration);
  for (const node of switcher.children) node.classList.toggle('active',node.dataset.tile===app);
  const asked = i >= (narrow.matches ? 2 : 3);
  byId('blank').hidden = asked;
  byId('reply').hidden = !asked;
  byId('answer-line').classList.toggle('selected',i >= (narrow.matches ? 3 : 6));
  setText('snippet',duration ? examples[0].selection : examples[0].claude);
  const notice = desk.querySelector('.interruption');
  notice.hidden = !['whatsapp','notes'].includes(app);
  if (!notice.hidden) {
    const message = examples[app==='whatsapp'?2:3];
    icon('interruption-icon',app);
    setText('interrupt-app',names[app]);
    setText('interrupt-title',message.channel);
    setText('interrupt-copy',message.message);
  }
  pointer.hidden = narrow.matches || reduced.matches || !duration;
  pointer.querySelector('span').textContent = keys==='⌘ C'?'Copied':keys==='⌘ V'?'Pasted':'';
  positionPointer();
  if (play && !narrow.matches && !reduced.matches && (i===2 || i===8)) carrySelection(i===8);
  if (!reduced.matches) byId('caption').animate([{opacity:0,transform:'translateY(5px)'},{opacity:1,transform:'none'}],{duration:230});
  setText('with-label',duration ? 'With PromptCast' : 'Try PromptCast');
  playback(play && (duration>0 || autoplay));
}
byId('playback').onclick = () => clock ? playback(false) : step(phase===detour.length-1 ? 0 : phase);
byId('next').onclick = () => step(Math.min(phase+1,detour.length-1),false);
reduced.addEventListener('change',()=>{
  if (reduced.matches) takeOver();
  if (!direct) step(phase,false);
});
hero.addEventListener('pointermove',e=>{
  if (direct || !clock || reduced.matches || e.pointerType!=='mouse') return;
  const rect=hero.getBoundingClientRect();
  desk.style.setProperty('--dx', ((e.clientX/rect.width-.5)*22)+'px');
  desk.style.setProperty('--dy', (((e.clientY-rect.top)/rect.height-.5)*16)+'px');
});

narrow.addEventListener('change',()=>{
  detour = narrow.matches ? phoneDetour : fullDetour;
  phase = 0;
  if (!direct) step(0,!!pendingBeat && !reduced.matches);
});

const scenarios = desk.querySelector('.scenarios');
const toolbox = desk.querySelector('.toolbox');
const result = desk.querySelector('.result');
function panel(view) {
  for (const item of [picker,byId('progress'),result,byId('invoke')]) item.hidden = item!==view;
}
function mode(inPlace) {
  clearFlight();
  direct = inPlace;
  clearTimeout(job);
  job = null;
  playback(false);
  hero.classList.toggle('direct',direct);
  desk.classList.remove('ping');
  pointer.hidden = desk.querySelector('.interruption').hidden = true;
  byId('try').hidden = byId('transport').hidden = direct;
  byId('replay').hidden = scenarios.hidden = toolbox.hidden = !direct;
  hero.classList.toggle('tour',direct && autoplay);
  byId('pause-tour').hidden = !direct || !autoplay;
  byId('hint').hidden = !direct || autoplay;
  setText('with-label','With PromptCast');
  byId('before').setAttribute('aria-pressed',String(!direct));
  byId('with').setAttribute('aria-pressed',String(direct));
  desk.dataset.focus = 'slack';
  const copy = direct ? ['Ask AI','right where you type.','Pick an example and choose Claude, Codex or a personal skill. The answer replaces your draft.'] : initial;
  ['lead','ending','problem'].forEach((id,i)=>setText(id,copy[i]));
}
function openPicker(focus = true) {
  if (!direct || job) return;
  panel(picker);
  setText('hint','');
  byId('skills').scrollTop = 0;
  if (focus && !narrow.matches) actions()[selected===0 ? 1 : selected===2 ? 0 : 2].focus({preventScroll:true});
}
function choose(i,focus = false) {
  clearTimeout(job);
  job = null;
  selected = i;
  lastAction = null;
  scenario.selectedIndex = i;
  for (const [n,b] of [...byId('cases').children].entries()) b.setAttribute('aria-pressed',String(n===i));
  renderDraft(i);
  const skills = byId('skills');
  skills.replaceChildren();
  for (const name of Object.keys(examples[i].skills)) {
    const button = document.createElement('button');
    button.dataset.run = 'skill';
    button.dataset.skill = name;
    button.innerHTML = '<svg aria-hidden="true"><use href="#pen"/></svg>';
    button.append(name);
    skills.append(button);
  }
  openPicker(focus);
}
examples.forEach(({app,name},i)=>{
  const b = document.createElement('button');
  b.dataset.case = i;
  b.dataset.brand = app;
  b.innerHTML = '<svg aria-hidden="true"><use href="#'+app+'"/></svg>';
  b.append(name);
  b.setAttribute('aria-label',names[app]+' · '+name);
  b.onclick = ()=>choose(i);
  byId('cases').append(b);
  scenario.add(new Option(names[app]+' · '+name,String(i)));
});
scenario.onchange = ()=>choose(scenario.selectedIndex);
byId('prev-case').onclick = ()=>choose((selected+examples.length-1)%examples.length);
byId('next-case').onclick = ()=>choose((selected+1)%examples.length);
byId('try').onclick = ()=>{
  mode(true);
  choose(0,true);
  if (!narrow.matches && desk.getBoundingClientRect().bottom>innerHeight) desk.scrollIntoView({block:'nearest',behavior:reduced.matches?'instant':'smooth'});
};
function startBefore() {
  mode(false);
  renderDraft(0);
  step(0,true);
  // Let Slack slide home before targeting its new selection coordinates.
  const slide = desk.querySelector('.work').getAnimations();
  if (slide.length && !pointer.hidden) {
    pointer.hidden = true;
    Promise.allSettled(slide.map(animation=>animation.finished)).then(()=>{
      if (direct || phase !== 0 || narrow.matches || reduced.matches) return;
      pointer.hidden = false;
      positionPointer();
    });
  }
}
byId('replay').onclick = ()=>{
  startBefore();
  if (!narrow.matches) byId('try').focus({preventScroll:true});
};
byId('with').onclick = ()=>{ if (!direct) byId('try').click(); };
byId('before').onclick = ()=>{ if (direct || phase===detour.length-1) byId('replay').click(); };
let touchStart;
const surface = desk.querySelector('.stage');
surface.addEventListener('touchstart',e=>{
  touchStart = e.touches.length===1 && !e.target.closest('button,select') ? e.touches[0] : null;
},{passive:true});
surface.addEventListener('touchcancel',()=>{ touchStart=null; });
surface.addEventListener('touchend',e=>{
  const start = touchStart;
  touchStart = null;
  if (!start || !narrow.matches || e.touches.length) return;
  const end = e.changedTouches[0];
  const dx = end.clientX-start.clientX, dy = end.clientY-start.clientY;
  if (Math.abs(dx)>55 && Math.abs(dx)>Math.abs(dy)*1.7) {
    if (!direct && dx<0) byId('with').click();
    if (direct && dx>0) byId('before').click();
  }
},{passive:true});
function cancelRun() {
  clearTimeout(job);
  job = null;
  panel(byId('invoke'));
  setText('hint','Your selection is unchanged. Open PromptCast to try another action.');
  byId('invoke').focus({preventScroll:true});
}
function run(action,automatic = false) {
  if (!direct || job) return;
  const data = examples[selected];
  const label = names[action] || action;
  lastAction = action;
  renderDraft(selected);
  panel(byId('progress'));
  setText('writing',label+'…');
  setText('hint','Working on the selection…');
  if (!automatic) byId('stop').focus({preventScroll:true});
  job = setTimeout(()=>{
    job = null;
    setText('snippet',data.skills[action] || data[action]);
    desk.classList.add('answered');
    panel(result);
    setText('receipt',label+' · Replaced in '+names[data.app]);
    setText('hint','Your draft is ready for review. Nothing was sent.');
    if (automatic) scheduleBeat(3400,startBefore);
    else byId('undo').focus({preventScroll:true});
  },reduced.matches ? 125 : 1550);
}
picker.addEventListener('click',e=>{
  const button=e.target.closest('button[data-run]');
  if (button) run(button.dataset.skill || button.dataset.run);
});
byId('invoke').onclick = ()=>openPicker();
byId('cancel').onclick = byId('stop').onclick = cancelRun;
byId('undo').onclick = ()=>choose(selected,true);
byId('rerun').onclick = ()=>run(lastAction);
document.addEventListener('keydown',e=>{
  if (steps.open || !(hero.contains(e.target) || (e.target===document.body && desk.getBoundingClientRect().bottom>0))) return;
  if (e.ctrlKey && e.altKey && e.code==='Space' && !e.repeat) {
    e.preventDefault();
    if (!direct) byId('try').click();
    else if (!desk.classList.contains('answered')) openPicker();
  }
  if (!direct) return;
  if (e.key==='Escape' && (job || !picker.hidden)) { e.preventDefault(); cancelRun(); }
  if (!picker.hidden && picker.contains(e.target) && ['ArrowDown','ArrowUp'].includes(e.key)) {
    e.preventDefault();
    const list=actions();
    list[(list.indexOf(e.target)+(e.key==='ArrowDown'?1:-1)+list.length)%list.length].focus();
  }
});
renderDraft(0);
setText('pasted',examples[0].selection);
setText('answer-line',examples[0].claude);
step(0,!reduced.matches);

// Draw a repeatable dusk landscape just on resize, independent of the animation.
function paintSky() {
  const canvas = byId('sky');
  const ctx = canvas.getContext('2d');
  const w = canvas.clientWidth, h = canvas.clientHeight, scale = Math.min(devicePixelRatio,2);
  canvas.width = w*scale;
  canvas.height = h*scale;
  ctx.scale(scale,scale);
  let seed = 421;
  const rand = () => (seed = seed * 16807 % 2147483647)/2147483647;
  function fill(stops) {
    const gradient = ctx.createLinearGradient(0,0,0,h);
    for (const [at,color] of stops) gradient.addColorStop(at,color);
    ctx.fillStyle = gradient;
    ctx.fillRect(0,0,w,h);
  }
  fill([[0,'#0f1535'],[.24,'#222c69'],[.42,'#4656b4'],[.54,'#8576d5'],[.65,'#ec919e'],[.735,'#ffcb98'],[1,'#181d4d']]);
  for (let i=0;i<w/2;i++) {
    ctx.globalAlpha = rand()*.65;
    ctx.fillStyle = '#fffbf0';
    ctx.beginPath();
    ctx.arc(rand()*w,rand()*h*.52,rand()**4*1.05+.22,0,2*Math.PI);
    ctx.fill();
  }
  ctx.globalAlpha=1;
  if (w>1200) {
    const moon = new Path2D();
    moon.arc(0,0,20,0,Math.PI*2);
    ctx.save();
    ctx.translate(w*.94,h*.26);
    ctx.clip(moon);
    ctx.fillStyle='#ffddbd';
    moon.moveTo(27,-9);
    moon.arc(7,-9,20,0,Math.PI*2);
    ctx.fill(moon,'evenodd');
    ctx.restore();
  }
  // Broken strips of cloud catch the last sunlight.
  for (let i=0;i<46;i++) {
    const x=rand()*w, y=(.42+rand()*.25)*h, length=rand()*w*.19;
    ctx.fillStyle=i%3?'#ffbdab35':'#4a3fae28';
    ctx.beginPath();
    ctx.moveTo(x,y);
    for(let j=0;j<=22;j++) ctx.lineTo(x+j*length/22,y-Math.sin(j/22*Math.PI)*rand()*6);
    ctx.lineTo(x+length*.52,y+2);
    ctx.fill();
  }
  function ridge(base,color,roughness,forest) {
    const knots = [1,3,8,16,32,70,144,288].map(f=>Array.from({length:f+1},()=>rand()-.5));
    ctx.beginPath();
    ctx.moveTo(0,h);
    const points = [];
    for(let x=0;x<=w;x++) {
      const t=x/w;
      const delta=knots.reduce((a,k,i)=>{
        const u=t*(k.length-1), left=Math.min(Math.floor(u),k.length-2);
        return a+((1-u+left)*k[left]+(u-left)*k[left+1])*.56**i;
      },0);
      const y=h*(base-.11*Math.abs(t-.5)*2)+roughness*delta;
      points.push(y);
      ctx.lineTo(x,y);
    }
    ctx.lineTo(w,h);
    ctx.closePath();
    ctx.fillStyle=color;
    ctx.fill();
    if (forest) for (let x=0;x<w;x+=1+Math.floor(rand()*4)) {
      const y=points[x]+3, height=(.1+rand()**3)*forest;
      ctx.beginPath();
      ctx.moveTo(x,y-height);
      for (const sign of [1,-1]) {
        for(let j=1;j<=9;j++) {
          ctx.lineTo(x+sign*j*height*.018,y-height+j*height*.115);
          ctx.lineTo(x+sign*j*height*.01,y-height+j*height*.108);
        }
        ctx.lineTo(x,y);
        ctx.lineTo(x,y-height);
      }
      ctx.fill();
    }
  }
  ridge(.74,'#a86591',145,0);
  ridge(.79,'#674783',97,0);
  ridge(.83,'#3c3265',105,12);
  ridge(.86,'#222047',75,24);
  ridge(.92,'#10142c',92,70);
  fill([[.65,'#0b0e1c00'],[.82,'#0b0e1cbb'],[1,'#0b0e1c']]);
}
new ResizeObserver(()=>{ paintSky(); positionPointer(); }).observe(hero);
