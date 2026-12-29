// All URLs are local fixtures intercepted by Playwright, including redirects.
const {chromium,webkit}=require('playwright'),fs=require('node:fs'),assert=require('node:assert/strict');
const script=name=>fs.readFileSync(__dirname+'/../Portal/'+name+'.js','utf8');
(async()=>{
 const browser=process.env.WEBKIT ? await webkit.launch() : await chromium.launch({executablePath:process.env.CHROMIUM || '/usr/bin/chromium',args:['--no-sandbox']});
 try{
 const cases=[
   ['Выберите профиль','portal'],['Выберите ученика','portal'],
   ['Для корректной работы сервиса отключите VPN','vpn'],
   ['Войти через Госуслуги</h1><h1>Отключите VPN','vpn'],
   ['Вход в Госуслуги','login'],['Сессия истекла','login'],
   ['Сервис временно недоступен','connection'],['503 Service Temporarily Unavailable','connection'],
   ['Нет подключения к интернету','connection'],
   ['Повторить тему VPN и вход в Госуслуги',null],
   ['<input type="password" value="dummy">','guard'],
   ['<input autocomplete="one-time-code" value="dummy">','guard'],
   ['<form action="/login"><button>Войти</button></form>','guard'],
   ['Вход в Госуслуги','guard','https://esia.gosuslugi.ru/login'],
   ['Выберите профиль','transient'],['Лента','briefForm'],['Лента','lateForm']
 ];
 for(const [text,expected,url] of cases){
    const page=await browser.newPage();
    page.on('pageerror',console.error);
    await page.route('**/*',r=>r.fulfill({contentType:'text/html; charset=utf-8',body:'<meta charset=utf-8><main><h1>'+text+'</h1></main>'}));
    await page.clock.install();
    await page.goto(url||'https://www.gosuslugi.ru/school/feed');
    await page.evaluate(()=>{
      window.msgs=[];window.reads=0;
      for(const field of document.querySelectorAll('input')){
        Object.defineProperty(field,'value',{get(){window.reads++;return 'dummy'}});
      }
      window.webkit={messageHandlers:{orbit:{postMessage:async msg=>{
        msgs.push(msg);
        return msg.command==='resume'?{ok:true,run:true,quiet:true}:{ok:true};
      }}}};
    });
    await page.addScriptTag({content:script('core')});
    await page.addScriptTag({content:script('sync')});
    const result=()=>page.evaluate(()=>({reads,msgs:msgs.filter(m=>['connection','login','portal','vpn'].includes(m.command)),all:msgs}));
    await page.clock.runFor(950);
    assert.deepEqual((await result()).msgs,[],text);
    if(expected==='transient')await page.evaluate(()=>document.querySelector('h1').innerText='Лента');
    if(expected==='briefForm'||expected==='lateForm'){
      await page.evaluate(()=>document.body.insertAdjacentHTML('beforeend','<input type="password">'));
      await page.clock.runFor(1050);
      assert.deepEqual((await result()).msgs,[]);
      if(expected==='briefForm')await page.evaluate(()=>document.querySelector('input').remove());
    }
    await page.clock.runFor(2200);
    const snapshot=await result();
    assert.equal(snapshot.reads,0);
    if(expected==='guard')assert.deepEqual(snapshot.all,[],text);
    else if(!expected||expected==='transient'||expected==='briefForm')assert.deepEqual(snapshot.msgs,[],text);
    else assert.deepEqual(snapshot.msgs,[{command:expected==='lateForm'?'login':expected,payload:''}],text);
    await page.close();
 }
 // Evaluate the exact wrapper shipped to WKWebView, on intercepted and blank documents.
 const native=fs.readFileSync(__dirname+'/../App/Portal.swift','utf8');
 const expand=body=>body.replace('\\(a)',()=>script('core')).replace('\\(b)',()=>script('sync'))
   .replace('\\(script)',()=>script('sync').replace('async function tick()','globalThis.testAccess=accessProblem; async function tick()'));
 const probe=expand(native.split('let probe="""')[1].split('"""')[0]);
 const source=expand(native.split('return """')[1].split('"""')[0]);
 const local=await browser.newPage();
 assert.equal(await local.evaluate(probe),'portal|vpn|login|connection|normal');
 await local.route('**/*',r=>r.fulfill({contentType:'text/html',body:'<meta charset=utf-8><input type="password">'}));
 await local.goto('https://esia.gosuslugi.ru/login');
 assert.equal(await local.evaluate(source),'outside');
 await local.goto('https://www.gosuslugi.ru/school/feed');
 assert.equal(await local.evaluate(source),'form');
 assert.equal(await local.evaluate(()=>!!window.OrbitCore),false);
 await local.evaluate(()=>document.querySelector('input').remove());
 assert.equal(await local.evaluate(source),true);
 await local.close();
 console.log('OK • Embedded simulator probe and login gate');
 console.log('OK • '+cases.length+' offline login, VPN and network scenarios');
 }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1});
