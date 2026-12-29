// Run with Playwright and a local Chromium executable. All requests are intercepted.
const {chromium}=require('playwright'),fs=require('node:fs'),assert=require('node:assert/strict');
const script=name=>fs.readFileSync(__dirname+'/../Portal/'+name+'.js','utf8');
(async()=>{
 const browser=process.env.WEBKIT ? await require("playwright").webkit.launch() : await chromium.launch({executablePath:process.env.CHROMIUM || '/usr/bin/chromium',args:['--no-sandbox']});
 try{
 const page=await browser.newPage({viewport:{width:393,height:860}});
 const fixture='<meta charset=utf-8><main><h1>Задания</h1><button aria-selected="true">16 ср</button><section><article><h3>Англ. яз.</h3><p>Стр. 65 Упр. 4,5,6</p></article><article><h3>Практикум по геометрии</h3><p>индивидуальные задания</p></article><article><h3>Электив по физике</h3><p>§ 4</p></article><article><h3 id="physics">Физика</h3><p>файл во вложении</p></article></section></main><footer><button>Скачать</button></footer>';
 await page.route('**/*',route=>route.fulfill({contentType:'text/html; charset=utf-8',body:fixture}));
 await page.goto('https://www.gosuslugi.ru/school/feed');
 await page.evaluate(()=>{
   Date.now=()=>Date.UTC(2026,11,15,12);
   window.webkit={messageHandlers:{orbit:{postMessage:async msg=>{
     if(msg.command==='locateFile')return {ok:true,index:3,auto:true};
     return {ok:false};
   }}}};
   window.clicks=[];
   document.addEventListener('click',e=>{e.preventDefault();clicks.push(e.target.id)});
   document.getElementById('physics').onclick=()=>{
      document.body.insertAdjacentHTML('beforeend','<section role="dialog"><h3>Физика</h3><a href="/files/a.pdf" id="pdf">Вариант 3</a><button type="button" aria-label="Скачать" id="doc">↓</button><button id="submit" type="submit">Скачать</button><form><button>Скачать</button></form><a href="https://invalid.example/b.pdf" id="external">Скачать</a><button>Отметить выполненным</button></section>');
   };
 });
 await page.addScriptTag({content:script('core')});
 await page.addScriptTag({content:script('sync').replace('globalThis.OrbitSync={start,','globalThis.testHooks={content,assignmentView,pageShape,showAssignment};globalThis.OrbitSync={start,')});
 const check=await page.evaluate(async()=>{
    const {content,assignmentView,pageShape,showAssignment}=testHooks;
    const nodes=content(),p=pageShape(nodes),day=assignmentView(p).page;
    if(!day)throw new Error(JSON.stringify([p.lines,p.taskLines,p.chosen,p.isTasks,[...p.map.keys()],assignmentView(p)]));
    await showAssignment(nodes,p.chosen,day);
    const count=OrbitSync.prepareFiles();
    const attempts=[0,0,1,2].map(OrbitSync.clickFile);
    const test=taskLines=>assignmentView({taskLines,chosen:'2026-12-16'}).empty;
    const empties=[['На выбранный день нет домашних заданий'],['Домашних заданий','пока нет'],['Физика','Не задано'],['Загрузка…'],['Нет заданий','Попробуйте сбросить фильтр'],['Физика','Решить пример','Нет заданий'],['15 декабря','Ничего не задано'],[]].map(test);
    return {day,count,attempts,clicks,empties};
 });
 assert.equal(check.day.key,'2026-12-16');
 assert.deepEqual(check.day.rows.map(r=>r.text),['Стр. 65 Упр. 4,5,6','индивидуальные задания','§ 4','файл во вложении']);
 assert.deepEqual(check.day.rows.map(r=>r.attachment),[false,false,false,true]);
 assert.equal(check.count,2);
 assert.deepEqual(check.attempts,[true,false,true,false]);
 assert.deepEqual(check.clicks,['physics','pdf','doc']);
 assert.deepEqual(check.empties,[true,true,true,false,false,false,false,false]);
 const more=await page.evaluate(async()=>{
    const {content,assignmentView,pageShape,showAssignment}=testHooks;
    const setTasks=html=>{
      document.body.innerHTML='<main><h1>Задания</h1><button aria-selected="true">16 ср</button><section>'+html+'</section></main>';
      const nodes=content(),p=pageShape(nodes);
      return [nodes,p.chosen,assignmentView(p).page];
    };
    window.webkit.messageHandlers.orbit.postMessage=async msg=>({ok:msg.command==='locateFile',index:1,auto:true});
    const both=setTasks('<article><h3>Алгебра</h3><p>§ 22</p><a href="/files/a.pdf" id="a">Скачать</a></article><article><h3>Алгебра</h3><p>№ 421</p><a href="/files/b.pdf" id="b">Скачать</a><a href="/files/c.pdf" id="c">Скачать</a></article>');
    await showAssignment(...both);
    const count=OrbitSync.prepareFiles();
    document.getElementById('b').outerHTML=document.getElementById('b').outerHTML;
    const result=[0,0,1].map(OrbitSync.clickFile);
    const mismatch=setTasks('<article><h3>Англ. яз.</h3><p>Перевести</p><p>Геометрия</p><p>На английский</p></article><article><h3 id="title">Физика</h3><p>Задание в файле</p></article>');
    document.getElementById('title').onclick=()=>document.body.insertAdjacentHTML('beforeend','<section role="dialog"><h3>Литература</h3><a href="/files/z.pdf">Скачать</a></section>');
    await showAssignment(...mismatch);
    const rejected=OrbitSync.prepareFiles();
    const empty=taskLines=>assignmentView({taskLines,chosen:'2026-12-16'}).empty;
    const cases=[['Домашних заданий на эту дату нет'],['ДЗ отсутствует'],['Задания отсутствуют'],['Нет заданий','Нет подключения к сети'],['Алгебра','Не задано','Физика','Не задано'],['Алгебра','Физика','Не задано']].map(empty);
    history.replaceState(null,'','/school/tasks');
    document.body.innerHTML='<nav><a href="/school/feed" id="home">Лента</a><button>Задания</button><button>Оценки</button><button>Расписание</button></nav>';
    history.replaceState(null,'','/school/feed');
    const reuse=[OrbitSync.canResume()];
    document.body.insertAdjacentHTML('afterbegin','<main>Сессия истекла</main>');
    reuse.push(OrbitSync.canResume());
    document.querySelector('main').remove();
    history.replaceState(null,'','/school/tasks');
    const warm=[OrbitSync.returnToFeed()];
    document.querySelector('a').href='/school/other';
    warm.push(OrbitSync.returnToFeed());
    document.querySelector('a').href='/school/feed';
    document.body.insertAdjacentHTML('beforeend','<input type="password">');
    warm.push(OrbitSync.returnToFeed());
    return {count,result,clicks,rejected,reuse,rows:mismatch[2].rows,flags:both[2].rows.map(r=>r.attachment),cases,warm};
 });
 assert.deepEqual(more.flags,[true,true]);
 assert.equal(more.count,2);
 assert.deepEqual(more.result,[true,false,true]);
 assert.deepEqual(more.clicks,['physics','pdf','doc','b','c','title','home']);
 assert.equal(more.rejected,0);
 assert.equal(more.rows.length,2);
 assert.equal(more.rows[0].text,'Перевести\nГеометрия\nНа английский');
 assert.deepEqual(more.cases,[true,true,true,false,true,false]);
 assert.deepEqual(more.reuse,[true,false]);
 assert.deepEqual(more.warm,[true,false,false]);
 console.log('Offline browser: duplicate subjects, inline links, mismatched popup, warm navigation and login guard OK');
 console.log('Offline browser: subject boundaries, two downloads, rejected controls and empty days OK');
 }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1});
