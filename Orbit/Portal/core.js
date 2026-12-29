// Read-only probe. No network, form values, URLs in messages, or storage access.
(() => {
'use strict';
const courses=['Практикум по геометрии','Практикум по алгебре','Россия МГ','Россия — мои горизонты (МГ)','РОВ','Разговоры о важном','Физ. культура','Рус. язык','Вер. и стат.','Информатика и ИКТ','Ин. яз.','Биол.','ОБЖиЗР','Геогр.','Английский яз.','Алгебра','Геометрия','Математика','Русский язык','Литература','Английский язык','Физика','Информатика','Биология','Химия','История','Обществознание','География','Труд','Музыка','Физическая культура','ОБЗР','Физкультура','Вероятность и статистика','ИЗО','Родной язык','Кубановедение','ТВиС','Англ. яз.','Инф. и ИКТ','Рус. яз.','Технология','Немецкий язык','Черчение','Основы безопасности и защиты Родины','Французский язык','Индивидуальный проект','Астрономия','ОБЖ','Россия — мои горизонты','История России','Всеобщая история','Изобразительное искусство','Труд (технология)'];
const workTypes=['Устный ответ','Ответ на уроке','Самостоятельная работа','Самостоятельная','Тест','Контрольная работа','Практическая работа','Домашнее задание','Лабораторная работа','Диктант','Сочинение','Проект','Проверочная работа','Классная работа'];
function workDetails(element){
  // Extract only a short date and an allowed category near the mark.
  for(let i=0,box=element.parentElement;i<4&&box&&box!==document.body;i++,box=box.parentElement){
    if(box.getBoundingClientRect().height>215||box.querySelector('input,textarea,select,iframe,form')) break;
    const label=box.innerText||'';
    if(label.length>240) break;
    const dates=label.match(/(?:^|[^0-9])(?:0?[1-9]|[12][0-9]|3[01])\s+(?:января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря)/gi)||[];
    if(dates.length!==1)continue;
    const date=dates[0].replace(/^\D+/,'').replace(/\s+/g,' ');
    const work=workTypes.find(t=>label.toLowerCase().includes(t.toLowerCase()));
    return work?{date,work}:{date};
  }
}
function inspect(){
  if (!['https://www.gosuslugi.ru','https://gosuslugi.ru'].includes(location.origin) ||
      !/^\/school(?:\/|$)/.test(location.pathname)) return {state:'outside'};
  if (!document.body || document.querySelector('input[type="password"],input[autocomplete="one-time-code"]'))
    return {state:'skip'};
  const block = 'script,style,template,noscript,svg,iframe,canvas,form,input,select,textarea,[contenteditable],[hidden],[aria-hidden="true"],[inert],nav,footer';
  const character = /^[1-5]$/;
  const weight = /^(?:вес\s*[:=]?\s*)?[×xх]?\s*([1-9]\d{0,2}|1000)$/i;
  const clean = text => text.replace(/\s+/g,' ').trim();
  function visible(element) {
    if (!element || element.closest(block)) return false;
    if (element.checkVisibility && !element.checkVisibility({opacityProperty:true,visibilityProperty:true})) {
      if (getComputedStyle(element).display !== 'contents') return false;
    }
    const s = getComputedStyle(element);
    return s.display!=='none' && s.visibility==='visible' && s.opacity!=='0';
  }
  // Start only with a standalone single-digit mark. A combined "520" is ambiguous.
  const scan = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  const hits = [], labels=[], grades=[];
  let textNode;
  while ((textNode=scan.nextNode())) {
    const raw = textNode.nodeValue;
    if(raw.length>90 || !raw.trim()) continue;
    if(labels.length<55 && visible(textNode.parentElement)) labels.push(clean(raw));
    if(!character.test(clean(raw))) continue;
    const mark = Number(clean(raw));
    let parent = textNode.parentElement;
    if (!visible(parent)) continue;
    // Both numbers must be the only two values of a small visual group.
    // Avoid counting a date, an overall score, or a full paragraph as a pair.
    for (let depth=0; depth<5 && parent && parent!==document.body; depth++,parent=parent.parentElement) {
      if (!visible(parent) || parent.querySelector('input,textarea,select,iframe,form')) break;
      const rect=parent.getBoundingClientRect();
      if (rect.height>180) break;
      if (rect.width<=0 || rect.height<=0) continue;
      const values=[];
      const local=document.createTreeWalker(parent,NodeFilter.SHOW_TEXT);
      let child;
      while ((child=local.nextNode())) {
        if (!visible(child.parentElement)) continue;
        const text=clean(child.nodeValue);
        if (!text) continue;
        values.push({text,child});
        if (values.length>4 || text.length>26) break;
      }
      if (values.length===1) continue;
      if (values[0]?.child!==textNode || values.length>4) break;
      const match = values.slice(1).map(v=>v.text).join(' ').match(weight);
      if (!match) break;
      // Do not infer a weight from two adjacent grade badges of equal prominence.
      const last=values[values.length-1].child.parentElement;
      const styleA=getComputedStyle(textNode.parentElement), styleB=getComputedStyle(last);
      if (Number(match[1])<=5 && values.length===2 && /^\d$/.test(values[1].text) &&
          parseFloat(styleB.fontSize)>=parseFloat(styleA.fontSize) && !last.matches('sub,sup')) break;
      hits.push([mark,Number(match[1])]);
      const grade={value:mark,weight:Number(match[1])};
      const meta=workDetails(parent);
      if(meta)Object.assign(grade,meta);
      grades.push(grade);
      if (hits.length>250) return {state:'many'};
      break;
    }
  }

  if(!hits.length)return {state:'empty'};
  const header=labels;
  const quarters=Array.from(header.join(' ').matchAll(/(?:^|\s)([1-4])(?:-я)?\s*(?:четверть|четв\.|чт\.)/gi));
  const quarter=quarters.length===1?quarters[0]:null;
  const found=courses.filter(t=>header.some(v=>v.toLowerCase()===t.toLowerCase()));
  const title=found[0];
  const ok=found.length===1 && quarter && /средний балл/i.test(header.join(' ')) &&
           !header.some(v=>/^(статистика|итоговые оценки|все предметы)$/i.test(v));
  const record=ok?{title,period:Number(quarter[1]),grades}:null;
  return {state:'found',pairs:hits,record};
}
const days=['вс','пн','вт','ср','чт','пт','сб'];
const months='января февраля марта апреля мая июня июля августа сентября октября ноября декабря'.split(' ');
const clean=s=>(s||'').replace(/\s+/gu,' ').trim();
const low=s=>clean(s).toLowerCase();
const dayMs=86400000;
function moscowMidnight(now=Date.now()){
  // Civil date in Krasnodar (UTC+3), represented internally as a UTC date.
  const day=new Date(now+10800000);
  return Date.UTC(day.getUTCFullYear(),day.getUTCMonth(),day.getUTCDate());
}
const iso=t=>new Date(t).toISOString().slice(0,10);
function calendarDate(label,now=Date.now(),timetable=false){
  const today=moscowMidnight(now);
  const a=low(label).match(/^(\d{1,2})\s*(пн|вт|ср|чт|пт|сб|вс)(?:\s*сегодня)?$/);
  if(!a)return null;
  // The recurring timetable may still display last week's Monday.
  // Homework keeps its own narrower date window.
  const earliest=timetable ? -7-(new Date(today).getUTCDay()+6)%7 : -6;
  for(let i=earliest;i<=13;i++){
    const d=new Date(today+i*dayMs);
    if(d.getUTCDate()===+a[1]&&days[d.getUTCDay()]===a[2])return iso(d);
  }
  return null;
}
function dateLabel(label,now=Date.now()){
  let l=low(label).replace(/^(на|срок сдачи|сдать до|до|к)[: ]+/, '');
  const today=moscowMidnight(now);
  if(l==='позавчера')return iso(today-2*dayMs);
  if(['вчера','сегодня','завтра','послезавтра'].includes(l))return iso(today+(['вчера','сегодня','завтра','послезавтра'].indexOf(l)-1)*dayMs);
  const m=l.match(/^(?:(?:сегодня|завтра|послезавтра|позавчера|вчера|понедельник|вторник|среда|четверг|пятница|суббота|воскресенье|пн|вт|ср|чт|пт|сб|вс)[, ]+)?(\d{1,2})[ .]+([а-яё]+|\d{2})(?:[ .]+(20\d\d))?(?:[, ]+(?:пн|вт|ср|чт|пт|сб|вс))?$/);
  if(!m)return null;
  const month=/^\d+$/.test(m[2])?+m[2]-1:months.indexOf(m[2]);
  if(month<0||month>11)return null;
  const year=new Date(today).getUTCFullYear();
  for(const y of m[3]?[+m[3]]:[year,year+1,year-1]){
    const t=Date.UTC(y,month,+m[1]);
    if(new Date(t).getUTCDate()===+m[1]&&Math.abs(t-today)<=182*dayMs)return iso(t);
  }
  return null;
}
const names=new Map(courses.map(t=>[low(t),t]));
const course=t=>names.get(low(t));
const range=/(\d{1,2})\s*:\s*([0-5]\d)\s*[-–—−‑‒]\s*(\d{1,2})\s*:\s*([0-5]\d)/;
const info=/^(?:лента|расписание|задания|оценки|назад|подробнее|готово|показать ещё|свернуть|отметить выполненным|не выполнено|выполнено|не сделано|сделано|открыть|домашнее задание|дз|на дом|предстоящие|все|задано|выполнить|добавить|скачать)$/i;
function lessonRows(lines){
  const found=[];
  lines=lines.flatMap(raw=>{
    // Attendance belongs to this date, not the repeating lesson title.
    const t=clean(raw).replace(/[\u200b-\u200f\u2060\ufeff]/g,'')
      .replace(/(?:^|\s+)пропуск(?=\s|$)/gi,' ').trim();
    if(!t)return [];
    const m=t.match(range);
    const head=m?t.slice(0,m.index).trim():t;
    const name=head.replace(/\s+ДЗ$/i,'').trim();
    if(course(name)&&(m||name!==head))return [name,...(name!==head?['ДЗ']:[]),...(m?[m[0]]:[])];
    return [t];
  });
  let current=null;
  for(let i=0;i<lines.length;i++){
    const s=clean(lines[i]),name=course(s);
    if(name){current={title:name};continue}
    if(!name&&/^[А-ЯЁ][а-яёА-ЯЁ .()—-]{1,54}$/.test(s)&&!info.test(s)&&
       !/^(?:время|сегодня|завтра|урок|кабинет|учитель|расписание|перемена|новое событие)/i.test(s)&&
       /^(?:ДЗ\s+)?\d{1,2}\s*:/.test(lines.slice(i+1,i+5).join(' '))&&subjectName(s)){
      current={title:s};continue;
    }
    if(!current)continue;
    if(/^ДЗ$/i.test(s))current.homework=true;
    const room=s.match(/^(?:каб(?:инет)?\.?|ауд\.?)\s*[:№]?\s*(.{1,30})$/i);
    if(room)current.room=room[1];
    const teacher=s.match(/^Учитель[: ]+([а-яё .-]{3,88})$/i);
    if(teacher)current.teacher=teacher[1];
    const m=[s,...lines.slice(i+1,i+8)].join(' ').match(range);
    if(!current.start && m && m.index===0 && /^\d{1,2}/.test(s)){
      const start=+m[1]*60+(+m[2]),end=+m[3]*60+(+m[4]);
      if(start>0&&start<end&&end<1440&&end-start<=180){
        current.start=start;current.end=end;
        found.push(current);
      }
    }
  }
  return found;
}
function fileHint(text){
  const s=clean(text).toLowerCase().replace(/ё/g,'е');
  if(/без (?:файл|вложен)|(?:вложений|файлов) нет|не прикрепл|не прилага|нет (?:вложений|файлов)/.test(s))return false;
  return /📎|(?:^|[^а-яa-z])(?:файл(?:а|ы|е|у|ов|ам|ами|ах|ом)?|вложени[а-я]*|вложенн[а-я]*|прикреп[а-я]*|прилага[а-я]*|приложенн[а-я]*|скача[йть][а-я]*|attachments?|paperclip|download|скрепка|материалы к уроку)(?![а-яa-z])|(?:см\.?|в|из)\s+приложени[ияе]|\.(?:pdf|docx?|pptx?|xlsx?|jpe?g|png|heic|rtf|txt|zip|mp[34]|mov|webp)(?![a-z0-9])/.test(s);
}
function learnCourses(list){
  if(!Array.isArray(list))return;
  for(const name of list.slice(0,100)){
    if(typeof name==='string'&&/^[А-ЯЁ][а-яёА-ЯЁ .()—-]{1,54}$/.test(name)&&subjectName(name)&&!course(name))
      names.set(low(name),name);
  }
}
function noHomework(input){
  const line=low(input).replace(/[.!…]+$/,'').replace(/ё/g,'е');
  const label=line.replace(/заданий на (?:сегодня|завтра|этот день|выбранный день|данный день|эту дату|выбранную дату) нет$/, 'заданий нет').replace(/^(?:(?:на )?(?:сегодня|завтра|этот день|выбранный день|данный день|эту дату|выбранную дату|этот урок)|пока|у вас)[,:]?\s+/,'')
    .replace(/\s+на (?:сегодня|завтра|этот день|выбранный день|данный день|эту дату|выбранную дату)$/,'');
  return /^(?:(?:домашних )?заданий (?:еще |пока )?(?:нет|не найдено|не задано)|(?:нет|не найдено) (?:домашних )?заданий|(?:пока |еще )?(?:ничего )?не задано|(?:домашние )?задания (?:еще |пока )?не (?:заданы|найдены)|домашнее задание (?:пока )?не задано|(?:дз|домашнее задание) (?:нет|отсутствует|не задано)|нет (?:дз|домашнего задания)|(?:домашние )?задания отсутствуют|(?:домашних )?заданий (?:еще |пока )?не выдано|ничего не задали)$/.test(label);
}
function tasks(lines,defaultDate=null,now=Date.now(),singleDay=false,bodyIndices=null){
  const groups=new Map();
  let day=defaultDate,name=null,body=[],file=false;
  function flush(){
    const text=body.join('\n').trim();
    if(day&&name&&(text||file)&&text.length<=1500){
      if(!groups.has(day))groups.set(day,[]);
      groups.get(day).push({title:name,text:text||'Задание во вложении',attachment:file});
    }
    name=null;body=[];file=false;
  }
  for(const [index,input] of lines.entries()){
    const l=clean(input);
    if(name&&bodyIndices?.has(index)){body.push(l);continue}
    if(/^лента$/i.test(l)&&name){flush();break}
    const date=singleDay&&name?null:dateLabel(l,now);
    if(date){flush();day=date;continue}
    if(course(l)){flush();name=course(l);continue}
    if(noHomework(l))continue;
    if(name&&fileHint(l)&&!/^https?:/i.test(l))file=true;
    if(!name||info.test(l)||range.test(l)||calendarDate(l,now))continue;
    if(/^[^\s/]+\.(?:pdf|docx?|pptx?|xlsx?|jpe?g|png|heic|rtf|txt|zip|mp[34]|mov|webp)$/i.test(l)){file=true;continue}
    if(/^(?:📎|файлы?|вложения?|прикрепленные файлы)(?:\s*[:(]?\s*\d+\)?)?$/i.test(l))continue;
    if(!l||/https?:\/\/|@|возможно, у вас подключён VPN|выберите профиль|^задано\s+\d/i.test(l))continue;
    body.push(l);
  }
  flush();
  return [...groups].map(([key,rows])=>({kind:'tasks',key,rows}));
}
// Annual summary: keep empty columns in place. Never use a neighbouring
// number from another row, or infer "official" from an integer alone.
function termKey(s){
  const v=low(s).replace(/\s+/g,'');
  if(/^(?:год|годовая|загод|итогзагод)$/.test(v))return 'year';
  const n=v.match(/^(1|2|3|4|i{1,3}|iv)(?:-?я)?(?:чт?|четв?|четверть|четверти)?\.?$/);
  return n?({i:'1',ii:'2',iii:'3',iv:'4'}[n[1]]||n[1]):null;
}
function annualGrid(rows,forecast=false){
  const out=new Map(), seen=new Set(), rejected=new Set();
  for(let i=0;i<rows.length;i++){
    const header=rows[i].map(c=>termKey(c.text));
    if(!['1','2','3','4','year'].every(k=>header.filter(v=>v===k).length===1))continue;
    if(header.join('|')==='1|2|3|4|year')header.unshift(null);
    const first=header.indexOf('1');
    if(first<1||!(first<header.indexOf('2')&&header.indexOf('2')<header.indexOf('3')&&header.indexOf('3')<header.indexOf('4')&&header.indexOf('4')<header.indexOf('year')))continue;
    for(const row of rows.slice(i+1)){
      if(row.length!==header.length)continue;
      const names=row.slice(0,first).map(c=>course(c.text)).filter(Boolean);
      if(names.length!==1)continue;
      const title=names[0];
      if(seen.has(title)){rejected.add(title);continue}
      seen.add(title);
      header.forEach((key,j)=>{
        if(!key)return;
        const cell=row[j],value=clean(cell.text).replace('.',',');
        if(!/^[1-5](?:,\d{1,2})?$/.test(value)||Number(value.replace(',','.'))>5)return;
        const meta=cell.meta||'';
        const prediction=/прогноз|forecast|predict|dashed/i.test(meta);
        const explicit=/(?:^|\s)(?:выставлено|выставлена|выставленная оценка|официальная оценка)(?:\s|$)/i.test(meta);
        const status=prediction?'forecast':explicit&&value.length===1?'official':forecast?'forecast':'unknown';
        if(!out.has(key))out.set(key,[]);
        out.get(key).push({title,value,status,annualColumn:true});
      });
    }
    return [...out].map(([key,items])=>({kind:'results',key,rows:items.filter(x=>!rejected.has(x.title))})).filter(p=>p.rows.length);
  }
  return null;
}
function results(lines,key){
  if(!key||!lines.some(v=>low(v)==='итоговые оценки'))return [];
  const forecast=lines.some(v=>/прогноз/i.test(v));
  const explicit=lines.some(v=>/^(?:итоговые оценки выставлены|выставленные итоговые оценки|итоговая оценка выставлена)$/i.test(clean(v)));
  const rows=[];
  for(let i=0;i<lines.length;i++){
    const title=course(lines[i]);
    if(!title)continue;
    const value=clean(lines[i-1]);
    if(!/^[1-5]([.,]\d{1,2})?$/.test(value)||Number(value.replace(',','.'))>5)continue;
    const status=forecast?'forecast':explicit&&value.length===1?'official':'unknown';
    rows.push({title,value:value.replace('.',','),status});
  }
  return rows.length?[{kind:'results',key,rows}]:[];
}

function feed(lines,now=Date.now()){
  const items=[];
  let day=null, group=null, item=[];
  function flush(){
    const idx=item.findIndex(v=>course(v));
    if(!day||!group||idx<0){item=[];return}
    const title=course(item[idx]);
    const clock=item.find(v=>/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(v));
    const data={day,title,kind:group,clock};
    const body=item.slice(idx+1).filter(t=>t!==clock&&!info.test(t)&&!/^не задано[.!]?$/i.test(t)&&!/\bhttps?:|@|VPN|^\d+$/.test(t)).join(' ').slice(0,400);
    if(group==='grade'){
      const nums=item.filter(t=>/^\d{1,4}$/.test(t)).map(Number);
      if(nums.length>0&&nums.length<=2&&nums[0]>=1&&nums[0]<=5){
        data.value=nums[0];
        if(nums[1]&&nums[1]<=1000)data.weight=nums[1];
        const work=workTypes.find(t=>low(body).includes(low(t)));
        if(work)data.body=work;
        items.push(data);
      }
    }else if(body&& !item.some(t=>/^не задано[.!]?$/i.test(t)))items.push({...data,body});
    item=[];
  }
  for(const raw of lines){
    const t=clean(raw);
    if(low(t)==='лента'&&day){flush();break}
    const d=dateLabel(t,now);
    if(d){flush();day=d;group=null;continue}
    if(/^(оценки|оценка|домашние задания|домашнее задание)$/i.test(t)){
      flush();group=/^оцен/i.test(t)?'grade':'homework';continue;
    }
    if(!day||!group)continue;
    if(/^\d\d:\d\d$/.test(t)&&item.some(s=>/^\d\d:\d\d$/.test(s)))flush();
    if(item.length<20)item.push(t);
  }
  flush();
  return items.slice(0,100);
}

// The grade tab groups several badges under a single Russian date heading.
const aliases=new Map(Object.entries({
 'англ. яз.':'Английский язык','английский яз.':'Английский язык',
 'твис':'Вероятность и статистика','вер. и стат.':'Вероятность и статистика',
 'инф. и икт':'Информатика','информатика и икт':'Информатика',
 'рус. яз.':'Русский язык','рус. язык':'Русский язык','биол.':'Биология',
 'физ. культура':'Физическая культура','физкультура':'Физическая культура',
 'геогр.':'География','труд (технология)':'Труд','основы безопасности и защиты родины':'ОБЗР'
}));
function subjectName(raw){
  const t=clean(raw);
  if(!/^[А-Яа-яЁё][А-Яа-яЁё0-9 .()—–-]{1,54}$/.test(t)||info.test(t)||
     /^(?:итоговые|статистика|средний балл|класс|вес|сегодня|вчера|позавчера|показать|загрузить|пока нет)/i.test(t)||
     workTypes.some(w=>low(t)===low(w)))return null;
  return aliases.get(low(t))||course(t)||t;
}
function quarter(month){return month>=11?2:month>=9?1:month>=4?4:3}
function gradeHistory(lines,now=Date.now(),ids=[]){
  const today=moscowMidnight(now),d=new Date(today);
  const year=d.getUTCFullYear()-(d.getUTCMonth()<8?1:0);
  const rows=[],a=lines.map(clean).filter(Boolean);
  let day=null,invalid=0,prior=false;
  for(let i=0;i<a.length;i++){
    const s=a[i];
    if(/^лента$/i.test(s))break;
    let label=s;
    if(/^\d{1,2}$/.test(s)&&months.includes(low(a[i+1])))label+=' '+a[++i];
    const m=low(label).match(/^(?:(?:позавчера|вчера|сегодня)[, ]+)?(\d{1,2})[ .]+([а-яё]+|\d{2})(?:[ .]+(20\d\d)(?:\s*г\.?)?)?$/);
    if(m&&(months.includes(m[2])||/^\d\d$/.test(m[2]))){
      const month=/^\d\d$/.test(m[2])?+m[2]-1:months.indexOf(m[2]);
      const y=m[3]?+m[3]:year+(month<8?1:0);
      const t=Date.UTC(y,month,+m[1]);
      day=null;
      if(month<0||month>11||new Date(t).getUTCDate()!==+m[1]){invalid++;continue}
      if(t>today){invalid++;prior=true;continue}
      if(t<Date.UTC(year,8,1)){prior=true;continue}
      day=iso(t);continue;
    }
    if(/^(?:сегодня|вчера|позавчера)$/i.test(s)){
      day=dateLabel(s,now);
      if(day<iso(Date.UTC(year,8,1))){prior=true;day=null}
      continue;
    }
    if(!day||!/^[1-5]$/.test(s))continue;
    let j=i+1;
    if(/^(вес[: ]?|×|x|х)$/i.test(a[j]))j++;
    const w=clean(a[j]).match(/^(?:вес\s*[:=]?\s*)?[×xх]?\s*([1-9]\d{0,2}|1000)$/i);
    if(!w){invalid++;continue}
    const title=subjectName(a[j+1]);
    if(!title){invalid++;continue}
    const month=Number(day.slice(5,7));
    const grade={value:+s,weight:+w[1],date:Number(day.slice(-2))+' '+months[month-1]};
    if(typeof ids[i]==='string'&&/^[a-zA-Z0-9_-]{1,64}$/.test(ids[i]))grade.workID=ids[i];
    const work=workTypes.find(t=>low(a[j+2]).startsWith(low(t)));
    if(work){
      // A numbered test and another test of the same type are distinct.
      const label=clean(a[j+2]);
      grade.work=label.length<=42 ? label : work;
    }
    rows.push({title,period:quarter(month),day,grade});
    i=j+1;
  }
  return {rows,invalid,prior};
}
// Compare day coverage after filtering repeated, fully described cards.
function collect(book,rows){
  const groups=new Map(),seen=new Set();
  for(const row of rows){
    const key=row.day+'|'+low(row.title);
    if(!groups.has(key))groups.set(key,[]);
    const g=row.grade;
    if(g.workID){
      const fingerprint=JSON.stringify([low(row.title),row.period,g.workID]);
      if(seen.has(fingerprint))continue;
      seen.add(fingerprint);
    }else if(g.work){
      const fingerprint=JSON.stringify([key,g.value,g.weight,low(g.work)]);
      if(seen.has(fingerprint))continue;
      seen.add(fingerprint);
    }
    groups.get(key).push(row);
  }
  for(const [key,items] of groups)if((book.get(key)?.length||0)<=items.length)book.set(key,items);
}
function records(book){
  const bySubject=new Map();
  for(const r of [...book.values()].flat().sort((x,y)=>y.day.localeCompare(x.day))){
    const key=r.period+'|'+low(r.title);
    if(!bySubject.has(key))bySubject.set(key,{title:r.title,period:r.period,grades:[]});
    bySubject.get(key).grades.push(r.grade);
  }
  return [...bySubject.values()];
}

globalThis.OrbitCore={learnCourses,noHomework,fileHint,termKey,annualGrid,gradeHistory,collect,records,quarter,subjectName,feed,inspect,course,calendarDate,dateLabel,lessonRows,tasks,results,moscowMidnight,iso,low,clean};
})()
