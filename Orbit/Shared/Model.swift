import Foundation

// The native chrome always shows the actual host, never a title supplied by a page.
enum PortalPolicy {
    static let feed = URL(string:"https://www.gosuslugi.ru/school/feed")!
    static let portal: Set<String> = ["www.gosuslugi.ru","gosuslugi.ru"]
    static func allowed(_ url: URL?) -> Bool {
        guard let u=url, u.scheme?.lowercased()=="https", u.port == nil || u.port==443,
              u.user==nil, u.password==nil, let host=u.host?.lowercased() else { return false }
        return portal.contains(host) || host=="esia.gosuslugi.ru"
    }
    static func matchesProfile(_ candidate:String,stored:Data?) -> Bool {
        guard candidate.utf8.count==64,candidate.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {return false}
        return stored==nil || stored==Data(candidate.utf8)
    }
    static func acceptsBridge(page:URL?,frame:URL?,host:String,port:Int) -> Bool {
        guard school(page),school(frame),portal.contains(host),port==0 || port==443 else {return false}
        return page?.host?.lowercased()==host && frame?.host?.lowercased()==host
    }
    static func school(_ url: URL?) -> Bool {
        guard let u=url, allowed(u), let host=u.host?.lowercased(), portal.contains(host) else {return false}
        return u.path.hasPrefix("/school/")
    }
}


// A navigation chain may briefly leave /school/ even with a valid sign-in.
// Bound both time and count; repeated observations never reset the wait.
struct PortalTransition {
    private var start: TimeInterval?
    private var visits=0
    var pending:Bool {start != nil}

    mutating func shouldWait(at now:TimeInterval,loading:Bool=false) -> Bool {
        if start == nil {
            visits += 1
            start=now
        }
        guard let start else {return false}
        return visits <= 2 && now >= start && now-start < (loading ? 45 : 20)
    }

    // A redirect may finish on its own. Offer the live page only once it settles.
    func canContinue(at now:TimeInterval,url:URL?,loading:Bool,attachment:Bool) -> Bool {
        guard let start,visits<=2,!loading,!attachment,now-start>=3,now-start<180 else {return false}
        return DiagnosticKind.location(url) == .esia
    }

    mutating func returned() {start=nil}
}


// A slow redirect, a profile chooser and a lost connection are not proof
// of logout. Only a school sign-in challenge sets the persistent login flag.
enum ReaderIssue: String, Codable {
    case login, portal, connection, vpn, calendar, retry, differentProfile

    var requiresInteraction:Bool {self == .login || self == .portal}
    var label:String {
        switch self {
        case .login: return "Сайт запросил вход"
        case .portal: return "Проверь переход на Госуслуги или выбор профиля"
        case .connection: return "Сайт недоступен. Проверь соединение"
        case .vpn: return "Сайт просит отключить VPN"
        case .calendar: return "Проверь календарь заданий"
        case .differentProfile: return "Не удалось подтвердить прежний профиль ученика"
        case .retry: return "Обновление прервалось"
        }
    }

    static func http(_ status:Int, school:Bool) -> ReaderIssue? {
        guard status>=400 else {return nil}
        if status==401 && school {return .login}
        if status==401 || status==403 {return .portal}
        return .connection
    }
    static func redirectEnded(loading:Bool) -> ReaderIssue {
        loading ? .connection : .portal
    }
    static func canRetry(quiet:Bool,retried:Bool,didSave:Bool,completed:Bool,attachment:Bool,redirecting:Bool,url:URL?) -> Bool {
        quiet && !retried && !didSave && !completed && !attachment && !redirecting && (url == nil || PortalPolicy.school(url))
    }
    static func transient(_ error:NSError) -> Bool {
        guard error.domain==NSURLErrorDomain else {return false}
        return [NSURLErrorNetworkConnectionLost,NSURLErrorTimedOut,NSURLErrorCannotConnectToHost,
                NSURLErrorCannotFindHost,NSURLErrorDNSLookupFailed,NSURLErrorNotConnectedToInternet].contains(error.code)
    }
}

struct AccessEvent: Codable, Identifiable {
    let time:Date
    let issue:ReaderIssue?
    var id:Date {time}
    static let key="orbit.accessEvents.v21"
    static func recent(_ data:Data) -> [AccessEvent] {
        (try? JSONDecoder().decode([AccessEvent].self,from:data)) ?? []
    }
    static func adding(_ issue:ReaderIssue?,to data:Data,now:Date=Date()) -> Data {
        let list=[AccessEvent(time:now,issue:issue)] + recent(data).prefix(11)
        return (try? JSONEncoder().encode(list)) ?? data
    }
}

