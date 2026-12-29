(() => {
'use strict';
if(globalThis.OrbitSync){globalThis.OrbitSync.boot(true);return}if(!globalThis.OrbitCore)return;
const {learnCourses,noHomework,termKey,annualGrid,gradeHistory,collect,records,feed,inspect,course,calendarDate,dateLabel,lessonRows,tasks,results,moscowMidnight,iso,low,clean}=globalThis.OrbitCore;
const send=(command,data)=>window.webkit.messageHandlers.orbit.postMessage({command,payload:data===undefined?'':JSON.stringify(data)});
const route=options=>send('route',options.state||null);
const validURL=u=>['https://www.gosuslugi.ru','https://gosuslugi.ru'].includes(u.origin)&&u.pathname.startsWith('/school/');
const safe=()=>validURL(location)&&!location.username&&!location.password&&document.body&&!document.querySelector('input[type=password],input[autocomplete=one-time-code],input[autocomplete=current-password],form[action*="login"]');
const forbidden='[hidden],[aria-hidden=true],[inert],form,input,textarea,select,[contenteditable],iframe,script,style,svg,noscript,[data-orbit-panel]';
let state=null,timer=null,working=false,last='',since=0,stopped=false,away=false;
function present(el){
  if(!el||el.closest(forbidden))return false;
  if(el.getClientRects().length===0&&getComputedStyle(el).display!=='contents')return false;
  const css=getComputedStyle(el);
  return css.display!=='none'&&css.visibility==='visible'&&css.opacity!=='0';
}
function content(){
  const nodes=[],scan=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);
  let t;
  while((t=scan.nextNode())&&nodes.length<9000){
    const s=clean(t.nodeValue);
    if(!s||s.length>1500||!present(t.parentElement))continue;
    nodes.push({text:s,el:t.parentElement});
  }
  return nodes;
}
function controlOK(el){
  if(!present(el)||el.closest('form,[disabled],[aria-disabled=true],[download],[role=checkbox],[role=switch],label'))return false;
  const a=el.closest('a');
  if(a){
    if(a.target&&a.target!=='_self')return false;
    const href=a.getAttribute('href')||'';
    try{
      const u=new URL(href,location.href);
      if(u.origin!==location.origin||!validURL(u)||u.username||u.password||/logout|delete|submit|\/auth\//i.test(u.pathname))return false;
    }catch{return false}
  }
  const control=el.closest('button,[role=button],a');
  const words=clean(control?.innerText)+' '+(control?.getAttribute('aria-label')||'');
  return !/новое событие|добавить|удалить|выполнить|отправить|отметить|сохранить|поделиться|войти|выйти|оплатить|скачать|отписаться/i.test(words);
}
function pick(nodes,text){
  const needle=low(text);
  const found=nodes.filter(n=>low(n.text)===needle&&controlOK(n.el));
  return found.find(n=>n.el.closest('nav,footer,[role=navigation]'))?.el||
    found.find(n=>n.el.closest('button,a,[role=button],[role=tab]'))?.el||found.at(-1)?.el;
}
// Only use a finished school tab. A real feed navigation refreshes the data
// without rebuilding the portal's page and its in-memory login state.
function returnToFeed(){
  if(!stopped||state||away||!safe()||document.hidden||/^\/school\/feed\/?$/.test(location.pathname))return false;
  const nodes=content(),label=pick(nodes,'Лента');
  const nav=label?.closest('nav,footer,[role=navigation],[role=tablist]');
  if(!nav||!['Расписание','Задания','Оценки'].every(t=>nodes.some(n=>n.text===t&&nav.contains(n.el))))return false;
  const control=label.closest('a,button,[role=tab],[role=button]')||label;
  if(!controlOK(control)||clean(control.innerText)!=='Лента')return false;
  if(control.matches('a')&&!/^\/school\/feed\/?$/.test(new URL(control.href,location.href).pathname))return false;
  control.click();
  return true;
}
function emphasis(el){
  if(el.matches('[aria-selected=true],[aria-pressed=true],[aria-current=true],[data-selected=true]')||
     /(^|[ _-])(selected|active|checked)([ _-]|$)/i.test(el.className||''))return 3;
  const style=getComputedStyle(el);
  const c=(style.backgroundColor||'').match(/[\d.]+/g);
  if(c && (c[3]==null||Number(c[3])>=0.6) && +c[2]>145&&+c[2]-c[0]>45)return 2;
  if(/gradient/.test(style.backgroundImage||''))return 1;
  return 0;
}
function dayRank(el){
  const basic=emphasis(el);
  if(basic>=3)return 8;
  const css=getComputedStyle(el);
  // On the diary the selected chip is a blue gradient, often on a
  // pseudo-element. Several unselected chips may also have gradients.
  const text=(css.color||'').match(/[\d.]+/g);
  let score=text&&text.length>=3&&text.slice(0,3).every(x=>Number(x)>225)?3:0;
  if(basic===2)score+=4;
  if(basic===1)score++;
  const images=[css.backgroundImage];
  if(typeof el.tagName==='string'){
    images.push(getComputedStyle(el,'::before').backgroundImage,getComputedStyle(el,'::after').backgroundImage);
  }
  if(images.some(img=>[...(img||'').matchAll(/rgba?\((\d+),\s*(\d+),\s*(\d+)/g)]
      .some(m=>+m[3]>155&&+m[3]-m[1]>70)))score+=3;
  return score;
}
function chipMap(nodes,kind,timetable=false){
  const now=Date.now();
  const label=text=>timetable?text.replace(/^⚡️?\s*/u,''):text;
  const map=new Map(),ranks=new Map();
  function rankOf(el){
    if(!ranks.has(el))ranks.set(el,dayRank(el));
    return ranks.get(el);
  }
  for(const n of nodes){
    if(kind==='days'?!/^\d{1,2}(?:\s*(пн|вт|ср|чт|пт|сб|вс)(?:\s*сегодня)?)?$/i.test(label(n.text)):!/^([1-4](?:\s*ч.*)?|год)$/i.test(n.text))continue;
    let el=n.el;
    for(let i=0;i<7&&el&&el!==document.body;i++,el=el.parentElement){
      const text=clean(el.innerText);
      if(text.length>38)break;
      const key=kind==='days'?calendarDate(label(text),now,timetable):/^[1-4]$/.test(text)?null:termKey(text);
      if(!key||!controlOK(el))continue;
      const target=el.closest('button,[role=button],[role=tab]')||el;
      const clickable=controlOK(target)&&target!==document.body&&clean(target.innerText).length<=38?target:el;
      const rank=Math.max(rankOf(n.el),rankOf(el),rankOf(clickable));
      const old=map.get(key);
      if(!old||old.rank<rank)map.set(key,{el:clickable,rank});
    }
  }
  return map;
}
function selection(map){
  const level=Math.max(0,...Array.from(map.values(),x=>x.rank));
  const options=[...map].filter(([,v])=>v.rank===level);
  return level>0&&options.length===1?options[0][0]:null;
}
function banner(text,finished=false){
  if(!finished)send('progress',text).catch(()=>{});
}
function newState(){
  return {until:Date.now()+300000,phase:'start',queue:[],done:[],wanted:null,entered:Date.now(),steps:0,
          report:{subjects:0,days:0,tasks:0,results:0,skipped:0,stopped:false}};
}
async function finish(cancel=false,problem=''){
  if(!state)return;
  apiController?.abort();stopped=true;clearTimeout(timer);
  const r={...state.report,stopped:cancel};
  if(state.requested){
    const checked=new Set([...(r.taskDates||[]),...(r.noTasks||[])]);
    r.taskDates=[...checked].sort();
    r.missedDates=state.requested.filter(k=>!checked.has(k));
    if(r.missedDates.length&&!cancel){
      r.calendarHelp=true;
      r.taskIssue??='skipped';
    }else if(!r.missedDates.length){delete r.taskIssue;r.calendarHelp=false}
  }
  state=null;reading=null;
  try{await send('report',r)}catch{}

}
function publish(){
  if(state?.quiet&&!stopped&&!away&&safe()&&!document.hidden)send('refresh').catch(()=>{});
}
function pause(ms=state?.quiet?185:450){
  clearTimeout(timer);
  if(state&&!away&&!stopped)timer=setTimeout(tick,ms);
}
// Isolate date controls from ordinary document text. Never read or focus
// form inputs, submit forms, or pass arbitrary controls through controlOK.
const verifiedCalendarCells=new WeakSet();
function dateOnly(el){
  if(!el?.isConnected||el.closest('a,nav,footer,input,select,textarea,iframe,[hidden],[inert],[disabled],[aria-disabled=true],[contenteditable],label,[role=checkbox],[role=switch],[download]'))return false;
  const button=el.closest('button');
  if(button?.closest('form')&&button.getAttribute('type')?.toLowerCase()!=='button')return false;
  if(button?.type==='reset'||el.querySelector?.('input,textarea,select,a,iframe,form'))return false;
  const css=getComputedStyle(el);
  return css.display!=='none'&&css.visibility!=='hidden'&&css.opacity!=='0'&&el.getClientRects().length>0;
}
function trustedDay(el){
  return !!el&&verifiedCalendarCells.has(el)&&dateOnly(el);
}
function calendarDigits(){
  const roots=[document],out=[];
  for(const root of roots){
    for(const host of root.querySelectorAll?.('*')||[]){
      if(host.shadowRoot&&roots.length<32&&!host.closest('nav,footer,iframe,[hidden],input,textarea,select'))roots.push(host.shadowRoot);
    }
    const cells=root.querySelectorAll?.('button,td,span,div,li,time,[role=gridcell],[role=button],[data-date],[datetime],[aria-label]')||[];
    for(const el of cells){
      if(el.childElementCount>3)continue;
      let txt=clean(el.textContent);
      if(!dayNumber.test(txt)){
        const key=['data-date','datetime','aria-label','title'].map(k=>el.getAttribute?.(k)||'')
           .map(t=>t.match(/^20\d\d-\d\d-\d\d/)?.[0]||dateLabel(t)).find(Boolean);
        if(!key)continue;
        txt=key.slice(-2);
      }
      if(dateOnly(el))out.push({el,text:txt});
    }
  }
  return out;
}
// The visible picker may be a separate overlay. Use its own bounds and
// verify the actual labels at the centres of the seven columns before tapping.
function panelCalendar(key,map){
  if(!document.elementFromPoint||!key)return null;
  const width=globalThis.innerWidth||440;
  const boxes=[...map.values()].map(v=>v.el.getBoundingClientRect()).filter(r=>r.right>0&&r.left<width);
  if(!boxes.length)return null;
  const bottom=boxes[0].top+boxes[0].height;
  const dt=new Date(key+'T00:00:00Z'),year=dt.getUTCFullYear(),month=dt.getUTCMonth();
  const start=(new Date(Date.UTC(year,month,1)).getUTCDay()+6)%7;
  const count=new Date(Date.UTC(year,month+1,0)).getUTCDate();
  const rows=Math.ceil((start+count)/7);
  function under(x,y){
    let el=document.elementFromPoint(x,y);
    for(let i=0;i<5;i++){
      const child=el?.shadowRoot?.elementFromPoint?.(x,y);
      if(!child||child===el)break;
      el=child;
    }
    return el;
  }
  for(let box=under(Math.min(135,width*.33),bottom+100);box&&box!==document.body;box=box.parentElement||box.getRootNode?.().host){
    const r=box.getBoundingClientRect();
    if(r.width<230||r.width>360||r.height<208||r.height>380||Math.abs(r.top-bottom)>45)continue;
    const label=low(box.innerText||box.textContent);
    if(!label.includes(monthNames[month])||!label.includes(String(year)))continue;
    const cells=[],verifiedDays=new Map(),dx=r.width/8,dy=r.width*32/280;
    for(let n=1;n<=count;n++){
      const k=start+n-1;
      const x=r.left+dx*(1+k%7),y=r.top+r.height-dy*(rows-Math.floor(k/7));
      const hit=under(x,y);
      if(!hit||!box.contains(hit))continue;
      let el=hit;
      while(el&&el!==box&&Number(clean(el.innerText||el.textContent))!==n)el=el.parentElement;
      if(!el||el===box||!dateOnly(el))continue;
      const id=key.slice(0,8)+String(n).padStart(2,'0');
      const parent=el.closest('button,td,[role=gridcell],[role=button]')||el;
      if(/outside|other.?month|adjacent.?month/i.test(descriptor(parent)))continue;
      const dates=[el,parent].flatMap(a=>['data-date','datetime','aria-label','title'].map(k=>a.getAttribute(k)||''))
        .map(t=>t.match(/^20\d\d-\d\d-\d\d/)?.[0]||dateLabel(t)).filter(Boolean);
      if(dates.some(t=>t!==id))continue;
      cells.push({el,text:String(n)});verifiedDays.set(id,el);
    }
    if(cells.length<21||!verifiedDays.has(key)||![1,2,-1,-7,7].some(i=>verifiedDays.has(shift(key,i))))continue;
    for(const el of verifiedDays.values())verifiedCalendarCells.add(el);
    return {root:box,year,month,heading:box,cells,verifiedDays};
  }
  return null;
}
function retryCalendar(el){
  if(!el?.isConnected||!controlOK(el)||!el.dispatchEvent||typeof MouseEvent!=='function')return;
  const r=el.getBoundingClientRect(),clientX=r.left+r.width/2,clientY=r.top+r.height/2;
  const hit=document.elementFromPoint?.(clientX,clientY);
  if(hit&&!el.contains(hit))return;
  const target=hit&&hit.closest?.('svg')?hit:el;
  const init={clientX,clientY,bubbles:true,composed:true,cancelable:true,button:0,view:window};
  for(const type of ['pointerdown','mousedown','pointerup','mouseup','click']){
    if(!state||!safe()||!el.isConnected||document.hidden)break;
    if(type==='click'&&calendarDigits().length>=20)break;
    if(type.startsWith('pointer')){
      if(typeof PointerEvent==='function')target.dispatchEvent(new PointerEvent(type,{...init,pointerType:'touch',pointerId:1,isPrimary:true}));
    }else target.dispatchEvent(new MouseEvent(type,init));
  }
}
function tapDate(leaf,key,attempt){
  // Only dispatch inside the previously verified day. Never click an
  // overlay or whatever happens to be at a fixed screen coordinate.
  const day=Number(key.slice(-2));
  const usable=e=>e?.isConnected&&(trustedDay(e)||controlOK(e))&&!e.closest('a,nav,footer')&&
    (+clean(e.innerText||e.textContent)===day||['data-date','datetime','aria-label','title'].some(k=>{
      const t=e.getAttribute?.(k)||'';
      return t.slice(0,10)===key||dateLabel(t)===key;
    }));
  if(!usable(leaf))return;
  const outer=leaf.closest('button,[role=button],[role=gridcell],td');
  const cell=usable(outer)?outer:leaf;
  const r=cell.getBoundingClientRect(),x=r.left+r.width/2,y=r.top+r.height/2;
  const hit=document.elementFromPoint?.(x,y);
  let el=leaf;
  if(attempt>1)el=hit&&cell.contains(hit)&&usable(hit)?hit:cell;
  if(!el.dispatchEvent||typeof MouseEvent!=='function'){el.click();return}
  const options={view:window,clientX:x,clientY:y,bubbles:true,cancelable:true,composed:true,button:0,detail:1};
  const valid=()=>state&&!stopped&&!away&&safe()&&!document.hidden&&usable(el);
  if(attempt>1&&typeof Touch==='function'&&typeof TouchEvent==='function'){
    try{
      const t=new Touch({identifier:1,target:el,clientX:x,clientY:y});
      for(const type of ['touchstart','touchend']){
        if(!valid())return;
        const touches=type==='touchstart'?[t]:[];
        el.dispatchEvent(new TouchEvent(type,{...options,touches,targetTouches:touches,changedTouches:[t]}));
      }
    }catch{} // Touch constructors are optional in WebKit.
  }
  for(const type of ['pointerdown','mousedown','pointerup','mouseup','click']){
    if(!valid())return;
    const init={...options,buttons:type.endsWith('down')?1:0};
    if(type.startsWith('pointer')){
      if(typeof PointerEvent==='function')el.dispatchEvent(new PointerEvent(type,{...init,pointerId:1,isPrimary:true,pointerType:'touch'}));
    }else if(type==='click'&&attempt>1&&typeof el.click==='function'&&el.tagName==='BUTTON')el.click();
    else el.dispatchEvent(new MouseEvent(type,init));
  }
}

async function go(phase,el=null,tap=0){
  if(!state||stopped||away)return;
  if(document.hidden||!safe()){await finish(true);return}
  if(phase==='toResults'&&state.apiAnnual)return await finish();
  if(phase==='schedule'||phase==='tasks'){
    state.section=phase;
    if(phase==='tasks'&&!state.requested){
      const span=homeworkDates(state.nextMonday);
      state.requested=state.fileDay?[state.fileDay]:state.onlyDates?.length?span.filter(k=>state.onlyDates.includes(k)):
        state.nextOnly?span.filter(k=>k>=state.nextMonday):span;
      state.rechecked=[];
    }
    state.altDate=null;state.wanted=null;state.gridStep=null;state.attempts=0;state.triedDay=false;
    state.queue=[];
  }
  if(phase!==state.phase&&['grades','schedule','tasks','toResults'].includes(phase))publish();
  state.phase=phase;state.entered=Date.now();state.steps++;last='';since=0;
  if(state.steps>135){await finish(true,'Лимит переходов.');return}
  if(!(await route({state}))?.ok)throw Error('storage');
  if(stopped||away||!state){if(stopped)await route({reset:true});return}
  if(el&&safe()&&!document.hidden&&el.isConnected&&(controlOK(el)||(tap&&trustedDay(el)))){
    if(tap)tapDate(el,state.altDate||state.wanted,tap);
    else el.click();
  }
  if(!state||away||stopped)return;
  // Wait for a stable view after each transition. Give date changes time
  // to replace the previous lesson list even when the header updates first.
  if(state.quiet)pause(el?(['date','term'].includes(phase)?600:315):165);
  else pause(el?1200:350);
}
function failed(){state.report.skipped++}
async function savePages(pages){
  if(!pages.length){failed();return}
  for(const page of pages.slice(0,20)){
    if(!state||away||stopped)return;
    if(!safe()||document.hidden){await finish(true);return}
    const reply=await send('page',page);
    if(!state)return;
    if(!reply?.ok){
      if(reply?.shorter){
        if(page.kind==='tasks')state.report.taskIssue??='shorter';
        failed();continue;
      }
      throw Error('storage');
    }
    if(page.kind==='lessons'){
      learnCourses(page.rows.map(r=>r.title));
      state.report.planDates=state.report.planDates||[];
      state.report.planDates.push(page.key);
      if(++state.report.days===1||state.weekOnly)publish();
    }
    if(page.kind==='results')state.report.results+=page.rows.length;
    if(page.kind==='tasks'){
      if(page.confirmedEmpty)(state.report.noTasks??=[]).push(page.key);
      state.report.tasks+=page.rows.length;
      (state.report.taskDates??=[]).push(page.key);
      if(state.report.taskDates.length===1)publish();
    }
  }
}
function annualView(nodes){
  const label=el=>clean(el.innerText||el.textContent);
  const cell=el=>({text:label(el),meta:descriptor(el)+' '+[...(el.querySelectorAll?.('[title],[aria-label],[class*="forecast" i]')||[])].slice(0,4).map(descriptor).join(' ')});
  const forecast=nodes.some(n=>/^(?:сейчас показан прогноз|прогноз итоговой оценки)/i.test(n.text));
  // Tables with semantic rows, including empty cells.
  for(const root of document.querySelectorAll?.('table,[role=table],[role=grid]')||[]){
    if(!root.matches('table,[role=table],[role=grid]')||!present(root))continue;
    const rows=[...root.querySelectorAll('tr,[role=row]')].filter(present).map(r=>{
      const cells=[...r.querySelectorAll('td,th,[role=cell],[role=gridcell],[role=columnheader],[role=rowheader]')];
      return cells.some(c=>c.colSpan>1||c.rowSpan>1)?[]:cells.map(cell);
    });
    const parsed=annualGrid(rows,forecast);
    if(parsed)return parsed;
  }
  // Some mobile layouts use flex/grid rows. Require aligned headers AND
  // a subject at the left of the row. Never shift missing marks to the left.
  const items=nodes.map(n=>{
    const r=n.el.getBoundingClientRect();
    return {...n,x:r.left+r.width/2,y:r.top+r.height/2};
  }).filter(n=>Number.isFinite(n.x)&&Number.isFinite(n.y)&&!n.el.closest('nav,footer'));
  const keys=['1','2','3','4','year'];
  for(const anchor of items.filter(n=>termKey(n.text)==='1')){
    const cols=keys.map(k=>items.filter(n=>termKey(n.text)===k&&Math.abs(n.y-anchor.y)<8&&!n.el.closest('button,[role=tab],a')));
    if(cols.some(c=>c.length!==1))continue;
    const xs=cols.map(c=>c[0].x);
    const step=Math.min(...xs.slice(1).map((x,i)=>x-xs[i]));
    if(step<14)continue;
    const rows=[[{text:'Предмет'},...keys.map(text=>({text:text==='year'?'Год':text}))]];
    for(const name of items.filter(n=>course(n.text)&&n.x<xs[0]-step*.4&&n.y>anchor.y+10)){
      const cells=xs.map(x=>{
        const matches=items.filter(n=>Math.abs(n.y-name.y)<13&&Math.abs(n.x-x)<step*.43&&/^[1-5](?:[.,]\d{1,2})?$/.test(n.text));
        return matches.length===1?{text:matches[0].text,meta:descriptor(matches[0].el)}:{text:''};
      });
      rows.push([{text:name.text},...cells]);
    }
    if(rows.length>1)return annualGrid(rows,forecast);
  }
  return null;
}
const cardSelector='article,li,[role=listitem],[class*="card" i],[class*="task-item" i],[class*="homework-item" i]';
function structuredCard(node){
  const card=node.el.closest(cardSelector);
  if(!card||!card.tagName||!card.querySelectorAll||card.closest('nav,footer,form')||!clean(card.innerText).startsWith(node.text))return null;
  if(card.querySelectorAll(cardSelector).length>0||clean(card.innerText).length>2000)return null;
  const headings=[...card.querySelectorAll('h2,h3,h4,b,strong,[role=heading],[class*="subject" i],[class*="title" i]')].filter(e=>course(clean(e.innerText)));
  if(headings.some(e=>!e.contains(node.el)&&!node.el.contains(e)))return null;
  if(!headings.length&&card.innerText.split('\n').filter(t=>course(clean(t))).length>1)return null;
  return card;
}
function cardHasFile(node){
  const card=structuredCard(node);
  if(card)return [...card.querySelectorAll(fileSelector)].some(fileControl)||
    [...card.querySelectorAll('[alt],[aria-label],[title],svg use,[class*="attach" i],[class*="paperclip" i],[data-testid]')].some(icon=>globalThis.OrbitCore.fileHint(descriptor(icon)));
  for(let box=node.el,i=0;box&&i<6&&box!==document.body;box=box.parentElement,i++){
    if(!box.querySelectorAll)continue;
    const r=box.getBoundingClientRect();
    if(r.height>550||clean(box.innerText).length>1700)break;
    const titles=(box.innerText||'').split('\n').filter(t=>course(clean(t)));
    if(titles.length>1)break;
    const icons=box.querySelectorAll('a[href],a[download],[alt],[aria-label],[title],svg use,[class*="attach" i],[class*="paperclip" i],[data-testid]');
    for(const icon of icons){
      if((icon.tagName==='A'&&fileControl(icon))||icon.hasAttribute?.('download')||globalThis.OrbitCore.fileHint(descriptor(icon)))return true;
    }
  }
  return false;
}
// No addresses or file contents cross the bridge. Only an explicit download
// belonging to the matched task may be activated by the unattended reader.
let openedTask=null;
const fileSelector='a[href],a[download],button,[role=button],[aria-label],[title],[data-testid],[class*="download" i]';
function fileControl(el){
  if(!el.isConnected||!present(el)||el.closest('nav,footer,form,label,[disabled],[aria-disabled=true],[role=checkbox],[role=switch],button[type=submit],button[type=reset]'))return false;
  const text=clean([el.innerText,el.title,el.getAttribute('aria-label'),el.getAttribute('data-testid')].filter(Boolean).join(' '));
  if(/отметить|отправить|удалить|выполнить|загрузить ответ|войти|скачайте приложение|скачать приложение|скачать все/i.test(text))return false;
  const anchor=el.closest('a');
  let file=el.hasAttribute('download');
  if(anchor){
    if(anchor!==el)return false;
    const raw=anchor.getAttribute('href');
    if(!raw)return false;
    try{
      const url=new URL(raw,location.href);
      if(url.username||url.password||url.port||/logout|delete|submit|\/auth\//i.test(url.pathname))return false;
      if(url.protocol==='blob:')return url.origin===location.origin;
      if(url.protocol!=='https:'||!/(^|\.)gosuslugi\.ru$/i.test(url.hostname)||url.hostname==='esia.gosuslugi.ru')return false;
      file=file||/\/(?:downloads?|attachments?|files?)(?:\/|$)|\.(?:pdf|docx?|pptx?|xlsx?|jpe?g|png|heic|rtf|txt|mp[34]|mov|webp)$/i.test(url.pathname);
    }catch{return false}
  }
  const explicit=[el.innerText,el.title,el.getAttribute('aria-label'),el.getAttribute('data-testid')].some(s=>/^(?:скачать|download)(?:$|[\s._-])/i.test(clean(s)));
  return file||explicit||/\.(?:pdf|docx?|pptx?|xlsx?|jpe?g|png|heic|rtf|txt|mp[34]|mov|webp)$/i.test(clean(el.innerText))||
    /(?:^|[-_ ])download(?:$|[-_ ])/i.test(el.className||'');
}
function fileControls(){
  const target=openedTask;
  if(!target||!safe()||document.hidden||away)return [];
  const visible=[...document.querySelectorAll(fileSelector)].filter(fileControl);
  return visible.filter(el=>{
    if(visible.some(other=>other!==el&&other.contains(el)))return false;
    if(target.card?.isConnected&&target.card.contains(el)&&target.card.contains(target.source)){
      const text=clean(target.card.innerText);
      return text.startsWith(target.sourceText)&&(!target.fragment||text.includes(target.fragment));
    }
    if(target.before.has(el)||target.direct)return false;
    const dialog=el.closest('dialog,[role=dialog],[aria-modal=true],[class*="modal" i],[class*="drawer" i],[class*="sheet" i],[class*="popup" i]');
    if(dialog){
      if(target.overlays.has(dialog))return false;
      const titles=dialog.innerText.split('\n').map(t=>course(clean(t))).filter(Boolean);
      return titles.length?titles.every(t=>t===target.title):!!target.fragment&&clean(dialog.innerText).includes(target.fragment);
    }
    for(let box=el.parentElement;box&&box!==document.body;box=box.parentElement){
      const label=clean(box.innerText);
      if(label.length>3500||box.matches('main,nav,footer')||box.querySelector('nav,[role=navigation]'))break;
      if(target.fragment&&label.includes(target.sourceText)&&label.includes(target.fragment)&&!box.contains(target.source)&&
         !box.innerText.split('\n').some(t=>course(clean(t))&&course(clean(t))!==target.title))return true;
    }
    return false;
  }).slice(0,8);
}
function prepareFiles(){
  const files=fileControls();
  if(!files.length)return 0;
  openedTask.files=files;
  openedTask.keys=files.map(fileKey);
  return files.length;
}
function fileKey(el){
  return [el.tagName,clean(el.innerText),el.getAttribute('href'),el.getAttribute('download'),el.getAttribute('aria-label'),el.title].join('|');
}
function clickFile(i){
  let el=openedTask?.files?.[i];
  if(!el)return false;
  const key=openedTask.keys[i],visible=fileControls();
  if(!visible.includes(el)||fileKey(el)!==key){
    const same=visible.filter(n=>fileKey(n)===key);
    if(same.length!==1||openedTask.keys.filter(k=>k===key).length!==1)return false;
    el=same[0];
  }
  openedTask.files[i]=null;
  el.click();
  return true;
}
async function showAssignment(nodes,key,page){
  const reply=await send('locateFile',page);
  stopped=true;clearTimeout(timer);state=null;
  if(!reply?.ok||!safe()||document.hidden)return;
  const current=content(),fresh=pageShape(current);
  openedTask=null;
  if(!fresh.isTasks||fresh.chosen!==key)return;
  const row=page.rows[reply.index];
  if(!row||!assignmentView(fresh).page?.rows.some(r=>r.title===row.title&&r.text===row.text))return;
  const body=row.text==='Задание во вложении'?'':clean(row.text);
  const labels=current.filter(n=>course(n.text)===row.title&&n.el.isConnected&&!n.el.closest('nav,footer,input,label,[role=checkbox],form,button[type=submit]'));
  const matches=labels.filter(n=>{
    const card=structuredCard(n);
    if(!card)return labels.length===1;
    return body?clean(card.innerText).includes(body):labels.length===1;
  });
  if(matches.length!==1)return;
  const source=matches[0],el=source.el,card=structuredCard(source);
  const direct=!!card&&[...card.querySelectorAll(fileSelector)].some(fileControl);
  if(reply.auto===true){
    openedTask={source:el,card,direct,sourceText:source.text,title:row.title,fragment:body.slice(0,38),
      before:new Set([...document.querySelectorAll(fileSelector)].filter(fileControl)),
      overlays:new Set([...document.querySelectorAll('dialog,[role=dialog],[aria-modal=true],[class*="modal" i],[class*="drawer" i],[class*="sheet" i],[class*="popup" i]')].filter(present))};
  }
  if(direct){card.scrollIntoView?.({block:'center'});return}
  if(!controlOK(el))return;
  el.scrollIntoView?.({block:'center'});
  el.click();
}
// If a course is new to the timetable, identify card headings by the
// structure of adjacent cards. Do not treat arbitrary lines as subjects.
function learnTaskHeadings(nodes){
  const courses=nodes.filter(n=>course(n.text));
  for(const node of courses){
    const heading=node.el;
    if(!heading.tagName)continue;
    for(let card=heading.parentElement,depth=0;card&&depth<5;card=card.parentElement,depth++){
      const group=card.parentElement;
      if(!group||group===document.body||!group.children||group.children.length<2)continue;
      if(card.closest('nav,form,footer')||!clean(card.innerText).startsWith(node.text))break;
      if(!card.matches('article,li,[role=listitem],[class*="card" i],[class*="task" i],[class*="homework" i]')&&
         !heading.matches('h2,h3,h4,b,strong,[role=heading],[class*="subject" i],[class*="title" i]'))continue;
      const shape=box=>Array.from(box.children).map(e=>e.tagName).join(',');
      const known=shape(card);
      if(!known||clean(card.innerText)===node.text)continue;
      const names=[];
      for(const sibling of group.children){
        if(sibling===card||sibling.tagName!==card.tagName||shape(sibling)!==known)continue;
        const first=nodes.find(n=>sibling.contains(n.el));
        if(!first||first.el.tagName!==heading.tagName||course(first.text)||first.text===clean(sibling.innerText))continue;
        if(!clean(sibling.innerText).startsWith(first.text)||first.el.closest('nav,form,footer')||
           /^(?:файлы|загрузить|новое событие|вложени|добавить|скачать|открыть|отметить|задание|домашнее задание|на сегодня)/i.test(first.text))continue;
        names.push(first.text);
      }
      learnCourses(names);
      break;
    }
  }
}
function pageShape(nodes){
  // Exclude the tab bar and profile label from records, while keeping them available to pick().
  const data=nodes.filter(n=>!n.el.closest('nav,footer,[role=navigation]'));
  const lines=data.map(n=>n.text);
  const bar=lines.findIndex((s,i)=>low(s)==='лента'&&low(lines[i+1])==='расписание');
  if(bar>=0)lines.splice(bar);
  const header=lines.slice(0,8).map(low);
  const has=t=>header.includes(low(t));
  const isStats=has('Статистика')&&lines.some(s=>/средний балл|все предметы/i.test(s));
  const isGrades=lines.some(s=>low(s)==='статистика')&&lines.some(s=>low(s)==='итоговые')&&!isStats;
  const isPlan=!has('Домашние задания')&&(has('Расписание')||lines.slice(0,20).some(x=>low(x)==='расписание'))&&!isGrades&&!isStats&&!has('Задания');
  const isTasks=(has('Задания')||has('Домашние задания'))&&!isStats&&!isGrades&&!isPlan;
  const isResults=has('Итоговые оценки')||has('Итоги года')||has('Итоговые оценки за год');
  const map=isPlan||isTasks?chipMap(nodes,'days',isPlan):new Map();
  const chosen=selection(map);
  const chipElements=new Set([...map.values()].map(item=>item.el));
  if(isTasks)learnTaskHeadings(data.slice(0,lines.length));
  const taskNodes=isTasks?data.slice(0,lines.length).filter(n=>{
    for(let el=n.el;el&&el!==document.body;el=el.parentElement)
      if(chipElements.has(el))return false;
    if(/^[✓✔☑]+$/u.test(n.text))return false;
    return !/^(?:сегодня|завтра|вчера)$/i.test(n.text)||!map.size;
  }):[];
  const taskLines=[],bodyIndices=new Set();
  let activeCard=null;
  for(const n of taskNodes){
    if(activeCard?.contains(n.el)){
      // Course names and dates inside a teacher's paragraph are plain text.
      if(course(n.text))bodyIndices.add(taskLines.length);
      taskLines.push(n.text);
      continue;
    }
    activeCard=null;
    taskLines.push(n.text);
    if(course(n.text)){
      activeCard=structuredCard(n);
      if(cardHasFile(n))taskLines.push('📎');
    }
  }
  const terms=isResults?chipMap(nodes.filter(n=>!n.el.closest('table,[role=table],[role=grid],[role=row]')),'terms'):new Map();
  const period=selection(terms);
  const pages=()=>{
    if(isResults){
      if(period==='year'||!terms.size||has('Итоги года')||has('Итоговые оценки за год')){
        const annual=annualView(data);
        if(annual)return annual;
        // An unrecognized annual grid must not be interpreted as a flat list.
        if(lines.filter(s=>termKey(s)==='year').length>1||lines.some(s=>low(s)==='предмет'))return [];
      }
      return results(lines,period);
    }
    if(isPlan&&chosen){
      const rows=lessonRows(lines);
      return rows.length?[{kind:'lessons',key:chosen,rows}]:[];
    }
    if(isTasks)return tasks(taskLines,chosen);
    return [];
  };
  return {gradeIDs:()=>data.slice(0,lines.length).map(n=>{
    if(!/^[1-5]$/.test(n.text))return null;
    const card=n.el.closest('[data-grade-id],[data-mark-id]');
    return card?.getAttribute?.('data-grade-id')||card?.getAttribute?.('data-mark-id')||null;
  }),isGrades,isStats,isPlan,isTasks,isResults,lines,taskLines,bodyIndices,map,chosen,terms,period,pages};
}
let reading=null;
function scrollHost(nodes){
  for(const n of nodes){
    if(!/^[1-5]$/.test(n.text))continue;
    for(let e=n.el;e&&e!==document.body;e=e.parentElement){
      if(e.clientHeight>120&&e.scrollHeight>e.clientHeight+5&&/auto|scroll|overlay/.test(getComputedStyle(e).overflowY))return e;
    }
  }
  return document.scrollingElement;
}
async function scanGrades(nodes,p){
  const host=scrollHost(nodes);
  if(!reading){
    reading={book:new Map(),steps:0,idle:0,stamp:'',started:Date.now()};
    if(host&&host.scrollTop>1){host.scrollTop=0;pause(550);return}
  }
  const r=reading;
  // Lazy lists keep the same DOM across several scroll ticks. Avoid
  // rebuilding the whole grade history while waiting for the next chunk.
  const day=moscowMidnight();
  if(!r.lines||day!==r.day||r.lines.length!==p.lines.length||p.lines.some((s,i)=>r.lines[i]!==s)){
    const sample=gradeHistory(p.lines,Date.now(),p.gradeIDs());
    const visible=new Map();
    collect(visible,sample.rows);
    for(const [key,items] of visible){
      if((r.book.get(key)?.length||0)<=items.length)r.book.set(key,items);
    }
    r.lines=p.lines;
    r.day=day;
    r.invalid=(r.invalid||0)+sample.invalid;
    // A virtualized or truncated list cannot prove that a work disappeared.
    r.contiguous=visible.size===r.book.size && [...visible].every(([key,v])=>v.length===r.book.get(key).length);
    r.ordered=sample.rows.every((row,i)=>!i||row.day<=sample.rows[i-1].day);
    r.prior=sample.prior;
    r.subjects=records(r.book);
    r.count=r.subjects.reduce((n,s)=>n+s.grades.length,0);
    banner('Лента оценок · работ '+r.count);
  }
  const stamp=p.lines.length+'|'+p.lines.slice(-12).join('|')+'|'+(host?.scrollHeight||0);
  r.idle=stamp===r.stamp?r.idle+1:0;r.stamp=stamp;
  r.steps++;
  const subjects=r.subjects;
  if(state.quiet&&subjects.length&&!r.preview){
    // Publish the most recent works before waiting for older pages.
    r.preview=new Map();
    for(const entry of subjects){
      if(!state||away||stopped||!safe()||document.hidden)return;
      if(entry.grades.length>250)continue;
      const reply=await send('save',entry);
      if(reply?.ok)r.preview.set(entry.period+'|'+entry.title,JSON.stringify(entry.grades));
    }
    if(!state||away||stopped)return;
    publish();
  }
  const limited=r.steps>=95||Date.now()-r.started>75000||p.lines.length>=8900;
  if(!limited&&!r.prior){
    const more=nodes.find(n=>/^(?:показать|загрузить) (?:ещё|еще)(?: оценки)?$/i.test(n.text)&&controlOK(n.el)&&!n.el.closest('nav,footer'));
    if(host&&host.scrollTop+host.clientHeight+4<host.scrollHeight){
      const before=host.scrollTop;
      host.scrollTop=Math.min(host.scrollHeight,host.scrollTop+Math.max(300,Math.round(host.clientHeight*1.6)));
      if(host.scrollTop>before){r.idle=0;pause(state.quiet?235:390);return}
    }
    r.pendingMore=!!more;
    if(more&&r.moreStamp!==stamp){
      r.moreStamp=stamp;
      await go('grades',more.el);return;
    }
    if(r.idle<4){pause(state.quiet?570:750);return}
  }
  if(host)host.scrollTop=0;
  if(r.invalid||limited)failed();
  if(!subjects.length){
    state.report.gradeRows=0;
    reading=null;
    banner('Проверяю предметы через статистику');
    return await go('stats',pick(nodes,'Статистика'));
  }
  state.report.gradeRows=r.count;
  state.report.oldest=[...r.book.keys()].sort()[0].slice(0,10);
  if(!limited&&!r.invalid&&!r.pendingMore&&r.contiguous&&r.ordered&&safe()&&!document.hidden&&
     subjects.every(item=>item.grades.length<=250)){
    const reply=await send('snapshot',subjects);
    if(!state||away||stopped)return;
    if(reply?.ok){
      state.report.subjects=new Set(subjects.map(item=>item.title)).size;
      reading=null;
      return await agenda(nodes);
    }
  }
  const saved=new Set();
  for(const item of subjects){
    if(!state||stopped||away)return;
    if(!safe()||document.hidden)return await finish(true);
    if(item.grades.length>250){failed();continue}
    if(r.preview?.get(item.period+'|'+item.title)===JSON.stringify(item.grades)){
      saved.add(item.title);continue;
    }
    const reply=await send('save',item);
    if(!state||stopped||away)return;
    if(reply?.ok)saved.add(item.title);
    else failed();
  }
  state.report.subjects=saved.size;
  reading=null;
  return await agenda(nodes);
}

const monthNames='январь февраль март апрель май июнь июль август сентябрь октябрь ноябрь декабрь'.split(' ');
function descriptor(el){
  return ['aria-label','title','class','data-testid','alt','href','xlink:href','name'].map(k=>el?.getAttribute?.(k)||'').join(' ');
}
function iconControl(el){
  return el.closest('button,[role=button]')||el.closest('svg')?.parentElement||el;
}
function opener(map){
  // Only an icon in the same row, immediately left of the weekday chips.
  const viewport=globalThis.innerWidth||430;
  const rects=[...map.values()].map(v=>v.el.getBoundingClientRect()).filter(r=>r.width>0&&r.right>0&&r.left<viewport);
  if(!rects.length)return null;
  const y=rects[0].top+rects[0].height/2;
  const all=document.querySelectorAll?.('button,[role=button],[aria-label],[title],[class*="calendar" i],svg,img,use,[class*="datepicker" i],[class*="date-picker" i],[class*="calendar" i] *')||[];
  const hits=new Map();
  for(const item of all){
    const el=iconControl(item);
    const rect=el.getBoundingClientRect();
    if(!(rect.width>=12&&rect.width<=84&&rect.height>=12&&rect.height<=84&&rect.left>=0&&rect.left+rect.width/2<=viewport*.22&&Math.abs(rect.top+rect.height/2-y)<19))continue;
    if(!controlOK(el)||el.closest('footer,a')||clean(el.innerText))continue;
    const desc=low(descriptor(el)+' '+descriptor(item));
    if(/добав|новое|событ|назад|удал|контрольн|share|back|create|add-event/.test(desc))continue;
    const labeled=/календар|выбрать дату|calendar|date.?picker/.test(desc);
    if(!labeled&&!el.querySelector('svg,img')&&!el.matches('button,[role=button]'))continue;
    hits.set(el,labeled||hits.get(el));
  }
  const named=[...hits].find(([,v])=>v)?.[0];
  if(named)return named;
  if(hits.size===1)return [...hits.keys()][0];
  // The round icon can be painted via CSS. Validate its bounds and
  // relation to the date strip. Never tap a raw screen coordinate.
  if(rects.length<3||!document.elementsFromPoint)return null;
  for(const e of document.elementsFromPoint(viewport*.10,y)){
    const r=e.getBoundingClientRect();
    if(r.width<36||r.width>78||r.height<36||r.height>78||Math.abs(r.width-r.height)>8||
       Math.abs(r.top+r.height/2-y)>12||r.left<0||r.right>viewport*.21)continue;
    if(!controlOK(e)||clean(e.innerText)||e.closest('a,footer,nav')||
       /добав|событ|подел|назад|контрольн|share|back|create|add-event/i.test(descriptor(e)))continue;
    if(e.matches('button,[role=button]')||e.querySelector('svg,img')||/calendar|date|календар/i.test(descriptor(e)))return e;
  }
  return null;
}
const dayNumber=/^(?:0?[1-9]|[12]\d|3[01])$/;
const headings=/пн\.?\s*вт\.?\s*ср\.?\s*чт\.?\s*пт\.?\s*сб\.?\s*вс\.?/;
function alignedMonth(root,cells,key){
  // If the month selectors have no text nodes, use both the seven column
  // labels and the actual weekday positions. Only in the current month.
  if(!key||key.slice(0,7)!==iso(moscowMidnight()).slice(0,7)||cells.length<20)return false;
  const labels=[...(root.querySelectorAll?.('th,span,div,[role=columnheader],abbr')||[])];
  const center=el=>{const r=el.getBoundingClientRect();return r.left+r.width/2};
  const days='пн вт ср чт пт сб вс'.split(' ');
  const cols=days.map(name=>labels.find(e=>low(e.innerText).replace(/\.$/,'')===name&&present(e)));
  if(cols.some(e=>!e))return false;
  const spacing=(center(cols[6])-center(cols[0]))/6;
  if(spacing<12||cols.some((e,i)=>Math.abs(center(e)-center(cols[0])-spacing*i)>spacing*.3))return false;
  const n=Number(key.slice(-2)), i=cells.findIndex(c=>+c.text===n);
  if(i<0||Math.abs(center(cells[i].el)-center(cols[0]))>spacing*.35)return false;
  const start=new Date(key.slice(0,7)+'-01T00:00:00Z').getUTCDay();
  let matched=0;
  for(let k=0;k<cells.length;k++){
    const d=+cells[k].text;
    if(d!==n+k-i)continue;
    const col=(d+start+5)%7;
    if(Math.abs(center(cells[k].el)-center(cols[col]))>spacing*.35)return false;
    matched++;
  }
  return matched>=20;
}
// Some pickers group dates by weekday in the DOM, not by calendar row.
// Validate a complete seven-column layout before using rendered positions.
function calendarColumns(group,key){
  if(!key||weekday(key)!==1||group.length>220)return null;
  const dt=new Date(key+'T00:00:00Z'),month=dt.getUTCMonth(),year=dt.getUTCFullYear();
  const labels=group.map(n=>low(n.text)).join(' ');
  if(!labels.includes(monthNames[month])||!labels.includes(String(year)))return null;
  const days='пн вт ср чт пт сб вс'.split(' ');
  const visible=group.map(n=>{
    const r=n.el.getBoundingClientRect();
    return {...n,x:r.left+r.width/2,y:r.top+r.height/2};
  });
  for(const mon of visible.filter(n=>/^пн\.?$/i.test(n.text))){
    const cols=days.map(name=>visible.find(n=>low(n.text).replace(/\.$/,'')===name&&Math.abs(n.y-mon.y)<6));
    if(cols.some(x=>!x))continue;
    const step=(cols[6].x-mon.x)/6;
    if(step<14||step>92||cols.some((c,i)=>Math.abs(c.x-mon.x-step*i)>step*.25))continue;
    const start=(new Date(Date.UTC(year,month,1)).getUTCDay()+6)%7;
    const count=new Date(Date.UTC(year,month+1,0)).getUTCDate();
    const found=visible.filter(n=>dayNumber.test(n.text)&&+n.text<=count&&n.y>mon.y+9&&
        Math.abs(n.x-cols[(start+Number(n.text)-1)%7].x)<step*.32);
    const get=n=>found.filter(x=>+x.text===n);
    const number=dt.getUTCDate();
    if(get(number).length!==1||get(number+1).length!==1||get(number+2).length!==1)continue;
    const day=get(number)[0];
    if(Math.abs(day.y-get(number+1)[0].y)>6||Math.abs(day.y-get(number+2)[0].y)>6)continue;
    if(new Set(found.map(n=>+n.text)).size<20||!controlOK(day.el)||day.el.closest('a,nav,footer'))continue;
    return {month,year,cells:found,heading:mon.el,verified:day.el,key};
  }
  return null;
}

// Month and year can be drawn by dropdowns. Reconstruct the visible
// month from seven columns and at least three weeks of aligned dates.
// Ignore DOM order, duplicate hidden slides and the horizontal day strip.
function visualCalendar(nodes,key,digits=[]){
  if(!key||weekday(key)!==1)return null;
  const [year,m]=key.split('-').map(Number),month=m-1;
  const max=new Date(Date.UTC(year,m,0)).getUTCDate();
  const start=(new Date(Date.UTC(year,month,1)).getUTCDay()+6)%7;
  const current=key.slice(0,7)===iso(moscowMidnight()).slice(0,7);
  const items=[],seen=new Set();
  const append=(el,txt,scoped=false)=>{
    if(!el||seen.has(el)||!dayNumber.test(txt)||!(scoped?dateOnly(el):controlOK(el))||el.closest('a,nav,footer'))return;
    const r=el.getBoundingClientRect();
    if(r.width<3||r.width>96||r.height<5||r.height>93||r.right<=0||r.left>=(globalThis.innerWidth||430))return;
    const x=r.left+r.width/2,y=r.top+r.height/2,d=Number(txt);
    if(items.some(c=>c.d===d&&Math.abs(c.x-x)<3&&Math.abs(c.y-y)<3))return;
    seen.add(el);items.push({el,text:txt,d,x,y,col:(start+d-1)%7,row:Math.floor((start+d-1)/7)});
  };
  for(const n of nodes)append(n.el,n.text);
  for(const n of digits)append(n.el,n.text,true);
  for(const el of document.querySelectorAll?.('button,td,[role=gridcell],[role=button],[data-date],[datetime],[aria-label]')||[]){
    const txt=clean(el.innerText);
    const stamp=['data-date','datetime','aria-label','title'].map(k=>el.getAttribute?.(k)||'')
      .map(t=>t.match(/^20\d\d-\d\d-\d\d/)?.[0]||dateLabel(t)).find(Boolean);
    if(stamp&&stamp.startsWith(key.slice(0,7))&&!dayNumber.test(txt))append(el,stamp.slice(-2));
    else append(el,txt);
  }
  if(items.length<21||items.length>240)return null;
  const candidates=new Map();
  for(const a of items.filter(c=>c.col===0&&c.d+6<=max)){
    for(const b of items.filter(c=>c.d===a.d+6&&Math.abs(c.y-a.y)<7)){
      const dx=(b.x-a.x)/6;
      if(dx<15||dx>80)continue;
      for(const z of items.filter(c=>c.d===a.d+7&&Math.abs(c.x-a.x)<dx*.25)){
        const dy=z.y-a.y;
        if(dy<15||dy>85)continue;
        const cells=items.filter(c=>c.d<=max&&Math.abs(c.x-a.x-dx*c.col)<dx*.29&&Math.abs(c.y-a.y-dy*(c.row-a.row))<dy*.26);
        if(new Set(cells.map(c=>c.d)).size<21||new Set(cells.map(c=>c.col)).size!==7||new Set(cells.map(c=>c.row)).size<4)continue;
        let root=a.el;
        while(root&&root!==document.body&&!cells.every(c=>root.contains(c.el)))root=root.parentElement;
        if(!root||root===document.body)continue;
        const near=nodes.filter(n=>{
          if(!/20\d\d/.test(n.text)&&!monthNames.some(v=>low(n.text).includes(v)))return false;
          const r=n.el.getBoundingClientRect(),y=r.top+r.height/2;
          const top=a.y-dy*a.row;
          return y<top&&y>top-175&&r.left<a.x+dx*7&&r.right>a.x-dx;
        }).map(n=>low(n.text)).join(' ');
        const months=monthNames.filter(v=>near.includes(v)),years=near.match(/20\d\d/g)||[];
        if(months.some(v=>v!==monthNames[month])||years.some(v=>Number(v)!==year))continue;
        if(!current&&(!months.length||!years.length))continue;
        const verified=new Map();
        for(const c of cells){
          if(cells.filter(other=>other.d===c.d).length!==1)continue;
          const box=c.el.closest('button,[role=button],[role=gridcell],td')||c.el;
          const date=key.slice(0,8)+String(c.d).padStart(2,'0');
          const stamps=[box,c.el].flatMap(e=>['data-date','datetime','aria-label','title'].map(k=>e.getAttribute?.(k)||''))
            .map(t=>t.match(/^20\d\d-\d\d-\d\d/)?.[0]||dateLabel(t)).filter(Boolean);
          if(stamps.some(t=>t!==date)||/outside|other.?month|adjacent.?month/i.test(descriptor(box)))continue;
          verified.set(date,c.el);
        }
        const target=verified.get(key)||verified.get(shift(key,1));
        if(target)candidates.set(target,{root,month,year,cells,verifiedDays:verified,heading:a.el});
      }
    }
  }
  if(candidates.size!==1)return null;
  const picked=[...candidates.values()][0];
  for(const el of picked.verifiedDays.values())verifiedCalendarCells.add(el);
  return picked;
}
function grid(nodes){
  // Read only visible calendar labels. Month/year may live in a separate
  // header, day numbers may be nested inside a cell or repeated by a carousel.
  const seeds=nodes.filter(n=>/^пн\.?(?:\s*вт.*)?$/i.test(n.text)||monthNames.includes(low(n.text).split(' ')[0])).map(n=>n.el);
  const extra=document.querySelectorAll?.('[role=grid],table,[class*="calendar" i],[class*="datepicker" i],[class*="date-picker" i]')||[];
  const seen=new Set();
  for(const seed of [...seeds,...extra]){
    for(let root=seed;root&&root!==document.body&&!seen.has(root);root=root.parentElement){
      seen.add(root);
      if(root.closest('form,nav,footer,iframe,[hidden],[inert]'))break;
      const label=low(root.innerText);
      if(label.length>1800)break;
      const group=nodes.filter(n=>root.contains(n.el));
      if(state?.phase==='calendar'&&group.length>=27){
        const byColumn=calendarColumns(group,state.wanted);
        if(byColumn)return {...byColumn,root};
      }
      const joined=group.map(n=>low(n.text)).join(' ');
      const titles=[label,joined].find(s=>headings.test(s));
      const semantics=root.matches('[role=grid],table')||/calendar|date.?picker/i.test(descriptor(root));
      if(!titles&&!semantics)continue;
      if(!titles&&!/20\d{2}/.test(label))continue;
      const head=(titles||label).split(headings)[0];
      let month=monthNames.findIndex(name=>head.includes(name)),year=head.match(/20\d{2}/);
      const first=group.findIndex(x=>/^пн\.?(?:\s*вт.*)?$/i.test(x.text));
      let cells=group.slice(first+1).filter(x=>dayNumber.test(x.text));
      // aria-hidden numeral in an accessible button, or CSS-painted date.
      if(cells.length<7){
        const list=root.querySelectorAll?.('button,td,[role=button],[role=gridcell],[data-date],[datetime],[aria-label],span,div')||[];
        cells=[];
        for(const el of list){
          if(!present(el)||el.closest('a,nav,footer'))continue;
          const text=clean(el.innerText)||el.getAttribute?.('data-date')?.match(/^20\d\d-\d\d-(\d\d)$/)?.[1];
          if(!dayNumber.test(text))continue;
          if(cells.length&&cells.at(-1).el.contains(el))cells.pop();
          cells.push({el,text});
        }
      }
      if(cells.length<7)continue;
      if(month<0||!year){
        if(!alignedMonth(root,cells,state.wanted))continue;
        const expectedMonth=Number(state.wanted.slice(5,7))-1;
        if(month>=0&&month!==expectedMonth)continue;
        month=expectedMonth;
        year=year||[state.wanted.slice(0,4)];
      }
      const heading=group.find(x=>low(x.text).includes(monthNames[month]))?.el||seed;
      return {root,year:+year[0],month,cells,heading};
    }
  }
  return null;
}
function gridTarget(g,isoKey){
  if(g.verifiedDays)return g.verifiedDays.get(isoKey)||null;
  const day=new Date(isoKey+'T00:00:00Z');
  const diff=(day.getUTCFullYear()-g.year)*12+day.getUTCMonth()-g.month;
  if(diff===0){
    const last=new Date(Date.UTC(g.year,g.month+1,0)).getUTCDate();
    const n=day.getUTCDate();
    const options=g.cells.filter((cell,i)=>{
      if(+cell.text!==n)return false;
      const box=cell.el.closest('button,[role=button],[role=gridcell],td')||cell.el;
      if(!g.root.contains(box)||!controlOK(cell.el)||cell.el.closest('a'))return false;
      if(/outside|other-month|otherMonth|adjacent-month/i.test(descriptor(box)))return false;
      const exact=[cell.el,box].flatMap(e=>['data-date','datetime','aria-label','title'].map(k=>e.getAttribute?.(k)||''))
        .map(s=>s.match(/^20\d\d-\d\d-\d\d/)?.[0]||dateLabel(s)).filter(Boolean);
      if(exact.length)return exact.every(s=>s===isoKey);
      const left=n===1||+g.cells[i-1]?.text===n-1;
      const right=n===last||+g.cells[i+1]?.text===n+1;
      return left&&right;
    });
    if(options.length!==1){
      if(g.key!==isoKey||!g.verified||options.length)return null;
      const box=g.verified.closest('button,[role=button],[role=gridcell],td')||g.verified;
      const stamped=[box,g.verified].flatMap(e=>['data-date','datetime','aria-label','title'].map(k=>e.getAttribute?.(k)||''))
        .map(s=>s.match(/^20\d\d-\d\d-\d\d/)?.[0]||dateLabel(s)).filter(Boolean);
      return !/outside|other-month|otherMonth|adjacent-month/i.test(descriptor(box))&&stamped.every(s=>s===isoKey)?g.verified:null;
    }
    // Start at the digit. Bubbling reaches a delegating parent as well.
    return options[0].el;
  }
  if(diff!==1)return null;
  const candidates=new Set();
  for(const item of g.root.querySelectorAll('button,[role=button],[aria-label],[title],svg,use,[class*="next" i]')){
    const el=iconControl(item),text=clean(el.innerText);
    if(!controlOK(el)||el.closest('a')||text&&!/^[›→>]$/.test(text))continue;
    const r=el.getBoundingClientRect(),h=g.heading.getBoundingClientRect();
    if(Math.abs(r.top+r.height/2-h.top-h.height/2)>24)continue;
    const desc=low(descriptor(el)+' '+descriptor(item));
    if(/год|year|prev|left|close|закрыть|назад|отмен/.test(desc))continue;
    if(/следующ|впер[её]д|next|right/.test(desc)||text)candidates.add(el);
  }
  return candidates.size===1?[...candidates][0]:null;
}
function scheduleSignature(lines){
  const rows=lessonRows(lines);
  if(!rows.length)return lines.some(s=>/уроков нет|нет уроков|выходной|нет занятий|занятий нет|можно отдохнуть/i.test(s))?'empty':null;
  return rows.map(r=>r.start+'-'+r.end+'-'+r.title.slice(0,7)).join('|').slice(0,480);
}
function monday(){
  const today=moscowMidnight();
  return today+(7-(new Date(today).getUTCDay()+6)%7)*86400000;
}
const shift=(key,n)=>iso(Date.parse(key+'T00:00:00Z')+n*86400000);
const weekday=key=>new Date(key+'T00:00:00Z').getUTCDay();
function homeworkDates(first){
  const today=iso(moscowMidnight()),days=[];
  for(let i=-7;i<5;i++){
    const key=shift(first,i);
    if(key>=today&&weekday(key)>=1&&weekday(key)<=5)days.push(key);
  }
  return days;
}
// Optional, read-only weekly import in WKContentWorld.defaultClient.
// No page-world hooks, credentials, redirects or user-supplied URLs.
// Only a comparison digest leaves the isolated world for the local Keychain.
async function confirmStudent(student){
  try{
    const bytes=new TextEncoder().encode('Orbit.student.v1:'+student);
    const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',bytes));
    const key=Array.from(digest,x=>x.toString(16).padStart(2,'0')).join('');
    return (await send('profileCheck',key))?.ok===true;
  }catch{return false}
}
let apiController=null;
function weekKey(mondayKey){
  const thu=Date.parse(mondayKey+'T00:00:00Z')+3*86400000;
  const year=new Date(thu).getUTCFullYear();
  return String(1+Math.floor((thu-Date.UTC(year,0,1))/604800000)).padStart(2,'0')+year;
}
function objectID(value){
  if(typeof value==='number'&&Number.isSafeInteger(value))return String(value);
  return typeof value==='string'&&value.trim()&&value.length<=160?value:null;
}
function apiDay(value){
  // Use only the server's civil day. Do not shift it through the device timezone.
  const day=typeof value==='string'&&value.match(/^(20\d\d-\d\d-\d\d)(?:[ T](?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?)?$/)?.[1];
  return day&&Number.isFinite(Date.parse(day))&&new Date(day).toISOString().slice(0,10)===day?day:null;
}
function completeTable(block){
  if(!block||block.error||block.partial||block.has_more||!Array.isArray(block.data)||block.data.length>500)return false;
  const status=String(block.data_status??'').toLowerCase();
  if(!['','snapshot','ready'].includes(status))return false;
  return block.data.every(row=>row&&typeof row==='object'&&!Array.isArray(row)&&
    String(row.obj_action||'').toLowerCase()!=='delete'&&row.deleted!==true);
}
function apiRows(items,type,week,student){
  if(!Array.isArray(items))return null;
  const hits=items.filter(x=>x?.obj_type===type&&String(x.interval_id)===week);
  const x=hits[0];
  if(hits.length!==1||!completeTable(x)||
     (x.student_id!=null&&String(x.student_id)!==student))return null;
  const rows=new Map();
  for(const item of x.data){
    if(!item||item.student_id!=null&&String(item.student_id)!==student)return null;
    const id=objectID((type==='student_lessons'?item.lesson_id:item.homeworks_id)??item.obj_id??item.id);
    if(typeof id!=='string'||!id.trim()||id.length>160)return null;
    if(rows.has(id)&&JSON.stringify(rows.get(id))!==JSON.stringify(item))return null;
    rows.set(id,item);
  }
  return [...rows.values()];
}
function materialURLs(row){
  // Never follow a link in free text or send the browser to an arbitrary host.
  const urls=[];
  for(const entry of (row.materials||[]).slice(0,8)){
    const raw=entry?.download_url??entry?.file_url??entry?.url??entry?.link;
    if(typeof raw!=='string'||raw.length>2048)continue;
    try{
      const u=new URL(raw,location.origin);
      if(u.protocol!=='https:'||u.username||u.password||u.href.includes('#')||/%(?:2f|5c|00|2e)/i.test(u.pathname))continue;
      const storage=u.origin==='https://edu.gosuslugi.ru'&&/storage/i.test(u.pathname)&&u.search.length>1;
      if(storage||(u.origin===location.origin&&
         /^\/api\/myschool\/(?:[A-Za-z0-9._-]+\/)*(?:files?|download|attachments?|materials?|documents?)(?:\/|$)/i.test(u.pathname)))
        urls.push(u.href);
    }catch{}
  }
  return [...new Set(urls)];
}
function apiPage(rows,key,kind,fast=false,strict=false){
  const list=[];
  const minutes=t=>{
    const m=typeof t==='string'&&t.match(/^\d{4}-\d\d-\d\d[ T]([01]\d|2[0-3]):([0-5]\d)(?::\d\d(?:\.\d+)?)?$/);
    return m&&t.startsWith(key)?Number(m[1])*60+Number(m[2]):-1;
  };
  for(const r of rows){
    const date=apiDay(kind==='tasks'?r.plan_ready_date:r.start_datetime);
    if(typeof date!=='string'||!/^20\d\d-\d\d-\d\d$/.test(date))return null;
    if(date!==key)continue;
    if(typeof r.subject_name!=='string')return null;
    const name=clean(r.subject_name);
    if(!name||name.length>55)return null;
    const title=course(name)||name;
    if(kind==='tasks'){
      if(r.description!=null&&typeof r.description!=='string')return null;
      const body=(r.description||'').trim();
      if(body.length>1500||/<[a-z][^>]*>|https?:\/\//i.test(body))return null;
      if(r.materials!=null&&!Array.isArray(r.materials))return null;
      // In fast mode keep the assignment text and the presence of files.
      // Vetted URLs are transient and never become part of the stored page.
      const extra=r.additional_content;
      const attachment=!!(r.materials?.length||(Array.isArray(extra)?extra.length:extra)||globalThis.OrbitCore.fileHint(body));
      const apiFiles=attachment?materialURLs(r):[];
      if((!body&&!apiFiles.length)||(!fast&&attachment&&!apiFiles.length))return null;
      list.push({title,text:body||"Вложение к заданию",attachment,...(apiFiles.length?{apiFiles}:{})});
    }else{
      const start=minutes(r.start_datetime),end=minutes(r.end_datetime);
      if(start<0||end<=start||r.cancelled===true||r.active===false)return null;
      const row={title,start,end};
      if(typeof r.room==='string'&&r.room!=='-'&&r.room.length<=35)row.room=r.room;
      const teacher=[r.lastname,r.firstname,r.patronymic].filter(x=>typeof x==='string').join(' ').trim();
      if(teacher&&teacher.length<=90)row.teacher=teacher;
      list.push(row);
    }
  }
  if(!list.length||list.length>80)return null;
  if(kind==='lessons'){
    list.sort((a,b)=>a.start-b.start);
    if(list.some((x,i)=>i&&x.start<list[i-1].end))return null;
  }
  return {kind,key,rows:list,parsedCards:true};
}
// One read-only batch for the current school year's work history and summary.
// Missing weeks or weights are never interpreted as deletions or unit weights.
function academicRange(today){
  const year=Number(today.slice(0,4))-(today.slice(5,7)<'09'?1:0);
  const first=year+'-09-01',weeks=[];
  for(let key=shift(first,-((weekday(first)+6)%7));key<=today;key=shift(key,7))
    weeks.push(weekKey(key));
  return {first,today,weeks,year:String(year)};
}
// A response can also include adjacent weeks. Never use an unrequested
// block for import, identity comparison or deciding whether to wait.
function requestedBlocks(items,queries){
  if(!Array.isArray(items))throw 'apiFormat';
  const selected=[];
  for(const block of items){
    if(!block||typeof block.obj_type!=='string')continue;
    const raw=String(block.interval_id);
    const interval_id=/^\d{5}$/.test(raw)?'0'+raw:raw;
    if(queries.some(q=>q.obj_type===block.obj_type&&q.interval_id===interval_id))
      selected.push({...block,interval_id});
  }
  return selected;
}
// Fold only standard UUID representations. Never case-fold opaque strings,
// round numeric IDs or infer identity by stripping prefixes.
function profileID(raw){
  const id=objectID(raw);
  if(!id)return null;
  if(/^(?:[\da-f]{32}|[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12})$/i.test(id))
    return id.replace(/-/g,'').toLowerCase();
  return id;
}
function identityProblem(items,student,excluded,aliases,matched){
  const primary=profileID(student);
  const check=(row,where)=>{
    const id=row?.student_id;
    if(id==null)return null;
    if(typeof id==='number'&&!Number.isSafeInteger(id))return 'apiIDPrecision';
    const value=profileID(id);
    if(!value)return 'apiIDInvalid';
    if(value!==primary)return where;
    row.student_id=student;
    return null;
  };
  for(const block of items){
    const conflict=check(block,'apiBlockConflict');
    if(conflict)return conflict;
    if(!Array.isArray(block.data))continue;
    const normalize=row=>{
      if(!row||row.student_id==null||block.student_id!==student)return;
      if(aliases.has(profileID(row.student_id))){
        row.student_id=student;
        matched.add(block);
      }
    };
    for(const row of block.data){
      normalize(row);
      if(Array.isArray(row?.students_test))for(const test of row.students_test)normalize(test);
      const mismatch=check(row,'apiRowConflict');
      if(mismatch==='apiRowConflict')excluded.add(block);
      else if(mismatch)return mismatch;
      if(Array.isArray(row?.periods))for(const period of row.periods){
        normalize(period);
        const issue=check(period,'apiPeriodConflict');
        if(issue)return issue;
      }
    }
  }
  return null;
}
function retryDelay(value,attempt){
  const fallback=attempt===0?900:1800;
  if(!value)return fallback;
  const seconds=/^\d+$/.test(value)?Number(value):(Date.parse(value)-Date.now())/1000;
  return Number.isFinite(seconds)?Math.max(fallback,seconds*1000):fallback;
}
function singleTable(items,type,interval,student){
  if(!Array.isArray(items))return null;
  const found=items.filter(x=>x?.obj_type===type&&String(x.interval_id)===interval);
  const obj=found[0];
  if(found.length!==1||!completeTable(obj)||
     obj.student_id!=null&&String(obj.student_id)!==student)return null;
  return obj.data.every(row=>row&&typeof row==='object'&&
    (row.student_id==null||String(row.student_id)===student))?obj.data:null;
}
// Keep decimal weights exact in Swift. Never synthesize a missing weight.
function apiWeight(raw){
  if(typeof raw!=='string'&&typeof raw!=='number')return null;
  const m=String(raw).match(/^(\d{1,4})(?:[.,](\d+))?$/);
  if(!m)return null;
  const decimal=(m[2]||'').replace(/0+$/,'');
  if(decimal.length>3)return null;
  const scale=10**decimal.length,weight=Number(m[1]+decimal);
  return weight>0&&weight<=1000*scale?{weight,weightScale:scale===1?undefined:scale}:null;
}
function weightedHistory(items,range,student,allowPartial=false,diagnostic={},strict=false){
  const reject=reason=>{diagnostic.reason=reason;return null};
  const uncertain=new Set();
  const snapshots=allowPartial&&range.weeks.every(week=>items.some(x=>x.obj_type==='student_marks'&&x.interval_id===week&&x.student_id===student&&x.data_status==='snapshot'));
  const months='января февраля марта апреля мая июня июля августа сентября октября ноября декабря'.split(' ');
  const known=new Map(),book=new Map(),rows=[];
  for(const week of range.weeks){
    const block=singleTable(items,'student_marks',week,student);
    if(!block){
      const count=items.filter(x=>x.obj_type==='student_marks'&&x.interval_id===week).length;
      return reject(!count?'weekMissing':count>1?'weekDuplicate':'weekInvalid');
    }
    for(const row of block){
      const day=apiDay(row.mark_date),id=objectID(row.marks_id??row.obj_id??row.id);
      if(typeof day!=='string'||!/^20\d\d-\d\d-\d\d$/.test(day)||!Number.isFinite(Date.parse(day))||
         iso(Date.parse(day))!==day||day<range.first||day>range.today)return reject(day<range.first?'older':day>range.today?'future':'dateFormat');
      if(!snapshots&&weekKey(shift(day,-((weekday(day)+6)%7)))!==week)return reject('otherWeek');
      if(typeof id!=='string'||!/^[-\w]{1,60}$/.test(id)||typeof row.subject_name!=='string'||
         row.active===false||row.deleted===true)return reject('idFormat');
      const title=globalThis.OrbitCore.subjectName(clean(row.subject_name));
      const nested=Array.isArray(row.students_test)?row.students_test.filter(m=>objectID(m?.student_id)===student):[];
      const detail=nested.length===1?nested[0]:null;
      if(detail&&row.mark_value1!=null&&String(row.mark_value1)!==String(detail.mark_value1))return reject('nested');
      if(!title)return reject('badSubject');
      const rawWeight=row.weight??detail?.weight;
      const absent=rawWeight==null||rawWeight===''||/^(?:0+)(?:[.,]0+)?$/.test(String(rawWeight));
      const mass=apiWeight(rawWeight)??(strict&&snapshots&&absent?{weight:0,weightMissing:true}:null);
      if(!mass&&!snapshots)return reject('unscopedWeight');
      const group=day+'|'+title.toLowerCase();
      const values=[row.mark_value1??detail?.mark_value1];
      const second=row.mark_value2??detail?.mark_value2;
      if(second!=null&&second!=='')values.push(second);
      if(!values.every(x=>['number','string'].includes(typeof x)&&/^[1-5]$/.test(String(x))))return reject('valueFormat');
      const month=Number(day.slice(5,7)),period=globalThis.OrbitCore.quarter(month);
      const label=typeof row.work_type_description==='string'?clean(row.work_type_description):'';
      const work=label.length<=42&&/^[а-яёА-ЯЁ0-9 №.()–—-]+$/.test(label)?label:undefined;
      const key=JSON.stringify([day,title,values.map(Number),mass,work]);
      // Adjacent weekly snapshots may repeat an unweighted record.
      // Quarantine the affected subject/day, never the entire school year.
      const prior=known.get(id);
      if(prior){
        if(prior.key===key)continue;
        if(!snapshots)return reject('idConflict');
        diagnostic.conflict=true;
        uncertain.add(prior.group);
        uncertain.add(group);
        continue;
      }
      known.set(id,{key,group});
      if(!mass){
        uncertain.add(group);
        continue;
      }
      values.forEach((v,i)=>rows.push({day,title,period,grade:{date:Number(day.slice(8))+' '+months[month-1],
        work,value:Number(v),...mass,workID:id+':'+i}}));
    }
  }
  if(!rows.length||rows.length>2000)return reject('sizeLimit');
  const usable=rows.filter(r=>!uncertain.has(r.day+'|'+r.title.toLowerCase()));
  if(!usable.length)return reject('noUsable');
  collect(book,usable);
  const entries=records(book);
  return {entries,partial:uncertain.size>0,count:usable.length,oldest:usable.map(x=>x.day).sort()[0]};
}
function annualSummary(items,year,student,flags={}){
  const terms=singleTable(items,'student_pmarks',year,student);
  const yearly=singleTable(items,'student_ymarks',year,student);
  if(!terms||!yearly)return null;
  const pages=new Map();
  function add(row,key){
    if(!row||row.student_id!=null&&String(row.student_id)!==student)return false;
    const fact=key==='year'?(row.final_fact??row.fact):row.fact;
    // A forecast for a future quarter does not invalidate completed quarters.
    if(fact==null||fact==='')return true;
    if(typeof row.subject_name!=='string'||!['number','string'].includes(typeof fact))return false;
    let value=String(fact).trim().match(/^([1-5])(?:[.,]0+)?$/)?.[1];
    if(!value&&flags.strict){
      const code=String(fact).trim().toLowerCase().replace(/ё/g,'е').replace(/\.$/,'');
      if(['зач','зачтено','зачет','зч'].includes(code))value='Зач.';
      if(['незач','незачтено','незачет','нз','не зачтено'].includes(code))value='Незач.';
      if(code==='осв')value='Осв.';
      if(code==='н/а')value='Н/А';
    }
    // Never infer a numerical grade from a pass/fail result.
    if(!value){
      if(!flags.fast)return false;
      flags.partial=true;
      return true;
    }
    const title=globalThis.OrbitCore.subjectName(clean(row.subject_name));
    if(!title||/^[1-5]$/.test(value)&&row.fivepoint_fact!=null&&row.fivepoint_fact!==''&&Number(String(row.fivepoint_fact).replace(',','.'))!==Number(value))return false;
    if(!pages.has(key))pages.set(key,{kind:'results',key,rows:[]});
    const rows=pages.get(key).rows;
    if(rows.some(r=>r.title===title))return false;
    rows.push({title,value,status:'official',annualColumn:true});
    return true;
  }
  for(const group of terms){
    if(!Array.isArray(group.periods))return null;
    for(const p of group.periods){
      const description=p?.period_type_description??p?.period_type_descrioption??
        (String(p?.period_type_value)==='1'?'четверть':p?.period_type_value);
      if(!/^[1-4]$/.test(String(p?.period_num))||typeof description!=='string'||!/четверт|^quarter$/i.test(description)||
          !add(p,String(p.period_num)))return null;
    }
  }
  for(const row of yearly)if(!add(row,'year'))return null;
  return pages.size?[...pages.values()]:null;
}
async function boundedJSON(res){
  // Bound decoded bytes as well as the advertised Content-Length.
  let raw='';
  if(res.body?.getReader){
    const reader=res.body.getReader(),decoder=new TextDecoder('utf-8',{fatal:true});
    let size=0;
    try{
      while(true){
        const {done,value}=await reader.read();
        if(done)break;
        size+=value.byteLength;
        if(size>2000000){await reader.cancel();throw 'apiFormat'}
        raw+=decoder.decode(value,{stream:true});
      }
      raw+=decoder.decode();
    }finally{reader.releaseLock()}
  }else raw=await res.text();
  if(raw.length>2000000)throw 'apiFormat';
  try{
    // Do not round numeric identifiers larger than JS's safe integer range.
    return JSON.parse(raw,(key,value,context)=>{
      if(['student_id','kid_id','student_oid','mdm_id','mdm_universal_id','obj_id','lesson_id','homeworks_id','marks_id','id'].includes(key)&&typeof value==='number'&&!Number.isSafeInteger(value)&&
         typeof context?.source==='string'&&/^\d+$/.test(context.source))return context.source;
      return value;
    });
  }catch{throw 'apiFormat'}
}

async function readWeeklyAPI(){
  const run=state,started=Date.now();
  const live=()=>state===run&&!away&&!stopped&&!document.hidden&&safe();
  const note=async(event,code)=>{
    if(state===run&&!away&&!stopped)try{await send('apiEvent',{event,code})}catch{}
  };
  const span=homeworkDates(run.nextMonday);
  const all=run.planOnly?[]:run.onlyDates?.length?span.filter(k=>run.onlyDates.includes(k)):
    run.nextOnly?span.filter(k=>k>=run.nextMonday):span;
  const saved=new Set();
  let plans=0;
  async function request(body,attempt){
    if(!live())throw 'apiStopped';
    const ctrl=new AbortController();
    apiController=ctrl;
    const timer=setTimeout(()=>ctrl.abort(),7000);
    try{
      const path=body?'/api/myschool/v1/datamart':'/api/myschool/v2/auth/student?role=student';
      const options={credentials:'same-origin',mode:'same-origin',redirect:'error',cache:'no-store',
        referrerPolicy:'no-referrer',signal:ctrl.signal,headers:{Accept:'application/json'}};
      if(body){
        options.method='POST';
        options.headers['Content-Type']='application/json';
        options.body=JSON.stringify(body);
      }
      const res=await fetch(location.origin+path,options);
      if(!live())throw 'apiStopped';
      await note('apiHTTP',res.status);
      if(res.status===401)throw 'apiLogin';
      if(res.status===202){
        // A 202 body is provisional, even when it contains plausible rows.
        try{await res.body?.cancel()}catch{}
        return {wait:retryDelay(res.headers.get('retry-after'),attempt)};
      }
      if(!res.ok)throw 'http';
      if(!/application\/(?:[\w.+-]+\+)?json\b/i.test(res.headers.get('content-type')||'')||
         Number(res.headers.get('content-length'))>2000000)throw 'apiFormat';
      const parsed=await boundedJSON(res);
      if(!body)return {value:parsed};
      const items=requestedBlocks(parsed,body);
      // A pending block must never mask a profile conflict in the same JSON response.
      await verify(items,body[0].student_id);
      if(items.some(x=>String(x.data_status).toLowerCase()==='pending'))
        return {wait:retryDelay(res.headers.get('retry-after'),attempt)};
      return {value:items};
    }catch(error){
      if(error==='differentProfile')throw error;
      if(ctrl.signal.aborted)throw 'apiTimeout';
      throw error;
    }finally{
      clearTimeout(timer);
      if(apiController===ctrl)apiController=null;
    }
  }
  async function json(body){
    for(let attempt=0;attempt<3;attempt++){
      const reply=await request(body,attempt);
      if(!live())throw 'apiStopped';
      if(reply.wait===undefined)return reply.value;
      await note('apiPending');
      if(!body||attempt===2||reply.wait>4000||Date.now()-started+reply.wait>25000)
        throw 'apiPendingLimit';
      // Only replay this read-only data query, never a form or a sign-in.
      await new Promise(resolve=>setTimeout(resolve,reply.wait));
      if(!live())throw 'apiStopped';
      await note('apiRetry');
    }
  }
  const excluded=new WeakSet(),matched=new WeakSet(),aliases=new Set();
  // The diagnostic simulator accepts only a small, fixed vocabulary. No field
  // values or dynamically discovered keys are sent to its diagnostic file.
  const shapeKeys=new Map(),shown=new Set();
  async function describe(items,student){
    const labels={student_marks:'marks',student_pmarks:'terms',student_ymarks:'year',
      student_lessons:'plan',student_homeworks_materials:'tasks'};
    for(const block of items){
      const kind=labels[block.obj_type];
      if(!kind||!Array.isArray(block.data)||shown.size>=16)continue;
      const scope=block.student_id==null?'unscoped':profileID(block.student_id)===profileID(student)?'scoped':'different';
      const status=String(block.data_status??'').toLowerCase();
      const tags=[kind,scope,!status?'unspecified':['snapshot','pending','delta','actual'].includes(status)?status:'otherStatus'];
      const rows=block.data.slice(0,500);
      const ids=new Set(rows.map(r=>profileID(r?.student_id)).filter(Boolean));
      if(!rows.length)tags.push('noRows');
      else if(!ids.size)tags.push('noKey');
      else if(ids.size>1)tags.push('mixedKeys');
      else{
        const id=[...ids][0];
        tags.push(id===profileID(student)?'sameKey':'oneKey',/^\d+$/.test(id)?'number':/^[a-f0-9]{32}$/i.test(id)?'uuid':'opaque',
          shapeKeys.has(id)?'matchingField':'noMatch');
        if(shapeKeys.has(id))tags.push(shapeKeys.get(id));
      }
      const some=fn=>rows.some(r=>r&&fn(r));
      if(some(r=>r.id!=null||r.obj_id!=null||r.marks_id!=null||r.homeworks_id!=null||r.lesson_id!=null))tags.push('idPresent');
      if(some(r=>r.weight!=null))tags.push('weightPresent');
      if(some(r=>Array.isArray(r.students_test)&&r.students_test.length))tags.push('nested');
      if(some(r=>r.mark_value1!=null))tags.push('valuePresent');
      if(some(r=>r.subject_name!=null))tags.push('subjectPresent');
      if(some(r=>r.mark_date||r.plan_ready_date||r.start_datetime))tags.push('datePresent');
      if(some(r=>Array.isArray(r.periods)))tags.push('periods');
      if(some(r=>r.fact!=null||r.final_fact!=null))tags.push('factPresent');
      if(kind==='marks'&&rows.length){
        if(some(r=>!/^[-\w]{1,60}$/.test(objectID(r.marks_id??r.obj_id??r.id)??'')))tags.push('idFormat');
        if(some(r=>!apiDay(r.mark_date)))tags.push('dateFormat');
        if(some(r=>!/^\d{1,4}(?:[.,]0+)?$/.test(String(r.weight))))tags.push('weightFormat');
        if(some(r=>!/^[1-5]$/.test(String(r.mark_value1))))tags.push('valueFormat');
        if(some(r=>r.mark_value2!=null&&r.mark_value2!==''&&!/^[1-5]$/.test(String(r.mark_value2))))tags.push('secondFormat');
      }
      if(kind==='tasks'&&rows.length){
        if(some(r=>Array.isArray(r.materials)&&materialURLs(r).length))tags.push('downloadable');
        if(some(r=>Array.isArray(r.materials)&&r.materials.length))tags.push('materials');
        if(some(r=>Array.isArray(r.materials)&&r.materials.some(m=>m?.download_url||m?.file_url||m?.url||m?.link)))tags.push('fileLink');
        if(some(r=>!apiDay(r.plan_ready_date)))tags.push('dateFormat');
        if(some(r=>!r.description||/<[a-z][^>]*>|https?:\/\//i.test(r.description)))tags.push('bodyFormat');
      }
      if(kind==='marks'&&rows.length){
        if(some(r=>r.weight==null||r.weight===''))tags.push('missingWeight');
        if(some(r=>Number(r.weight)===0))tags.push('zeroWeight');
        if(some(r=>Number.isFinite(Number(r.weight))&&!Number.isInteger(Number(r.weight))))tags.push('fraction');
        if(some(r=>!globalThis.OrbitCore.subjectName(clean(r.subject_name||''))))tags.push('badSubject');
        if(some(r=>r.active===false||r.deleted===true))tags.push('inactive');
        if(some(r=>apiDay(r.mark_date)&&weekKey(shift(apiDay(r.mark_date),-((weekday(apiDay(r.mark_date))+6)%7)))!==block.interval_id))tags.push('otherWeek');
      }
      if(kind==='terms'){
        const periods=rows.flatMap(r=>Array.isArray(r?.periods)?r.periods:[]).filter(Boolean);
        if(periods.some(p=>p.fact!=null&&p.fact!==''))tags.push('hasFact');
        if(periods.some(p=>p.fact!=null&&p.fact!==''&&!/^[1-5]$/.test(String(p.fact))))tags.push('badFact');
        if(periods.some(p=>/^(?:зач(?:тено|ёт|ет)?\.?|незач(?:тено|ёт|ет)?\.?|н\/а|осв\.?|зч|нз)$/i.test(String(p.fact).trim())))tags.push('credit');
        if(periods.some(p=>/^(?:0|[-—])$/.test(String(p.fact).trim())))tags.push('placeholder');
        if(periods.some(p=>p.fivepoint_fact!=null))tags.push('fivePoint');
        if(periods.some(p=>!p.subject_name))tags.push('noSubject');
        if(periods.some(p=>!/^[1-4]$/.test(String(p.period_num))))tags.push('badNum');
        if(periods.some(p=>!/четверт|^quarter$/i.test(p.period_type_description??p.period_type_descrioption??(String(p.period_type_value)==='1'?'четверть':p.period_type_value))))tags.push('badType');
        if(periods.some(p=>p.period_type_value!=null))tags.push('hasType');
        if(periods.some(p=>p.period_type_description||p.period_type_descrioption))tags.push('hasDesc');
        if(periods.some(p=>p.fact!=null&&p.fact!==''&&p.fivepoint_fact!=null&&Number(p.fivepoint_fact)!==Number(p.fact)))tags.push('mismatch');
      }
      if(!completeTable(block))tags.push('incomplete');
      const signature=tags.join(' ');
      if(!shown.has(signature)&&live()){
        shown.add(signature);
        await send('simShape',tags);
      }
    }
  }
  async function verify(items,student){
    if(run.inspectShape)await describe(items,student);
    const issue=identityProblem(items,student,excluded,aliases,matched);
    if(issue){await note(issue);throw 'differentProfile'}
    if(items.some(block=>matched.has(block)&&!excluded.has(block)))await note('apiProfileAlias');
    if(items.some(block=>excluded.has(block))){
      await note('apiRowConflict');
      const reasons={student_homeworks_materials:'apiConflictTasks',student_lessons:'apiConflictPlan',
        student_marks:'apiConflictMarks',student_pmarks:'apiConflictAnnual',student_ymarks:'apiConflictAnnual'};
      const affected=items.filter(block=>excluded.has(block));
      for(const reason of new Set(affected.map(block=>reasons[block.obj_type])))if(reason)await note(reason);
      // Keep the table key so duplicate tables cannot pass the uniqueness check.
      for(const block of items)if(excluded.has(block))delete block.data;
    }
  }
  await note('apiStart');
  try{
    await note('apiProfile');
    const people=await json();
    if(!Array.isArray(people))throw 'apiFormat';
    if(people.length>1){
      await note('apiProfiles');
      throw 'differentProfile';
    }
    if(!people.length)throw 'apiProfiles';
    const student=people[0]?.student_id;
    if(typeof student!=='string'||!student.trim()||student.length>160)throw 'apiFormat';
    if(!live())return false;
    if(!await confirmStudent(student)){
      await note('apiLocalConflict');
      throw 'differentProfile';
    }
    // Row keys may use a profile's opaque MDM identifier. Match exactly,
    // only inside a table whose header already matches the primary ID.
    for(const value of [people[0].student_oid,people[0].kid_id,people[0].mdm_id]){
      const alias=profileID(value);
      if(alias&&alias!==profileID(student)&&/^[^\s\x00-\x1f\x7f]{3,160}$/u.test(alias)&&!/^[-0_]+$|^null$|^undefined$/i.test(alias))aliases.add(alias);
    }
    if(run.inspectShape)for(const key of ['student_id','kid_id','student_oid','mdm_id','mdm_universal_id']){
      const id=profileID(people[0][key]);
      if(id)shapeKeys.set(id,({student_id:'primary',student_oid:'oid',kid_id:'kid',mdm_id:'mdm',mdm_universal_id:'universal'})[key]);
    }
    await note('apiProfileOK');
    if(!live())return false;
    const weeks=[];
    for(const monday of [shift(run.nextMonday,-7),run.nextMonday]){
      const dates=all.filter(d=>d>=monday&&d<=shift(monday,4));
      // A weekend has no remaining homework dates this week, but the
      // Monday–Friday lesson template still needs its first import.
      const plan=!run.weekOnly&&monday<run.nextMonday&&run.savedDays.length<5;
      if(!dates.length&&!plan)continue;
      const week=weekKey(monday);
      const types=dates.length?['student_homeworks_materials']:[];
      if(plan)types.push('student_lessons');
      weeks.push({monday,dates,week,types,queries:types.map(obj_type=>({student_id:student,interval_id:week,obj_type}))});
    }
    const range=academicRange(iso(moscowMidnight()));
    const academic=run.weekOnly||run.planOnly?[]:range.weeks.map(interval_id=>({student_id:student,interval_id,obj_type:'student_marks'}));
    if(!run.weekOnly&&!run.planOnly)for(const obj_type of ['student_pmarks','student_ymarks'])
      academic.push({student_id:student,interval_id:range.year,obj_type});
    let batch;
    // Fill gaps on a holiday week from the preceding week in the same batch.
    // Already saved days and days present this week always take priority.
    const earlier=shift(run.nextMonday,-14);
    if(run.fastAPI&&weeks.some(w=>w.types.includes('student_lessons'))&&earlier>=range.first){
      const week=weekKey(earlier);
      weeks.push({monday:earlier,dates:[],week,types:['student_lessons'],
        queries:[{student_id:student,interval_id:week,obj_type:'student_lessons'}]});
    }
    if(run.fastAPI){
      if(!weeks.length&&!academic.length)throw 'apiFormat';
      await note('apiBatch');
      batch=await json([...weeks.flatMap(w=>w.queries),...academic]);
    }
    // A task can be issued in one interval and due in the next. Combine
    // only complete, unambiguous snapshots of this same pupil, by due date.
    const taskType='student_homeworks_materials';
    const taskWeeks=weeks.filter(w=>w.types.includes(taskType));
    const byDue=new Map();
    let joined=run.apiOnly&&taskWeeks.length===2;
    if(joined)for(const {week} of taskWeeks){
      const rows=apiRows(batch,taskType,week,student);
      if(!rows||!batch.some(b=>b.obj_type===taskType&&b.interval_id===week&&
          b.student_id===student&&b.data_status==='snapshot')){joined=false;break}
      for(const row of rows){
        const date=apiDay(row.plan_ready_date);
        const id=objectID(row.homeworks_id??row.obj_id??row.id);
        if(!date||!id||byDue.has(id)&&JSON.stringify(byDue.get(id))!==JSON.stringify(row)){
          joined=false;break;
        }
        byDue.set(id,row);
      }
      if(!joined)break;
    }
    for(const {monday,dates,week,types,queries} of weeks){
      if(!batch)await note('apiWeek');
      const items=batch??await json(queries);
      for(const type of types){
        if(items.some(block=>block.obj_type===type&&block.interval_id===week&&excluded.has(block)))continue;
        const rows=joined&&type===taskType?[...byDue.values()].filter(r=>{
          const day=apiDay(r.plan_ready_date);
          return day>=monday&&day<=shift(monday,6);
        }):apiRows(items,type,week,student);
        if(!rows){await note('apiFormat');continue}
        const hw=type==='student_homeworks_materials';
        // Only a unique, complete, explicitly scoped weekly snapshot can
        // confirm an empty date. A malformed record cannot imply an empty day.
        const emptyAllowed=hw&&run.fastAPI&&items.some(b=>b.obj_type===type&&b.interval_id===week&&
          b.student_id===student&&b.data_status==='snapshot')&&rows.every(r=>{
            const day=apiDay(r.plan_ready_date);
            return day&&day>=monday&&day<=shift(monday,6);
          });
        const keys=hw?dates:[0,1,2,3,4].map(n=>shift(monday,n)).filter(k=>!run.savedDays.includes(weekday(k)));
        for(const key of keys){
          if(!live())throw 'apiStopped';
          let page=apiPage(rows,key,hw?'tasks':'lessons',run.fastAPI,run.apiOnly);
          if(!page&&emptyAllowed&&!rows.some(r=>apiDay(r.plan_ready_date)===key))
            page={kind:'tasks',key,rows:[],parsedCards:true,confirmedEmpty:true};
          if(!page){
            if(hw&&run.inspectShape)await send('simShape',['tasks',rows.some(r=>apiDay(r.plan_ready_date)===key)?'bodyFormat':'otherWeek']);
            continue;
          }
          const reply=await send('apiPage',page);
          if(!live())throw 'apiStopped';
          if(!reply?.ok){await note('apiRejected');continue}
          if(hw){
            saved.add(key);
            if(page.confirmedEmpty)(run.report.noTasks??=[]).push(key);
            else (run.report.taskDates??=[]).push(key);
            run.report.tasks+=page.rows.length;
          }else{
            run.savedDays.push(weekday(key));
            (run.report.planDates??=[]).push(key);
            run.report.days++;plans++;
            learnCourses(page.rows.map(r=>r.title));
          }
        }
      }
    }
    if(!run.weekOnly&&!run.planOnly&&live()){
      if(!batch)await note('apiAcademic');
      const items=batch??await json(academic);
      if(!live())throw 'apiStopped';
      const diagnostic={};
      const history=weightedHistory(items,range,student,run.fastAPI,diagnostic,run.apiOnly);
      if(run.inspectShape&&history?.partial)await send('simShape',['marks',diagnostic.conflict?'idConflict':'missingWeight']);
      if(run.inspectShape&&!history&&diagnostic.reason)await send('simShape',['marks',diagnostic.reason]);
      if(history&&(await send(history.partial?'apiPartialGrades':'apiGrades',history.entries))?.ok){
        run.apiGrades=true;
        run.report.gradeRows=history.count;
        run.report.oldest=history.oldest;
        run.report.subjects=new Set(history.entries.map(x=>x.title)).size;
        await note(history.partial?'apiMarksPartial':'apiMarksOK');
      }else {
        await note(history?'apiMarksRejected':'apiMarksIncomplete');
        if(!run.fastAPI)await note('apiMarksWeb');
      }
      if(!live())throw 'apiStopped';
      const flags={fast:run.fastAPI,strict:run.apiOnly};
      const summary=annualSummary(items,range.year,student,flags);
      if(summary&&(await send(flags.partial?'apiPartialAnnual':'apiAnnual',summary))?.ok){
        run.apiAnnual=true;
        run.report.results=summary.reduce((n,page)=>n+page.rows.length,0);
        await note(flags.partial?'apiAnnualPartial':'apiAnnualOK');
      }else {
        await note(summary?'apiAnnualRejected':'apiAnnualIncomplete');
        if(!run.fastAPI)await note('apiAnnualWeb');
      }
    }
  }catch(e){
    // One endpoint can reject a valid browser session. Stop making API
    // requests and let the normal access gate check the actual diary page.
    if(e==='differentProfile'){
      if(live()){state=null;stopped=true;await send('differentProfile')}
      return false;
    }
    if(e==='apiLogin'){run.verifyAccess=true;await note('apiUnauthorized')}
    else if(e!=='http')await note(['apiProfiles','apiTimeout','apiFormat','apiStopped','apiPendingLimit'].includes(e)?e:'apiNetwork');
  }
  if(!live())return false;
  run.requested=all.filter(k=>!saved.has(k));
  run.rechecked=[];
  await note('apiTasks',saved.size);
  await note('apiPlan',plans);
  if(run.requested.length)await note(run.fastAPI?'apiUnverified':'apiFallback',run.requested.length);
  await note('apiElapsed',Math.min(60000,Math.max(0,Date.now()-started)));
  if(!run.fastAPI&&(saved.size||plans))publish();
  return live();
}

async function agenda(nodes){
  const saved=state.savedDays.length;
  const needPlan=saved<5&&!state.planAttempted;
  if(!needPlan&&state.requested?.length===0)return await go('toResults',pick(nodes,'Оценки'));
  const section=needPlan?'schedule':'tasks';
  const el=pick(nodes,needPlan?'Расписание':'Задания');
  if(!el&&needPlan){
    state.report.planIssue='page';failed();
    if(state.requested?.length===0)return await go('toResults',pick(nodes,'Оценки'));
    return await go('tasks',pick(nodes,'Задания'));
  }
  return await go(section,el);
}
function assignmentView(p){
  const lines=p.taskLines;
  // Only a date heading before the first card can override the selected day.
  // A date written by the teacher inside the assignment belongs to its body.
  const start=lines.findIndex(s=>course(s));
  const headings=start<0?lines:lines.slice(0,start);
  const dates=headings.map(s=>dateLabel(s)).filter(Boolean);
  const items=tasks(lines,p.chosen,Date.now(),true,p.bodyIndices);
  const page=items.find(item=>item.key===p.chosen);
  if(page)page.parsedCards=true;
  const dated=dates.includes(p.chosen);
  const conflict=dates.length>0&&!dated;
  const pending=lines.some(t=>/^(?:идет загрузка|идёт загрузка|загрузка|загружаем|загружаются|попробуйте|произошла ошибка|нет соединения|не удалось|нет подключения|сервис временно недоступен|ошибка загрузки)|сбросить фильтр|измените фильтр|по вашему запросу|с выбранными фильтрами/i.test(t));
  const signals=lines.filter(t=>noHomework(t)).length;
  const titles=lines.filter(t=>course(t)).length;
  const splitLabel=lines.some((t,i)=>i+1<lines.length&&noHomework(t+' '+lines[i+1]));
  const emptyCards=titles>0&&lines.every((t,i)=>{
    if(!course(t))return true;
    const end=lines.findIndex((v,j)=>j>i&&course(v));
    const body=lines.slice(i+1,end<0?undefined:end);
    return body.some(noHomework)||noHomework(body.join(' '));
  });
  const empty=!pending&&!page&&!conflict&&(
    titles===0 ? signals>0||splitLabel : emptyCards);
  // Save just a small fingerprint in the navigation state, never the text.
  const text=JSON.stringify(items.flatMap(item=>item.rows));
  let hash=0;
  for(let i=0;i<text.length;i++)hash=(Math.imul(31,hash)+text.charCodeAt(i))|0;
  return {page:pending?null:page,empty,dated,conflict,stamp:empty?'empty':items.length?'hw'+hash:null};
}
function promptDate(key){
  const d=new Date(key+'T00:00:00Z');
  banner('В календаре заданий выбери '+d.toLocaleDateString('ru-RU',{day:'numeric',month:'long',timeZone:'UTC'})+'. Дальше проверю будни.');
}

// No form values or raw messages leave the page. A generic outage or
// a request to choose a profile must not invalidate a working session.
function accessProblem(lines){
  const words=lines.slice(0,14).map(t=>clean(t).toLowerCase());
  if(words.some(t=>/^(?:для (?:корректной работы|доступа)[^.!?]{0,80} )?(?:пожалуйста,? )?(?:отключите|выключите) (?:vpn|впн)(?:[.! ,]|$)/i.test(t)))return 'vpn';
  if(words.some(t=>/^(?:нет подключения к (?:сети|интернету)|сервис временно недоступен|ошибка соединения|не удалось подключиться к серверу|(?:502|503|504) .{1,70})[.!]?$/.test(t)))return 'connection';
  if(words.some(t=>/^(?:выберите профиль|выберите ученика|подтвердите, что вы не робот)[.!]?$/.test(t)))return 'portal';
  if(words.some(t=>/^(?:войти через госуслуги|вход в госуслуги|подтвердите вход|код из смс|сессия истекла|время сеанса истекло)[.!]?$/.test(t)))return 'login';
  return null;
}

let checkingProblem=null,problemSince=0;
function stableProblem(problem){
  if(problem!==checkingProblem){checkingProblem=problem;problemSince=Date.now()}
  return Date.now()-problemSince>=1600;
}
async function tick(){
  if(!state||away||stopped)return;
  if(working){pause(500);return}
  if(!safe()&&validURL(location)&&document.body&&(state.quiet||state.resumeLogin)){
    if(!stableProblem('form')){pause(250);return}
    state=null;stopped=true;await send('login');return
  }
  if(!safe()||Date.now()>state.until){await finish(true);return}
  if(document.hidden){pause(900);return}
  working=true;
  try{
    // Both API paths can use the current trusted school document. A 401
    // must reach the native session check before any page fallback.
    if(state.apiOnly||state.fastAPI){
      const current=state;
      if(!current.useAPI||current.phase!=='start'||current.fileDay)return await finish(true);
      current.useAPI=false;
      banner('Обновляю через API');
      const ok=await readWeeklyAPI();
      if(state!==current||away||stopped)return;
      if(current.verifyAccess){
        // Ask the native owner to reopen the normal feed once. Never submit a form.
        stopped=true;state=null;await send('apiAccessDenied');return;
      }
      return await finish(!ok);
    }
    const nodes=content(),p=pageShape(nodes);
    const problem=accessProblem(p.lines);
    if(problem){
      if(state.quiet||state.resumeLogin){
        if(!stableProblem(problem)){pause(250);return}
        stopped=true;state=null;await send(problem);return
      }
      await finish(true);return
    }
    checkingProblem=null;
    const signature=p.lines.join('|')+'#'+p.chosen+'#'+p.period;
    const expired=Date.now()-state.entered>(reading?85000:8500);
    if(last!==signature){last=signature;since=Date.now()}
    const stable=state.quiet?(state.phase==='start'||state.phase==='grades'?520:350):800;
    if((!reading&&Date.now()-since<stable)||document.querySelector('[aria-busy=true]')){
      if(!expired){pause();return}
      if(document.querySelector('[aria-busy=true]')){await finish(true,'Страница ещё загружается.');return}
    }
    const nav=text=>pick(nodes,text);
    const advance=async (next,text)=>{const el=nav(text);if(!el)failed();await go(next,el)};
    const again=()=>{if(!expired){pause();return true}failed();return false};
    const phase=state.phase;
    if(state.verifyAccess){
      if(!nav('Оценки')||!nav('Задания')){
        if(!expired){pause(250);return}
        return await finish(true);
      }
      state.verifyAccess=false;
      await send('apiEvent',{event:'apiWebConfirmed'});
      if(!state||stopped||away||!safe())return;
    }
    if(phase==='resetTasks'){
      if((p.isTasks||!nav('Задания'))&&!expired){pause();return}
      return await advance('tasks','Задания');
    }
    if(phase==='start'&&state.useAPI&&!state.fileDay&&!state.planOnly){
      if(!state.fastAPI&&!nav('Задания')&&!nav('Оценки')&&!expired){pause();return}
      state.useAPI=false;
      banner('API · проверяю дневник');
      const current=state;
      if(!await readWeeklyAPI()){
        if(state===current&&!away&&!stopped)await finish(true);
        return;
      }
      // Check for a real sign-in screen before falling back to web controls.
      last='';since=0;state.entered=Date.now();pause(50);return;
    }
    if(phase==='start'&&state.weekOnly&&state.requested?.length===0)return await finish();
    if(phase==='start'&&(state.weekOnly||state.planOnly)){
      const section=state.planOnly?'schedule':'tasks';
      if((state.planOnly?p.isPlan:p.isTasks)&&(p.map.size||grid(nodes)))return await go(section);
      const label=state.planOnly?'Расписание':'Задания';
      if(!nav(label)&&!expired){pause();return}
      return await advance(section,label);
    }
    if(phase==='start'){
      banner('Открываю оценки');
      if(!state.apiGrades&&!nav('Оценки')&&again())return;
      if(/^\/school\/feed\/?$/.test(location.pathname)){
        const items=feed(p.lines);
        if(items.length) {
          for(let offset=0;offset<items.length;offset+=20) {
            if(!state||!safe()||away)return;
            const r=await send('feed',items.slice(offset,offset+20));
            if(!r?.ok)failed();
          }
        }
      }
      // Use the main navigation while it is available. Subject detail
      // pages can hide the timetable tab, and grade scans may take a while.
      if(state.savedDays.length<5&&!state.planAttempted&&(p.isPlan||nav('Расписание'))){
        state.planAttempted=true;
        state.beforeGrades=true;
        banner('Сохраняю расписание на iPhone');
        return await go('schedule',p.isPlan?null:nav('Расписание'));
      }
      if(state.apiGrades)return await agenda(nodes);
      return await go('grades',p.isGrades||p.isStats?null:nav('Оценки'));
    }
    if(phase==='grades'){
      if(!p.isGrades&&!p.isStats&&!reading){if(again())return;return await agenda(nodes)}
      if((p.isGrades||reading)&&!state.done.length){
        if(p.isTasks||p.isPlan||p.isResults||p.isStats)return await finish(true);
        return await scanGrades(nodes,p);
      }
      return await go('stats',p.isStats?null:nav('Статистика'));
    }
    if(phase==='stats'){
      if(!p.isStats){if(again())return;return await agenda(nodes)}
      const list=[...new Set(p.lines.map(course).filter(Boolean))].filter(name=>!state.done.includes(name));
      if(!list.length&&!state.done.length&&again())return;
      if(list.length&&state.done.length<35){
        const name=list[0];state.wanted=name;state.done.push(name);
        banner('Оценки · '+name);
        const el=nav(name);
        if(!el){failed();return await go('stats')}
        return await go('subject',el);
      }
      return await agenda(nodes);
    }
    if(phase==='subject'){
      const data=inspect().record;
      if(data?.title===state.wanted){
        const reply=await send('save',data);
        if(!state)return;
        if(reply?.ok)state.report.subjects++;else if(reply?.shorter)failed();else throw Error('save');
      }else if(again())return;
      if(p.isStats)return await go('stats');
      if(nav('Назад'))return await go('stats',nav('Назад'));
      return await advance('grades','Оценки');
    }
    if(['schedule','tasks','date','calendar'].includes(phase)){
      const hw=state.section==='tasks';
      const done=async()=>{
        if(!hw){
          if(state.planOnly)return await finish();
          if(state.beforeGrades){
            delete state.beforeGrades;
            publish();
            if(state.apiGrades)return await agenda(nodes);
            return await advance('grades','Оценки');
          }
          if(state.requested?.length===0)return await advance('toResults','Оценки');
          return await advance('tasks','Задания');
        }
        publish();
        if(state.weekOnly)return await finish();
        return await advance('toResults','Оценки');
      };
      const miss=reason=>{
        if(hw){
          state.report.taskIssue??=reason;
          state.report.calendarHelp=true;
        }else state.report.planIssue??=reason;
        failed();
      };
      if(!(hw?p.isTasks:p.isPlan)&&!(hw&&phase==='calendar')){
        if(!expired){pause();return}
        miss('page');return await done();
      }
      const first=state.nextMonday;
      if(phase==='schedule'||phase==='tasks'){
        if(!p.map.size&&!expired){pause();return}
        state.calendarUsed=false;
        state.previousRows=null;
        if(!hw){
          // The timetable repeats. One source date per missing weekday is enough.
          // Stay in the strip that is already on screen, even on Sundays.
          state.queue=[];
          for(let index=1;index<=5;index++){
            if(state.savedDays.includes(index)&&!state.planOnly)continue;
            const key=[...p.map.keys()].sort().find(k=>weekday(k)===index);
            if(key)state.queue.push(key);
            else miss('strip');
          }
        }else{
          const days=state.requested;
          if(!p.map.size){
            // Compatibility with a dated list layout. Never infer a due date
            // from a feed timestamp or use an unselected day's text.
            const dated=tasks(p.lines,null).filter(x=>days.includes(x.key));
            if(dated.length)await savePages(dated);
            if(!state)return;
            if(dated.length<days.length)miss('strip');
            return await done();
          }
          // If the user already picked Monday, keep that week on screen.
          const nextOpen=(p.chosen&&p.chosen>=first)||!!grid(nodes);
          if(state.onlyDates?.length&&nextOpen&&days.some(k=>k<first)&&!state.resetStrip&&nav('Лента')){
            state.resetStrip=true;
            return await go('resetTasks',nav('Лента'));
          }
          state.queue=days.filter(k=>k>=first||!nextOpen);
          // Retrying Tuesday to Friday may still require the calendar to
          // reach that week. In that case Monday is only a navigation step.
          const entry=state.queue.findIndex(k=>k>=first);
          if(entry!==-1&&state.queue[entry]!==first&&!p.map.has(state.queue[entry]))
            state.queue.splice(entry,0,first);
        }
      }else if(phase==='calendar'){
        let g=grid(nodes);
        let digits=[];
        if(!g||!gridTarget(g,first)){
          digits=calendarDigits();
          const panel=panelCalendar(first,p.map);
          const visual=panel||visualCalendar(nodes,first,digits);
          if(visual)g=visual;
          state.report.calendarNumbers=Math.max(state.report.calendarNumbers||0,digits.length);
          if(visual)state.report.calendarMethod=panel?'panel':'columns';
        }
        if(g&&!state.report.calendarMethod)state.report.calendarMethod='grid';
        // A carousel can expose future chips while the previous week is still active.
        const switched=p.chosen>=first&&p.chosen<=shift(first,6)&&p.map.has(first);
        if(p.isTasks&&switched&&(!g||p.chosen===first)){
          state.report.calendarConfirmed=true;
          state.altDate=null;
          if(state.requested.includes(first))state.queue.unshift(first);
        }else{
          if(g){
            const month=g.year+'-'+g.month;
            const same=state.gridStep===month;
            const target=gridTarget(g,first);
            const isDay=first.slice(0,7)===g.year+'-'+String(g.month+1).padStart(2,'0');
            if(!state.altDate&&target&&(!same||(isDay&&state.attempts<2&&Date.now()-state.entered>=1250))){
              state.attempts=same?state.attempts+1:1;
              state.gridStep=month;
              state.triedDay=isDay;
              if(isDay)state.report.calendarTapped=true;
              banner(isDay?'Задания · выбираю понедельник':'Задания · переключаю месяц');
              return await go('calendar',target,isDay?state.attempts:0);
            }
          }
          // Some pickers ignore taps on Monday (first column under the
          // floating control). Reach the same week via another verified
          // weekday, then explicitly select Monday in the top strip.
          if(g&&!state.altDate&&Date.now()-state.entered>=1550){
            const month=g.year+'-'+String(g.month+1).padStart(2,'0');
            for(const offset of [1,2,3,4]){
              const alt=shift(first,offset);
              if(!alt.startsWith(month+'-'))continue;
              const cell=gridTarget(g,alt);
              if(!cell)continue;
              state.altDate=alt;
              banner('Открываю нужную неделю через соседний будний день');
              return await go('calendar',cell,1);
            }
          }
          const age=Date.now()-state.entered;
          if(!g&&!state.triedDay&&!state.reopened&&digits.length<20&&age>=1550){
            const icon=opener(p.map);
            if(icon&&!/close|закрыть/i.test(descriptor(icon))&&icon.getAttribute('aria-expanded')!=='true'){
              state.reopened=true;state.report.calendarRetry=true;
              retryCalendar(icon);pause(400);return;
            }
          }
          if(age<5600){pause(250);return}
          if(!state.quiet&&age<35000){
            promptDate(first);pause(500);return;
          }
          const numeric=Math.max(digits.length,nodes.filter(n=>dayNumber.test(n.text)).length);
          miss(state.triedDay?'tap':g?'grid':numeric>=20?'layout':state.foundOpener?'open':'noIcon');
          return await done();
        }
      }else{
        const key=state.wanted;
        if(!p.map.has(key)||p.chosen!==key){
          if(!expired){pause();return}
          if(hw&&key===first&&!state.calendarUsed){
            state.calendarUsed=true;
            const popup=grid(nodes);
            const button=popup?null:opener(p.map);
            state.foundOpener=!!button||!!popup;
            return await go('calendar',button);
          }
          miss('selection');
        }else{
          const section=hw?assignmentView(p):null;
          const signature=hw?section.stamp:scheduleSignature(p.lines);
          const unchanged=state.previousRows&&state.previousRows===signature;
          if(unchanged&&Date.now()-state.entered<2800){pause(250);return}
          if(hw){
            // A changed header alone is not proof that the old list is gone.
            if(section.conflict||(unchanged&&!section.dated&&!section.empty)){
              if(!expired){pause(400);return}
              miss('stale');
            }else if(section.page){
              if(state.fileDay===key)return await showAssignment(nodes,key,section.page);
              await savePages([section.page]);
              if(!state)return;
            }else if(section.empty){
              if(Date.now()-since<900&&!expired){pause(250);return}
              await savePages([{kind:'tasks',key,rows:[],confirmedEmpty:true}]);
              if(!state)return;
            }else{
              // One extra pass within this same week. Never repeat the entire
              // import and never treat an unrecognised page as an empty day.
              const repeat=state.rechecked.includes(key);
              if(!expired&&(repeat||Date.now()-state.entered<4100)){pause(350);return}
              if(!repeat){
                state.rechecked.push(key);
                const boundary=state.queue.findIndex(k=>(k<first)!==(key<first));
                state.queue.splice(boundary<0?state.queue.length:boundary,0,key);
              }else miss('homework');
            }
          }else{
            const pages=p.pages();
            if(pages.length){
              await savePages(pages);
              if(!state)return;
            }else{
              if(signature!=='empty'&&!expired){pause();return}
              miss('lessons');
            }
          }
        }
      }
      while(state.queue.length){
        const key=state.queue.shift(),chip=p.map.get(key);
        if(weekday(key)<1||weekday(key)>5)continue;
        state.wanted=key;
        if(hw&&key===first&&!state.calendarUsed&&p.chosen!==first){
          const popup=grid(nodes);
          const calendarButton=popup?null:opener(p.map);
          const box=chip?.el.getBoundingClientRect();
          const offscreen=box&&(box.right<=0||box.left>=(globalThis.innerWidth||430));
          if(calendarButton||popup||!chip||(offscreen&&!chip.el.scrollIntoView)){
            state.calendarUsed=true;
            state.previousRows=assignmentView(p).stamp;
            banner('Задания · открываю календарь');
            const button=calendarButton;
            state.foundOpener=!!button||!!popup;
            return await go('calendar',button);
          }
        }
        if(hw&&!state.requested.includes(key))continue;
        if(!chip){miss('strip');continue}
        const retry=hw&&state.rechecked.includes(key);
        banner((retry?'Повторная проверка':hw?'Задания':'Расписание')+' · '+key.split('-').reverse().join('.'));
        if(phase!=='calendar'||key!==p.chosen)
          state.previousRows=key===p.chosen?null:hw?assignmentView(p).stamp:scheduleSignature(p.lines);
        if(key!==p.chosen&&chip.el.scrollIntoView)chip.el.scrollIntoView({block:'nearest',inline:'center',behavior:'instant'});
        return await go('date',key===p.chosen&&!retry?null:chip.el);
      }
      return await done();
    }
    if(phase==='toResults'){
      if(!p.isGrades||!nav('Итоговые')){if(again())return;return await finish()}
      banner('Проверяю итоги');
      return await advance('results','Итоговые');
    }
    if(phase==='results'||phase==='term'){
      if(!p.isResults){if(again())return;return await finish()}
      if(phase==='results'){
        if(!p.terms.size){
          const grid=p.pages().filter(page=>page.rows.every(r=>r.annualColumn));
          if(grid.length)await savePages(grid);
          else if(again())return;
          return await finish()
        }
        // Preserve the currently selected quarter as the first read.
        const first=p.period;
        state.queue=[...p.terms.keys()].filter(k=>k!==first);
        if(first)state.queue.unshift(first);
        // Read the annual matrix last, so its columns can fill gaps.
        if(state.queue.includes('year'))state.queue=state.queue.filter(k=>k!=='year').concat('year');
      }else{
        if(p.period!==state.wanted){if(again())return}
        else {
          const pages=p.pages();
          if(pages.length)await savePages(pages);
          else if(!p.lines.some(s=>/нет (?:итоговых )?оценок|оценок нет|нет данных|не выставлены/i.test(s))&&again())return;
          if(!state)return;
        }
      }
      while(state.queue.length){
        const key=state.queue.shift(),chip=p.terms.get(key);
        if(!chip){failed();continue}
        state.wanted=key;banner(key==='year'?'Итоги года':'Итоги · '+key+' четверть');
        return await go('term',key===p.period?null:chip.el);
      }
      return await finish();
    }
  }catch{await finish(true,'Не удалось завершить чтение. Проверь доступ к дневнику.')}
  finally{working=false}
}
async function start(s){
  if(state||!safe()||document.hidden)return false;

  checkingProblem=null;
  reading=null;stopped=false;state=s||newState();last='';since=0;
  state.savedDays??=[];state.nextMonday??=iso(monday());
  banner('Обновляю дневник. Оставь окно открытым.');
  pause(state.quiet?110:250);return true;
}
function canResume(){
  if(!stopped||state||away||document.hidden||!safe())return false;
  const nodes=content();
  return !accessProblem(nodes.map(n=>n.text))&&!!pick(nodes,'Оценки')&&!!pick(nodes,'Задания');
}
globalThis.OrbitSync={start,returnToFeed,canResume,prepareFiles,clickFile,stop:()=>finish(true)};
addEventListener('pagehide',()=>{apiController?.abort();away=true;clearTimeout(timer);state=null;reading=null});
async function boot(restart=false){
  if(restart&&!state&&!away)stopped=false;
  if(!safe()||document.hidden||state||stopped)return;
  try{
    const reply=await send('resume');
    if(reply?.ok&&reply.run){
      learnCourses(reply.courses);
      const routeState=reply.route&&!reply.apiOnly?JSON.parse(reply.route):newState();
      routeState.apiOnly=reply.apiOnly===true;
      routeState.quiet=reply.quiet===true;
      routeState.resumeLogin=reply.resumeLogin===true;
      routeState.weekOnly=reply.weekOnly===true;
      if(routeState.weekOnly&&/^20[0-9]{2}-[0-9]{2}-[0-9]{2}$/.test(reply.fileDay||''))routeState.fileDay=reply.fileDay;
      if(!reply.route||routeState.apiOnly){
        routeState.planOnly=reply.planOnly===true;
        routeState.useAPI=reply.useAPI===true&&(!routeState.planOnly||routeState.apiOnly)&&!reply.fileDay;
        routeState.inspectShape=reply.inspectShape===true;
        routeState.fastAPI=routeState.useAPI&&(routeState.apiOnly||(routeState.quiet&&!routeState.weekOnly&&reply.fastAPI===true));
        routeState.nextOnly=routeState.weekOnly&&reply.nextOnly===true;
        if(routeState.weekOnly&&Array.isArray(reply.onlyDates))
          routeState.onlyDates=reply.onlyDates.slice(0,10);
        routeState.savedDays=routeState.planOnly?[]:[1,2,3,4,5].filter(n=>Array.isArray(reply.savedDays)&&reply.savedDays.includes(n));
        if(!routeState.weekOnly&&!routeState.planOnly)routeState.report.reused=routeState.savedDays.length;
        routeState.nextMonday=iso(monday());
      }
      await start(routeState);
    }
  }catch{}
}
document.addEventListener?.('visibilitychange',()=>{if(!document.hidden&&!state&&!stopped&&!away)boot()});
addEventListener('pageshow',()=>{if(away){away=false;boot()}});
globalThis.OrbitSync.boot=boot;
boot();
})()
