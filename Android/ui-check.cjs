const assert=require('node:assert/strict')
const script=require('node:fs').readFileSync(__dirname+'/assets/ui.html','utf8').split('<script>')[1].split('</script>')[0]
const nodes={}
const el={style:{setProperty(){}},classList:{toggle(){}}}
const document={documentElement:el,body:el,addEventListener(){},querySelector:k=>nodes[k]??={},querySelectorAll:()=>[]}
global.scrollY=0
const noop=()=>{}
new Function('document','assert','requestAnimationFrame','scrollTo','matchMedia','OrbitLocal',script+`
init({prefs:{animate:false}})
assert.equal(avg([{weight:5,weightScale:10,value:5},{weight:1,value:2},{weightMissing:true,weight:0,value:5}]),'3,00')
assert.equal(avg([{weight:0,value:5}]),'—')
assert.equal(avg([{weight:5,value:5},{weight:5,value:5},{weight:5,value:2}]),'4,00')
assert.equal(dateKey('4 января'),'2027-01-04'.replace('2027',String(+now.slice(0,4)+(+now.slice(5,7)>=9))))
for(let i=0;i<6;i++){
 go(i)
 assert.ok($('main').innerHTML.includes(labels[i]||'Настройки'))
}
assert.ok(!settings().includes('Стекло'))
assert.equal(pageStep(85,300,380),1);assert.equal(pageStep(-85,300,380),-1);assert.equal(pageStep(7,150,380),0)
openPanel(1);assert.ok(settings().includes("Светлая"));back();back();assert.equal(tab,4)
go(1)
showSubject(0,true);openCalc();
calc(0,1);assert.equal(scenarios[0].length,1);calc(0,-1);assert.equal(scenarios[0].length,0)
function checkActions(html){
 for(const action of html.matchAll(/ on(?:click|input|change|focus)="([^"]*)"/g))new Function('event',action[1])
}
assert.equal(avg([{value:5,weight:1},{value:4,weight:199}]),'4,01')
assert.equal(avg([{value:4,weight:15,weightScale:10},{value:5,weight:10,weightScale:10}]),'4,40')
back();back()
select(1);go(0)
assert.equal(q,2)
assert.ok(home().includes('4,67'))
showSubject(0);assert.equal(detail.title,'Алгебра')
openCalc();checkActions(calculator())
calc(0,1);assert.ok(calculator().includes('4,71'))
back();assert.deepEqual(scenarios,{})
back();assert.equal(tab,0)
go(4);select(4)
assert.ok(targets().includes('Годовые оценки'))
go(1);assert.equal(q,2);assert.ok(marks().includes('Ноябрь – декабрь'))
go(3);toggleTask(0)
assert.ok(assignments().includes('Выполнено 1 из 4'))
go(0);assert.ok(home().includes('Выполнено'))
go(5)
for(const page of [0,1,6,5]){
 openPanel(page)
 assert.ok(!settings().includes('Стекло'))
 checkActions(settings())
}
// The same controls must work with imported pages and unknown, missing or forecast results.
const key=week
const sample={profile:true,prefs:{animate:false,scripts:true},grades:[
 {period:2,title:'Математика',grades:[{value:4,weight:1,work:' Обычная   отметка ',date:'7 декабря'}]}],
 lessons1:{key,rows:[{title:'Английский язык',start:480,end:525},{title:'Английский язык',start:540,end:585}]},
 ['tasks'+key]:{rows:[
  {title:'Англ. яз.',text:'Exercise 1',attachment:true},
  {title:'Математика',text:'<img onerror="test()">'},{title:'Рус. яз.',text:'Не задано'}]},
 ['tasks'+plus(key,1)]:{rows:[],confirmedEmpty:true},
 results2:{rows:[{title:'Математика',value:'5',status:'forecast'},
 {title:'Биология',value:'4',status:'official',annualColumn:true}]}}
init(sample);q=2;day=key;go(2)
assert.equal(schedule().split('Exercise 1').length,2)
assert.equal(schedule().split('aria-label="Вложение').length,2)
assert.ok(!schedule().includes('<img'))
const a='a'.repeat(64),b='b'.repeat(64)
const attachments=files({title:'Физика',files:[a,b,a,'invalid']})
checkActions(attachments)
assert.equal(attachments.split('class="action file"').length,2)
assert.ok(attachments.includes('Файл 2')&&!attachments.includes('Файл 3'))
assert.ok(!files({files:[a]}).includes('dialog'))
assert.equal(files({files:['invalid']}),'')
go(3);assert.ok(assignments().includes('Ничего не задано'))
toggleTask(0);filters(2)
assert.ok(assignments().includes('1/3')&&assignments().includes('Exercise 1')&&!assignments().includes('Математика'))
go(1)
assert.ok(missingNames().includes('Английский язык'))
showSubject(0,true)
assert.ok(!subjectScreen().includes('Обычная'))
back();go(4);select(1)
assert.ok(targets().includes('Выставлено 1 из 2'))
assert.ok(!targets().includes('Оценка 5'))
for(let i=0;i<6;i++){go(i);checkActions($('main').innerHTML)}
day=now
updateDate(new Date('2027-01-04T00:01:00Z'))
assert.equal(day,'2027-01-04');assert.equal(week,day)
day='2027-01-07'
updateDate(new Date('2027-01-05T00:01:00Z'))
assert.equal(day,'2027-01-07')
console.log("OK · navigation, demo and imported screens, grade calculation, schedule, filters, settings")

`)(document,assert,noop,noop,()=>({matches:false}),{post:noop})