// Only full diary requests advance this clock. No user or school data in defaults.
enum RefreshWindow {
    static let interval: TimeInterval = 20 * 60
    private static let key = "orbit.lastFullAttempt.v14"

    static func canStart(last: TimeInterval, now: TimeInterval, automatic: Bool) -> Bool {
        guard automatic, last > 0, last.isFinite, now >= last else { return true }
        return now - last >= interval
    }

    // All callers run on the main actor, before presenting a reader.
    @MainActor static func begin(automatic: Bool, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let stamp = now.timeIntervalSince1970
        guard canStart(last: defaults.double(forKey:key), now:stamp, automatic:automatic) else { return false }
        defaults.set(stamp, forKey:key)
        return true
    }

    @MainActor static func reset() { UserDefaults.standard.removeObject(forKey:key) }
}


struct Grade: Codable, Hashable {
    static func visibleWork(_ raw:String?) -> String? {
        guard let raw else {return nil}
        let label=raw.split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
        return label.isEmpty || label.lowercased()=="обычная отметка" ? nil : raw
    }
    var value: Int
    var weight: Int
    var date: String? = nil
    var work: String? = nil
    var workID: String? = nil
    // Integer numerator, optional decimal denominator. Old integer records
    // decode with a nil denominator and retain their original value.
    var weightScale: Int? = nil
    var weightMissing: Bool? = nil
    var scale:Int {weightScale ?? 1}
    var validWeight:Bool {
        [1,10,100,1000].contains(scale) && (1...1000*scale).contains(weight)
    }
    static func display(_ amount:Int,scale:Int?) -> String {
        guard let scale,scale>1 else {return String(amount)}
        return String(describing:Decimal(amount)/Decimal(scale)).replacingOccurrences(of:".",with:",")
    }
}

struct Subject: Codable, Identifiable {
    var title: String
    var period: Int
    var grades: [Grade]
    var updated: Date
    var id: String { "\(period)-\(title)" }
    var score: Score { Score(grades) }
}

struct Score {
    let count: Int
    let points: Int
    let weights: Int
    let scale:Int
    init(_ grades: [Grade]) {
        let factor=grades.filter(\.validWeight).map(\.scale).max() ?? 1
        scale=factor
        count = grades.count
        var sum = 0, mass = 0
        for g in grades where g.validWeight {
            let weight=g.weight*(factor/g.scale)
            sum += g.value * weight
            mass += weight
        }
        points = sum
        weights = mass
    }
    static func format(_ a: Int, _ b: Int) -> String {
        guard b > 0 else { return "—" }
        let h = (a * 200 + b) / (2 * b)
        return String(format: "%d,%02d", h / 100, h % 100)
    }
    var weighted: String { Self.format(points, weights) }
    var ratio: Double { weights > 0 ? Double(points) / Double(weights) : 0 }
    func fives(target: Int, weight: Int) -> String {
        guard weights > 0, weight > 0 else { return "Пока нет оценок" }
        let need = target * weights - 100 * points
        if need <= 0 { return "Цель достигнута" }
        let step = (500 - target) * weight * scale
        if step <= 0 { return "Ровно 5,00 уже недостижимо добавлением оценок" }
        return "Пятёрок до цели — \((need + step - 1) / step)"
    }
}

