const assert=require("node:assert/strict")
global.window=global;global.location=new URL('https://www.gosuslugi.ru/school/feed')
global.addEventListener=()=>{}
global.document={body:{},hidden:false,querySelector:()=>null,querySelectorAll:()=>[]}
global.orbitSavedDays=[1,2,3,4,5]
const start=Date.now(),clock=Date.now
Date.now=()=>Date.UTC(2027,0,2,12)+(clock()-start)
global.fetch=async (url,opt)=>{
 if(!opt.body)return Response.json([{student_id:'private-profile'}])
 const rows=JSON.parse(opt.body)
 return Response.json(rows.map(q=>({...q,data:q.obj_type==='student_homeworks_materials'?[{homeworks_id:'hidden',plan_ready_date:'2027-01-04',subject_name:'Физика',description:'пример'}]:[]})))
}
require('./assets/core.js')
require('./assets/sync.js')
setTimeout(()=>{
 const d=JSON.parse(orbitAndroidRead())
 assert.ok(d?.done)
 assert.equal(d.profile.length,64)
 assert.equal(d.pages.find(p=>p.key==='2027-01-04').rows[0].title,'Физика')
 console.log("OK · Android API adapter")
},1700)
