import Foundation

struct SchoolRow: Codable, Hashable {
    let title: String
    var start: Int?
    var end: Int?
    var room: String?
    var teacher: String?
    var text: String?
    var homework: Bool?
    var attachment: Bool?
    var value: String?
    var status: String?
    var annualColumn: Bool?
    func hasAttachment(savedCount:Int) -> Bool {
        attachment == true || savedCount > 0
    }

    var validTitle: Bool {
        !title.isEmpty && title.count <= 55 && title.range(of:#"^[А-Яа-яЁё .()—-]+$"#,options:.regularExpression) != nil
    }
}

struct SchoolPage: Codable, Identifiable {
    let kind: String
    let key: String
    var rows: [SchoolRow]
    var updated: Date?
    var confirmedEmpty: Bool?
    var parsedCards:Bool?
    func preservingMissingTasks(from old:SchoolPage) -> SchoolPage {
        guard kind=="tasks",old.id==id,!rows.isEmpty else {return self}
        var copy=self
        let titles=Set(rows.map {SchoolRules.name($0.title).lowercased()})
        copy.rows += old.rows.filter { !titles.contains(SchoolRules.name($0.title).lowercased()) }
        return copy
    }
    var fromAnnual:Bool {kind=="results" && !rows.isEmpty && rows.allSatisfy {$0.annualColumn==true}}
    var id: String { fromAnnual ? "page.results.annual.\(key)" : "page.\(kind).\(key)" }
    var valid: Bool {
        guard rows.count<=80, !rows.isEmpty || (kind=="tasks" && confirmedEmpty==true), rows.allSatisfy({ $0.validTitle }) else { return false }
        if kind == "results" {
            return ["1","2","3","4","year"].contains(key) && rows.allSatisfy {
                guard let value = $0.value, let status = $0.status else { return false }
                if status == "official" { return ["1","2","3","4","5","Зач.","Незач.","Осв.","Н/А"].contains(value) }
                guard ["forecast","unknown"].contains(status), let v = Double(value.replacingOccurrences(of:",",with:".")) else { return false }
                return value.count <= 5 && (1.0...5.0).contains(v)
            }
        }
        guard key.range(of:#"^20[0-9]{2}-[01][0-9]-[0-3][0-9]$"#,options:.regularExpression) != nil else { return false }
        let date = DateFormatter()
        date.locale = Locale(identifier:"en_US_POSIX")
        date.timeZone = TimeZone(identifier:"Europe/Moscow")
        date.dateFormat = "yyyy-MM-dd"
        guard let day = date.date(from:key), date.string(from:day)==key else {return false}
        switch kind {
        case "lessons":
            return rows.allSatisfy { row in
                guard let a=row.start, let b=row.end else { return false }
                return a>=0 && a<b && b<1440 && (row.room?.count ?? 0)<=35 && (row.teacher?.count ?? 0)<=90
            }
        case "tasks":
            return rows.allSatisfy { row in
                guard let body=row.text else { return false }
                return (1...1500).contains(body.count)
            }
        default: return false
        }
    }
}

// Derived from writes acknowledged by the native store, never from HTTP status.
struct SyncSources: Codable {
    enum Origin: String, Codable {
        case api = "API"
        case web = "Скрипт"
    }
    var grades: Origin?
    var annual: Origin?
    var partialGrades:Bool?
    var partialAnnual:Bool?
    var apiLessons=0, webLessons=0, cachedLessons=0
    var apiTasks=0, webTasks=0
    var summary:String {
        let api = grades == .api || annual == .api || apiLessons>0 || apiTasks>0
        let web = grades == .web || annual == .web || webLessons>0 || webTasks>0
        var parts=[String]()
        if api {parts.append("API")}
        if web {parts.append("Скрипт")}
        if cachedLessons>0 {parts.append("iPhone")}
        return parts.isEmpty ? "Нет обновлений" : parts.joined(separator:" · ")
    }
    private func days(_ api:Int,_ web:Int,_ cached:Int=0) -> String {
        var parts=[String]()
        if api>0 {parts.append("API × \(api)")}
        if web>0 {parts.append("Скрипт × \(web)")}
        if cached>0 {parts.append("iPhone × \(cached)")}
        return parts.isEmpty ? "Нет обновлений" : parts.joined(separator:" · ")
    }
    var lessonsLabel:String {days(apiLessons,webLessons,cachedLessons)}
    var tasksLabel:String {days(apiTasks,webTasks)}
}

struct SyncReport: Codable {
    var sources: SyncSources?
    var fastAPI: Bool?
    var apiOnly: Bool?
    var needsWebCheck: Bool {
        guard fastAPI==true,let sources else {return false}
        return sources.grades==nil || sources.partialGrades==true || sources.annual==nil || sources.partialAnnual==true || sources.cachedLessons+sources.apiLessons<5 || !uncheckedDates.isEmpty
    }
    var subjects: Int
    var days: Int
    var tasks: Int
    var results: Int
    var skipped: Int
    var stopped: Bool
    var calendarHelp: Bool?
    var planDates: [String]?
    var planIssue: String?
    var taskDates: [String]?
    var missedDates: [String]?
    var noTasks: [String]?
    var taskIssue: String?
    var calendarNumbers:Int?
    var calendarMethod:String?
    var calendarRetry:Bool?
    var calendarTapped:Bool?
    var calendarConfirmed:Bool?
    var calendarStatus:String? {
        guard calendarMethod != nil || calendarNumbers != nil || calendarRetry == true else {return nil}
        let method:String
        switch calendarMethod {
        case "panel": method="панель"
        case "columns": method="столбцы"
        case "grid": method="сетка"
        default: method="поиск"
        }
        let step = calendarConfirmed == true ? "неделя выбрана" : (calendarTapped == true ? "нажатие без подтверждения" : "дата не подтверждена")
        let detail = calendarNumbers.map { " · чисел " + String($0) } ?? ""
        return "Календарь · " + method + detail + " · " + step + (calendarRetry == true ? " · повтор" : "")
    }
    var uncheckedDates:[String] {
        let checked=Set((taskDates ?? []) + (noTasks ?? []))
        return (missedDates ?? []).filter{!checked.contains($0)}
    }
    var taskMessage: String? {
        switch taskIssue {
        case "page": return "Не открылся раздел заданий."
        case "noIcon": return "Не нашёл кнопку календаря рядом с датами в «Заданиях»."
        case "open": return "После нажатия кнопки календаря не удалось распознать даты."
        case "layout": return "Вижу числа календаря, но не удалось подтвердить месяц и расположение дней."
        case "grid": return "Календарь найден, но нужная дата не определена однозначно."
        case "tap": return "В заданиях не подтвердился понедельник. Нажми нужное число в открытом календаре."
        case "strip","selection": return "Часть дат в строке заданий не подтверждена."
        case "stale": return "Не удалось подтвердить смену списка ДЗ. Предыдущие записи сохранены."
        case "homework": return "Не удалось распознать список ДЗ."
        case "shorter": return "Новый список короче. Сохранены прежние записи."
        case "skipped": return "Проверка охватила часть дат."
        default: return nil
        }
    }
    var reused: Int?
    var planMessage:String? {
        switch planIssue {
        case "page": return "Не открылось расписание."
        case "open": return "Не удалось распознать календарь. Выбери понедельник вручную."
        case "grid": return "Не удалось найти однозначную дату в сетке календаря."
        case "tap": return "После двух попыток сайт не подтвердил понедельник. Выбери его в календаре вручную."
        case "selection": return "Не удалось подтвердить выбранный день."
        case "strip": return "В верхней строке видны не все дни расписания."
        case "lessons": return "Часть будней пока без уроков. Проверим их при следующем обновлении."
        default: return nil
        }
    }
    var gradeRows: Int?
    var oldest: String?
    var updated: Date?
    var valid: Bool { [subjects,days,tasks,results,skipped].allSatisfy { (0...2000).contains($0) } }
}

// The screen and the exported file use the same fields. Never include
// raw portal strings, assignment text, individual grades or profile IDs.
struct DiaryReport {
    struct Field {
        let title:String
        let value:String
        init(_ title:String,_ value:String){self.title=title;self.value=value}
    }
    let last:SyncReport?
    let pending:[String]
    let history:[AccessEvent]