struct Incoming: Codable {
    let title: String
    let period: Int
    let grades: [Grade]
    var valid: Bool {
        guard (1...4).contains(period), (1...250).contains(grades.count),
              (1...55).contains(title.count),
              title.range(of: #"^[А-Яа-яЁё][А-Яа-яЁё0-9 .()—–-]*$"#, options: .regularExpression) != nil else { return false }
        return grades.allSatisfy { g in
            (1...5).contains(g.value) && (g.weightMissing==true ?
                (g.weight==0 && g.weightScale==nil && g.workID?.contains(":")==true) : g.validWeight)
            && (g.date?.count ?? 0) <= 24 && (g.work?.count ?? 0) <= 42 && (g.workID?.utf8.count ?? 0)<=64
        }
    }
}

enum SchoolRules {
    static func name(_ raw:String) -> String {
        switch raw.lowercased() {
        case "англ. яз.", "английский яз.": return "Английский язык"
        case "твис", "вер. и стат.": return "Вероятность и статистика"
        case "инф. и икт", "информатика и икт": return "Информатика"
        case "рус. яз.", "рус. язык": return "Русский язык"
        case "биол.": return "Биология"
        case "физ. культура", "физкультура": return "Физическая культура"
        case "геогр.": return "География"
        case "труд (технология)": return "Труд"
        case "основы безопасности и защиты родины": return "ОБЗР"
        default: return raw
        }
    }
    static let calendar: Calendar = {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(identifier:"Europe/Moscow") ?? .current
        return c
    }()
    static func month(_ date:Date) -> Int {
        calendar.component(.month,from:date)
    }
    static func year(_ date:Date) -> Int {
        calendar.component(.year,from:date) - (month(date)<9 ? 1:0)
    }
    static func quarter(_ m:Int) -> Int {
        switch m {
        case 9...10: return 1
        case 11...12: return 2
        case 1...3: return 3
        default: return 4
        }
    }
    static var current:Int { quarter(month(Date())) }
    static let captions=["Сентябрь – октябрь","Ноябрь – декабрь","Январь – март","С апреля до конца учебного года"]
    private static let monthNames="января февраля марта апреля мая июня июля августа сентября октября ноября декабря".split(separator:" ")
    static func day(_ g:Grade) -> Int? {
        let parts=(g.date ?? "").lowercased().split(separator:" ")
        let names=monthNames
        guard parts.count==2,let d=Int(parts[0]),(1...31).contains(d),
              let m=names.firstIndex(of:parts[1]) else {return nil}
        return ((m+4)%12)*100+d
    }
    static func periodForWork(_ grade:Grade) -> Int? {
        guard let index=day(grade) else {return nil}
        return quarter((index / 100 + 8) % 12 + 1)
    }

    // Called per subject within one academic year. Without a date or work
    // type there is not enough information to collapse two observations.
    static func uniqueWorks(_ grades:[Grade]) -> [Grade] {
        var seen=Set<Grade>()
        var ids=Set<String>()
        return grades.filter { grade in
            if let id=grade.workID,!id.isEmpty {return ids.insert(id).inserted}
            guard let date=day(grade), let work=grade.work else {return true}
            let label=work.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
            guard !label.isEmpty else {return true}
            var key=grade
            key.date=String(date)
            key.work=label
            return seen.insert(key).inserted
        }
    }

