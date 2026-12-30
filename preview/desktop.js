'use strict';

// Simulated windows, local examples only. The shuffle never touches the real clipboard.
const demos = {
  slack: {
    before:'Hey Maya, here’s the line for Friday. ',
    sample:'Signups went from 240 to 312 this week. What’s the percentage increase? Write one sentence for the team.',
    after:' I’ll add the chart after lunch.',
    rough:'hey team, quick heads up that we’re gonna move the launch to friday because we still need to check the signup flow on mobile. maya can you pls test it before lunch and let us know if anything looks off? thx!',
    polished:'Hi team, we’re moving the launch to Friday so we can check the mobile signup flow. Maya, could you test it before lunch and flag anything that looks off? Thanks!',
    tip:'Change the signup numbers, or try Refine Text on a rough draft.'
  },
  whatsapp: {
    before:'Thanks for last night! ',
    sample:'I covered the $126 dinner bill. How much does each person owe if we add a 20% tip and split it between 4 people?',
    after:' You can pay me when we meet next week.',
    rough:'hi everyone!! i just realized that i left my dark blue jacket at the restaurant last night. if anyone grabbed it by mistake can you pls bring it to practice tomorrow? thx so much',
    polished:'Hi everyone! I left my dark blue jacket at the restaurant last night. If you picked it up by mistake, could you bring it to practice tomorrow? Thanks so much!',
    tip:'Edit the bill, tip or group size. Ask either assistant for each share.'
  },
  notes: {
    before:'Before we leave for the studio\n',
    sample:'Make a checklist: charge the camera batteries, pack the tripod and spare lenses, confirm the address with Leo, call Maya about the new start time',
    after:'',
    rough:'just a reminder that we’re gonna need a bit more time to set up the lights on thursday. pls ask leo if we can get into the studio half an hour early so we’re ready when maya arrives',
    polished:'We’ll need extra time to set up the lights on Thursday. Ask Leo if we can get into the studio 30 minutes early so we’re ready when Maya arrives.',
    tip:'Add an item, then try the checklist skill on the selected list.'
  }
};
const hero = byId('playground'), desk = hero.querySelector('.desktop');
const windows = [...desk.querySelectorAll('.window')];
const switches = [...desk.querySelectorAll('[data-demo]')];
const draft = byId('draft'), mirror = byId('mirror'), picker = byId('picker');
const actions = [...picker.querySelectorAll('[data-run]')];
const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
const hint = text => { byId('hint').textContent = text; };
const drafts = new Map();
let app = 'slack', pending = null, job = null, direct = false;
function resetDraft(key, rough = false) {
  const demo = demos[key];
  const value = rough ? demo.rough : demo.before + demo.sample + demo.after;
  drafts.set(key, {value, start:rough ? 0 : demo.before.length, end:value.length-(rough ? 0 : demo.after.length), undo:null, rough});
}
Object.keys(demos).forEach(key => resetDraft(key));

