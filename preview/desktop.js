'use strict';

// Every selection and response is a local fixture. No user input or provider calls.
const examples = [
  {
    app:'slack', name:'Weekly update', channel:'# launch-week', sender:'Maya Chen',
    message:'Can you give me a line for Friday’s leadership update? I’d love to show how much signups grew this week.',
    before:'Hey Maya, here’s the line for Friday. ',
    selection:'Signups went from 240 to 312 this week. What’s the percentage increase? Write one sentence for the team.',
    after:' I’ll add the chart after lunch.',
    codex:'Weekly signups rose 30%, from 240 to 312.',
    claude:'We had 312 signups this week, up 30% from 240 last week.',
    skill:'Weekly Recap', result:'Signups · 312 this week, up 72 (+30%) from last week.'
  },
  {
    app:'whatsapp', name:'Split dinner', channel:'Dinner crew', sender:'Noa',
    message:'Thanks for picking up the bill last night! How much do we each owe you with the tip?',
    before:'I had a great time last night! ',
    selection:'I covered the $126 dinner bill. How much does each person owe if we add a 20% tip and split it between four people?',
    after:' Next week, pizza at mine?',
    codex:'It’s $37.80 each, including the 20% tip.',
    claude:'With the tip, it came to $151.20 for the four of us. That’s $37.80 each.',
    skill:'Split the Bill', result:'$126 dinner + $25.20 tip = $151.20 total. $37.80 per person.'
  },
  {
    app:'notes', name:'Meeting actions', channel:'Launch review', sender:'Tuesday · 9:30 AM',
    message:'We have a launch date. I need a short list of decisions and owners for anyone who missed the call.',
    selection:'Pull out the decision and next steps. We agreed to launch on Friday. Maya will test mobile signup by noon Thursday. Leo will update the help page before launch.',
    codex:'Decision — Launch Friday.\nMaya — Test mobile signup by Thursday noon.\nLeo — Update the help page before Friday.',
    claude:'We’re launching Friday. Maya will test mobile signup by noon on Thursday, and Leo will update the help page before launch.',
    skill:'Meeting Notes', result:'Launch on Friday\n☐ Maya · Test mobile signup by Thursday noon\n☐ Leo · Update the help page before Friday'
  },
  {
    app:'slack', name:'Refine a reply', channel:'Direct message', sender:'Sam Park',
    message:'I’m still finishing the report. Would it be okay if I sent it over tomorrow morning?',
    selection:'help me say this kindly. i get that you’re busy but we really need the revenue numbers today or we’ll miss the board deadline. can you pls send just that part by 4?',
    codex:'I know you’re busy. Could you send just the revenue numbers by 4 today? We need them for the board deadline. Tomorrow works for the rest.',
    claude:'Tomorrow morning works for the full report. Could you send the revenue numbers by 4 today so we can meet the board deadline? Thanks, Sam.',
    skill:'Refine Text', result:'Thanks for the heads-up, Sam. Tomorrow works for the report. Could you send just the revenue numbers by 4 today? That’ll help us meet the board deadline.'
  },
  {
    app:'notes', name:'Pitch an idea', channel:'Product ideas', sender:'Customer interviews',
    message:'Three people lost their place in long reports this week. I’m collecting small experiments to try next sprint.',
    selection:'Turn this into a short proposal. Let readers bookmark a paragraph and jump back to it when they reopen a report. Start on desktop. How would we know it works?',
    codex:'Test paragraph bookmarks on desktop. Compare how long returning readers take to find their place with and without a bookmark.',
    claude:'Help readers pick up where they left off. Try a bookmark beside each paragraph on desktop and measure how quickly people resume reading.',
    skill:'Product Brief', result:'Problem · Readers lose their place.\nExperiment · Test paragraph bookmarks on desktop.\nMeasure · Time to resume reading after reopening a report.'
  }
];
const names = {slack:'Slack',whatsapp:'WhatsApp',notes:'Notes',claude:'Claude',codex:'Codex'};
const hero = byId('playground'), desk = hero.querySelector('.desktop');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const narrow = matchMedia('(max-width: 800px)');
const setText = (id, value) => { byId(id).textContent = value; };
const icon = (id, name) => byId(id).setAttribute('href','#'+name);
const pointer = desk.querySelector('.pointer');
const scenario = byId('scenario');
const picker = byId('picker');
const actions = [...picker.querySelectorAll('[data-run]')];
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
  setText('prefix',data.before || '');
  setText('snippet',data.selection);
  setText('suffix',data.after || '');
  desk.classList.remove('answered');
  byId('draft').scrollTop = 0;
}