    // Split even older mixed snapshots by work date. A correctly filed
    // day takes precedence over a stale copy under a different period.
    static func byQuarter(_ stored:[Subject], now:Date = Date()) -> [Subject] {
        var result=[String:Subject]()
        let current=stored.filter {year($0.updated)==year(now)}.sorted { $0.updated > $1.updated }
        for corrected in [false,true] {
            for source in current {
                let groups=Dictionary(grouping:uniqueWorks(source.grades),by:{periodForWork($0) ?? 0})
                for (term,grades) in groups where term != 0 && (term != source.period)==corrected {
                    var item=Subject(title:name(source.title),period:term,grades:grades,updated:source.updated)
                    let key=item.id.lowercased()
                    let existing=result[key]
                    let prior=existing?.grades ?? []
                    let days=Set(prior.compactMap {day($0)})
                    let extra=grades.filter { !days.contains(day($0) ?? -1) }
                    item.grades=(prior+extra).sorted { (day($0) ?? 0) > (day($1) ?? 0) }
                    if let existing {item.updated=existing.updated;item.title=existing.title}
                    result[key]=item
                }
            }
        }
        return result.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // The oldest day can be cut off by lazy loading. Never infer deletions there.
    static func reconciled(_ fresh:[Grade], _ old:[Grade], after boundary:Int) -> [Grade] {
        let retained=old.filter { (day($0) ?? 0)<=boundary }
        return merged(fresh,retained) ?? old
    }

    // A shorter or conflicting API history must be confirmed by the visible grade feed.
    static func coversCache(_ entries:[Incoming],previous:[Subject]) -> Bool {
        var days=[String:[Int:Int]]()
        var ids=Set<String>()
        for item in entries {
            let key="\(item.period)-\(name(item.title))"
            guard item.valid,days[key]==nil else {return false}
            for grade in item.grades {
                guard let id=grade.workID,!id.isEmpty,ids.insert(id).inserted,
                      let d=day(grade),periodForWork(grade)==item.period else {return false}
                days[key,default:[:]][d,default:0]+=1
            }
        }
        for item in previous {
            guard var counts=days[item.id] else {return false}
            for grade in item.grades {
                guard let d=day(grade),(counts[d] ?? 0)>0 else {return false}
                counts[d,default:0]-=1
            }
        }
        return !days.isEmpty
    }

    // Compare coverage only after removing duplicate rows on both sides.
    static func merged(_ fresh:[Grade], _ old:[Grade]) -> [Grade]? {
        let fresh=uniqueWorks(fresh), old=uniqueWorks(old)
        guard fresh.allSatisfy({day($0) != nil}),old.allSatisfy({day($0) != nil}) else {
            return fresh.count >= old.count ? fresh:nil
        }
        var groups=Dictionary(grouping:fresh,by:{day($0) ?? 0})
        for (k,v) in Dictionary(grouping:old,by:{day($0) ?? 0}) {
            if v.count > (groups[k]?.count ?? 0) {groups[k]=v}
        }
        return groups.keys.sorted(by: >).flatMap { groups[$0] ?? [] }
    }
}

// No free-form fields: never serialize web content, request URLs or NSError.userInfo.
enum DiagnosticKind:String,Codable {
    case launch, active, background, memory, autoRefresh, manualRefresh, throttled
    case freshTab, reusedTab, fileTab, visibleTab, quietTab, parked, closed
    case school, portal, esia, httpSchool, httpPortal, network, webKit, processLost
    case loginOffered, loginContinued, loginReturned
    case retryRead, form, confirmedForm, waiting, scriptError, timeout, storage, cacheRead
    case start, grades, stats, schedule, tasks, calendar, toResults, results
    case loginRequired, profile, offline, vpnMessage, calendarIssue, interrupted, completed
    case missedDays, skipped, fileSaved, fileError, stopped, cancelled
    case apiPlanCached, apiPlanScript, apiTasksScript, apiMarksScript, apiAnnualScript
    case apiScopeMissing, apiScopeMixed, apiScopeIncomplete, apiScopeSparse, apiScopeUnconfirmed, apiScopeConfirmed
    case apiConflictTasks, apiConflictPlan, apiConflictMarks, apiConflictAnnual
    case apiFileLimit, apiFileEmpty, apiFileTimeout
    case apiFileStart, apiFileHTTP, apiFileSaved, apiFileFailed, apiFileRejected, apiFileRedirect, apiFileNetwork, apiFileStorage
    case apiSessionCheck, apiSessionResumed, apiSessionDenied, apiSessionTest
    case apiOnly, apiMarksPartial, apiAnnualPartial
    case apiBatch, apiProfileAlias, apiUnverified, apiFast, apiMarksRejected, apiMarksIncomplete, apiAnnualRejected, apiAnnualIncomplete
    case apiPending, apiRetry, apiPendingLimit, apiProfileOK, apiLocalConflict
    case apiBlockConflict, apiRowConflict, apiPeriodConflict, apiIDPrecision, apiIDInvalid
    case apiProfileMismatch, apiAcademic, apiMarksOK, apiMarksWeb, apiAnnualOK, apiAnnualWeb, apiUnauthorized, apiWebConfirmed
    case apiStart, apiProfile, apiWeek, apiHTTP, apiFormat, apiProfiles, apiNetwork, apiTimeout
    case apiFallback, apiTasks, apiPlan, apiElapsed, apiLogin, apiStopped, apiDisabled, apiRejected
    var isAPI:Bool {rawValue.hasPrefix("api")}

    static func phase(_ data:Data) -> Self? {
        struct Route:Decodable {let phase:String}
        guard let route=try? JSONDecoder().decode(Route.self,from:data),
              let kind=Self(rawValue:route.phase),
              [.grades,.stats,.schedule,.tasks,.calendar,.toResults,.results].contains(kind)
        else {return nil}
        return kind
    }
    static func problem(_ issue:ReaderIssue) -> Self {
        switch issue {
        case .login:return .loginRequired
        case .portal:return .profile
        case .connection:return .offline
        case .vpn:return .vpnMessage
        case .calendar:return .calendarIssue
        case .differentProfile:return .apiProfileMismatch
        case .retry:return .interrupted
        }
    }
    static func location(_ url:URL?) -> Self? {
        guard PortalPolicy.allowed(url) else {return nil}
        if PortalPolicy.school(url) {return .school}
        return url?.host?.lowercased()=="esia.gosuslugi.ru" ? .esia : .portal
    }
}

struct APISignal:Decodable {
    let event:DiagnosticKind
    let code:Int?
    var valid:Bool {
        guard event.isAPI else {return false}
        // Source summaries are written by SchoolBrowser after local storage succeeds.
        if event.rawValue.hasPrefix("apiFile") || [.apiSessionCheck,.apiSessionResumed,.apiSessionDenied,.apiSessionTest,.apiPlanCached,.apiPlanScript,.apiTasksScript,.apiMarksScript,.apiAnnualScript].contains(event) {return false}
        switch event {
        case .apiHTTP:return (100...599).contains(code ?? -1)
        case .apiElapsed:return (0...60000).contains(code ?? -1)
        case .apiTasks,.apiPlan,.apiFallback,.apiUnverified:return (0...15).contains(code ?? -1)
        default:return code==nil
        }
    }
}

struct DiagnosticEntry:Codable {
    let time:Date
    let channel:Int
    let event:DiagnosticKind
    let code:Int?