const story = [
  ['slack','⌘ C','Copy the question from Slack',3200],
  ['codex','⌘ ⇥','Wrong window. That’s the code.',1900],
  ['claude','⌘ ⇥','There’s Claude. Find a new chat.',1650],
  ['claude','⌘ V','Paste the question. Get the answer.',2300],
  ['whatsapp','⌘ ⇥','A message. Who paid for dinner?',2000],
  ['claude','⌘ C','Back to Claude. Copy the answer.',1900],
  ['notes','⌘ ⇥','Where was I writing that reply?',1850],
  ['slack','⌘ ⇥','Found it. Select the question again.',1700],
  ['slack','⌘ V','Six switches for one reply.',0]
];
const original = byId('problem').textContent;
const pointer = desk.querySelector('.pointer');
// The pointer is part of the story, never an input or a system pointer.
function pointAtStep() {
  pointer.hidden = direct || inspecting || reduced.matches || !timer;
  if (pointer.hidden) return;
  const key = story[index][0];
  const stage = desk.querySelector('.stage').getBoundingClientRect();
  const dock = desk.querySelector('[data-demo="'+key+'"]').getBoundingClientRect();
  const narrow = stage.width < 720;
  let x = dock.left + dock.width*.6 - stage.left;
  let y = dock.top + dock.height*.4 - stage.top;
  let note = '';
  if (index === 0 || index === 7) {
    x = stage.width/2 + (narrow ? 26 : 109);
    y = stage.height/2 + (narrow ? 86 : 100);
    note = index === 0 ? 'Copied' : 'Select';
  } else if (index === 3 || index === 5) {
    x = stage.width/2 + (narrow ? -18 : 48);
    y = stage.height/2 + (index === 3 ? -55 : 52);
    note = index === 3 ? 'Pasted' : 'Copied';
  }
  pointer.style.transform = 'translate('+x+'px,'+y+'px)';
  pointer.querySelector('span').textContent = note;
}
let index = 0, timer = null, inspecting = false;
const paneFor = id => windows.find(w => w.dataset.id === id);
function foreground(id) {
  // Swap a window into the centre while keeping the other four in their slots.
  const current = windows.find(w => w.dataset.slot === 'center');
  const target = paneFor(id);
  current.dataset.slot = target.dataset.slot;
  target.dataset.slot = 'center';
  for (const win of windows) {
    win.classList.toggle('front',win === target);
    win.querySelector('.raise').hidden = win === target;
    win.querySelector('.pane').inert = win !== target;
  }
  switches.forEach(b => b.setAttribute('aria-pressed',String(b.dataset.demo === id)));
  desk.dataset.app = id;
}
function playback(playing) {
  clearTimeout(timer);
  timer = null;
  const done = index === story.length-1 && !inspecting;
  const toggle = byId('playback');
  toggle.setAttribute('aria-label',playing ? 'Pause shuffle' : done ? 'Replay shuffle' : 'Play shuffle');
  toggle.querySelector('use').setAttribute('href',playing ? '#pause' : done ? '#restore' : '#play');
  hero.classList.toggle('paused',!playing && !direct && !done);
  byId('next').disabled = done;
  if (playing) timer = setTimeout(()=>step(index+1),story[index][3]);
  pointAtStep();
}
const initialSlots = windows.map(w=>w.dataset.slot);
function restoreSlots() {
  windows.forEach((w,i)=>w.dataset.slot = initialSlots[i]);
}
function step(i, play = true) {
  index = i;
  inspecting = false;
  const [id,keys,caption,ms] = story[i];
  if (!i || !ms) restoreSlots();
  foreground(id);
  byId('key').textContent = keys;
  byId('beat').textContent = caption;
  byId('blank').hidden = i >= 3;
  byId('reply').hidden = i < 3;
  byId('answer-line').classList.toggle('selected',i >= 5);
  byId('snippet').textContent = ms ? demos.slack.sample : answer(demos.slack.sample);
  byId('snippet').classList.toggle('done',!ms);
  hero.classList.toggle('complete',!ms);
  byId('problem').textContent = ms ? original : 'Six switches to answer Maya. Try the same question without leaving Slack.';
  desk.classList.toggle('ping',i === 3);
  if (play && !reduced.matches) byId('caption').animate([{opacity:0,transform:'translateY(6px)'},{opacity:1,transform:'none'}],{duration:280});
  playback(play && ms > 0);
}
byId('next').onclick = () => step(Math.min(index+1,story.length-1),false);
byId('playback').onclick = () => {
  if (timer) playback(false);
  else step(index === story.length-1 ? 0 : index);
};
function chooseWindow(id) {
  if (direct) {
    if (demos[id]) showApp(id);
    return;
  }
  inspecting = true;
  foreground(id);
  playback(false);
  byId('key').textContent = 'Ⅱ';
  byId('beat').textContent = 'Pick another window or try PromptCast';
}
switches.forEach(b=>b.onclick = ()=>chooseWindow(b.dataset.demo));
windows.forEach((win,i)=>{
  const raise = document.createElement('button');
  raise.className = 'raise';
  raise.tabIndex = -1; // The dock provides the keyboard controls.
  raise.setAttribute('aria-label','Switch to '+win.querySelector('.titlebar').textContent);
  raise.onclick = ()=>chooseWindow(win.dataset.id);
  win.append(raise);
  win.style.setProperty('--phase',(-i*1.85)+'s');
});
hero.addEventListener('pointermove',e=>{
  if (reduced.matches || e.pointerType !== 'mouse' || hero.classList.contains('paused')) return;
  const bounds = hero.getBoundingClientRect();
  desk.style.setProperty('--dx', ((e.clientX/bounds.width-.5)*26)+'px');
  desk.style.setProperty('--dy', (((e.clientY-bounds.top)/bounds.height-.5)*19)+'px');
});
reduced.addEventListener('change',()=>{ if (reduced.matches && !direct) playback(false); });
document.addEventListener('visibilitychange',()=>{ if (document.hidden && timer) playback(false); });

