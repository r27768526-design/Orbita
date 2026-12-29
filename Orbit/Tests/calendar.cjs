// Local simulated DOM with a nested scroll area and a popover. Node 18+.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const rawSource=['core','sync'].map(n=>fs.readFileSync(__dirname+'/../Portal/'+n+'.js','utf8')).join('\n;\n');
const source=rawSource.replace('function gradeHistory(lines,now=Date.now(),ids=[]){',
  'function gradeHistory(lines,now=Date.now(),ids=[]){globalThis.readCount=(globalThis.readCount||0)+1;');
class Element {
  constructor(tag){
    this.tag=tag;this.textContent='';this.children=[];this.style={};this.attrs={};this.className='';
    this.isConnected=true;this._top=0;
  }
  get scrollTop(){return this._top}
  set scrollTop(x){this._top=Math.min(x,this.scrollHeight-this.clientHeight);this.onscroll?.()}
  get clientHeight(){return this.id==='scroll'?240:40}
  get scrollHeight(){return this.id==='scroll'?this.children.length*100:40}
  append(...items){items.forEach(e=>{e.parentElement=this;this.children.push(e)})}
  replaceChildren(...items){this.children=[];this.append(...items)}
  remove(){this.parentElement.children=this.parentElement.children.filter(e=>e!==this)}
  click(){this.onclick?.()}
  contains(child){return this.all.includes(child)}
  get all(){return [this,...this.children.flatMap(e=>e.all)]}
  get innerText(){return this.all.map(e=>e.textContent).join(' ')}
  getAttribute(k){return this.attrs[k]}
  setAttribute(k,v){this.attrs[k]=v}
  closest(s){
    for(let n=this;n;n=n.parentElement)if(s.split(',').includes(n.tag))return n;
    return null;
  }
  matches(s){return s.split(',').includes(this.tag)}
  querySelector(){return null}
  querySelectorAll(s){return this.all.filter(e=>e.tag==='button'||s?.startsWith('th,')&&e.tag==='span')}
  getClientRects(){return [1]}
  getBoundingClientRect(){
    const left=this._left??((this.parentElement?.children.indexOf(this)||0)*50);
    return {top:this._y??(this.parentElement?.id==='grid'?110:60),width:50,height:45,left,right:left+50};
  }
}
async function exercise(mode){
  const body=new Element('body');body.append(new Element('main'),new Element('nav'));
  const document={body,hidden:false,querySelector:s=>body.children.find(e=>e.tag===s)||null,
    querySelectorAll:()=>body.querySelectorAll(),createElement:s=>new Element(s),
    getElementById:s=>body.all.find(e=>e.id===s),
    createTreeWalker:e=>{const a=e.all.filter(n=>n.textContent).map(n=>({nodeValue:n.textContent,parentElement:n}));return {nextNode:()=>a.shift()}}};
  let timer=null;
  const ctx=vm.createContext({document,innerWidth:430,URL,location:new URL('https://www.gosuslugi.ru/school/feed'),
      NodeFilter:{SHOW_TEXT:4},addEventListener(){},setTimeout(fn){timer=fn;return 1},clearTimeout(){timer=null},
      getComputedStyle:e=>({color:e.light?'rgb(255, 255, 255)':'rgb(22, 30, 45)',backgroundImage:e.gradient?'linear-gradient(rgb(0, 100, 255), rgb(0, 160, 240))':'none',display:'block',opacity:'1',visibility:'visible',overflowY:e.id==='scroll'?'auto':'visible'})});
  ctx.window=ctx;ctx.mode=mode;
  const strict=mode.startsWith('api-only');
  if(strict||mode==='api-fast-401-data')document.createTreeWalker=()=>{ctx.scanned=true;throw Error('DOM reader disabled')};
  const api=mode.startsWith('api-'),calls=[],events=[],apiPages=[],routes=[];
  ctx.AbortController=AbortController;
  ctx.crypto=require('node:crypto').webcrypto;
  ctx.TextEncoder=TextEncoder;
  ctx.fetch=async (url,options)=>{
    calls.push({url,options});
    assert.equal(options.credentials,'same-origin');
    assert.equal(options.redirect,'error');
    assert.equal(options.mode,'same-origin');
    assert(url.startsWith('https://www.gosuslugi.ru/api/myschool/'));
    const req=options.body&&JSON.parse(options.body);
    const status=mode==='api-login'||mode==='api-only-401'||mode==='api-fast-401'||(mode==='api-fast-401-data'&&req)?401:mode==='api-denied'?403:200;
    if(mode==='api-network'||mode==='api-only-error')throw Error('SECRET');
    if(mode==='api-cancel'){await ctx.OrbitSync.stop();throw Error('cancelled')}
    let data=[{student_id:'SECRET',student_first_name:'PRIVATE'}];
    if(mode==='api-multi')data.push({student_id:'OTHER'});
    if(strict||mode.startsWith('api-fast'))data[0].student_oid='LOCAL_PRIVATE';
    if(mode.startsWith('api-fast-region')&&!mode.endsWith('reject'))data[0].mdm_id='REGIONAL_PRIVATE';
    if(req&&(strict||mode.startsWith('api-fast'))){
      data=req.map(({obj_type,interval_id})=>{
        const block={obj_type,interval_id,student_id:'SECRET',data_status:'snapshot',data:[]};
        if(obj_type==='student_marks'&&interval_id==='502026'){
          block.data=[10,11].map(day=>({student_id:'LOCAL_PRIVATE',id:day,subject_name:'Физика',
            mark_date:'2026-12-'+day+' 00:00:00',mark_value1:5,weight:'12'}));
          if(mode==='api-fast-delta')block.data_status='delta';
        }else if(obj_type==='student_pmarks'){
          block.data=[{periods:[{period_num:1,period_type_value:'Четверть',subject_name:'Физика',fact:4}]}];
        }else if(obj_type==='student_homeworks_materials'){
          block.data=Array.from({length:5},(_,i)=>({student_id:'LOCAL_PRIVATE',obj_id:i+1,
            subject_name:'Физика',plan_ready_date:'2026-12-'+(i+14)+'T00:00:00',description:'API '+i}));
          block.data[0].materials=[{link:'PRIVATE'}];
          if(mode==='api-fast-other')block.data[1].student_id='OTHER';
          if(mode==='api-fast-unbound')delete block.student_id;
        }
        if(mode==='api-only-dates'&&obj_type==='student_homeworks_materials'&&interval_id==='502026'){
          block.data=[{student_id:'LOCAL_PRIVATE',obj_id:200,subject_name:'Химия',plan_ready_date:'2026-12-15',description:'API cross'}];
        }
        if(strict&&obj_type==='student_marks'&&block.data.length){
          block.data[0].weight=null;
          block.data.push({...block.data[0]});
        }
        if(strict&&obj_type==='student_pmarks')block.data[0].periods[0].fact='зачтено';
        if(strict&&obj_type==='student_homeworks_materials'){
          block.data[0].materials=[{link:'/api/myschool/v1/files/test'},{url:'https://example.net/api/myschool/v1/files/test'},{url:'/api/user/delete'},
            {link:'https://edu.gosuslugi.ru/storage/get?id=1'},
            {link:'http://edu.gosuslugi.ru/storage/get?id=1'},
            {link:'https://edu.gosuslugi.ru.example.net/storage/get?id=1'},
            {link:'https://edu.gosuslugi.ru/profile?id=1'},
            {link:'https://edu.gosuslugi.ru:8080/storage/get?id=1'}];
          if(mode==='api-only-dates')block.data[0].description='';
        }
        if(strict&&obj_type==='student_lessons'&&interval_id==='502026')
          block.data=[{lesson_id:'l',subject_name:'Физика',start_datetime:'2026-12-07 08:00:00',end_datetime:'2026-12-07 08:40:00'}];
        if(mode.startsWith('api-fast-region')){
          const regional='REGIONAL_PRIVATE';
          if(obj_type==='student_marks'&&interval_id==='502026'){
            block.data=['Физика','Алгебра','Химия'].flatMap((title,i)=>[7,8,9,10].map(day=>({
              marks_id:i*100+day,subject_name:title,mark_date:'2026-12-'+String(day).padStart(2,'0'),weight:12,mark_value1:4+day%2
            })));
          }
          if(obj_type==='student_pmarks'){
            block.data[0].periods[0].period_type_value=1;
            block.data[0].periods.push({period_type_value:1,period_num:2,recent_plan:'5',subject_name:'Физика'});
          }
          if(obj_type==='student_lessons'){
            block.data=[{lesson_id:'l',subject_name:'Физика',start_datetime:'2026-12-07 08:00:00',end_datetime:'2026-12-07 08:40:00'}];
          }
          if(mode==='api-fast-region-partial'){
            if(obj_type==='student_marks'&&block.data.length){
              block.data[0].weight='0,5';
              block.data[1].mark_date='2026-12-04';
              const missing={...block.data[2],marks_id:'other',weight:null};
              block.data.push(missing,{...missing});
              // Two different IDs with identical grades must both survive.
              block.data.push({...block.data[3],marks_id:'same-grade'});
            }
            if(obj_type==='student_pmarks')block.data[0].periods.push({
              period_num:2,period_type_value:1,subject_name:'Химия',fact:'зач.'});
            if(obj_type==='student_homeworks_materials')block.data=[];
            if(obj_type==='student_lessons'){
              if(interval_id==='502026')block.data=[];
              else block.data=[{lesson_id:'l',subject_name:'Физика',start_datetime:'2026-11-30 08:00:00',end_datetime:'2026-11-30 08:40:00'}];
            }
          }
          for(const row of block.data)row.student_id=regional;
          if(obj_type==='student_homeworks_materials'){
            if(mode==='api-fast-region-mixed')block.data[2].student_id='OTHER';
            if(mode==='api-fast-region-unbound')delete block.student_id;
          }
        }
        return block;
      });
    }else if(req?.[0]?.obj_type==='student_marks'){
      assert(req.length>10&&req.length<=56);
      data=req.map(({obj_type,interval_id})=>{
        const block={obj_type,interval_id,data:[]};
        if(!mode.startsWith('api-year'))return block;
        if(obj_type==='student_marks'&&interval_id==='502026'){
          const row={mark_date:'2026-12-10',subject_name:'Физика',marks_id:'a',mark_value1:'4',weight:'15',work_type_description:'Тест'};
          if(mode==='api-year-no-weight')delete row.weight;
          if(mode==='api-year-other')row.student_id='OTHER';
          block.data=[row,row,{...row,marks_id:'b',mark_value1:'5',mark_date:'2026-12-11'}];
        }
        if(obj_type==='student_pmarks'){
          const cell={period_num:'1',period_type_description:'четверть',subject_name:'Физика',fact:'4'};
          if(mode==='api-year-period')cell.student_id='OTHER';
          if(mode==='api-year-forecast'){delete cell.fact;cell.recent_plan='5'}
          block.data=[{periods:[cell]}];
        }
        return block;
      });
      if(mode==='api-year-gap')data.shift();
    }else if(req){
      const start=req[0].interval_id==='502026'?7:14;
      assert(['502026','512026'].includes(req[0].interval_id));
      assert(req.every(q=>q.student_id==='SECRET'));
      data=req.map(({obj_type,interval_id})=>{
        const date=i=>'2026-12-'+String(i+start).padStart(2,'0');
        const rows=Array.from({length:5},(_,i)=>obj_type==='student_lessons'?
          {lesson_id:'l'+i,subject_name:'Физика',start_datetime:date(i)+' 09:00:00.0',end_datetime:date(i)+' 09:45:00.0'}:
          {homeworks_id:'h'+i,plan_ready_date:date(i),issue_date:'2026-12-01',subject_name:'Физика',description:'API '+date(i),materials:[]});
        if(mode==='api-partial')rows[0].materials=[{link:'PRIVATE'}];
        if(mode==='api-empty')rows.length=0;
        if(mode==='api-conflict')rows.push({...rows[0],description:'other'});
        if(mode==='api-wrong')interval_id='482026';
        if(mode==='api-profile'||mode==='api-reset')rows[1].student_id='OTHER';
        if(mode==='api-mixed')return {obj_type,interval_id,data:rows,student_id:'OTHER',data_status:'pending'};
        if(mode==='api-invalid-id')rows[0].student_id={};
        if(mode==='api-block')return {obj_type,interval_id,student_id:'OTHER',data:rows};
        return {obj_type,interval_id,data:rows.concat(rows.slice(0,1))};
      });
    }
    if(req&&mode==='api-neighbor')data.push({obj_type:'student_homeworks_materials',interval_id:'492026',student_id:'OTHER',data:[]});
    return {ok:status===200,status,headers:{get:k=>k==='content-type'?'application/json':null},
            text:async()=>mode==='api-invalid'?'<html>':JSON.stringify(data)};
  };
  ctx.capture=(command,v)=>{
    if(['apiGrades','apiPartialGrades'].includes(command))ctx.history=v;
    if(['apiAnnual','apiPartialAnnual'].includes(command))ctx.summary=v;
    if(command==='apiEvent')events.push(v);
    if(command==='simShape')(ctx.shapes??=[]).push(v);
    if(command==='apiPage')apiPages.push(v);
    if(command==='apiAccessDenied')ctx.denials=(ctx.denials||0)+1;
    if(command==='route')routes.push(v);
  };
  vm.runInContext('('+fixture.toString()+')(mode)',ctx);vm.runInContext(source,ctx);
  const settle=()=>new Promise(resolve=>setImmediate(resolve));await settle();
  if(mode==='week-resume'){
    await ctx.OrbitSync.stop();await settle();
    assert(ctx.report.stopped);
    ctx.showMonday();ctx.report=null;timer=null;
    vm.runInContext(source,ctx);await settle();
  }
  for(let i=0;timer&&i<500;i++){const fn=timer;timer=null;await fn();await settle()}
  const result={clicks:ctx.clicks,saved:ctx.saved,days:ctx.pages.filter(x=>x.kind==='lessons').map(x=>x.key),bad:ctx.bad,report:ctx.report};
  assert(!result.bad);
  if(!api)assert.equal(calls.length,0);
  if(api){
    const labels=events.map(x=>x.event);
    const joined=JSON.stringify([routes,events,apiPages,ctx.shapes]);
    if(mode==='api-fast'){
      assert(ctx.shapes.some(tags=>tags.includes('matchingField')&&tags.includes('marks')));
      assert(ctx.shapes.some(tags=>tags.includes('tasks')&&tags.includes('datePresent')));
      assert(!/Физика|2026-12|API 0|LOCAL_PRIVATE/.test(JSON.stringify(ctx.shapes)));
    }
    assert(!/SECRET|PRIVATE|OTHER/.test(joined));
    assert.equal(calls[0].options.body,undefined);
    assert.equal(labels[0],'apiStart');
    if(mode.startsWith('api-fast-401')){
      assert.equal(calls.length,mode==='api-fast-401'?1:2);
      assert.equal(ctx.denials,1);
      assert(labels.includes('apiUnauthorized')&&!ctx.needsLogin&&!result.report);
      assert(!ctx.scanned&&!result.clicks.length&&!apiPages.length);
      console.log(mode,'OK');return;
    }
    if(strict){
      assert(!ctx.scanned&&!ctx.readCount&&!routes.length&&!result.clicks.length&&!ctx.pages.length&&!result.saved.length);
      if(mode==='api-only-401'){
        assert.equal(calls.length,1);
        assert.equal(ctx.denials,1);
        assert(labels.includes('apiUnauthorized')&&!ctx.needsLogin&&!ctx.history&&!apiPages.length);
        console.log(mode,'OK');return;
      }
      assert(result.report&&!labels.includes('apiFallback')&&!labels.includes('apiMarksWeb'));
      if(mode==='api-only-error'){
        assert.equal(calls.length,1);
        assert(labels.includes('apiNetwork')&&!ctx.history&&!ctx.summary&&!apiPages.length);
      }else{
        assert.equal(calls.length,2);
        const types=new Set(JSON.parse(calls[1].options.body).map(x=>x.obj_type));
        if(mode==='api-only-plan'){
          assert.deepEqual([...types],['student_lessons']);
          assert.equal(result.report.days,1);
        }else if(mode==='api-only-week'){
          assert.deepEqual([...types],['student_homeworks_materials']);
          assert.equal(result.report.taskDates.length,5);
        }else{
          assert.equal(types.size,5);
          assert.equal(ctx.history[0].grades.length,2);
          assert(ctx.history[0].grades.some(g=>g.weightMissing&&g.weight===0));
          assert.equal(ctx.summary[0].rows[0].value,'Зач.');
          const file=apiPages.find(p=>p.kind==='tasks'&&p.rows.length).rows[0];
          assert.deepEqual(Array.from(file.apiFiles),['https://www.gosuslugi.ru/api/myschool/v1/files/test','https://edu.gosuslugi.ru/storage/get?id=1']);
          if(mode==='api-only-dates')assert.equal(file.text,'Вложение к заданию');
          assert(ctx.history&&ctx.summary&&result.report.days===1);
          if(mode==='api-only-dates'){
            assert.equal(apiPages.find(p=>p.key==='2026-12-15').rows.length,2);
            assert.equal(result.report.missedDates.length,0);
          }else assert.equal(result.report.taskDates.length,5);
        }
      }
      console.log(mode,'OK');return;
    }
    if(mode==='api-profile'||mode==='api-year-other'){
      assert(labels.includes('apiProfileOK')&&labels.includes('apiRowConflict'));
      assert(!ctx.blocked&&!ctx.needsLogin&&!result.report.stopped);
      if(mode==='api-profile'){
        assert.equal(apiPages.length,0);
        assert(labels.includes('apiAcademic')&&!labels.includes('apiFormat'));
        assert.equal(ctx.pages.filter(p=>p.kind==='tasks').length,5);
      }
    }
    if(mode.startsWith('api-fast-region')){
      assert.equal(calls.length,2);
      assert(!ctx.blocked&&!ctx.needsLogin&&!result.report.stopped);
      assert(!result.clicks.length&&!ctx.pages.length&&!result.saved.length);
      assert.equal(result.report.reused,4);
      if(mode==='api-fast-region-partial'){
        assert(labels.includes('apiMarksPartial')&&labels.includes('apiAnnualPartial'));
        assert.equal(result.report.gradeRows,12);
        const grades=ctx.history.find(x=>x.title==='Физика').grades;
        assert.equal(grades.filter(x=>x.date==='10 декабря').length,2);
        assert(grades.some(x=>x.weight===5&&x.weightScale===10));
        assert(grades.some(x=>x.date==='4 декабря')&&!grades.some(x=>x.date==='9 декабря'));
        assert.equal(ctx.summary.length,1);
        assert.equal(result.report.noTasks.length,5);
        assert.equal(apiPages.filter(p=>p.confirmedEmpty&&p.rows.length===0).length,5);
        assert(apiPages.some(p=>p.kind==='lessons'&&p.key==='2026-11-30'));
      }else if(mode==='api-fast-region'){
        assert(labels.includes('apiProfileAlias')&&!labels.includes('apiRowConflict'));
        assert.equal(ctx.history.length,3);
        assert.equal(result.report.gradeRows,12);
        assert.equal(ctx.summary.length,1);
        assert.equal(result.report.days,1);
        assert.equal(result.report.taskDates.length,5);
        assert.equal(apiPages.length,6);
      }else{
        assert(labels.includes('apiConflictTasks')&&labels.includes('apiRowConflict'));
        assert.equal(apiPages.filter(p=>p.kind==='tasks').length,0);
        if(mode.endsWith('reject'))assert(!ctx.history&&!ctx.summary&&!apiPages.length);
        else assert(ctx.history&&ctx.summary);
      }
    }else if(mode.startsWith('api-fast')){
      assert.equal(calls.length,2);
      const q=JSON.parse(calls[1].options.body);
      assert(q.some(x=>x.obj_type==='student_marks')&&q.some(x=>x.obj_type==='student_homeworks_materials'));
      assert(!q.some(x=>x.obj_type==='student_lessons'));
      assert(!result.report.stopped&&!ctx.blocked&&!ctx.needsLogin);
      assert(labels.includes('apiBatch')&&labels.includes('apiProfileAlias'));
      assert(!labels.includes('apiFallback')&&!labels.includes('apiMarksWeb'));
      assert.deepEqual(Array.from(result.clicks),[]);
      assert(!ctx.pages.length&&!result.saved.length);
      assert(ctx.summary);
      assert.equal(!!ctx.history,mode!=='api-fast-delta');
      if(ctx.history)assert.equal(ctx.history[0].grades[0].weight,12);
      if(['api-fast-other','api-fast-unbound'].includes(mode)){
        assert(labels.includes('apiRowConflict')&&labels.includes('apiUnverified')&&labels.includes('apiConflictTasks'));
        assert.equal(apiPages.length,0);
        assert.equal(result.report.missedDates.length,5);
      }else{
        assert.equal(apiPages.length,5);
        assert.equal(apiPages[0].rows[0].attachment,true);
        assert.equal(result.report.missedDates.length,0);
      }
    }else if(mode==='api-week'){
      assert.equal(calls.length,2);
      assert.equal(apiPages.length,5);
      assert.equal(result.clicks.length,0);
      assert.equal(result.report.taskDates.length,5);
      assert(!result.report.stopped);
    }else if(['api-changed','api-multi','api-block','api-mixed','api-invalid-id','api-year-period'].includes(mode)){
      const reason={'api-mixed':'apiBlockConflict','api-changed':'apiLocalConflict','api-multi':'apiProfiles',
        'api-block':'apiBlockConflict','api-invalid-id':'apiIDInvalid','api-year-period':'apiPeriodConflict'};
      assert(labels.includes(reason[mode]));
      assert(!ctx.history&&!ctx.summary);
      if(!mode.startsWith('api-year'))assert.equal(apiPages.length,0);
      assert(ctx.blocked&&!ctx.needsLogin&&!result.saved.length&&!result.clicks.length);
      if(mode==='api-changed'||mode==='api-multi')assert.equal(calls.length,1);
    }else if(mode.startsWith('api-year')){
      const fallback=['api-year-no-weight','api-year-other','api-year-gap'].includes(mode);
      assert.equal(!!ctx.history,!fallback);
      assert.equal(!!ctx.summary,mode!=='api-year-forecast');
      assert(!result.report.stopped);
      if(!fallback){
        assert.equal(ctx.history[0].grades.length,2);
        assert.equal(ctx.history[0].grades[0].weight,15);
        assert.equal(result.report.gradeRows,2);
        if(mode==='api-year')assert.equal(result.clicks.length,0);
      }else assert(result.saved.length>0&&labels.includes('apiMarksWeb'));
      if(mode==='api-year-forecast')assert(result.clicks.includes('Итоговые'));
    }else if(mode==='api-login'){
      assert(!ctx.needsLogin&&labels.includes('apiUnauthorized')&&labels.includes('apiWebConfirmed'));
      assert.equal(calls.length,1);
      assert.equal(result.report.stopped,false);
      assert(result.saved.length>0);
    }else if(mode==='api-cancel'){
      assert(result.report.stopped&&!apiPages.length);
    }else{
      assert.equal(result.report.stopped,false);
      assert(result.saved.length>0&&result.clicks.includes('Итоговые'));
      assert.equal(result.report.taskDates.length,mode==='api-plan'?8:5);
      assert.equal(new Set(result.report.taskDates).size,result.report.taskDates.length);
      if(mode==='api-reset'||mode==='api-weekend-plan'){
        const request=JSON.parse(calls[1].options.body);
        assert.deepEqual(request.map(q=>q.obj_type),['student_lessons']);
        assert.equal(result.report.reused,0);
        assert.equal(result.report.days,5);
        assert.equal(new Set(result.report.planDates).size,5);
        if(mode==='api-reset'){
          assert(labels.includes('apiRowConflict')&&!ctx.blocked);
          assert.equal(apiPages.length,0);
          assert.equal(result.clicks[0],'Расписание');
          assert.equal(result.clicks.filter(x=>x==='Расписание').length,1);
          assert.equal(result.days.length,5);
          assert.equal(ctx.pages.filter(p=>p.kind==='tasks').length,5);
        }else{
          assert(!result.clicks.includes('Расписание'));
          assert.equal(apiPages.filter(p=>p.kind==='lessons').length,5);
        }
      }else if(mode==='api-plan'){
        assert.equal(calls.length,4);
        assert.equal(apiPages.filter(p=>p.kind==='lessons').length,5);
        assert(!result.clicks.includes('Расписание'));
      }else if(['api-ok','api-neighbor','api-partial'].includes(mode)){
        assert.equal(calls.length,3);
        assert.equal(JSON.parse(calls[1].options.body).length,1);
        assert.equal(apiPages.length,mode==='api-partial'?4:5);
        assert(apiPages.every(p=>p.rows.length===1&&p.rows[0].text==='API '+p.key));
        assert.equal(ctx.pages.filter(p=>p.kind==='tasks').length,mode==='api-partial'?1:0);
      }else{
        assert(labels.includes('apiFallback')&&result.clicks.includes('Задания'));
        if(mode!=='api-storage')assert.equal(apiPages.length,0);
      }
    }
    console.log(mode,'OK');return;
  }
  if(mode==='week-file'){
    assert.equal(ctx.located,'2026-12-16');
    assert.equal(ctx.opened,16);
    assert.equal(ctx.pages.length,0);
    assert.equal(ctx.clicks.filter(x=>x==='Физика').length,1);
    console.log('Targeted attachment OK');return;
  }
  if(mode==='quiet-cached'){
    assert.equal(ctx.readCount,2,'Only the initial and the extended grade lists should be parsed');
    console.log('History parsing passes:',ctx.readCount,'for',result.report.gradeRows,'works');
  }
  if(mode==='quiet-login'){
    assert(ctx.needsLogin);assert.equal(result.saved.length,0);assert.equal(result.clicks.length,0);return;
  }
  assert.equal(result.report.stopped,false,JSON.stringify(result));
  const read=ctx.pages.filter(x=>x.kind==='tasks');
  assert(!result.clicks.some(c=>/ (сб|вс)$/.test(c)),JSON.stringify(result.clicks));
  assert(ctx.pages.every(p=>![0,6].includes(new Date(p.key).getUTCDay())));
  if(mode.startsWith('week-visual')||mode==='week-dec14'||mode==='week-dec21'||mode==='week-side'){
    const start=mode==='week-dec14'||mode.startsWith('week-visual')?14:21;
    const days=Array.from({length:26-start},(_,i)=>start+i).filter(i=>i<19||i>=21);
    assert.deepEqual(Array.from(read,p=>+p.key.slice(-2)),days);
    for(const page of read)assert.equal(page.rows[0].text,'§ '+Number(page.key.slice(-2)));
    if(mode==='week-visual-panel'){
      assert.equal(result.report.calendarMethod,'panel');
      assert(result.report.calendarTapped&&result.report.calendarConfirmed);
    }
    if(mode==='week-side')assert.deepEqual(Array.from(result.clicks).slice(-6),['22','21 пн','22 вт','23 ср','24 чт','25 пт']);
    assert.equal(result.report.skipped,0);
    console.log(mode,JSON.stringify(result.clicks),'OK');return;
  }
  if(mode==='quiet-empty')assert.deepEqual(Array.from(result.report.noTasks),['2026-12-16']);
  if(['week-blank','week-recovered','week-only','week-earlier','week-shorter'].includes(mode)){
    const missing=['week-blank','week-shorter'].includes(mode);
    const single=mode==='week-only'||mode==='week-earlier';
    assert.deepEqual(Array.from(result.report.missedDates),missing?['2026-12-16']:[]);
    assert.equal(result.report.tasks,single?1:missing?4:5);
    assert.equal(new Set(read.map(p=>p.key)).size,read.length);
    assert.equal(read.length,result.report.tasks);
    if(single)assert.equal(read[0].key,mode==='week-only'?'2026-12-16':'2026-12-10');
    else if(mode==='week-shorter')assert.equal(result.report.taskIssue,'shorter');
    else assert.equal(result.clicks.filter(s=>s==='16 ср').length,2);
    if(mode==='week-blank')assert.equal(result.report.taskIssue,'homework');
    if(!missing)assert.equal(result.report.skipped,0);
    console.log(mode,JSON.stringify(result.clicks),'OK');return;
  }
  if(mode==='plan-absence'){
    assert.equal(result.report.days,5,JSON.stringify(result.report));
    assert.deepEqual(Array.from(result.days),[21,22,23,24,25].map(d=>'2026-12-'+d));
    const rows=ctx.pages[0].rows;
    assert.deepEqual(Array.from(rows,r=>r.title),['РОВ','Обществознание','Русский язык','Физическая культура','Физика']);
    assert(rows.slice(0,4).every(r=>r.homework));
    assert.equal(rows[0].start,480);
    assert.equal(rows[4].end,740);
    assert(!result.report.planIssue&&!result.report.stopped);
    assert.equal(ctx.OrbitCore.calendarDate('21 пн'),null,'Homework date window must not change');
    console.log('Previous Monday with absence badges, 5/5 days OK');return;
  }
  if(mode==='plan-only'){
    assert.deepEqual(Array.from(result.clicks),['Расписание','7 пн','8 вт','9 ср','10 чт','11 пт']);
    assert.equal(result.days.length,5);assert(!read.length);
    console.log('Forced plan without calendar OK');return;
  }
  if(mode.startsWith('week-')){
    assert(!result.clicks.includes('Оценки')&&!result.clicks.includes('Расписание'));
    const expected=['15 вт','16 ср','17 чт','18 пт'];
    if(mode!=='week-resume')expected.unshift('14');
    if(mode==='week-retry')expected.unshift('14');
    if(!['week-popup','week-resume'].includes(mode))expected.unshift('Задания','');
    assert.deepEqual(Array.from(result.clicks),expected);
  }else{
    assert.equal(result.saved.length,mode==='weekday'?3:7);
    assert.equal(result.report.subjects,mode==='weekday'?3:6);
    assert.equal(result.report.gradeRows,mode==='weekday'?3:7);
    assert.equal(result.report.oldest,mode==='weekday'?'2026-12-09':'2026-10-31');
    if(mode.startsWith('quiet'))assert.equal(ctx.prompts,0);
    if(mode==='quiet-stuck'||mode==='quiet-missing'){
      assert(result.report.calendarHelp);
      if(mode==='quiet-stuck'){
        assert.equal(result.report.taskIssue,'tap');
        assert.equal(result.clicks.filter(s=>s==='14').length,2);
      }
      assert.equal(read.length,0);console.log(mode,'No date misattribution OK');return;
    }
    if(['quiet-cached','weekday','saturday','quiet-stale','quiet-empty'].includes(mode)){
      assert(!result.clicks.includes('Расписание'));
      assert.equal(result.report.reused,5);
    }else if(mode==='quiet-partial'){
      assert.deepEqual(Array.from(result.days),['2026-12-09']);
      assert.equal(result.report.reused,4);
    }else{
      assert.equal(result.days.length,5,JSON.stringify(result));
      assert.equal(ctx.pages[0].rows.length,7);
      assert.equal(ctx.pages[0].rows[6].end,840);
    }
  }
  let keys=[14,15,16,17,18];
  if(mode==='weekday')keys.unshift(9,10,11);
  if(mode==='quiet-stale'){keys.splice(1,1);assert.equal(result.report.taskIssue,'stale')}
  if(mode==='cross')keys=[31,1,4,5,6,7,8];
  const expected=keys.map(n=>(mode==='cross'&&n<20?'2027-01-':'2026-12-')+String(n).padStart(2,'0'));
  assert.deepEqual(Array.from(read,p=>p.key),expected,JSON.stringify(result));
  for(const p of read){
    const n=Number(p.key.slice(-2));
    if(mode==='quiet-empty'&&n===16){assert(p.confirmedEmpty);assert.equal(p.rows.length,0);continue}
    assert.equal(p.rows[0].text,'§ '+n);
  }
  console.log(mode,JSON.stringify(result.clicks),'OK');
}
function fixture(mode){
    class Synthetic {constructor(type,init){this.type=type;Object.assign(this,init)}}
    window.PointerEvent=window.MouseEvent=window.TouchEvent=window.Touch=Synthetic;
    const weekly=mode.startsWith("week-");
    const monday=mode.startsWith('week-visual')||['week-dec14','week-dec21','week-side'].includes(mode);
    const main=document.querySelector('main'),nav=document.querySelector('nav');
    window.prompts=0;window.published=[];window.clicks=[];window.saved=[];window.pages=[];
    window.webkit={messageHandlers:{orbit:{postMessage:async({command,payload})=>{
      const v=payload?JSON.parse(payload):null;
      capture(command,v);
      if(command==='profileCheck')return {ok:mode!=='api-changed'&&/^[0-9a-f]{64}$/.test(v)};
      if(command==='differentProfile')window.blocked=true;
      if(command==='apiPage'&&mode==='api-storage')return {ok:false};
      if(command==='locateFile'){window.located=v.key;return {ok:true,index:0}}
      if(command==='save')saved.push(v);
      if(command==='snapshot'){saved.length=0;saved.push(...v);}
      if(command==='login')window.needsLogin=true;
      if(command==='refresh')published.push({works:saved.length,pages:pages.length});
      if(command==='progress'&&v.includes('В календаре'))window.prompts++;
      if(command==='page'&&mode==='week-shorter'&&v.key==='2026-12-16')return {ok:false,shorter:true};
      if(command==='page')pages.push(v);
      if(command==='report')window.report=v;
      if(command==='progress'&&v.includes('В календаре')&&mode==='manual')schedule(14);
      const savedDays=mode==='quiet-partial'?[1,2,4,5]:['quiet-cached','quiet-stuck','weekday','saturday','quiet-empty','quiet-stale','plan-only'].includes(mode)?[1,2,3,4,5]:[];
      if(mode.startsWith('api-only'))return {ok:true,run:true,apiOnly:true,useAPI:true,fastAPI:false,quiet:false,
        savedDays:mode==='api-only-plan'?[1,2,3,4,5]:[],weekOnly:mode==='api-only-week',planOnly:mode==='api-only-plan'};
      return {ok:true,run:true,inspectShape:mode==='api-fast',fastAPI:mode.startsWith('api-fast'),useAPI:mode.startsWith('api-'),fileDay:mode==="week-file"?"2026-12-16":null,savedDays:mode.startsWith('api-fast-region')?[2,3,4,5]:mode.startsWith('api-')&&!['api-plan','api-reset','api-weekend-plan'].includes(mode)?[1,2,3,4,5]:savedDays,nextOnly:monday&&mode!=='week-dec14'&&!mode.startsWith('week-visual'),onlyDates:mode==='week-only'?['2026-12-16']:mode==='week-earlier'?['2026-12-10']:[],weekOnly:weekly||mode==='api-week',planOnly:mode==='plan-only'||mode==='plan-absence',quiet:mode.startsWith('api-fast')||mode.startsWith('quiet')||mode.startsWith('week-visual')};
    }}}};
    const el=(name,s,fn)=>{const a=document.createElement(name);a.textContent=s;
      if(fn)a.onclick=()=>{clicks.push(s);fn()};return a};
    const btn=(s,fn)=>el('button',s,fn);
    function gradeScreen(){
      const scroll=el('div','');scroll.id='scroll';
      const row=(s,w)=>{const x=el('article','');for(const t of ['5',w,s,'Ответ на уроке'])x.append(el('span',t));return x};
      main.replaceChildren(el('h2','Оценки'),btn('Статистика',()=>{}),btn('Итоговые',()=>main.replaceChildren(el('h2','Итоговые оценки'))),scroll);
      scroll.append(el('p','Позавчера, 11 декабря'),row('Инф. и ИКТ','10'),el('p','10 декабря'),row('ТВиС','15'),el('p','9 декабря'),row('Англ. яз.','10'),row('Физика','10'),row('Алгебра','20'));
      scroll.onscroll=()=>{if(scroll.scrollTop>0){scroll.onscroll=null;scroll.append(el('p','31 октября'),row('Алгебра','30'),row('Робототехника','10'))}};
    }
    function schedule(day,plan=false){
      if(plan){
        const dates=mode==='plan-absence'?[21,22,23,24,25,26,27]:mode==='cross'?[28,29,30,31,1,2,3]:[7,8,9,10,11,12,13];
        const bar=el('div','');
        const open=btn('',()=>{window.bad=true});
        open.setAttribute('aria-label','Открыть календарь');if(mode==='week-visual-pointer'){
          open.onclick=()=>{};
          open.dispatchEvent=e=>{if(e.type==='pointerdown')popup(false)};
        }
        bar.append(open);
        dates.forEach((v,i)=>{
          const icon=mode==='plan-absence'&&i===0?'⚡ ':'';
          const b=btn(icon+v+' '+'пн вт ср чт пт сб вс'.split(' ')[i],()=>schedule(v,true));
          if(v===day)b.className='active';bar.append(b);
        });
        main.replaceChildren(el('h2','Расписание'),bar,btn('Новое событие',()=>{window.bad=true}));
        const add=(...labels)=>main.append(...labels.map(x=>el('span',x)));
        if(day===21&&mode==='plan-absence'){
          add('РОВ','ДЗ','пропуск','08:00—08:40','-','Обществознание ДЗ пропуск','08:50—09:30',
              'Русский язык','ДЗ','Пропуск','09:50—10:30','Физическая культура ДЗ пропуск 10:50—11:30',
              'Физика','ДЗ','11:40—12:20');
        }else if(day===dates[0])add('РОВ','ДЗ','08:00—08:40','-','Обществознание','08:50','—','09:30','-','Русский язык','09:50—10:30','-','Физическая культура','10:50—11:30','Физика','11:40—12:20','Англ. яз.','12:30—13:10','Алгебра','13:20—14:00');
        else if(dates.indexOf(day)<5)add('Физика','08:00—08:40');
        else add('Выходной');
        return;
      }
      const cross=mode==='cross',week=monday?[14,15,16,17,18,19,20]:cross?[28,29,30,31,1,2,3]:[7,8,9,10,11,12,13];
      const next=monday?[21,22,23,24,25,26,27]:cross?[4,5,6,7,8,9,10]:[14,15,16,17,18,19,20];
      const dates=week.includes(day)?week:next;
      const bar=el('div','');bar.style.display='flex';
      if(mode!=='manual'&&mode!=='quiet-missing'){
        const open=btn('',()=>popup(false));open.setAttribute('aria-label','Открыть календарь');if(mode==='week-visual-pointer'){
          open.onclick=()=>{};
          open.dispatchEvent=e=>{if(e.type==='pointerdown')popup(false)};
        }
        bar.append(open);
      }
      dates.forEach((v,i)=>{
        const b=btn(v+' '+'пн вт ср чт пт сб вс'.split(' ')[i],()=>schedule(v));
        if(weekly){
          const a=el('span',String(v)),z=el('span','пн вт ср чт пт сб вс'.split(' ')[i]);
          b.textContent='';b.append(a,z);a.light=v===day;b.gradient=v===day;
        }else if(v===day)b.className='active';
        bar.append(b);
      });
      main.replaceChildren(el('h2','Задания'),bar,btn('Добавить',()=>{window.bad=true}));
      if(day===16&&(mode==='week-blank'||mode==='week-recovered'&&clicks.filter(s=>s==='16 ср').length===1)){
        main.append(el('div','Загрузка…'));return;
      }
      if((mode==='week-delay'||mode==='quiet-stale')&&day===15){
        const stale=el('p','§ 14');main.append(el('p','Физика'),stale);
        const ready=now+2350;
        if(mode==='week-delay')window.pending=()=>{if(now>=ready){stale.textContent='§ 15';window.pending=null}};
      }else if(mode==='quiet-empty'&&day===16)main.append(el('p','Заданий нет'));
      else if(day===13||day===12)main.append(el('p','Выходной'));
      else main.append(el('p','Физика',()=>{window.opened=day}),el('p','§ '+day));
      if(mode==='week-popup'&&day===13)popup(false);
      function popup(jan){
        document.getElementById('grid')?.remove();
        const grid=el(mode==='week-visual-form'?'form':'div','');grid.id='grid';
        if(mode==='week-visual-panel'){
          grid.getBoundingClientRect=()=>({left:16,top:118,width:280,height:277,right:296});
          grid.append(el('span','Декабрь 2026'));
          const cells=[];
          for(let d=1;d<=31;d++){
            const cell=btn(String(d),()=>{document.elementFromPoint=undefined;schedule(d)});
            cell.setAttribute('type','button');
            const left=35+35*(d%7),top=217+32*Math.floor(d/7);
            cell.getBoundingClientRect=()=>({left,top,right:left+32,width:32,height:32});
            cells.push(cell);grid.append(cell);
          }
          document.elementFromPoint=(x,y)=>cells.find(c=>{
            const b=c.getBoundingClientRect();return x>=b.left&&x<b.right&&y>=b.top&&y<b.top+b.height;
          })||grid;
          grid.tag='form';
          main.append(grid);return;
        }
        if(mode.startsWith('week-visual')){
          for(let col=0;col<7;col++){
            for(let d=(col+6)%7+1;d<=31;d+=7){
              if(mode==='week-visual-alt'&&d===21)continue;
              const cell=btn(String(d),()=>schedule(d));
              cell.setAttribute('type','button');
              cell._left=26+col*34;cell._y=265+32*Math.floor(d/7);
              grid.append(cell);
            }
          }
          if(mode==='week-visual-shadow'){
            const host=el('div','');host.shadowRoot=grid;
            main.append(host);
            const query=document.querySelectorAll;
            document.querySelectorAll=selector=>selector==='*'?[host]:query(selector);
          }else main.append(grid);
          return;
        }
        if(mode!=='week-columns')grid.append(el('span',jan?'Январь':'Декабрь'),el('span',jan?'2027':'2026'));
        const arrow=btn('›',()=>popup(true));arrow.setAttribute('aria-label','Следующий месяц');
        if(mode==='week-by-column'){
          'пн вт ср чт пт сб вс'.split(' ').forEach((w,i)=>{
            const title=el('span',w);title._left=40+i*36;title._y=130;grid.append(title);
            for(let d=(i+6)%7+1;d<=31;d+=7){
              const value=btn(String(d),()=>schedule(d));value._left=title._left;value._y=170+32*Math.floor(d/7);grid.append(value);
            }
          });
          main.append(grid);return;
        }
        if(mode==='week-columns'){
          const row=el('div','');
          'пн вт ср чт пт сб вс'.split(' ').forEach((w,i)=>{const a=el('span',w);a._left=i*50;row.append(a)});
          grid.append(row);
        }else grid.append(arrow,el('div','пн вт ср чт пт сб вс'));
        for(let i=1;i<=(weekly?27:31);i++){
          const choose=()=>{
            if(mode==='week-side'&&i===21||mode==='quiet-stuck'||mode==='week-retry'&&clicks.filter(s=>s==='14').length===1)return;
            if(cross&&!jan)window.bad=true;schedule(i)
          };
          if(mode==='week-leaf'){
            const parent=btn('',()=>{window.bad=true});
            parent.append(el('span',String(i),choose));grid.append(parent);
          }else if(['week-pointer','week-touch','week-columns'].includes(mode)){
            const button=btn(String(i),choose);
            button._left=(i%7)*50;
            let events=[];
            button.dispatchEvent=e=>{
              events.push(e.type);
              if(e.type==='click'){
                if(e.clientX!==25||!e.bubbles||!e.composed||i!==14)window.bad=true;
                if(events.slice(-5).join(' ')!=='pointerdown mousedown pointerup mouseup click')window.bad=true;
                if(mode==='week-touch'&&!events.includes('touchend'))return;
                button.click();
              }
            };
            grid.append(button);
          }else grid.append(btn(String(i),choose));
        }
        main.append(grid);
      }
    }
    const start=mode==='api-only-dates'?11:mode==='plan-absence'?21:monday?14:mode==='cross'?31:(mode==='weekday'||mode==='api-plan'||mode==='week-earlier')?9:mode==='saturday'?12:13;
    nav.append(btn('Лента',()=>main.replaceChildren(el('h2','Лента'))),btn('Расписание',()=>schedule(start,true)),btn('Задания',()=>schedule(start)),btn('Оценки',gradeScreen));
    if(mode==='quiet-login')main.append(el('div','Вход в Госуслуги'));
    window.showMonday=()=>schedule(14);
    if(mode==='week-popup')schedule(13);
    if(mode==='week-earlier')schedule(18);
    // 01:29 Krasnodar, 28 December. The selected strip shows the previous week.
    let now=mode==='plan-absence'?Date.UTC(2026,11,27,22,29):Date.UTC(2026,11,start,9);
    Date.now=()=>now;
    const run=window.setTimeout.bind(window);
    window.setTimeout=(fn,ms)=>run(async()=>{now+=ms;window.pending?.();await fn()},12);

}
(async()=>{for(const scenario of (process.argv.length>2?process.argv.slice(2):['api-fast-401','api-fast-401-data','api-only-401','api-only','api-only-dates','api-only-week','api-only-plan','api-only-error','api-fast-region','api-fast-region-partial','api-fast-region-reject','api-fast-region-mixed','api-fast-region-unbound','api-fast','api-fast-other','api-fast-unbound','api-fast-delta','api-reset','api-weekend-plan','api-mixed','api-neighbor','api-invalid-id','api-block','api-year-period','api-week','api-changed','api-year','api-year-no-weight','api-year-other','api-year-gap','api-year-forecast','api-ok','api-partial','api-login','api-denied','api-cancel','api-multi','api-wrong','api-profile','api-conflict','api-invalid','api-network','api-empty','api-storage','api-plan','week-visual-panel','week-visual-form','week-visual-shadow','week-visual-pointer','week-visual','week-visual-alt','week-file','calendar','manual','cross','quiet','quiet-missing','quiet-login','week-start','week-popup','week-resume','week-delay','week-leaf','week-retry','week-pointer','week-touch','week-columns','week-by-column','quiet-stuck','quiet-cached','quiet-partial','weekday','saturday','plan-only','plan-absence','quiet-stale','quiet-empty','week-blank','week-recovered','week-only','week-earlier','week-shorter','week-dec14','week-dec21','week-side']))await exercise(scenario)})().catch(err=>{console.error(err);process.exitCode=1});