    // Apply the same restrictions to entries restored from older installations.
    var technicalCode:Int? {
        guard let code else {return nil}
        switch event {
        case .apiHTTP,.apiFileHTTP,.httpSchool,.httpPortal: return (100...599).contains(code) ? code : nil
        case .apiElapsed: return (0...60000).contains(code) ? code : nil
        case .network,.webKit,.storage,.cacheRead,.apiFileNetwork,.apiFileStorage:
            return (-99999...99999).contains(code) ? code : nil
        default:return nil
        }
    }
}

// Keep a few short sign-in traces when ordinary sync events roll out of the log.
// A redirect or a single 401 alone cannot establish that the user signed out.
private struct SessionTrace:Codable {
    let opened:Date
    let channel:Int
    let context:[DiagnosticKind]
    let sinceProfile:Int?
    let inBackground:Int?
    let steps:[DiagnosticEntry]

    init?(_ log:ArraySlice<DiagnosticEntry>) {
        guard let last=log.last,last.channel != 0,
              let start=log.lastIndex(where:{$0.channel==last.channel && [.quietTab,.visibleTab,.fileTab].contains($0.event)}),
              log[start].event != .fileTab else {return nil}
        let tab=log[start...].filter{$0.channel==last.channel}
        guard !tab.contains(where:{$0.event == .apiSessionTest}) else {return nil}
        let notes=tab.filter { entry in
            switch entry.event {
            case .apiHTTP,.httpSchool,.httpPortal: return entry.code==401 || entry.code==403
            case .loginOffered,.loginContinued,.loginReturned,
                 .apiProfile,.apiBatch,.apiWeek,.apiAcademic,.apiProfileOK,.apiSessionCheck,
                 .apiSessionDenied,.apiSessionResumed,.apiWebConfirmed,.esia,.confirmedForm,
                 .loginRequired,.processLost,.network,.webKit: return true
            default:return false
            }
        }
        guard let index=notes.firstIndex(where:{[.apiHTTP,.httpSchool,.httpPortal,.esia,.confirmedForm,.loginRequired].contains($0.event)}) else {return nil}
        let prior=log[..<start]
        let entry=prior.lastIndex(where:{[.launch,.active].contains($0.event)})
        let trigger=prior.last(where:{[.autoRefresh,.manualRefresh,.quietTab,.active,.launch].contains($0.event)})
        let kind=tab.first(where:{[.freshTab,.reusedTab].contains($0.event)})
        let mode:DiagnosticKind?
        if log[start].event == .visibleTab {mode = .visibleTab}
        else if let trigger,[.autoRefresh,.manualRefresh].contains(trigger.event) {mode=trigger.event}
        else {mode=nil}
        context=[entry.map{prior[$0].event},mode,kind?.event].compactMap{$0}
        func minutes(_ from:Date?,_ to:Date) -> Int? {
            guard let from else {return nil}
            let seconds=to.timeIntervalSince(from)
            return (0...604800).contains(seconds) ? Int(seconds/60) : nil
        }
        if let entry,prior[entry].event == .active,
           let previous=prior[..<entry].last(where:{[.background,.launch,.active].contains($0.event)}),
           previous.event == .background {
            inBackground=minutes(previous.time,prior[entry].time)
        } else {inBackground=nil}
        let accepted=notes[..<index].last(where:{$0.event == .apiProfileOK})
        sinceProfile=minutes(accepted?.time ?? prior.last(where:{$0.event == .apiProfileOK})?.time,notes[index].time)
        opened=log[start].time
        channel=last.channel
        // Preserve the first rejection and the outcome even after repeated redirects.
        steps=notes.count<=24 ? notes : Array(notes.prefix(12)+notes.suffix(12))
    }

