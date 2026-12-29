import Foundation

let last=SyncReport(sources:SyncSources(grades:.api,annual:.api,cachedLessons:5,apiTasks:10),
                    fastAPI:true,apiOnly:true,subjects:7,days:0,tasks:12,results:6,skipped:0,stopped:false,
                    taskDates:["2026-12-28","PRIVATE"],taskIssue:"PRIVATE")
let history=AccessEvent.recent(AccessEvent.adding(.connection,to:Data()))
let file=DiaryReport(last:last,pending:[],history:history).export(log:"apiHTTP | 200")
for text in ["Только API","История подключений",ReaderIssue.connection.label,"apiHTTP | 200"] {
    precondition(file.contains(text))
}
precondition(!file.contains("PRIVATE") && file.components(separatedBy:"apiHTTP | 200").count==2)
for forbidden in ["2026-12-28","Предметов","Загружено заданий","Строки итогов","Работ с оценками"] {
    precondition(!file.contains(forbidden))
}
precondition(DiagnosticEntry(time:Date(),channel:1,event:.grades,code:17).technicalCode == nil)
precondition(DiagnosticEntry(time:Date(),channel:1,event:.apiHTTP,code:12345678).technicalCode == nil)
print("Unified report OK")

if #available(macOS 14.0, *) {
    MainActor.assumeIsolated {
        let suite="orbit.trace.test."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        let log=OrbitLog(defaults:prefs)
        let now=Date()
        let before=now.addingTimeInterval(-8*3600)
        log.add(.apiProfileOK,channel:55,now:before)
        log.add(.background,now:before)
        log.add(.active,now:now)
        log.add(.autoRefresh,now:now)
        log.add(.quietTab,channel:61,now:now)
        log.add(.reusedTab,channel:61,now:now)
        log.add(.apiProfile,channel:61,now:now)
        log.add(.apiHTTP,401,channel:61,now:now)
        log.add(.apiSessionCheck,channel:61,now:now)
        log.add(.apiProfileOK,channel:61,now:now)
        log.add(.apiSessionResumed,channel:61,now:now)
        log.add(.closed,channel:61,now:now)
        for _ in 0..<OrbitLog.limit {log.add(.start)}
        let saved=OrbitLog(defaults:prefs)
        let full=saved.report()
        for expected in ["возврат · автообновление · прежняя вкладка","в фоне 480 мин","до события 480 мин",
                         "Профиль HTTP 401 → Повтор через ленту → Профиль подтверждён → Доступ восстановлен"] {
            precondition(full.contains(expected),expected)
        }
        precondition(!full.contains("| apiHTTP | 401") && !saved.report(apiOnly:true).contains("События входа"))
        saved.add(.visibleTab,channel:62)
        saved.add(.freshTab,channel:62)
        saved.add(.apiProfileOK,channel:62)
        saved.add(.apiBatch,channel:62)
        saved.add(.apiHTTP,403,channel:62)
        saved.add(.esia,channel:62)
        precondition(saved.report().contains("Профиль подтверждён → Данные дневника HTTP 403 → Переход в ЕСИА"))
        precondition(!saved.report().contains("Запрос входа"))
        precondition(!saved.report(now:now.addingTimeInterval(8*86400)).contains("События входа"))
        saved.clear()
        saved.add(.fileTab,channel:63)
        saved.add(.esia,channel:63)
        saved.add(.apiFileHTTP,401)
        saved.add(.closed,channel:63)
        saved.add(.quietTab,channel:64)
        saved.add(.apiSessionTest,channel:64)
        saved.add(.apiHTTP,401,channel:64)
        saved.add(.closed,channel:64)
        precondition(!OrbitLog(defaults:prefs).report().contains("События входа"))
        for channel in 65...69 {
            saved.add(.quietTab,channel:channel)
            saved.add(.confirmedForm,channel:channel)
            saved.add(.loginRequired,channel:channel)
            saved.add(.closed,channel:channel)
        }
        precondition(saved.report().components(separatedBy:"Форма входа осталась → Запрос входа").count==5)
        saved.clear()
        precondition(!OrbitLog(defaults:prefs).report().contains("События входа"))
        print("Session history OK")
    }
}