function mode(inPlace) {
  direct = inPlace;
  hero.classList.toggle('direct',direct);
  hero.classList.remove('complete');
  desk.classList.remove('ping');
  byId('ending').textContent = direct ? 'One window.' : 'Five windows.';
  byId('try').hidden = byId('transport').hidden = direct;
  byId('replay').hidden = byId('editor').hidden = byId('hint').hidden = !direct;
  switches.forEach(b => b.hidden = direct && !demos[b.dataset.demo]);
  restoreSlots();
}
function tryDemo(chosen, pick = true) {
  mode(true);
  playback(false);
  byId('problem').textContent = 'Select text right where you’re writing. Ask Claude or Codex, or run one of your skills.';
  showApp(chosen);
  if (pick) openPicker();
  else draft.focus({preventScroll:true});
  if (desk.getBoundingClientRect().bottom > innerHeight) desk.scrollIntoView({block:'nearest',behavior:reduced.matches?'instant':'smooth'});
}
byId('try').onclick = () => tryDemo(inspecting && demos[desk.dataset.app] ? desk.dataset.app : 'slack');
for (const key of Object.keys(demos)) {
  const target = paneFor(key).querySelector(key === 'notes' ? '.thread' : '.snapshot');
  const start = document.createElement('button');
  start.className = 'start-edit';
  start.setAttribute('aria-label','Edit the '+paneFor(key).querySelector('.titlebar').textContent+' example');
  start.onclick = () => tryDemo(key,false);
  target.append(start);
}
byId('replay').onclick = () => {
  if (pending) cancelRun();
  Object.assign(drafts.get(app),snapshot());
  desk.querySelector('.stage').append(byId('editor'));
  mode(false);
  step(0,true);
  byId('playback').focus({preventScroll:true});
};