    func line(_ stamp:ISO8601DateFormatter) -> String {
        var facts=context.compactMap { kind -> String? in
            switch kind {
            case .launch:return "запуск"
            case .active:return "возврат"
            case .freshTab:return "новая вкладка"
            case .reusedTab:return "прежняя вкладка"
            case .autoRefresh:return "автообновление"
            case .manualRefresh:return "ручное обновление"
            case .visibleTab:return "открытый сайт"
            default:return nil
            }
        }
        if let inBackground {facts.append("в фоне \(inBackground) мин")}
        if let sinceProfile {facts.append("с предыдущего подтверждения профиля до события \(sinceProfile) мин")}
        var phase="API"
        let sequence=steps.compactMap { item -> String? in
            switch item.event {
            case .apiProfile:phase="Профиль"
            case .apiBatch,.apiWeek,.apiAcademic:phase="Данные дневника"
            case .apiHTTP:return "\(phase) HTTP \(item.technicalCode ?? 0)"
            case .httpSchool:return "Страница дневника HTTP \(item.technicalCode ?? 0)"
            case .httpPortal:return "Портал HTTP \(item.technicalCode ?? 0)"
            case .apiProfileOK:return "Профиль подтверждён"
            case .apiSessionCheck:return "Повтор через ленту"
            case .apiSessionDenied:return "Повторный отказ API"
            case .apiSessionResumed:return "Доступ восстановлен, данные приняты"
            case .apiWebConfirmed:return "Сайт доступен"
            case .loginOffered:return "Предложено продолжить вход"
            case .loginContinued:return "Открыта та же вкладка"
            case .loginReturned:return "Возврат к дневнику"
            case .esia:return "Переход в ЕСИА"
            case .confirmedForm:return "Форма входа осталась"
            case .loginRequired:return "Запрос входа"
            case .processLost:return "Процесс страницы завершён"
            case .network,.webKit:return "Ошибка соединения или браузера"
            default:break
            }
            return nil
        }
        return ([stamp.string(from:opened)]+facts).joined(separator:" · ")+"\n"+sequence.joined(separator:" → ")
    }
}

@MainActor final class OrbitLog {
    static let shared=OrbitLog(defaults:.standard)
    static let limit=300
    nonisolated static let scriptKey="orbit.allowPageReader.v1"
    nonisolated static let fastKey="orbit.quickAPI.v1"
    nonisolated static let apiKey="orbit.useWeekAPI.v1"
    private let key="orbit.diagnostics.v1"
    private let sessionKey="orbit.sessionTraces.v1"
    private var sessions=[SessionTrace]()
    private let defaults:UserDefaults
    private var entries:[DiagnosticEntry]
    init(defaults:UserDefaults) {
        self.defaults=defaults
        entries=(try? JSONDecoder().decode([DiagnosticEntry].self,from:defaults.data(forKey:key) ?? Data())) ?? []
        if let data=defaults.data(forKey:sessionKey) {
            sessions=(try? JSONDecoder().decode([SessionTrace].self,from:data)) ?? []
        } else {
            // Recover finished checks from the preceding build, if still available.
            for i in entries.indices where entries[i].event == .closed {
                rememberSession(entries[...i])
            }
        }
        let count=entries.count
        trim(Date())
        if entries.count != count {persist()}
    }
    private func rememberSession(_ log:ArraySlice<DiagnosticEntry>) {
        guard let trace=SessionTrace(log) else {return}
        sessions.removeAll{$0.channel==trace.channel && $0.opened==trace.opened}
        sessions.append(trace)
        if sessions.count>4 {sessions.removeFirst(sessions.count-4)}
        saveSessions()
    }
    private func saveSessions() {
        if let data=try? JSONEncoder().encode(sessions) {defaults.set(data,forKey:sessionKey)}
    }
    #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
    // A simulator-only build flag plus an explicit launch argument are required.
    // Only fixed tags, HTTP status, durations and bounded counters may leave the log.
    static var diagnosticRun:Bool {
        Bundle.main.bundleIdentifier=="dev.study.orbit.simdiagnostic232" &&
        ProcessInfo.processInfo.arguments.contains("--orbit-api-diagnostic")
    }
    private var diagnosticLines=[String]()
    private func appendDiagnostic(_ line:String) {
        guard Self.diagnosticRun else {return}
        diagnosticLines.append(line)
        if diagnosticLines.count>240 {diagnosticLines.removeFirst(diagnosticLines.count-240)}
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("OrbitAPIStatus.txt")
        try? Data(diagnosticLines.joined(separator:"\n").utf8).write(to:file,options:.atomic)
    }
    func recordShape(_ tags:[String]) {
        let allowed:Set<String>=["downloadable","credit","placeholder","materials","fileLink","weekMissing","weekDuplicate","weekInvalid","older","future","unscopedWeight","weightRepeat","idConflict","sizeLimit","noUsable",
           "missingWeight","zeroWeight","fraction","badSubject","inactive","otherWeek","hasFact","badFact","fivePoint","noSubject","badNum","badType","hasType","hasDesc","mismatch","incomplete",
           "primary","oid","kid","mdm","universal","idFormat","dateFormat","weightFormat","valueFormat","secondFormat","bodyFormat",
           "marks","terms","year","tasks","plan","scoped","unscoped","different",
           "snapshot","pending","delta","actual","unspecified","otherStatus","noRows","noKey",
           "sameKey","oneKey","mixedKeys","uuid","number","opaque","matchingField","noMatch",
           "idPresent","weightPresent","nested","valuePresent","subjectPresent","datePresent","periods","factPresent"]
        guard !tags.isEmpty,tags.count<=22,tags.allSatisfy(allowed.contains) else {return}
        appendDiagnostic("shape "+tags.joined(separator:" "))
    }
    #endif
    func add(_ event:DiagnosticKind,_ code:Int?=nil,channel:Int=0,now:Date=Date()) {
        #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
        if event.isAPI || [.launch,.start,.school,.portal,.esia,.completed,.interrupted,.loginRequired,.network,.webKit,.timeout,.storage,.cacheRead,.scriptError,.stopped,.offline,.vpnMessage].contains(event) {
            let number = code.flatMap { value in
                if [.apiFileNetwork,.apiFileStorage].contains(event) && (-99999...99999).contains(value) {return String(value)}
                if event == .apiFileHTTP && (100...599).contains(value) {return String(value)}
                if [.apiPlanCached,.apiPlanScript,.apiTasksScript].contains(event) && (0...15).contains(value) {return String(value)}
                if [.cacheRead,.storage,.network,.webKit].contains(event) && (-99999...0).contains(value) {return String(value)}
                return APISignal(event:event,code:value).valid ? String(value) : nil
            }
            appendDiagnostic(event.rawValue+(number.map {" "+$0} ?? ""))
        }
        #endif
        let safe=DiagnosticEntry(time:now,channel:channel,event:event,code:code).technicalCode
        entries.append(DiagnosticEntry(time:now,channel:channel,event:event,code:safe))
        trim(now)
        // Save before a possible app termination during a sign-in challenge.
        let denied=[DiagnosticKind.apiHTTP,.httpSchool,.httpPortal].contains(event) && (code==401 || code==403)
        let challenge=[DiagnosticKind.esia,.confirmedForm,.loginRequired].contains(event)
        let progress=sessions.last?.channel==channel && [.loginContinued,.loginReturned,.loginOffered,.apiSessionCheck,.apiSessionDenied,.apiSessionResumed,
                                                         .apiWebConfirmed,.apiProfileOK,.closed].contains(event)
        if channel != 0 && (denied || challenge || progress) {rememberSession(entries[...])}
        persist()
    }
    private func trim(_ now:Date) {
        let count=sessions.count
        sessions.removeAll {now.timeIntervalSince($0.opened)>=7*86400}
        if sessions.count != count {saveSessions()}
        entries.removeAll {now.timeIntervalSince($0.time)>=7*86400}
        if entries.count>Self.limit {entries.removeFirst(entries.count-Self.limit)}
    }
    private func persist() {
        if let data=try? JSONEncoder().encode(entries) {defaults.set(data,forKey:key)}
    }
    func clear(apiOnly:Bool=false) {
        #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
        if Self.diagnosticRun {diagnosticLines=[];appendDiagnostic("cleared")}
        #endif
        sessions=[]
        defaults.removeObject(forKey:sessionKey)
        if apiOnly {entries.removeAll {$0.event.isAPI};persist();return}
        entries=[]
        defaults.removeObject(forKey:key)
    }
    func report(now:Date=Date(),apiOnly:Bool=false) -> String {
        let count=entries.count
        trim(now)
        if count != entries.count {persist()}
        let selected=entries.filter {!apiOnly || $0.event.isAPI}
        let stamp=ISO8601DateFormatter()
        stamp.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        let bundle=Bundle.main
        let version=bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?"
        let build=bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "?"
        let os=ProcessInfo.processInfo.operatingSystemVersion
        var lines=[
            "Орбита \(version) (\(build)) · iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            "Создан \(stamp.string(from:now)) · UTC · событий \(selected.count)",
            "Время | вкладка | событие | код ошибки, HTTP или время в мс",
            "0 — приложение. Номера вкладок случайные."
        ]
        if !apiOnly {
            if !sessions.isEmpty {
                lines += ["","События входа · UTC","Время начала проверки. Переход в ЕСИА сам по себе не означает выход."]
                lines += sessions.reversed().map{$0.line(stamp)}
                lines += ["","Обозначения журнала"]
            }
            lines += ["form — замечена форма, confirmedForm — осталась после ожидания.",
                      "profile — переход или выбор профиля. loginRequired — запрошен вход.",
                      "network — код сети, webKit — код браузера, http — статус ответа.",
                      "missedDays — пропущено дней, skipped — пропущено записей."]
        }
        let script=defaults.bool(forKey:Self.scriptKey)
        lines += ["Скрипт · \(script ? "разрешён" : "выключен") на момент экспорта",
                  "apiOnly — только запросы API, без чтения страниц.",
                  "API · \(!script || defaults.bool(forKey:Self.apiKey) ? "включён" : "выключен") на момент экспорта",
                  "apiFast — быстрая проверка без переходов. apiBatch — общий запрос недель, оценок и итогов.",
                  "apiConflictTasks / Plan / Marks / Annual — раздел с неподтверждённым номером ученика.",
                  "apiProfileAlias — дополнительный ID из подтверждённого профиля совпал. apiUnverified — дней ДЗ без подтверждения.",
                  "apiMarksPartial / apiAnnualPartial — принята часть записей. Остальные требуют сверки с сайтом.",
                  "apiMarks / apiAnnual с окончанием Incomplete — неполный ответ, Rejected — запись отклонена на iPhone.",
                  "apiFileLimit — превышен размер, apiFileEmpty — пустой файл, apiFileTimeout — превышено время загрузки.",
                  "apiFileStart — запрос файла, apiFileHTTP — статус, apiFileSaved — комплект сохранён. apiFileRejected — ответ отклонён, apiFileRedirect — перенаправление заблокировано, apiFileNetwork — код ошибки загрузки, apiFileStorage — ошибка сохранения, apiFileFailed — загрузка не завершена.",
                  "apiProfile / apiWeek — запрос профиля / недели. apiHTTP — статус.",
                  "apiTasks / apiPlan — сохранено дней ДЗ / расписания. apiElapsed — миллисекунды.",
                  "apiPlanCached — будни из памяти iPhone. apiPlanScript / apiTasksScript — дни, сохранённые скриптом.",
                  "apiMarksScript / apiAnnualScript — оценки / итоги сохранены скриптом с сайта.",
                  "apiFallback — дней ДЗ для проверки через WebKit. apiLogin — запрос входа в старой версии.",
                  "apiSessionCheck — повторное открытие ленты после отказа API. apiSessionResumed — профиль подтверждён и данные приняты.",
                  "apiSessionDenied — повторный отказ API. apiSessionTest — проверка сценария на симуляторе.",
                  "apiUnauthorized — API ответил 401. apiWebConfirmed — страница доступна после 401.",
                  "apiMarksOK / apiAnnualOK — приняты оценки / итоги. Окончание Web — проверка на сайте.",
                  "apiPending — данные готовятся. apiRetry — повтор чтения. apiPendingLimit — ожидание завершено.",
                  "apiProfileOK — локальная проверка пройдена. apiLocalConflict — проверить привязку не удалось.",
                  "apiBlockConflict / apiRowConflict / apiPeriodConflict — расхождение в блоке, строке или периоде.",
                  "apiIDPrecision / apiIDInvalid — небезопасное число или неверный формат идентификатора.",
                  "apiProfileMismatch — импорт остановлен до проверки профиля.",
                  "apiProfiles — нет единственного профиля. apiFormat — неожиданный ответ.",
                  "apiRejected — запись отклонена. apiTimeout / apiNetwork — ожидание / сеть."]
        for item in selected {
            lines.append("\(stamp.string(from:item.time)) | \(item.channel) | \(item.event.rawValue)" + (item.technicalCode.map {" | \($0)"} ?? ""))
        }
        return lines.joined(separator:"\n")
    }
}
