'use strict';
// In-memory DOM fixtures. No network, authentication or school data needed.
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs'),path=require('node:path');
const src=n=>fs.readFileSync(path.join(__dirname,'..','Portal',n+'.js'),'utf8');
const day=Date.UTC(2026,11,13,9);
const plain=x=>JSON.parse(JSON.stringify(x));
const env={};
vm.runInNewContext(src('core'),env);
const c=env.OrbitCore;
const lessons=['РОВ','08:00—08:40','ДЗ','Обществознание','08:50—09:30','ДЗ','Русский язык','09:50—10:30','ДЗ','Физическая культура','10:50—11:30','Физика','11:40—12:20','ДЗ','Англ. яз.','12:30—13:10','ДЗ','Алгебра','13:20—14:00','ДЗ'];
const parsed=c.lessonRows(lessons);
assert.equal(parsed.length,7);
assert.equal(parsed[0].start,480);assert.equal(parsed.at(-1).end,840);
assert.equal(parsed.filter(x=>x.homework).length,6);
assert.equal(c.calendarDate('14 пн',day),'2026-12-14');
assert.equal(c.calendarDate('14 вс',day),null);
assert.equal(c.calendarDate('1 пт',Date.UTC(2026,11,31)),'2027-01-01');
assert.equal(c.dateLabel('Завтра, 14 декабря',day),'2026-12-14');
assert.equal(c.dateLabel('31 февраля',day),null);
const friday = c.tasks(['География','Подготовить карточки','Индивидуальный проект','Индивидуальные задания','История','§5, стр. 41-49','к 17.12','Труд','Повторить записи в тетради'],'2026-12-18',day,true);
assert.equal(friday.length,1);assert.equal(friday[0].key,'2026-12-18');assert.equal(friday[0].rows.length,4);
assert.ok(friday[0].rows[2].text.includes('к 17.12'));
assert.equal(c.tasks(['Физика','файл.pdf'],'2026-12-18',day,true)[0].rows[0].attachment,true);
assert.equal(c.tasks(['Алгебра','§ 12'],null,day).length,0);
assert.deepEqual(plain(c.tasks(['На 14 декабря','Физика','§ 15','Упражнение 2','файл.pdf','Лента','Оценки'],null,day)),[{kind:'tasks',key:'2026-12-14',rows:[{title:'Физика',text:'§ 15\nУпражнение 2',attachment:true}]}]);
assert.equal(c.results(['Итоговые оценки','5','Алгебра'],'2')[0].rows[0].status,'unknown');
assert.equal(c.results(['Итоговые оценки','Итоговые оценки выставлены','5','Алгебра'],'1')[0].rows[0].status,'official');
assert.equal(c.results(['Итоговые оценки','Прогноз','5','Алгебра'],'2')[0].rows[0].status,'forecast');
assert.equal(c.results(['Итоговые оценки','5','Алгебра'],null).length,0);
const feedSample=['Сегодня, 13 декабря','Пока нет уведомлений','11 декабря','домашние задания','17:43','Россия МГ','не задано','оценки','17:30','4','30','Литература','Ответ на уроке','10 декабря','домашние задания','16:31','Англ. яз.','повторить неправильные глаголы','оценки','15:36','5','15','География','Ответ на уроке'];
const events=plain(c.feed(feedSample,day));
assert.deepEqual(events,[
  {kind:'grade',day:'2026-12-11',title:'Литература',value:4,weight:30,body:'Ответ на уроке',clock:'17:30'},
  {kind:'homework',day:'2026-12-10',title:'Англ. яз.',clock:'16:31',body:'повторить неправильные глаголы'},
  {kind:'grade',day:'2026-12-10',title:'География',value:5,weight:15,body:'Ответ на уроке',clock:'15:36'}
]);
assert.equal(c.feed(['Оценки','4','30','Литература'],day).length,0);
const url='https://www.gosuslugi.ru/school/feed';
function node(...items){
  const n={isConnected:true,innerText:'',className:'',leaves:[],style:{},click(){},closest(){return null},matches(s){return !!this.chosen&&s.includes('aria-selected')},checkVisibility(){return true},
    getClientRects(){return [1]},getBoundingClientRect(){return {width:50,height:42}},querySelector(){return null},
    append(...children){if(children[0])children[0].nextElementSibling=children[1]},appendChild(){},attachShadow(){return node()},setAttribute(){},remove(){this.isConnected=false}};
  for(const item of items){
    if(typeof item==='string'){n.leaves.push({nodeValue:item,parentElement:n})}
    else {item.parentElement=n;n.leaves.push(...item.leaves)}
  }
  n.innerText=n.leaves.map(t=>t.nodeValue).join(' ');
  return n;
}
async function run(mode){
  let now=day,cb,clicks=[],records=[],pages=[],reports=[],active=13,term="2",claim=true,screen='Лента';
  class Clock extends Date {static now(){return now}}
  const location=new URL(url);
  const doc={hidden:false,body:node(),createElement:()=>node(),querySelector(sel){return sel.includes('password')&&mode==='password'},createTreeWalker(el){let index=0;return {nextNode(){return el.leaves[index++]}}}};
  function btn(label,target,chosen=false){
    const x=node(label);
    x.chosen=chosen;
    x.click=()=>{clicks.push(target);render(target)};
    return x;
  }
  function render(title){
    screen=title;
    let body;
    if(title==='Лента')body=feedSample;
    if(title==='Оценки')body=['Оценки',btn('Статистика','Статистика'),btn('Итоговые','Итоговые')];
    if(title==='Статистика')body=['Статистика','2 четверть','Все предметы','Средний балл',btn('Алгебра','Алгебра'),'4.5',btn('Геометрия','Геометрия'),'4.5'];
    if(['Алгебра','Геометрия'].includes(title)){
      const pair=(a,b)=>node(node(String(a)),node(String(b)));
      body=[btn('Назад','Статистика'),title,'2 четверть','4.5','Средний балл',pair(5,20),pair(5,15),pair(5,10),pair(5,15),pair(4,30)];
    }
    if(title==='Расписание'||typeof title==='number'){
      if(typeof title==='number')active=title;
      body=['Расписание',btn('13 вс',13,active===13),btn('14 пн',14,active===14),btn('15 вт',15,active===15),...['16 ср','17 чт','18 пт','19 сб','20 вс'].map((s,i)=>btn(s,i+16,active===i+16)),
            ...(active===13||active>15?['Выходной']:active===14?lessons:['Труд','08:00','—','08:40','ДЗ'])];
    }
    if(title==='Задания')body=['Задания','Завтра, 14 декабря','Алгебра','Решить № 84','Физика','§ 17','15 декабря','Геометрия','Теорема 5'];
    if(['Итоговые','1','year'].includes(title)){
      if(title!=='Итоговые')term=title;
      body=['Итоговые оценки','9 класс',btn('1 чт.','1',term==='1'),btn('2 чт.','2',term==='2'),btn('Год','year',term==='year'),
       ...(term==='2'?['Сейчас показан прогноз итоговой оценки','4.45','Алгебра','4','Геометрия']:term==='1'?['Итоговые оценки выставлены','5','Алгебра']:['Нет данных'])];
    }
    doc.body=node(...body,btn('Лента','Лента'),btn('Расписание','Расписание'),btn('Задания','Задания'),btn('Оценки','Оценки'));
  }
  let route='',sent=[];
  const postMessage=async({command,payload})=>{
    if(command==='resume')return {ok:true,run:claim,route};
    const value=payload?JSON.parse(payload):null;
    if(command==='route')route=payload;
    if(command==='feed')sent.push(...value);
    if(command==='save')records.push(value);
    if(command==='page')pages.push(value);
    if(command==='report'){reports.push(value);route=''}
    return {ok:true};
  };
  const runPage=()=>{
    const ctx=vm.createContext({document:doc,location,URL,Date:Clock,window:{webkit:{messageHandlers:{orbit:{postMessage}}}},NodeFilter:{SHOW_TEXT:4},getComputedStyle:()=>({display:'block',opacity:'1',visibility:'visible',fontSize:'14px'}),
      addEventListener(){},setTimeout(fn,ms){cb=async()=>{now+=ms;await fn()};return 1},clearTimeout(){cb=null}});
    vm.runInContext(src('core'),ctx);vm.runInContext(src('sync'),ctx);
    return ctx;
  };
  if(mode==='outside')location.hostname='esia.gosuslugi.ru';
  if(mode==='evil')location.hostname='www.gosuslugi.ru.example.org';
  if(mode==='login')location.pathname='/login';
  if(mode==='idle')claim=false;
  render('Лента');let ctx=runPage();
  const settle=()=>new Promise(resolve=>setImmediate(resolve));
  await settle();
  if(['outside','idle','password','evil','login'].includes(mode)){assert(!cb);assert(!clicks.length);assert(!records.length);return}
  let resumed=false;
  for(let i=0;cb&&i<500;i++){
    const fn=cb;cb=null;
    await fn();await settle();
    if(mode==='cancel'&&screen==='Статистика'){await ctx.OrbitSync.stop();break}
    if(mode==='reload'&&screen==='Алгебра'&&!resumed){cb=null;ctx=runPage();resumed=true;await settle()}
  }
  if(mode==='cancel'){assert(!records.length);assert(reports[0].stopped);return}
  assert.deepEqual(reports,[{reused:0,planIssue:'lessons',taskIssue:'strip',calendarHelp:true,missedDates:['2026-12-16','2026-12-17','2026-12-18'],taskDates:['2026-12-14','2026-12-15'],planDates:['2026-12-14','2026-12-15'],gradeRows:0,subjects:2,days:2,tasks:3,results:3,skipped:4,stopped:false}],JSON.stringify({clicks,records,pages,reports}));
  assert.deepEqual(records.map(r=>r.title),['Алгебра','Геометрия']);
  assert.deepEqual(pages.map(r=>r.key),['2026-12-14','2026-12-15','2026-12-14','2026-12-15','2','1']);
  assert.equal(pages[0].rows.length,7);assert.equal(pages[4].rows[1].status,'forecast');
  assert.equal(pages[1].rows[0].end,520);
  assert.equal(route,"");assert.deepEqual(sent,events);
  assert.equal(pages[5].rows[0].status,'official');assert(clicks.includes('year'));
}
(async()=>{for(const scenario of ['normal','reload','cancel','idle','outside','password','evil','login']){await run(scenario);console.log(scenario,'OK')}})().catch(e=>{console.error(e);process.exitCode=1});
for(const line of ['Задание в файле','См. вложения','Прочитайте прикреплённый документ','Пример прилагается','📎','Скачать','См. приложение','см. таблицу a.xlsx','Откройте во вложении','в приложенном документе']){
  assert(c.fileHint(line),line);
  assert(c.tasks(['Физика',line],'2026-12-18',day,true)[0].rows[0].attachment,line)
}
for(const line of ['Прочитать параграф','нет файлов','без вложений','файлов нет','Не прикреплено','профайл'])assert(!c.fileHint(line),line);
assert.equal(c.tasks(['Физика','Заполни таблицу в файле','История','§ 12'],'2026-12-18',day,true)[0].rows[1].attachment,false);
console.log('Attachment hints OK');

const separate=c.tasks(['Англ. яз.','Стр. 65 Упр. 4,5,6','Практикум по геометрии','индивидуальные задания','Физика','файл во вложении'],'2026-12-16',day,true)[0].rows;
assert.deepEqual(plain(separate.map(r=>r.text)),['Стр. 65 Упр. 4,5,6','индивидуальные задания','файл во вложении']);
assert(separate[2].attachment&&!separate[0].attachment);
c.learnCourses(['Высшая математика','не задано','@','Открыть']);
assert.equal(c.tasks(['Физика','§ 12','Высшая математика','§ 8'],'2026-12-16',day,true)[0].rows.length,2);
assert(!c.course('Открыть'));
for(const label of ['На этот день нет домашних заданий','Ничего не задано!','Домашних заданий пока нет','Не задано','ДЗ нет','На выбранную дату заданий нет','Заданий на сегодня нет']){
  assert(c.noHomework(label),label)
}
assert(!c.noHomework('Ждём, идёт загрузка'));
assert(!c.noHomework('Не задано упражнение 3, решить 4'));
assert.equal(c.tasks(['Физика','Не задано','Алгебра','§ 12'],'2026-12-16',day,true)[0].rows.length,1);
