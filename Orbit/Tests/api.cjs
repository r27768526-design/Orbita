// Isolated fake portal. Every request is fulfilled locally or aborted.
const {chromium,webkit}=require('playwright');
const fs=require('node:fs'),assert=require('node:assert/strict');
const script=name=>fs.readFileSync(__dirname+'/../Portal/'+name+'.js','utf8');
(async()=>{
  const browser=process.env.WEBKIT?await webkit.launch():await chromium.launch({executablePath:process.env.CHROMIUM || '/usr/bin/chromium'});
  try {
    for(const mode of ['ok','longID','nearID','accepted','pending','exhausted','later','profile202','login','expired','redirect','slow','off']){
      const page=await browser.newPage({serviceWorkers:'block'});
      const large=['longID','nearID'].includes(mode);
      const profile=large?'9007199254740993':'private-profile';
      const calls=[],origin='https://www.gosuslugi.ru';
      await page.route('**/*',async route=>{
        const request=route.request(),url=new URL(request.url());
        if(url.origin!==origin)return route.abort();
        if(url.pathname==='/school/feed')return route.fulfill({contentType:'text/html; charset=utf-8',
          body:'<main>Лента</main><nav><button>Оценки</button><button>Задания</button></nav>'});
        calls.push(request);
        if(mode==='slow')return;
        if(mode==='expired'){
          await page.evaluate(()=>document.body.innerHTML='<main>Сессия истекла</main>');
          return route.fulfill({status:401,json:{}});
        }
        if(mode==='login')return route.fulfill({status:401,json:{}});
        if(mode==='redirect')return route.fulfill({status:302,headers:{location:origin+'/other'}});
        if(mode==='profile202')return route.fulfill({status:202,json:[{student_id:'private-profile'}]});
        if(url.pathname.endsWith('/student'))return route.fulfill({json:[{student_id:profile}]});
        if(url.pathname.endsWith('/datamart')){
          const rows=request.postDataJSON();
          if((calls.length===2&&['accepted','pending'].includes(mode))||['exhausted','later'].includes(mode)){
            const pending=mode==='pending';
            return route.fulfill({status:pending?200:202,headers:mode==='later'?{'retry-after':'60'}:{},
              json:[{...rows[0],student_id:pending?'private-profile':'unconfirmed',data_status:pending?'pending':'ready',
                data:[{homeworks_id:'hidden',plan_ready_date:'2027-01-04',subject_name:'Физика',description:'provisional'}]}]});
          }
          if(large&&calls.length===2){
            const id=mode==='nearID'?'9007199254740992':profile;
            const body=JSON.stringify([{...rows[0],student_id:'value',data:[{homeworks_id:'hidden',
              plan_ready_date:'2027-01-04',subject_name:'Физика',description:'пример'}]}]).replace('"value"',id);
            return route.fulfill({contentType:'application/json',body});
          }
          return route.fulfill({json:rows.map(q=>({obj_type:q.obj_type,interval_id:q.interval_id,
            data:[{homeworks_id:'hidden',plan_ready_date:'2027-01-04',subject_name:'Физика',description:'пример'}]}))});
        }
        return route.abort();
      });
      await page.goto(origin+'/school/feed');
      await page.evaluate(enabled=>{
        const start=Date.now(),clock=Date.now;
        Date.now=()=>Date.UTC(2027,0,2,12)+(clock()-start);
        window.messages=[];
        window.webkit={messageHandlers:{orbit:{postMessage:async({command,payload})=>{
          const value=payload?JSON.parse(payload):null;
          window.messages.push({command,value});
          if(command==='resume')return {ok:true,run:true,quiet:true,useAPI:enabled,savedDays:[1,2,3,4,5]};
          return {ok:true};
        }}}};
      },mode!=='off');
      for(const name of ['core','sync'])await page.addScriptTag({content:script(name)});
      await page.waitForFunction(()=>messages.some(x=>['login','route','differentProfile'].includes(x.command)),null,{timeout:16000});
      const messages=await page.evaluate(()=>window.messages);
      const events=messages.filter(x=>x.command==='apiEvent').map(x=>x.value);
      assert(!JSON.stringify(messages).includes('private-profile'));
      assert(!JSON.stringify(events).includes('пример'));
      assert(!/provisional|unconfirmed/.test(JSON.stringify(messages)));
      assert(!JSON.stringify(messages).includes('900719925474099'));
      const exact=large&&await page.evaluate(()=>JSON.parse('9007199254740993',(k,v,c)=>c?.source)==='9007199254740993');
      if(large&&(!exact||mode==='nearID')){
        assert.equal(calls.length,2);
        assert(events.some(x=>x.event===(exact?'apiBlockConflict':'apiIDPrecision')));
        assert(messages.some(x=>x.command==='differentProfile'));
        assert(!messages.some(x=>['route','apiPage','apiGrades','apiAnnual'].includes(x.command)));
      }else if(['ok','longID','accepted','pending'].includes(mode)){
        const retries=['ok','longID'].includes(mode)?0:1;
        assert.equal(calls.length,3+retries);
        assert.equal(events.filter(x=>x.event==='apiPending').length,retries);
        assert.equal(events.filter(x=>x.event==='apiRetry').length,retries);
        assert.equal(messages.filter(x=>x.command==='apiPage').length,1);
        assert(events.some(x=>x.event==='apiProfileOK'));
        assert(!events.some(x=>/Conflict|apiFormat|apiPendingLimit/.test(x.event)));
        if(retries)assert.equal(calls[1].postData(),calls[2].postData());
        assert.equal(calls[0].method(),'GET');
        assert.equal(calls[1].method(),'POST');
        assert.equal(calls[1].postDataJSON()[0].interval_id,'012027');
        assert.equal(messages.find(x=>x.command==='apiPage').value.key,'2027-01-04');
        assert(events.some(e=>e.event==='apiFallback'&&e.code===4));
      }else if(['exhausted','later','profile202'].includes(mode)){
        assert.equal(calls.length,mode==='profile202'?1:mode==='later'?2:4);
        assert.equal(events.filter(x=>x.event==='apiRetry').length,mode==='exhausted'?2:0);
        assert(events.some(x=>x.event==='apiPendingLimit'));
        assert(events.some(x=>x.event==='apiFallback'&&x.code===5));
        assert(!messages.some(x=>['login','differentProfile','apiPage','apiGrades','apiAnnual'].includes(x.command)));
      }else if(mode==='off'){
        assert.equal(calls.length,0);
      }else{
        assert.equal(calls.length,1);
        assert(events.some(x=>x.event===({login:'apiUnauthorized',expired:'apiUnauthorized',redirect:'apiNetwork',slow:'apiTimeout'})[mode]));
        assert.equal(messages.some(x=>x.command==='login'),mode==='expired');
        if(mode==='login')assert(events.some(e=>e.event==='apiWebConfirmed'));
      }
      console.log('Offline API browser',mode,'OK');
      await page.close();
    }
  }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1});