function showApp(key) {
  if (pending) cancelRun();
  if (byId('editor').closest('.pane')) Object.assign(drafts.get(app),snapshot());
  app = key;
  foreground(app);
  paneFor(app).querySelector('.pane').append(byId('editor'));
  loadDraft();
}
function loadDraft() {
  const state = drafts.get(app);
  restore(state);
  desk.classList.toggle('answered',!!state.undo);
  byId('alternate').textContent = state.rough ? 'Question' : 'Rough draft';
  hint(state.rough ? 'Open PromptCast and try the Refine Text skill.' : demos[app].tip);
}
byId('reset').onclick = () => { resetDraft(app); loadDraft(); };
byId('alternate').onclick = () => {
  const previous = drafts.get(app);
  previous[previous.rough ? 'writing' : 'question'] = {...snapshot(),undo:previous.undo};
  const rough = !previous.rough;
  resetDraft(app,rough);
  Object.assign(drafts.get(app),{writing:previous.writing,question:previous.question},rough ? previous.writing : previous.question);
  loadDraft();
  openPicker();
  if (rough) picker.querySelector('[data-run="refine"]').focus({preventScroll:true});
};
function syncMirror() {
  const start = draft.selectionStart, end = draft.selectionEnd;
  const text = draft.value;
  const selected = document.createElement('mark');
  selected.textContent = text.slice(start, end);
  mirror.replaceChildren(text.slice(0,start), selected, text.slice(end), '\n');
  mirror.scrollTop = draft.scrollTop;
  for (const b of desk.querySelectorAll('.controls button:not(#invoke)')) b.disabled = !!job;
  byId('invoke').disabled = !text.trim() || !!job;
  byId('undo').hidden = !drafts.get(app).undo || !!job;
  byId('edit').hidden = !byId('undo').hidden || !!job;
}
function snapshot() {
  return {value:draft.value, start:draft.selectionStart, end:draft.selectionEnd, scroll:draft.scrollTop};
}
function restore(state) {
  draft.value = state.value;
  draft.setSelectionRange(state.start,state.end);
  draft.scrollTop = state.scroll || 0;
  syncMirror();
}
byId('undo').onclick = () => {
  const state = drafts.get(app);
  if (!state.undo) return;
  restore(state.undo);
  state.undo = null;
  desk.classList.remove('answered');
  syncMirror();
  hint('Previous draft restored');
};
byId('edit').onclick = () => {
  draft.focus();
  const num = draft.value.match(/\d+(?:\.\d+)?/);
  if (num) draft.setSelectionRange(num.index,num.index+num[0].length);
  else draft.setSelectionRange(draft.value.length,draft.value.length);
};
draft.addEventListener('input', () => {
  drafts.get(app).undo = null;
  desk.classList.remove('answered');
  syncMirror();
  hint(draft.value.trim() ? 'Highlight a phrase, or run on the whole draft' : 'Try “What’s 18 × 7?” or paste a rough list');
});
for (const event of ['select','scroll','blur','keyup','pointerup']) draft.addEventListener(event,syncMirror);

