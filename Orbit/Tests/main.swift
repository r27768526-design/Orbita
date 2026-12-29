import Foundation
// From Orbit directory, with Xcode installed on macOS, run
// xcrun swiftc Shared/Model.swift Shared/Pages.swift App/Example.swift Tests/main.swift -o /tmp/orbit-math && /tmp/orbit-math
let legacy=try JSONDecoder().decode(Grade.self,from:Data(#"{"value":5,"weight":1}"#.utf8))
let half=Grade(value:3,weight:5,weightScale:10)
let fractional=Score([half,legacy])
precondition(legacy.scale==1 && half.validWeight && fractional.weighted=="4,33")
precondition(fractional.fives(target:450,weight:1)=="Пятёрок до цели — 1")
precondition(Grade.display(half.weight,scale:half.scale)=="0,5")
precondition(!Grade(value:4,weight:2,weightScale:0).validWeight)
let missingWeight=Grade(value:2,weight:0,date:"8 декабря",workID:"sample:0",weightMissing:true)
precondition(Incoming(title:"Физика",period:2,grades:[missingWeight]).valid)
precondition(Score([missingWeight,legacy]).weighted=="5,00")
precondition(Score([missingWeight]).weighted=="—")
precondition(SchoolPage(kind:"results",key:"1",rows:[SchoolRow(title:"Труд",value:"Зач.",status:"official",annualColumn:true)]).valid)
let algebra = Example.data(period:2)[0]
let s = algebra.score
precondition(s.weighted == "4,67")
precondition(s.weights == 90 && s.points == 420 && s.count == 5)
precondition(s.fives(target:470,weight:15) == "Пятёрок до цели — 1")
precondition(s.fives(target:467,weight:15) == "Пятёрок до цели — 1")
precondition(s.fives(target:466,weight:15) == "Цель достигнута")
precondition(s.fives(target:500,weight:1).contains("недостижимо"))
precondition(Score([]).weighted == "—")
precondition(Score.format(801,200) == "4,01")
precondition(Score(algebra.grades+[Grade(value:5,weight:15)]).weighted == "4,71")
precondition(!Incoming(title:"Алгебра",period:2,grades:[Grade(value:3,weight:0)]).valid)
precondition(Incoming(title:"Труд (технология)",period:1,grades:algebra.grades).valid)
for q in 1...4 {
    for sub in Example.data(period:q) {
        let v = try JSONDecoder().decode(Subject.self,from:JSONEncoder().encode(sub))
        precondition(v.id == sub.id && v.grades == sub.grades)
        for t in stride(from:400,to:500,by:1) {
            for w in [1,10,15,20,30] {
                var n = 0
                while (v.score.points+5*w*n)*100 < t*(v.score.weights+w*n) { n += 1 }
                let expected = n == 0 ? "Цель достигнута" : "Пятёрок до цели — \(n)"
                precondition(v.score.fives(target:t,weight:w) == expected)
            }
        }
    }
}
print("Orbit • расчёты проверены")
let page = try JSONDecoder().decode(SchoolPage.self,from:Data(#"{"kind":"lessons","key":"2026-12-14","rows":[{"title":"РОВ","start":480,"end":520,"homework":true}]}"#.utf8))
precondition(page.valid)
precondition(!SchoolPage(kind:"lessons",key:"2026-02-31",rows:page.rows).valid)
precondition(!SchoolPage(kind:"lessons",key:"2026-12-14",rows:[SchoolRow(title:"Физика",start:600,end:590)]).valid)
precondition(SchoolPage(kind:"tasks",key:"2026-12-14",rows:[SchoolRow(title:"Алгебра",text:"§ 11")]).valid)
precondition(!SchoolPage(kind:"results",key:"1",rows:[SchoolRow(title:"Алгебра",value:"4,45",status:"official")]).valid)
precondition(SchoolPage(kind:"results",key:"2",rows:[SchoolRow(title:"Алгебра",value:"4,45",status:"forecast")]).valid)
print("Orbit • проверены данные разделов")

precondition((1...12).map { SchoolRules.quarter($0) } == [3,3,3,4,4,4,4,4,1,1,2,2])
let mark=Grade(value:5,weight:20,date:"9 декабря")
let earlier=Grade(value:4,weight:30,date:"16 ноября")
precondition(SchoolRules.merged([mark,mark],[mark,earlier]) == [mark,mark,earlier])
precondition(SchoolRules.merged([mark],[mark]) == [mark])
precondition(SchoolRules.name("ТВиС") == "Вероятность и статистика")

let lessonDay = SchoolPage(kind:"lessons",key:"2026-12-14",
                           rows:[SchoolRow(title:"Англ. яз."),SchoolRow(title:"Англ. яз.")])
let assignments = [
    SchoolPage(kind:"tasks",key:"2026-12-15",rows:[SchoolRow(title:"Английский язык",text:"Завтра")]),
    SchoolPage(kind:"tasks",key:"2026-12-14",rows:[SchoolRow(title:"Физика",text:"Лабораторная"),
                                                    SchoolRow(title:"Английский язык",text:"Выучить слова")])
]
precondition(lessonDay.assignment(at:0,from:assignments)=="Выучить слова")
precondition(lessonDay.assignment(at:1,from:assignments)==nil)
precondition(lessonDay.assignment(at:0,from:[assignments[0]])==nil)
let t0=ISO8601DateFormatter().date(from:"2026-12-13T10:00:00Z")!
let plan=WeeklyPlan([page, SchoolPage(kind:"lessons",key:"2026-12-19",rows:page.rows)],now:t0)
precondition(plan.count==1)
precondition(!plan.usesTemplate(for:page.key))
precondition(plan.usesTemplate(for:"2027-01-04"))
precondition(!plan.usesTemplate(for:"2026-12-19"))
precondition(plan.page(for:"2026-12-21")?.rows.first?.title=="РОВ")
precondition(plan.page(for:"2026-12-21")?.rows.first?.homework==nil)
precondition(plan.page(for:"2026-12-21")?.assignment(at:0,from:assignments)==nil)
precondition(plan.page(for:"2026-12-19")==nil && plan.page(for:"2026-12-20")==nil)
precondition(plan.page(for:"2027-01-04")?.key=="2027-01-04")
precondition(plan.page(for:"2027-09-06")==nil)
precondition(WeeklyPlan.weekday("2026-02-31")==nil)
precondition(!SchoolPage(kind:"tasks",key:"2026-12-14",rows:[]).valid)
precondition(SchoolPage(kind:"tasks",key:"2026-12-14",rows:[],confirmedEmpty:true).valid)
precondition(!SchoolPage(kind:"lessons",key:"2026-12-14",rows:[],confirmedEmpty:true).valid)
print("Orbit • учебная неделя и сопоставление ДЗ проверены")

// The app saves the time only for accepted requests. Use a disposable suite.
let firstCheck = t0.timeIntervalSince1970
precondition(RefreshWindow.interval == 1200)
precondition(RefreshWindow.canStart(last:0,now:firstCheck,automatic:true))
precondition(!RefreshWindow.canStart(last:firstCheck,now:firstCheck,automatic:true))
precondition(!RefreshWindow.canStart(last:firstCheck,now:firstCheck+1199.999,automatic:true))
precondition(RefreshWindow.canStart(last:firstCheck,now:firstCheck+1200,automatic:true))
precondition(RefreshWindow.canStart(last:firstCheck,now:firstCheck-10,automatic:true))
precondition(RefreshWindow.canStart(last:firstCheck,now:firstCheck+1,automatic:false))
precondition(plan.contains("2026-12-21") && !plan.contains("2026-12-20"))
print("Orbit • границы 20-минутного интервала проверены")
if #available(macOS 14.0, *) {
    MainActor.assumeIsolated {
        let suite="orbit.test."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        precondition(RefreshWindow.begin(automatic:true,now:t0,defaults:prefs))
        for seconds in [1,300,1140,1199] {
            let time=t0.addingTimeInterval(Double(seconds))
            precondition(!RefreshWindow.begin(automatic:true,now:time,defaults:UserDefaults(suiteName:suite)!))
        }
        precondition(RefreshWindow.begin(automatic:true,now:t0.addingTimeInterval(1200),defaults:prefs))
        precondition(RefreshWindow.begin(automatic:false,now:t0.addingTimeInterval(1500),defaults:prefs))
        precondition(!RefreshWindow.begin(automatic:true,now:t0.addingTimeInterval(2400),defaults:prefs))
        precondition(RefreshWindow.begin(automatic:true,now:t0.addingTimeInterval(2700),defaults:prefs))
    }
}

do {
    var login=PortalTransition()
    let esia=URL(string:"https://esia.gosuslugi.ru/login")!
    precondition(login.shouldWait(at:0))
    precondition(!login.canContinue(at:2,url:esia,loading:false,attachment:false))
    precondition(login.canContinue(at:3,url:esia,loading:false,attachment:false))
    precondition(login.canContinue(at:21,url:esia,loading:false,attachment:false))
    precondition(!login.canContinue(at:21,url:esia,loading:true,attachment:false))
    precondition(!login.canContinue(at:21,url:esia,loading:false,attachment:true))
    precondition(!login.canContinue(at:21,url:PortalPolicy.feed,loading:false,attachment:false))
    precondition(!login.canContinue(at:21,url:URL(string:"https://esia.gosuslugi.ru.example.org/"),loading:false,attachment:false))
    precondition(login.canContinue(at:90,url:esia,loading:false,attachment:false))
    precondition(!login.canContinue(at:180,url:esia,loading:false,attachment:false))
    login.returned()
    precondition(!login.canContinue(at:23,url:esia,loading:false,attachment:false))
    print("ESIA continuation OK")
}
var redirect=PortalTransition()
precondition(!redirect.pending)
precondition(redirect.shouldWait(at:100))
precondition(redirect.pending)
precondition(redirect.shouldWait(at:119.99))
precondition(!redirect.shouldWait(at:120))
precondition(!redirect.shouldWait(at:121))
redirect.returned()
precondition(!redirect.pending)
precondition(redirect.shouldWait(at:122))
redirect.returned()
precondition(!redirect.shouldWait(at:125))
print("Orbit • проверены короткие переходы и ограничение повторов")

let annual16 = try JSONDecoder().decode(SchoolPage.self,from:Data(#"{"kind":"results","key":"1","rows":[{"title":"Алгебра","value":"5","status":"unknown","annualColumn":true}]}"#.utf8))
precondition(annual16.valid && annual16.fromAnnual && annual16.id=="page.results.annual.1")

do {
    let c=SchoolRules.calendar
    func date(_ year:Int,_ month:Int,_ day:Int)->Date {
        c.date(from:DateComponents(year:year,month:month,day:day))!
    }
    let today=date(2026,12,30)
    let w=ScheduleWindow(now:today,earliest:date(2026,12,24))
    precondition(w.days.count==21 && Set(w.days).count==21)
    precondition(w.days.first==date(2026,12,21) && w.days.last==date(2027,1,10))
    precondition(w.days[13]==date(2027,1,3) && w.days[14]==date(2027,1,4))
    precondition(ScheduleWindow.monday(w.days[13])==w.currentMonday)
    precondition(w.selection(in:w.mondays[2],selected:today)==w.days[14])
    precondition(w.selection(in:w.currentMonday,selected:w.days[14])==today)
    precondition(w.selection(in:w.currentMonday,selected:w.days[13])==w.days[13])
    precondition(ScheduleWindow(now:today,earliest:nil).days.count==14)
}
print("Schedule pages OK")

var mergedAnnual = annual16
mergedAnnual.rows += [SchoolRow(title:"Физика",value:"4",status:"unknown",annualColumn:true)]
precondition(mergedAnnual.valid && mergedAnnual.fromAnnual && mergedAnnual.rows.count == 2)
precondition(annual16.rows.count == 1)

// A later publication day must not create another card.
do {
    let now=SchoolRules.calendar.date(from:DateComponents(year:2026,month:12,day:14))!
    let work="Ответ на уроке"
    let mark=Grade(value:2,weight:30,date:"3 декабря",work:work)
    let english=Subject(title:"Английский язык",period:2,grades:[mark],updated:now)
    let lit=Subject(title:"Литература",period:2,grades:[Grade(value:4,weight:10,date:"8 декабря",work:work)],updated:now)
    let late=[
        DiaryEvent(kind:"grade",day:"2026-12-10",title:"Англ. яз.",clock:"12:16",body:work,value:2,weight:30),
        DiaryEvent(kind:"grade",day:"2026-12-10",title:lit.title,clock:"13:13",body:work,value:4,weight:10)
    ]
    let rows=HomeGrades.rows([english,lit],events:late,now:now)
    precondition(rows.map{$0.event.day} == ["2026-12-03","2026-12-08"])
    precondition(rows.allSatisfy{$0.event.clock==nil})
    precondition(HomeGrades.rows([],events:late,now:now).isEmpty)
    let exact=DiaryEvent(kind:"grade",day:"2026-12-03",title:"Англ. яз.",clock:"12:16",body:work,value:2,weight:30)
    precondition(HomeGrades.rows([english],events:late+[exact],now:now).first?.event.clock=="12:16")
    var twice=english
    twice.grades.append(mark)
    let pair=HomeGrades.rows([twice],events:[exact],now:now)
    precondition(pair.count==2 && pair.allSatisfy{$0.event.clock==nil})
    precondition(HomeGrades.rows([english],events:[exact,exact],now:now).count==1)
    print("Home grade dates and multiplicity OK")
}

do {
    let now=SchoolRules.calendar.date(from:DateComponents(year:2026,month:12,day:15))!
    let october=Grade(value:3,weight:30,date:"31 октября")
    let november=Grade(value:5,weight:10,date:"1 ноября")
    let mixed=Subject(title:"Биол.",period:2,grades:[october,november,november],updated:now)
    let original=Subject(title:"Биология",period:1,grades:[october],updated:now)
    let fixed=SchoolRules.byQuarter([mixed,original],now:now)
    precondition(fixed.count==2)
    precondition(fixed.first(where:{$0.period==1})?.grades == [october])
    precondition(fixed.first(where:{$0.period==2})?.grades == [november,november])
    precondition(SchoolRules.periodForWork(Grade(value:4,weight:10,date:"1 января"))==3)
    precondition(SchoolRules.periodForWork(Grade(value:4,weight:10,date:"1 апреля"))==4)
    print("Biology quarter repair OK")
}

do {
    let day="2026-12-16",english="Англ. яз.",lab="Практикум по геометрии"
    let page=SchoolPage(kind:"tasks",key:day,rows:[
        SchoolRow(title:english,text:"Стр. 65 Упр. 4,5,6\nПрактикум по геометрии\nиндивидуальные задания"),
        SchoolRow(title:"Физика",text:"Файл во вложении",attachment:true)])
    precondition(!page.rows[0].hasAttachment(savedCount:0))
    precondition(!SchoolRow(title:english,attachment:false).hasAttachment(savedCount:0))
    precondition(page.rows[0].hasAttachment(savedCount:1))
    precondition(page.rows[1].hasAttachment(savedCount:0))
    let fixed=page.repaired(using:[lab,english])
    precondition(fixed.rows.count==3 && fixed.rows==fixed.repaired(using:[lab,english]).rows)
    let merged=DiaryEvent(kind:"homework",day:day,title:"Английский язык",body:HomeworkEvents.flat(page.rows[0].text))
    let correct=DiaryEvent(kind:"homework",day:day,title:english,body:fixed.rows[0].text)
    precondition(HomeworkEvents.visible([merged,correct],pages:[fixed])==[correct])
    precondition(HomeworkEvents.visible([merged],pages:[])==[merged])
    let lessons=SchoolPage(kind:"lessons",key:day,rows:["Английский язык",lab,"Физика","Физика"].map{SchoolRow(title:$0)})
    precondition(lessons.assignment(at:0,from:[fixed])=="Стр. 65 Упр. 4,5,6")
    precondition(lessons.assignment(at:1,from:[fixed])=="индивидуальные задания")
    precondition(lessons.assignmentIndices(at:2,from:fixed)==[2] && fixed.rows[2].attachment==true)
    precondition(lessons.assignmentIndices(at:3,from:fixed).isEmpty)
    let blank=SchoolPage(kind:"tasks",key:day,rows:[],confirmedEmpty:true)
    precondition(blank.valid && lessons.assignmentIndices(at:0,from:blank).isEmpty)
    precondition(!SchoolPage(kind:"tasks",key:day,rows:[]).valid)
    print("Cached assignments, attachments and empty days OK")
}
do {
    let annual=SchoolPage(kind:"results",key:"1",rows:[SchoolRow(title:"Англ. яз.",value:"4",status:"unknown",annualColumn:true)])
    let direct=SchoolPage(kind:"results",key:"1",rows:[SchoolRow(title:"Английский язык",value:"5",status:"official")])
    let name="Английский язык"
    let forecast=SchoolPage(kind:"results",key:"1",rows:[SchoolRow(title:name,value:"4",status:"forecast",annualColumn:true)])
    precondition(ResultCell([forecast],subject:name,period:"1").mark==nil)
    precondition(ResultCell([forecast,direct],subject:name,period:"1").official)
    precondition(Grade.visibleWork(" Обычная  отметка ")==nil && Grade.visibleWork("Тест")=="Тест")
    let conflict=ResultCell([direct,annual],subject:name,period:"1")
    precondition(conflict.mark?.value=="4" && conflict.conflict=="5" && !conflict.official)
    precondition(ResultCell([direct],subject:name,period:"1").official)
    precondition(ResultCell([direct,annual],subject:name,period:"year").mark==nil)
    precondition(!ResultCell([annual],subject:name,period:"1").official)
    print("Annual results and conflicts OK")
}

do {
    let lab="Практикум по геометрии"
    var saved=SchoolPage(kind:"tasks",key:"2026-12-16",rows:[SchoolRow(title:"Англ. яз.",text:"Стр. 65\n\(lab)\nЗадание в файле")])
    let repaired=saved.repaired(using:[])
    precondition(repaired.rows.count==2 && repaired.rows[1].attachment==true && repaired.rows[0].attachment==false)
    saved.parsedCards=true
    precondition(saved.repaired(using:[lab]).rows.count==1)
    let report=SyncReport(subjects:0,days:0,tasks:1,results:0,skipped:0,stopped:false,taskDates:["2026-12-16"],missedDates:["2026-12-16","2026-12-17","2026-12-18"],noTasks:["2026-12-17"])
    precondition(report.uncheckedDates==["2026-12-18"])
    print("Structured tasks and confirmed empty days OK")
}
do {
    let cal=SchoolRules.calendar
    func date(_ d:Int,_ h:Int,_ m:Int)->Date {cal.date(from:DateComponents(year:2026,month:12,day:d,hour:h,minute:m))!}
    let mon=SchoolPage(kind:"lessons",key:"2026-12-14",rows:[
        SchoolRow(title:"Физика",start:530,end:570),
        SchoolRow(title:"РОВ",start:480,end:520)])
    let fri=SchoolPage(kind:"lessons",key:"2026-12-18",rows:[SchoolRow(title:"Алгебра",start:480,end:520)])
    let plan=WeeklyPlan([mon,fri],now:date(14,8,0))
    precondition(plan.upcoming(at:date(14,7,59))?.lesson.title=="РОВ")
    precondition(plan.upcoming(at:date(14,8,0))?.active==true)
    precondition(plan.upcoming(at:date(14,8,40))?.active==false)
    precondition(plan.upcoming(at:date(14,8,40))?.lesson.title=="Физика")
    for d in 18...20 {
        precondition(plan.upcoming(at:date(d,14,0))?.key=="2026-12-21")
    }
    precondition(WeeklyPlan([]).upcoming(at:date(14,8,0))==nil)
    print("Dashboard lesson, breaks and weekend rollover OK")
}

// The app only retries a read of the official feed, before any changes.
do {
    let feed = PortalPolicy.feed
    let esia = URL(string:"https://esia.gosuslugi.ru/login")!
    precondition(PortalPolicy.school(feed) && PortalPolicy.allowed(esia) && !PortalPolicy.school(esia))
    for url in ["https://www.gosuslugi.ru.example.com/school/feed","http://gosuslugi.ru/school/feed",
                "https://x@gosuslugi.ru/school/feed","https://gosuslugi.ru:444/school/feed"] {
        precondition(!PortalPolicy.allowed(URL(string:url)))
    }
    precondition(!PortalPolicy.school(URL(string:"https://gosuslugi.ru/account")))
    precondition(ReaderIssue.redirectEnded(loading:true) == .connection)
    precondition(ReaderIssue.redirectEnded(loading:false) == .portal)
    precondition(ReaderIssue.http(401,school:true) == .login)
    precondition(ReaderIssue.http(401,school:false) == .portal)
    precondition(ReaderIssue.http(403,school:true) == .portal)
    precondition(ReaderIssue.http(302,school:true) == nil)
    for code in [429,500,502,503,504] { precondition(ReaderIssue.http(code,school:true) == .connection) }
    for code in [NSURLErrorNetworkConnectionLost,NSURLErrorTimedOut,NSURLErrorNotConnectedToInternet] {
        precondition(ReaderIssue.transient(NSError(domain:NSURLErrorDomain,code:code)))
    }
    for code in [NSURLErrorCancelled,NSURLErrorServerCertificateUntrusted,NSURLErrorUserAuthenticationRequired] {
        precondition(!ReaderIssue.transient(NSError(domain:NSURLErrorDomain,code:code)))
    }
    for mask in 0..<64 {
        for url in [feed,esia,nil] {
            let retry = ReaderIssue.canRetry(quiet:mask & 1 == 0,retried:mask & 2 != 0,
                            didSave:mask & 4 != 0,completed:mask & 8 != 0,attachment:mask & 16 != 0,
                            redirecting:mask & 32 != 0,url:url)
            precondition(retry == (mask == 0 && url != esia))
        }
    }
    var history = Data("invalid".utf8)
    precondition(AccessEvent.recent(history).isEmpty)
    for i in 1...17 {
        history = AccessEvent.adding(i==17 ? nil : .connection,to:history,now:Date(timeIntervalSince1970:Double(i)))
    }
    let entries=AccessEvent.recent(history)
    precondition(entries.count==12 && entries.first?.issue==nil && entries.last?.time.timeIntervalSince1970==6)
    precondition(entries[1].issue == .connection)
    print("OK • Portal navigation, retry conditions (192 combinations), HTTP errors, local history")
}

do {
    var slow=PortalTransition()
    precondition(slow.shouldWait(at:0,loading:true))
    precondition(slow.shouldWait(at:30,loading:true))
    precondition(!slow.shouldWait(at:45,loading:true))
    slow.returned()
    precondition(!slow.pending)
    print("OK • Slow portal navigation")
}

do {
    let now=SchoolRules.calendar.date(from:DateComponents(year:2026,month:12,day:25))!
    func bio(_ date:String,_ value:Int=5,_ weight:Int=10,_ work:String="Ответ на уроке")->Grade {
        Grade(value:value,weight:weight,date:date,work:work)
    }
    let four=bio("5 ноября",4,20)
    let expected=[bio("22 декабря"),bio("17 декабря"),bio("15 декабря"),bio("15 декабря",4,15),
                  bio("8 декабря"),bio("3 декабря"),bio("12 ноября",5,20),four]
    let cached=expected+[four]
    let biology=Subject(title:"Биология",period:2,grades:cached,updated:now)
    let result=SchoolRules.byQuarter([biology],now:now)
    precondition(result.count==1 && result[0].grades==expected)
    precondition(result[0].score.points==490 && result[0].score.weights==105 && result[0].score.weighted=="4,67")
    precondition(HomeGrades.rows(result,events:[],now:now).count==8)
    precondition(SchoolRules.merged([four],cached)==expected)
    precondition(SchoolRules.merged(cached,expected)==expected)
    precondition(SchoolRules.merged([expected[0]],cached)==expected)
    let distinct=[four,bio("5 ноября",5,20),bio("5 ноября",4,10),bio("5 ноября",4,20,"Тест"),bio("6 ноября",4,20)]
    precondition(SchoolRules.uniqueWorks(distinct+[bio("05 ноября",4,20," ответ  НА уроке ")])==distinct)
    let other=Subject(title:"Физика",period:2,grades:[four],updated:now)
    precondition(SchoolRules.byQuarter([biology,other],now:now).flatMap{$0.grades}.count==9)
    print("Biology duplicate repair, partial sync and home OK • 490 / 105 = 4,67")
}

do {
    let edge=Grade(value:3,weight:1,date:"30 ноября")
    let a=Grade(value:4,weight:5,date:"2 декабря",work:"Тест №1")
    let b=Grade(value:4,weight:5,date:"2 декабря",work:"Тест №2")
    var fixed=a
    fixed.value=5
    var x=a,y=a
    x.workID="1"
    y.workID="2"
    precondition(SchoolRules.uniqueWorks([x,y,x])==[x,y])
    let boundary=SchoolRules.day(edge)!
    precondition(SchoolRules.uniqueWorks([a,b,a]) == [a,b])
    precondition(SchoolRules.reconciled([fixed],[a,b,edge],after:boundary)==[fixed,edge])
    precondition(SchoolRules.reconciled([],[a,b,edge],after:boundary)==[edge])
    precondition(SchoolRules.merged([fixed],[a,b])==[a,b])
    let physics=SchoolRow(title:"Физика",text:"§ 2")
    let math=SchoolRow(title:"Алгебра",text:"№ 3")
    let old=SchoolPage(kind:"tasks",key:"2026-12-15",rows:[physics])
    var page=SchoolPage(kind:"tasks",key:old.key,rows:[math])
    precondition(page.preservingMissingTasks(from:old).rows==[math,physics])
    page.rows=[]
    page.confirmedEmpty=true
    precondition(page.preservingMissingTasks(from:old).rows.isEmpty)
    print("Corrections, deletions, partial snapshots and homework OK")
}

if #available(macOS 14.0, *) {
    MainActor.assumeIsolated {
        let suite="orbit.log.test."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        let log=OrbitLog(defaults:prefs)
        let raw=Data(#"{"phase":"grades","token":"SECRET","title":"PRIVATE"}"#.utf8)
        precondition(DiagnosticKind.phase(raw) == .grades)
        precondition(DiagnosticKind.phase(Data(#"{"phase":"apiStart"}"#.utf8)) == nil)
        let url=URL(string:"https://esia.gosuslugi.ru/login?token=SECRET")
        precondition(DiagnosticKind.location(url) == .esia)
        log.add(.httpSchool,401)
        for _ in 0..<OrbitLog.limit {log.add(.start)}
        precondition(!log.report().contains("httpSchool"))
        log.add(DiagnosticKind.phase(raw)!)
        log.add(DiagnosticKind.location(url)!)
        log.add(.network,-1009)
        let reasons:[DiagnosticKind] = [.apiPending,.apiRetry,.apiPendingLimit,.apiProfileOK,
            .apiLocalConflict,.apiBlockConflict,.apiRowConflict,.apiPeriodConflict,.apiIDInvalid,.apiIDPrecision]
        for kind in reasons {
            precondition(APISignal(event:kind,code:nil).valid && !APISignal(event:kind,code:123).valid)
            log.add(kind,channel:55)
        }
        log.add(.apiHTTP,403,channel:55)
        let restored=OrbitLog(defaults:prefs)
        let report=restored.report()
        precondition(report.contains("network | -1009") && report.contains("grades") && report.contains("esia"))
        for token in ["SECRET","PRIVATE","gosuslugi","https://"] {precondition(!report.contains(token))}
        let api=restored.report(apiOnly:true)
        for kind in reasons { precondition(api.contains("55 | " + kind.rawValue)) }
        precondition(api.contains("55 | apiHTTP | 403") && !api.contains("network | -1009"))
        precondition(!APISignal(event:.apiHTTP,code:999).valid && !APISignal(event:.network,code:nil).valid)
        precondition(APISignal(event:.apiElapsed,code:999).valid && !APISignal(event:.apiTasks,code:99).valid)
        restored.clear(apiOnly:true)
        precondition(!restored.report().contains("apiHTTP | 403") && restored.report().contains("network | -1009"))
        precondition(!restored.report(now:Date().addingTimeInterval(7*86400)).contains("network | -1009"))
        restored.add(.form)
        restored.clear()
        precondition(!OrbitLog(defaults:prefs).report().contains("| form"))
        print("General and API diagnostics, privacy, limits, retention, persistence and deletion OK")
    }
}

do {
    let feed=PortalPolicy.feed
    let host="www.gosuslugi.ru"
    precondition(PortalPolicy.acceptsBridge(page:feed,frame:feed,host:host,port:0))
    precondition(PortalPolicy.acceptsBridge(page:feed,frame:feed,host:host,port:443))
    precondition(!PortalPolicy.acceptsBridge(page:feed,frame:feed,host:host,port:8443))
    precondition(!PortalPolicy.acceptsBridge(page:feed,frame:feed,host:"gosuslugi.ru",port:443))
    precondition(!PortalPolicy.acceptsBridge(page:feed,frame:URL(string:"https://esia.gosuslugi.ru/login"),host:host,port:443))
    let g=Grade(value:4,weight:15,date:"2 декабря",work:"Тест",workID:"a:0")
    var other=g
    other.workID="b:0"
    let before=Subject(title:"Физика",period:2,grades:[g,other],updated:Date())
    func covers(_ grades:[Grade])->Bool {
        SchoolRules.coversCache([Incoming(title:before.title,period:2,grades:grades)],previous:[before])
    }
    precondition(covers([g,other]) && !covers([g]) && !covers([g,g]))
    other.value=5
    precondition(covers([g,other]))
    other.weight=0
    precondition(!covers([g,other]))
    print("Bridge origin and weighted API coverage checks OK")
}
do {
    let identity=String(repeating:"ab",count:32)
    let stored=Data(identity.utf8)
    precondition(PortalPolicy.matchesProfile(identity,stored:nil))
    precondition(PortalPolicy.matchesProfile(identity,stored:stored))
    precondition(!PortalPolicy.matchesProfile(String(repeating:"00",count:32),stored:stored))
    precondition(!PortalPolicy.matchesProfile("invalid",stored:nil))
    print("Device profile comparison OK")
}