// Each row is one real action in this example, including the two interruptions.
const detour = [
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
let phase = 0, clock = null;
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
  if (narrow.matches) middle[0] += back ? -26 : 26;
  else middle[1] += back ? 88 : -88;
  const point = ([x,y],scale) => 'translate('+x+'px,'+y+'px) translate(-50%,-50%) scale('+scale+')';
  parcel.hidden = false;
  parcel.classList.toggle('back',back);
  parcel.textContent = back ? '312 signups this week, up 30%…' : 'Signups went from 240 to 312…';
  flight = parcel.animate([
    {transform:point(start,.6),opacity:0},
    {transform:point(middle,1),opacity:1,offset:.38},
    {transform:point(middle,1),opacity:1,offset:.59},
    {transform:point(end,.7),opacity:0}
  ],{duration:1440,easing:'ease-in-out',fill:'both'});
}
function playback(playing) {
  clearTimeout(clock);
  clock = null;
  if (!playing && flight) flight.pause();
  const done = phase === detour.length-1;
  const toggle = byId('playback');
  toggle.setAttribute('aria-label',playing ? 'Pause walkthrough' : done ? 'Replay walkthrough' : 'Play walkthrough');
  toggle.querySelector('use').setAttribute('href',playing ? '#pause' : done ? '#restore' : '#play');
  byId('next').disabled = done;
  hero.classList.toggle('paused',!playing);
  if (playing) clock = setTimeout(()=>step(phase+1),detour[phase][3]);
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
  desk.classList.toggle('ping',i===3);
  desk.classList.toggle('answered',!duration);
  for (const node of switcher.children) node.classList.toggle('active',node.dataset.tile===app);
  byId('blank').hidden = i>=3;
  byId('reply').hidden = i<3;
  byId('answer-line').classList.toggle('selected',i>=6);
  setText('snippet',duration ? examples[0].selection : examples[0].claude);
  const notice = desk.querySelector('.interruption');
  notice.hidden = !['whatsapp','notes'].includes(app);
  if (!notice.hidden) {
    const message = examples[app==='whatsapp'?1:2];
    icon('interruption-icon',app);
    setText('interrupt-app',names[app]);
    setText('interrupt-title',message.channel);
    setText('interrupt-copy',message.message);
  }
  pointer.hidden = reduced.matches || !duration;
  pointer.querySelector('span').textContent = keys==='⌘ C'?'Copied':keys==='⌘ V'?'Pasted':'';
  positionPointer();
  if (play && !reduced.matches && (i===2 || i===8)) carrySelection(i===8);
  if (!reduced.matches) byId('caption').animate([{opacity:0,transform:'translateY(5px)'},{opacity:1,transform:'none'}],{duration:230});
  playback(play && duration>0);
}
byId('playback').onclick = () => clock ? playback(false) : step(phase===detour.length-1 ? 0 : phase);
byId('next').onclick = () => step(Math.min(phase+1,detour.length-1),false);
document.addEventListener('visibilitychange',()=>{ if (document.hidden && clock) playback(false); });
reduced.addEventListener('change',()=>{ if (!direct) step(phase,false); });
hero.addEventListener('pointermove',e=>{
  if (!clock || reduced.matches || e.pointerType!=='mouse') return;
  const rect=hero.getBoundingClientRect();
  desk.style.setProperty('--dx', ((e.clientX/rect.width-.5)*22)+'px');
  desk.style.setProperty('--dy', (((e.clientY-rect.top)/rect.height-.5)*16)+'px');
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
  byId('replay').hidden = byId('hint').hidden = scenarios.hidden = toolbox.hidden = !direct;
  const copy = direct ? ['Now your AI is','right here.','Choose a scenario. Ask Claude or Codex, or apply a skill to the highlighted text.'] : initial;
  ['lead','ending','problem'].forEach((id,i)=>setText(id,copy[i]));
}
function openPicker(focus = true) {
  if (!direct || job) return;
  panel(picker);
  setText('hint','Choose an action. Only the highlighted words will change.');
  if (focus) actions[selected===1?0:selected>=3?2:1].focus({preventScroll:true});
}
function choose(i,focus = false) {
  clearTimeout(job);
  job = null;
  selected = i;
  lastAction = null;
  scenario.selectedIndex = i;
  for (const [n,b] of [...byId('cases').children].entries()) b.setAttribute('aria-pressed',String(n===i));
  renderDraft(i);
  setText('skill-title',examples[i].skill);
  openPicker(focus);
}
examples.forEach(({app,name},i)=>{
  const b = document.createElement('button');
  b.dataset.case = i;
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
  if (desk.getBoundingClientRect().bottom>innerHeight) desk.scrollIntoView({block:'nearest',behavior:reduced.matches?'instant':'smooth'});
};
byId('replay').onclick = ()=>{
  mode(false);
  renderDraft(0);
  step(0,true);
  byId('try').focus({preventScroll:true});
};
function cancelRun() {
  clearTimeout(job);
  job = null;
  panel(byId('invoke'));
  setText('hint','Your selection is unchanged. Open PromptCast to try another action.');
  byId('invoke').focus({preventScroll:true});
}
function run(action) {
  if (!direct || job) return;
  const data = examples[selected];
  const label = action==='skill' ? data.skill : names[action];
  lastAction = action;
  renderDraft(selected);
  panel(byId('progress'));
  setText('writing',label+'…');
  setText('hint','Working on the selection…');
  byId('stop').focus({preventScroll:true});
  job = setTimeout(()=>{
    job = null;
    setText('snippet',action==='skill' ? data.result : data[action]);
    desk.classList.add('answered');
    panel(result);
    setText('receipt',label+' · Replaced in '+names[data.app]);
    setText('hint','Your draft is ready for review. Nothing was sent.');
    byId('undo').focus({preventScroll:true});
  },reduced.matches ? 125 : 1550);
}
actions.forEach(b=>b.onclick = ()=>run(b.dataset.run));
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
    actions[(actions.indexOf(e.target)+(e.key==='ArrowDown'?1:-1)+actions.length)%actions.length].focus();
  }
});
renderDraft(0);
setText('pasted',examples[0].selection);
setText('answer-line',examples[0].claude);
step(0,!reduced.matches);