const fmt = n => n.toLocaleString('en-US',{maximumFractionDigits:2});
const money = n => n.toLocaleString('en-US',{minimumFractionDigits:2,maximumFractionDigits:2});
function checklist(text) {
  const parts = text.replace(/^(?:make|write|create|turn (?:this|these) into) (?:me )?(?:a )?(?:to.do list|checklist|list)\s*:?\s*/i,'')
    .split(/[,;\n]+/).map(s => s.trim().replace(/^[-•☐]\s*/, '')).filter(Boolean);
  if (!parts.length) return null;
  return parts.map(s => '☐ ' + s[0].toUpperCase() + s.slice(1)).join('\n');
}
function refine(text) {
  const demo = demos[app];
  if (text === demo.rough) return demo.polished;
  if (text === demos.slack.sample) return 'Signups rose from 240 to 312 this week. Can you summarize the percentage increase in one sentence for the team?';
  if (text === demos.whatsapp.sample) return 'I paid $126 for dinner. How much does each of us owe if we add a 20% tip and split the bill four ways?';
  if (text === demos.notes.sample) return 'Before the shoot, charge the camera batteries, pack the tripod and spare lenses, confirm the address with Leo and call Maya about the new start time.';
  return text.replace(/\bgonna\b/gi,'going to').replace(/\bjust wanted to let you know that +/gi,'')
    .replace(/\b(friday|thursday|maya|leo)\b/gi,w=>w[0].toUpperCase()+w.slice(1))
    .replace(/[^\S\n]+/g,' ').replace(/ +([,.!?])/g,'$1')
    .replace(/\bpls\b/gi,'please').replace(/\bthx\b/gi,'thanks').replace(/\bi\b/g,'I')
    .replace(/(^|[.!?]\s+|\n)([a-z])/g, (_,start,char)=>start+char.toUpperCase())
    .replace(/([a-z0-9])$/i,'$1.');
}
// Small, explicit operations keep the example editable without a provider or API key.
function answer(text) {
  if (/checklist|to.do list/i.test(text) || (app === 'notes' && /[,;\n]/.test(text))) return checklist(text);
  const q = text.toLowerCase().replace(/(\d),(?=\d{3}\b)/g,'$1');
  const nums = (q.match(/\d+(?:\.\d+)?/g) || []).map(Number);
  if (nums.some(n => !Number.isFinite(n) || n > 1e10)) return null;
  if (/split|tip|people|ways/.test(q)) {
    if (/[-−]\s*[$£€]?\s*\d/.test(q)) return null;
    const people = q.match(/\b(\d+)\s*(?:people|ways|persons|friends)\b/) || q.match(/(?:between|among|split by)\s+(\d+)\b/);
    const tip = q.match(/([\d.]+)\s*%/);
    const amount = q.match(/([$£€])\s*(\d+(?:\.\d+)?)/);
    if (!people || +people[1] < 1 || !nums.length || nums.length !== (tip ? 3 : 2)) return null;
    const bill = amount ? +amount[2] : nums[0];
    const total = bill*(1+(tip ? Number(tip[1])/100 : 0));
    if (!Number.isFinite(total)) return null;
    return (amount?.[1] || '$')+money(total/+people[1])+' each'+(tip ? ', including the '+tip[1]+'% tip.' : '.');
  }
  if (nums.length !== 2) return null;
  const [a,b] = nums;
  if (/increase|decrease|growth|change|grow|grew|how much more|how much less|%.*from/.test(q)) {
    if (/[-−]\s*\d/.test(q)) return null;
    if (a === 0) return null;
    if (a !== b && /signups/.test(q)) return 'Weekly signups '+(b>a?'rose ':'fell ')+fmt(Math.abs(b-a)*100/a)+'%, from '+fmt(a)+' to '+fmt(b)+'.';
    if (a === b) return 'No change (0%).';
    return 'That’s a '+fmt(Math.abs(b-a)*100/a)+'% '+(b > a ? 'increase' : 'decrease')+', from '+fmt(a)+' to '+fmt(b)+'.';
  }
  if (/\d\s*%\s+of\b/.test(q)) return fmt(a*b/100);
  const expr = q.match(/^(?:(?:what is|what’s|what's|calculate)\s+)?\d+(?:\.\d+)?\s*(plus|minus|times|divided by|[+×x*/÷-])\s*\d+(?:\.\d+)?\??$/);
  if (!expr) return null;
  const op = expr[1];
  if (['+', 'plus'].includes(op)) return fmt(a+b);
  if (['-', 'minus'].includes(op)) return fmt(a-b);
  if (['*','×','x','times'].includes(op)) return fmt(a*b);
  return b ? fmt(a/b) : null;
}

function openPicker() {
  if (!direct) return;
  if (pending || !draft.value.trim()) {
    if (!pending) { draft.focus(); hint('Type a draft first, or reset the example.'); }
    return;
  }
  if (!draft.value.slice(draft.selectionStart,draft.selectionEnd).trim()) draft.setSelectionRange(0,draft.value.length);
  pending = snapshot();
  draft.readOnly = true;
  syncMirror();
  desk.classList.add('focused');
  picker.hidden = false;
  byId('invoke').setAttribute('aria-expanded','true');
  actions[0].focus({preventScroll:true});
  hint('Choose an action for the highlighted text. Press Esc to edit.');
}
function finish() {
  clearTimeout(job);
  job = null;
  pending = null;
  draft.readOnly = false;
  picker.hidden = true;
  byId('invoke').setAttribute('aria-expanded','false');
  byId('progress').hidden = true;
  desk.classList.remove('focused');
  syncMirror();
}
function cancelRun() {
  if (!pending) return;
  const prev = pending;
  finish();
  restore(prev);
  byId('invoke').focus({preventScroll:true});
  hint('Cancelled. Your draft is unchanged.');
}
function run(action) {
  if (!pending || job) return;
  const prev = pending;
  const part = prev.value.slice(prev.start,prev.end);
  const text = part.trim();
  const result = action === 'list' ? checklist(text) : action === 'refine' ? refine(text) : answer(text);
  if (result == null) {
    hint('This local demo handles math, bill splits and lists. Try a skill for other text.');
    return;
  }
  picker.hidden = true;
  byId('invoke').setAttribute('aria-expanded','false');
  byId('progress').hidden = false;
  byId('stop').focus({preventScroll:true});
  const name = {ask:'Codex',claude:'Claude',refine:'Refine Text',list:'Make a checklist'}[action];
  byId('writing').textContent = name+' · Writing…';
  hint('Working on your selection…');
  const insert = part.replace(text,()=>result);
  job = setTimeout(() => {
    if (prev !== pending || draft.value !== prev.value) { cancelRun(); return; }
    drafts.get(app).undo = prev;
    finish();
    draft.setRangeText(insert,prev.start,prev.end,'select');
    // Keep a replacement near the end of a long draft in view.
    draft.scrollTop = 0;
    syncMirror();
    const marked = mirror.querySelector('mark');
    if (marked) draft.scrollTop = Math.max(0,marked.offsetTop-24);
    desk.classList.add('answered');
    syncMirror();
    byId('undo').focus({preventScroll:true});
    hint(name+' demo · Replaced in place. Edit the result, undo or try another app.');
  },reduced.matches ? 120 : 1150);
  syncMirror();
}
actions.forEach(b => b.onclick = () => run(b.dataset.run));
byId('invoke').onclick = () => pending ? cancelRun() : openPicker();
byId('cancel').onclick = byId('stop').onclick = cancelRun;
document.addEventListener('pointerdown',event=>{
  if (pending && !job && !picker.contains(event.target) && !byId('invoke').contains(event.target)) cancelRun();
});
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && pending) { e.preventDefault(); cancelRun(); return; }
  if (e.ctrlKey && e.altKey && e.code === 'Space' && !e.repeat && !steps.open &&
      (hero.contains(e.target) || document.activeElement === document.body && desk.getBoundingClientRect().bottom > 0)) {
    e.preventDefault();
    if (direct) openPicker();
    else byId('try').click();
  }
  if (!picker.hidden && e.key === 'Tab' && ((e.shiftKey && e.target === byId('cancel')) || (!e.shiftKey && e.target === actions.at(-1)))) {
    cancelRun();
    return;
  }
  if (!picker.hidden && ['ArrowDown','ArrowUp'].includes(e.key)) {
    e.preventDefault();
    const index = actions.indexOf(document.activeElement);
    actions[(index + (e.key === 'ArrowDown' ? 1 : -1) + actions.length) % actions.length].focus();
  }
});

byId('pasted').textContent = demos.slack.sample;
byId('answer-line').textContent = answer(demos.slack.sample);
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
  fill([[0,'#0f1535'],[.24,'#202f6f'],[.42,'#495acc'],[.54,'#a082d5'],[.65,'#fc998c'],[.735,'#ffcb98'],[1,'#181d4d']]);
  for (let i=0;i<w/2;i++) {
    ctx.globalAlpha = rand()*.65;
    ctx.fillStyle = '#fffbf0';
    ctx.beginPath();
    ctx.arc(rand()*w,rand()*h*.52,rand()**4*1.05+.22,0,2*Math.PI);
    ctx.fill();
  }
  ctx.globalAlpha=1;
  if (w>950) {
    const moon = new Path2D();
    moon.arc(0,0,20,0,Math.PI*2);
    ctx.save();
    ctx.translate(w*.915,h*.213);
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
new ResizeObserver(()=>{ paintSky(); pointAtStep(); }).observe(hero);
