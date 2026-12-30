'use strict';

// Writing surfaces and optional reads are different things. Choosing a node here
// only illustrates the route. Nothing is connected or authorized by this page.
const surfaces = [
  ['slack','Slack',0], ['whatsapp','WhatsApp',2],
  ['notes','Notes',3], ['messages','Messages',2],
  ['notion','Notion',5], ['teams','Teams',4],
  ['discord','Discord',6], ['docs','Google Docs',5],
  ['vscode','VS Code',6], ['safari','Safari',0]
];
const contextTypes = [
  ['github','GitHub','both','Review an issue or PR. Claude uses the linked title, state and description.'],
  ['slack','Slack','both','Read the specific message or reply you link, without searching other conversations.'],
  ['folder','Project files','both','Use relevant excerpts from a folder you choose.'],
  ['style','Writing style','both','Apply your personal writing guidance. Claude lets you review it first.'],
  ['gmail','Gmail','codex','Find the date a supplier promised in an email.'],
  ['drive','Drive','codex','Look up a figure in a Google Drive report.'],
  ['docs','Google Docs','claude','Fetch a linked document, review its text and check the excerpt to include it.'],
  ['calendar','Google Calendar','codex','Check the time of your next team meeting.'],
  ['icloud','iCloud Calendar','codex','Look up a calendar event before replying.'],
  ['space','ChatGPT Space','codex','Find a project note in the space you approved.']
];
const map = document.querySelector('.map');
const wires = byId('wires');
const layer = byId('layer');
let source = 'slack', model = 'codex', contextKey = 'github', withSkill = false;
function makeNodes(items,group,key) {
  const container = map.querySelector(group);
  for (const [i,[id,label]] of items.entries()) {
    const b = document.createElement('button');
    b.dataset[key] = id;
    b.className = 'tile';
    b.style.setProperty('--n',i);
    b.innerHTML = '<svg aria-hidden="true"><use href="#'+id+'"/></svg>';
    const title = document.createElement('span');
    title.textContent = label;
    b.append(title);
    container.append(b);
  }
}
makeNodes(surfaces,'.sources','source');
makeNodes(contextTypes,'.contexts','context');
const nodes = [...map.querySelectorAll('.nodes button')];
const hub = map.querySelector('.orbit');
function activeNode(b,from,to,key) {
  return b.dataset.source===from || b.dataset.model===to || b.dataset.context===key;
}
function wire() {
  const ns='http://www.w3.org/2000/svg';
  const group=document.createElementNS(ns,'g');
  for (const type of ['track','shine','pulse','return']) {
    const path = document.createElementNS(ns,'path');
    path.classList.add(type);
    path.setAttribute('pathLength','100');
    group.append(path);
  }
  wires.append(group);
  return group;
}
const lines=nodes.map(wire);
function positionMap(to=model) {
  const base = map.getBoundingClientRect();
  const point = el=>{
    const r=el.getBoundingClientRect();
    return [r.left-base.left+r.width/2,r.top-base.top+r.height/2];
  };
  const origin = point(hub);
  const assistant = point(map.querySelector('[data-model="'+to+'"]'));
  nodes.forEach((button,i)=>{
    const p = point(button);
    const [a,b] = button.dataset.source ? [p,origin] : button.dataset.context ? [assistant,p] : [origin,p];
    const [x,y] = a, [u,v] = b, midX=(x+u)/2, midY=(y+v)/2;
    const bend = narrow.matches ? [x,midY,u,midY] : [midX,y,midX,v];
    // Give the mobile spokes a slight curve around the icon.
    const curve = narrow.matches && button.dataset.source
      ? 'Q'+[midX+(v-y)*.12,midY-(u-x)*.12].join(' ')
      : 'C'+bend.join(' ');
    const path = 'M'+a.join(' ')+curve+' '+b.join(' ');
    for (const stroke of lines[i].children) stroke.setAttribute('d',path);
  });
}
function trace(from=source,to=model,key=contextKey) {
  nodes.forEach((b,i)=>{
    const on=activeNode(b,from,to,key);
    b.setAttribute('aria-pressed',String(activeNode(b,source,model,contextKey)));
    b.classList.toggle('lit',on);
    lines[i].classList.toggle('lit',on);
    lines[i].classList.toggle('second',!!b.dataset.model);
    lines[i].classList.toggle('extra',!!b.dataset.context);
  });
  positionMap(to);
  const [,label,index]=surfaces.find(row=>row[0]===from);
  const context=contextTypes.find(row=>row[0]===key);
  const item=examples[index];
  const skill=Object.keys(item.skills)[0];
  layer.setAttribute('aria-pressed',String(withSkill));
  layer.querySelector('span').textContent=(withSkill?'✓ ':'+ ')+skill;
  layer.setAttribute('aria-label','Include '+skill+' skill');
  setText('trace-from','Selected in '+label);
  setText('trace-to','Returned to '+label);
  setText('outbound',item.selection);
  setText('inbound',withSkill ? item.skills[skill] : item[to]);
  setText('trace-label',names[to]+(withSkill?' with the '+skill+' skill':' · Select a skill under the cat to change the reply.'));
  setText('context-note',context
    ? context[1]+' · '+(context[2]==='both'?'Claude and Codex':names[context[2]]+' only')+' — '+context[3]
    : 'Explore an optional source to see how it can help. You choose what to share.');
  for (const animation of wires.getAnimations({subtree:true})) animation.currentTime=0;
}
function routeFor(button) {
  const data=button.dataset;
  let to=data.model || model;
  let key=data.context || contextKey;
  const required=contextTypes.find(c=>c[0]===key)?.[2];
  if (required && required!=='both' && required!==to) {
    if (data.context) to=required;
    else key=null;
  }
  return [data.source || source,to,key];
}
for (const button of nodes) {
  button.onclick = ()=>{
    const [from,to,key]=routeFor(button);
    source=from;
    model=to;
    contextKey=button.dataset.context===contextKey ? null : key;
    trace();
  };
  button.addEventListener('pointerenter',e=>{
    if (e.pointerType==='mouse' && !activeNode(button,source,model,contextKey)) trace(...routeFor(button));
  });
  button.addEventListener('pointerleave',e=>{
    if (e.pointerType==='mouse' && !activeNode(button,source,model,contextKey)) trace();
  });
}
layer.onclick=()=>{withSkill=!withSkill;trace();};
byId('trace-replay').onclick=()=>trace();
new ResizeObserver(()=>positionMap()).observe(map);
narrow.addEventListener('change',()=>positionMap());
new IntersectionObserver(([entry])=>map.classList.toggle('playing',entry.isIntersecting)).observe(map);
trace();