// The map uses the same examples. Paths follow the centres of their real DOM buttons.
const map = document.querySelector('.map');
const wires = byId('wires');
const sourceButtons = [...map.querySelectorAll('[data-source]')];
const modelButtons = [...map.querySelectorAll('[data-model]')];
const nodes = [...sourceButtons,...modelButtons];
const layer = byId('layer');
let source = 'slack', model = 'claude', withSkill = false;
const svgNS = 'http://www.w3.org/2000/svg';
const lines = nodes.map(button=>{
  const group = document.createElementNS(svgNS,'g');
  for (const type of ['track','shine','pulse','return']) {
    const path = document.createElementNS(svgNS,'path');
    path.classList.add(type);
    path.setAttribute('pathLength','100');
    group.append(path);
  }
  wires.append(group);
  const active = ()=>button.dataset.source===source || button.dataset.model===model;
  const select = ()=>{
    if (button.dataset.source) source = button.dataset.source;
    else model = button.dataset.model;
    drawRoute();
  };
  button.onclick = select;
  button.addEventListener('pointerenter',e=>{
    if (e.pointerType==='mouse' && !active()) drawRoute(button.dataset.source,button.dataset.model);
  });
  button.addEventListener('pointerleave',e=>{
    if (e.pointerType==='mouse' && !active()) drawRoute();
  });
  return group;
});
function positionMap() {
  const base = map.getBoundingClientRect();
  const center = el=>{
    const r=el.getBoundingClientRect();
    return [r.left-base.left+r.width/2,r.top-base.top+r.height/2];
  };
  const hub = center(map.querySelector('.orbit'));
  nodes.forEach((button,i)=>{
    const p = center(button);
    const [a,b] = button.dataset.source ? [p,hub] : [hub,p];
    const [x,y] = a, [u,v] = b, midX=(x+u)/2, midY=(y+v)/2;
    const bend = narrow.matches ? [x,midY,u,midY] : [midX,y,midX,v];
    const path = 'M'+a.join(' ')+' C'+bend.join(' ')+' '+b.join(' ');
    for (const stroke of lines[i].children) stroke.setAttribute('d',path);
  });
}
function drawRoute(from=source,to=model) {
  nodes.forEach((button,i)=>{
    const on = button.dataset.source===from || button.dataset.model===to;
    button.setAttribute('aria-pressed',String(button.dataset.source===source || button.dataset.model===model));
    button.classList.toggle('lit',on);
    lines[i].classList.toggle('lit',on);
    lines[i].classList.toggle('second',!!button.dataset.model);
  });
  const item = examples.find(e=>e.app===from);
  layer.setAttribute('aria-pressed',String(withSkill));
  layer.querySelector('span').textContent = (withSkill?'✓ ':'+ ')+item.skill;
  layer.setAttribute('aria-label','Include '+item.skill+' skill');
  setText('trace-from','Selected in '+names[from]);
  setText('trace-to','Returned to '+names[from]);
  setText('outbound',item.selection);
  setText('inbound',withSkill ? item.result : item[to]);
  setText('trace-label',names[to]+(withSkill?' with the '+item.skill+' skill.':' with the selection alone. Add a skill under the cat to change the instructions.'));
  // Restart the outbound and return highlights together, including on replay.
  for (const animation of wires.getAnimations({subtree:true})) animation.currentTime=0;
}
layer.onclick = ()=>{ withSkill=!withSkill; drawRoute(); };
byId('trace-replay').onclick = ()=>drawRoute();
new ResizeObserver(positionMap).observe(map);
narrow.addEventListener('change',positionMap);
drawRoute();
new IntersectionObserver(([entry])=>map.classList.toggle('playing',entry.isIntersecting)).observe(map);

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