    var fields:[Field] {
        guard let r=last else {return []}
        var rows=[Field]()
        if let date=r.updated {rows.append(Field("Время UTC",ISO8601DateFormatter().string(from:date)))}
        rows.append(Field("Режим",r.apiOnly==true ? "Только API" : (r.fastAPI==true ? "Быстрая проверка" : "Полное обновление")))
        let incomplete=r.needsWebCheck || !pending.isEmpty || r.skipped>0 || r.planIssue != nil
        rows.append(Field("Статус",r.stopped ? "Прервано" : (incomplete ? "Есть пропуски" : "Завершено")))
        if let reason=r.planMessage {rows.append(Field("Расписание",reason))}
        if let reason=r.taskMessage {rows.append(Field("Задания",reason))}
        return rows
    }

    func export(log:String)->String {
        let stamp=ISO8601DateFormatter()
        var lines=["Орбита · Отчёт","", "Последнее обновление"]
        if last==nil {lines.append("Обновлений пока нет")}
        lines += fields.map { $0.title+" — "+$0.value }
        lines += ["","История подключений · UTC"]
        if history.isEmpty {lines.append("Проверок пока нет")}
        lines += history.prefix(12).map {stamp.string(from:$0.time)+" — "+($0.issue?.label ?? "Дневник доступен")}
        lines += ["","Журнал приложения и API",log]
        return lines.joined(separator:"\n")
    }
}

struct DiaryEvent: Codable, Hashable {
    let kind: String
    let day: String
    let title: String
    var clock: String? = nil
    var body: String? = nil
    var value: Int? = nil
    var weight: Int? = nil
    var weightScale:Int? = nil
    var sortKey: String { day + (clock ?? "") }
    var valid: Bool {
        guard SchoolRow(title:title).validTitle,
              day.range(of:#"^20[0-9]{2}-[01][0-9]-[0-3][0-9]$"#,options:.regularExpression) != nil,
              (body?.count ?? 0)<=400 else {return false}
        if let time=clock, time.range(of:#"^([01][0-9]|2[0-3]):[0-5][0-9]$"#,options:.regularExpression)==nil {return false}
        if kind=="homework" {return !(body ?? "").isEmpty && value==nil && weight==nil}
        guard kind=="grade", let score=value, (1...5).contains(score) else {return false}
        if let w=weight {return (1...1000).contains(w)}
        return true
    }
}

enum HomeworkEvents {
    static func flat(_ text:String?) -> String {
        (text ?? "").split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }
    static func course(_ name:String) -> String {SchoolRules.name(flat(name)).lowercased()}

    // A cached notification sometimes contains two cards. Suppress it only
    // when the complete pair is present together on a dated task page.
    static func visible(_ events:[DiaryEvent],pages:[SchoolPage]) -> [DiaryEvent] {
        var pairs=[String:String]()
        for page in pages where page.kind=="tasks" && page.rows.count>1 {
            for (a,b) in zip(page.rows,page.rows.dropFirst()) where course(a.title) != course(b.title) {
                let key=course(a.title)+"\n"+flat(a.text)+" "+flat(b.title)+" "+flat(b.text)
                pairs[key]=max(page.key,pairs[key] ?? "")
            }
        }
        return events.filter { item in
            guard item.kind=="homework" else {return false}
            let key=course(item.title)+"\n"+flat(item.body)
            guard let due=pairs[key] else {return true}
            return item.day>due
        }
    }
}

// Reuse existing local lesson records, including pages from 0.11.
// Use stable calendar dates for both pagers, even across a week or year boundary.
struct ScheduleWindow {
    let today:Date
    let currentMonday:Date
    let mondays:[Date]
    let days:[Date]

    static func monday(_ date:Date) -> Date {
        let c=SchoolRules.calendar
        let back=(c.component(.weekday,from:date)+5)%7
        return c.date(byAdding:.day,value:-back,to:c.startOfDay(for:date))!
    }
    static func week(_ monday:Date) -> [Date] {
        (0..<7).map {SchoolRules.calendar.date(byAdding:.day,value:$0,to:monday)!}
    }
    init(now:Date, earliest:Date?) {
        let c=SchoolRules.calendar
        today=c.startOfDay(for:now)
        let current=Self.monday(now)
        currentMonday=current
        let first=min(current,Self.monday(earliest ?? now))
        let count=(c.dateComponents([.day],from:first,to:current).day ?? 0)/7
        mondays=(-count...1).map { c.date(byAdding:.day,value:$0*7,to:current)! }
        days=mondays.flatMap(Self.week)
    }

    func selection(in monday:Date,selected:Date) -> Date {
        if Self.monday(selected)==monday {return selected}
        return monday==currentMonday ? today:monday
    }
}

struct WeeklyPlan {
    private var entries = [Int:SchoolPage]()
    private let schoolYear: Int
    static func weekday(_ key:String, year:Int? = nil) -> Int? {
        let parts=key.split(separator:"-").compactMap { Int($0) }
        guard parts.count==3 else {return nil}
        if let year, parts[0] - (parts[1]<9 ? 1:0) != year {return nil}
        let cal=SchoolRules.calendar
        let dateParts=DateComponents(year:parts[0],month:parts[1],day:parts[2])
        guard dateParts.isValidDate(in:cal), let date=cal.date(from:dateParts) else {return nil}
        let day=(cal.component(.weekday,from:date)+5)%7+1
        return day<=5 ? day : nil
    }
    init(_ pages:[SchoolPage],now:Date=Date()) {
        schoolYear=SchoolRules.year(now)
        for page in pages where page.kind=="lessons" && !page.rows.isEmpty {
            guard let day=Self.weekday(page.key,year:schoolYear) else {continue}
            if let old=entries[day] {
                let a=old.updated ?? .distantPast, b=page.updated ?? .distantPast
                if a>b || (a==b && old.key>=page.key) {continue}
            }
            entries[day]=page
        }
    }
    var count:Int { entries.count }
    func upcoming(at now:Date) -> (key:String,lesson:SchoolRow,active:Bool)? {
        let c=SchoolRules.calendar
        let minute=c.component(.hour,from:now)*60+c.component(.minute,from:now)
        for offset in 0...7 {
            guard let date=c.date(byAdding:.day,value:offset,to:now) else {continue}
            let d=c.dateComponents([.year,.month,.day],from:date)
            guard let y=d.year,let m=d.month,let day=d.day else {continue}
            let key=String(format:"%04d-%02d-%02d",y,m,day)
            guard let page=page(for:key) else {continue}
            let lessons=page.rows.filter{($0.end ?? 0) > (offset==0 ? minute:0)}
            if let row=lessons.min(by:{($0.start ?? 1440)<($1.start ?? 1440)}),let start=row.start {
                return (key,row,offset==0 && start<=minute)
            }
        }
        return nil
    }
    // A recurring timetable is not confirmation for a particular date.
    func usesTemplate(for key:String) -> Bool {
        guard let day=Self.weekday(key,year:schoolYear),let source=entries[day] else {return false}
        return source.key != key
    }
    func contains(_ key:String) -> Bool {
        guard let weekday=Self.weekday(key,year:schoolYear) else {return false}
        return entries[weekday] != nil
    }
    func page(for key:String) -> SchoolPage? {
        guard let day=Self.weekday(key,year:schoolYear),let original=entries[day] else {return nil}
        let rows=original.rows.map { row in
            SchoolRow(title:row.title,start:row.start,end:row.end,room:row.room,teacher:row.teacher)
        }
        return SchoolPage(kind:"lessons",key:key,rows:rows,updated:original.updated)
    }
}

extension SchoolPage {
    // Recover old flattened cards only at a whole, independently known course line.
    func repaired(using titles:Set<String>) -> SchoolPage {
        guard kind=="tasks",parsedCards != true else {return self}
        var copy=self
        copy.rows=rows.flatMap { row -> [SchoolRow] in
            let lines=(row.text ?? "").components(separatedBy:"\n")
            guard lines.count>=3 else {return [row]}
            var result=[SchoolRow]()
            var part=row
            var body=[String]()
            for (i,line) in lines.enumerated() {
                let title=line.trimmingCharacters(in:.whitespacesAndNewlines)
                if i>0, i<lines.count-1, !body.isEmpty, (titles.contains(title) || title=="Практикум по геометрии"),
                   SchoolRules.name(title) != SchoolRules.name(row.title),
                   !rows.contains(where:{$0.title==title}) {
                    part.text=body.joined(separator:"\n")
                    result.append(part)
                    body=[]
                    part=SchoolRow(title:title)
                } else {body.append(line)}
            }
            guard !result.isEmpty else {return [row]}
            part.text=body.joined(separator:"\n")
            result.append(part)
            let flagged=result.indices.filter { result[$0].text?.range(of:#"(?i)файл|вложен|прикреп|📎"#,options:.regularExpression) != nil }
            if !flagged.isEmpty {
                for i in result.indices {result[i].attachment=flagged.contains(i)}
            }
            return result
        }
        return copy.valid ? copy : self
    }
    func assignmentIndices(at index:Int, from page:SchoolPage) -> [Int] {
        guard kind=="lessons", rows.indices.contains(index),page.kind=="tasks",page.key==key else {return []}
        let name=SchoolRules.name(rows[index].title).lowercased()
        func same(_ row:SchoolRow) -> Bool { SchoolRules.name(row.title).lowercased()==name }
        guard !rows.prefix(index).contains(where:same) else {return []}
        return page.rows.indices.filter {same(page.rows[$0]) && page.rows[$0].text?.lowercased() != "не задано"}
    }
    func assignment(at index: Int, from tasks: [SchoolPage]) -> String? {
        guard let page=tasks.first(where: { $0.kind=="tasks" && $0.key==key }) else {return nil}
        let lines=assignmentIndices(at:index,from:page).compactMap {page.rows[$0].text}
        return lines.isEmpty ? nil : lines.joined(separator:"\n")
    }
}

// Only subject records create grade cards. Notifications can supply a clock
// for a unique exact match, never a new mark or a replacement date.
enum HomeGrades {
    struct Row {
        let subject:Subject
        var event:DiaryEvent
    }
    static func rows(_ subjects:[Subject], events:[DiaryEvent], now:Date = Date()) -> [Row] {
        let academicYear=SchoolRules.year(now)
        let months="января февраля марта апреля мая июня июля августа сентября октября ноября декабря".split(separator:" ")
        func key(_ date:String?) -> String? {
            guard let date else {return nil}
            let parts=date.lowercased().split(separator:" ")
            guard parts.count==2,let day=Int(parts[0]),let idx=months.firstIndex(of:parts[1]),(1...31).contains(day) else {return nil}
            return String(format:"%04d-%02d-%02d",academicYear+(idx<8 ? 1:0),idx+1,day)
        }

        func identity(_ event:DiaryEvent) -> DiaryEvent {
            DiaryEvent(kind:"grade",day:event.day,title:SchoolRules.name(event.title),
                       body:event.body,value:event.value,weight:event.weight,weightScale:event.weightScale)
        }
        let notices=Dictionary(grouping:events.filter { $0.kind=="grade" },by:identity)
        var rows=[Row]()
        var counts=[DiaryEvent:Int]()
        for subject in subjects {
            for grade in subject.grades {
                guard let day=key(grade.date) else {continue}
                let event=DiaryEvent(kind:"grade",day:day,title:subject.title,
                                     body:grade.work,value:grade.value,weight:grade.weightMissing==true ? nil : grade.weight,weightScale:grade.weightScale)
                counts[identity(event),default:0] += 1
                rows.append(Row(subject:subject,event:event))
            }
        }
        for i in rows.indices {
            let id=identity(rows[i].event)
            if counts[id]==1, let matches=notices[id], matches.count==1 {
                rows[i].event.clock=matches[0].clock
            }
        }
        return rows
    }
}


struct ResultCell {
    let mark: SchoolRow?
    let conflict: String?
    var official: Bool {mark?.status=="official" && conflict==nil}
    init(_ pages:[SchoolPage], subject:String, period:String) {
        let rows=pages.filter{$0.kind=="results" && $0.key==period}.flatMap(\.rows)
            .filter{$0.status != "forecast" && SchoolRules.name($0.title)==subject}
        let column=rows.first{$0.annualColumn==true}
        let direct=rows.first{$0.annualColumn != true}
        if let direct,direct.status=="official",let column,column.value != direct.value {
            mark=column
            conflict=direct.value
        } else {
            mark=direct?.status=="official" ? direct : (column ?? direct)
            conflict=nil
        }
    }
}
