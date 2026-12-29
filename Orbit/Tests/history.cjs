const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const env={};
vm.runInNewContext(fs.readFileSync(__dirname+'/../Portal/core.js','utf8'),env);
const c=env.OrbitCore,now=Date.UTC(2026,11,13,9);
const first=['Оценки','Статистика','Итоговые','Позавчера, 11 декабря','5','10','Инф. и ИКТ','Ответ на уроке','10 декабря','5','15','ТВиС','Ответ на уроке','9 декабря','5','10','Англ. яз.','Ответ на уроке','5','10','Физика','Ответ на уроке','5','20','Алгебра','Ответ на уроке'];
const rest=['7 декабря','5','15','Алгебра','25 ноября','5','10','Алгебра','23 ноября','5','15','Алгебра','16 ноября','4','30','Алгебра','1','ноября','4','1','Робототехника','4','1','Робототехника','31 октября','2','25','Алгебра'];
const sample=c.gradeHistory(first,now);
assert.equal(sample.rows.length,5);assert.equal(sample.invalid,0);
assert.equal(sample.rows[0].day,'2026-12-11');
const book=new Map();
for(const lines of [first,[...first,...rest],rest,first]){
  const sample=c.gradeHistory(lines,now);assert.equal(sample.invalid,0);
  c.collect(book,sample.rows);
}
const records=c.records(book);
assert.equal(records.length,7);
assert.equal(records.find(s=>s.title==='Робототехника').grades.length,2);
assert.equal(records.find(s=>s.period===1).grades[0].value,2);
const algebra=records.find(s=>s.title==='Алгебра'&&s.period===2);
assert.equal(algebra.grades.length,5);
const points=algebra.grades.reduce((a,g)=>a+g.value*g.weight,0),weights=algebra.grades.reduce((a,g)=>a+g.weight,0);
assert.equal(points,420);assert.equal(weights,90);
assert.equal((points/weights).toFixed(2),'4.67');
const year=c.gradeHistory(['1 апреля','5','5','Химия','31 марта','4','3','Химия','1 января','5','10','Труд','31 декабря','5','10','Труд','1 сентября','4','30','Труд','31 августа 2026','5','30','Литература'],Date.UTC(2027,4,10));
assert.equal(year.rows.map(r=>r.period).join(','),'4,3,3,2,1');
assert(year.prior);
assert.equal(c.gradeHistory(['1 ноября','5','Алгебра','4','0','Труд','31 ноября','5','10','Физика'],now).rows.length,0);
assert.equal(c.gradeHistory(['Сегодня','5','15','Инф. и ИКТ'],Date.UTC(2026,10,30,22)).rows[0].day,'2026-12-01');
console.log('Grade groups, aliases, duplicate works, year, quarters, weights OK');

{
 const book=new Map();
 const sample=c.gradeHistory(['14 декабря','4','20','Биол.','1 ноября','5','10','Биология','31 октября','2','30','Биол.'],Date.UTC(2026,11,15));
 c.collect(book,sample.rows);
 const groups=c.records(book);
 assert.equal(groups.length,2);
 assert.equal(groups.find(x=>x.period===2&&x.title==='Биология').grades.map(x=>x.value).join(','),'4,5');
 assert.equal(groups.find(x=>x.period===1).grades[0].value,2);
 console.log('Biology Oct/Nov/Dec OK');
}
{
 const b=new Map(),date=Date.UTC(2026,11,25);
 const row=['4','20','Биология','Ответ на уроке'];
 const rows=['15 декабря','5','10','Биология','Ответ на уроке','4','15','Биология','Ответ на уроке','5 ноября',...row,...row];
 for(const lines of [rows,rows,['5 ноября',...row]])c.collect(b,c.gradeHistory(lines,date).rows);
 assert.equal(JSON.stringify(c.records(b)[0].grades.map(g=>[g.value,g.weight])), '[[5,10],[4,15],[4,20]]');
 c.collect(b,c.gradeHistory(['5 ноября',...row,'4','20','Биол.','Тест',...row],date).rows);
 assert.equal(c.records(b)[0].grades.length,4);
 console.log('Biology duplicate and separate work types OK');
}
{
 const b=new Map(),lines=['9 декабря','5','10','Химия','Тест №1','5','10','Химия','Тест №2'];
 for(let i=0;i<2;i++)c.collect(b,c.gradeHistory(lines,now).rows);
 assert.equal(c.records(b)[0].grades.length,2);
 assert.equal(c.gradeHistory(['20 декабря'],now).invalid,1);
 assert(c.fileHint('Скрепка'));
 assert(!c.fileHint('Вложений нет'));
 console.log('Numbered tests, future dates and attachment hints OK');
}
{
 const lines=['9 декабря',...Array(3).fill(['4','10','Химия','Тест']).flat()];
 const ids=[];ids[1]='a';ids[5]='b';ids[9]='a';
 const book=new Map();
 c.collect(book,c.gradeHistory(lines,now,ids).rows);
 assert.equal(c.records(book)[0].grades.map(g=>g.workID).join(','),'a,b');
 console.log('Identical cards with distinct grade IDs OK');
}
