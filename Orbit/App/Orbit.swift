import SwiftUI
import UniformTypeIdentifiers
import UIKit
import Combine
import Foundation
import WebKit

@main
struct OrbitApp: App {
    init() {
        // Registration supplies a default only. Keep an explicit WebKit-only preference.
        let defaults=UserDefaults.standard
        OrbitPalette.migrateAccent(defaults)
        defaults.register(defaults:[OrbitLog.apiKey:true,OrbitLog.fastKey:true])
        if defaults.object(forKey:OrbitLog.scriptKey)==nil {
            let legacyWeb = !defaults.bool(forKey:OrbitLog.apiKey) || !defaults.bool(forKey:OrbitLog.fastKey)
            defaults.set(legacyWeb,forKey:OrbitLog.scriptKey)
        }
    }
    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--orbit-self-test") {
                OrbitSimulatorCheck()
            } else {
                ThemedDiary()
            }
            #else
            ThemedDiary()
            #endif
        }
    }
}

extension Color {
    static var orbitWarning:Color {mark(3)}
    static func mark(_ n: Int) -> Color {
        Color(uiColor:UIColor { traits in
            let dark=traits.userInterfaceStyle == .dark
            switch n {
            case 5:return dark ? UIColor(red:0.46,green:0.77,blue:1,alpha:1):UIColor(red:0.04,green:0.32,blue:0.72,alpha:1)
            case 4:return dark ? UIColor(red:0.77,green:0.71,blue:1,alpha:1):UIColor(red:0.37,green:0.22,blue:0.68,alpha:1)
            case 3:return dark ? .systemOrange:UIColor(red:0.61,green:0.26,blue:0,alpha:1)
            default:return dark ? .systemPink:UIColor(red:0.72,green:0.08,blue:0.25,alpha:1)
            }
        })
    }
}

extension View {
    func panel(_ color:Color? = nil) -> some View { modifier(OrbitPanel(color:color)) }
}

struct Heading: View {
    var title: String
    init(_ title:String) { self.title=title }
    var body: some View {
        Text(title).font(.title3.bold()).padding(.top,6).frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct Badge: View {
    let n: Int
    var body: some View {
        Text(String(n)).font(.headline.weight(.bold)).foregroundStyle(Color.mark(n))
            .frame(width:33,height:35).background(Color.mark(n).opacity(0.13),in:RoundedRectangle(cornerRadius:11))
    }
}

struct Diary: View {
    @Environment(\.orbitEffects) private var fx
    @Environment(\.orbitPalette) private var palette
    @Environment(\.scenePhase) private var lifecycle
    @State private var tab = 0
    @State private var scheduleTarget:String?
    @AppStorage("orbit.homeLesson") private var homeLesson=true
    @AppStorage("orbit.homeScore") private var homeScore=true
    @AppStorage("orbit.scoreFirst") private var scoreFirst=false
    @AppStorage("orbit.gradeOrder") private var gradeOrder=0
    @AppStorage("orbit.showMissing") private var showMissing=true
    @State private var quarter = SchoolRules.current
    @State private var demo = true
    @State private var records = [Subject]()
    @State private var pages:[SchoolPage]=[]
    @State private var report:SyncReport?
    #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
    @State private var openDiagnosticOnce=false
    #endif
    @State private var firstLaunch=true
    @State private var feedLines:[FeedLine]=[]
    @State private var browser=false
    @State private var startNow=false
    @State private var resumeLogin=false
    @State private var weekOnly=false
    @State private var planOnly=false
    @State private var openPlan=false
    @State private var returned=false
    @State private var loginPresentation=LoginPresentation.hidden
    @State private var runID:UUID?
    @State private var issue:ReaderIssue?
    @AppStorage("orbit.loginRequired.21") private var loginRequired=false
    @AppStorage(AccessEvent.key) private var checksLog=Data()
    @State private var fileIssue:ReaderIssue?
    private func recordCheck(_ result:ReaderIssue?) {
        if let result,result != .differentProfile {OrbitLog.shared.add(.problem(result))}
        checksLog=AccessEvent.adding(result,to:checksLog)
        issue=result
        loginRequired=result == .login
    }
    @StateObject private var attachments=AttachmentIndex()
    @AppStorage("orbit.lastFilePass") private var lastFilePass=0.0
    @State private var fileTotal=0
    @State private var openLogin=false
    @State private var nextOnly=false
    @State private var openManual=false
    @State private var readingCache=true
    @State private var refreshID=UUID()
    @State private var cacheTask: Task<Void, Never>?
    @State private var needsReload=false
    @State private var cacheDay=""
    @State private var removing=false
    @AppStorage("orbit.refreshOnEntry.v9") private var autoOpen=true
    @AppStorage("orbit.done.v7") private var done=""
    @AppStorage("orbit.connected") private var connected=false
    @State private var warning = ""
    @State private var settings = false
    @State private var reportOpen=false
    @State private var deletion = false
    @State private var search = ""
    @AppStorage("sample.checks.v1") private var checks = 0
    private var data: [Subject] {
        demo ? Example.data(period:quarter) : records.filter { $0.period==quarter }
    }
    private var score: Score { Score(data.flatMap { $0.grades }) }
    private var taskCount: Int { Example.tasks.filter { (checks & (1 << $0.id)) == 0 }.count }


    private var available:Bool { !records.isEmpty || !pages.isEmpty || !feedLines.isEmpty }
    private var plans:[SchoolPage] {pages.filter{$0.kind=="lessons"}}
    @AppStorage(OrbitLog.scriptKey) private var scripts=false
    @AppStorage("orbit.autoFiles") private var autoFiles=true
    @AppStorage("orbit.startTab") private var startTab=0
    @State private var fileQueue:[FileAssignment]=[]
    @State private var taskDays:[HomeworkDay]=[]
    private func openPortal(manual:Bool,week:Bool=false,plan:Bool=false,next:Bool=false) {
        guard !removing,!browser,runID==nil else {return}
        nextOnly=next
        weekOnly=week
        planOnly=plan
        resumeLogin=connected && !manual && issue?.requiresInteraction == true
        startNow=manual
        browser=true
    }
    private func launchSync() { startFullCheck(automatic:false) }
    private func startFullCheck(automatic:Bool){
        guard !removing,!browser,runID==nil else {return}
        if !connected {
            openPortal(manual:false)
            return
        }
        guard RefreshWindow.begin(automatic:automatic) else {OrbitLog.shared.add(.throttled);return}
        OrbitLog.shared.add(automatic ? .autoRefresh : .manualRefresh)
        issue=nil
        fileQueue=[]
        loginPresentation = .hidden
        runID=UUID()
    }
    private func entered(){
        AttachmentCache.purge()
        guard lifecycle == .active,!browser,!removing else {return}
        guard firstLaunch || returned || !warning.isEmpty else {return}
        OrbitLog.shared.add(firstLaunch ? .launch : .active)
        if firstLaunch {
            tab=startTab
            if connected && loginRequired {issue = .login}
            attachments.reload()
        }
        let entry = firstLaunch || returned
        let today = SchoolTime.key(Date())
        if firstLaunch || needsReload || !warning.isEmpty || today != cacheDay {
            needsReload=false
            refresh(reselect:firstLaunch)
        }
        firstLaunch=false
        returned=false
        #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
        if OrbitLog.diagnosticRun && connected && !openDiagnosticOnce &&
            ProcessInfo.processInfo.arguments.contains("--orbit-quick-check") {
            openDiagnosticOnce=true
            startFullCheck(automatic:false)
            return
        }
        if OrbitLog.diagnosticRun && entry && !connected && !openDiagnosticOnce {
            openDiagnosticOnce=true
            openPortal(manual:false)
            return
        }
        #endif
        if entry && autoOpen && connected {
            startFullCheck(automatic:true)
        }
    }
    @ViewBuilder private var reader:some View {
        if let id=runID {
            QuietReader(login:$loginPresentation,partial:{
                guard runID==id,!removing else {return}
                refresh(partial:true)
            },finish:{ result in
                guard runID==id,!removing else {return}
                loginPresentation = .hidden
                runID=nil
                recordCheck(result)
                refresh(files:result==nil || result == .calendar)
            }).id(id)
        } else if autoFiles, connected, lifecycle == .active, !browser, !demo, !removing, !attachments.browsing,
                  !loginRequired, issue != .login, let item=fileQueue.first {
            AutoFileReader(item:item){problem in
                guard fileQueue.first?.id==item.id else {return}
                if let problem, problem.requiresInteraction || problem == .vpn || problem == .connection {
                    // A separate download tab cannot invalidate the diary's session.
                    fileIssue=problem
                    attachments.failures.formUnion(fileQueue.map(\.id))
                    fileQueue=[]
                    return
                }
                if AttachmentCache.complete(item) {attachments.failures.remove(item.id)}
                else {attachments.failures.insert(item.id)}
                fileQueue.removeFirst()
            }.id(item.id)
        }
    }
    private func pendingFiles(_ days:[HomeworkDay]) -> [FileAssignment] {
        let today=SchoolTime.key(Date())
        return days.filter{$0.page.key>=today}.flatMap { day in
            day.page.rows.indices.compactMap { index -> FileAssignment? in
                let item=day.item(index)
                guard item.row.attachment==true, scripts || APIMaterials.available(item), !AttachmentCache.complete(item) else {return nil}
                return item
            }
        }
    }
    private func queueFiles(_ days:[HomeworkDay], force:Bool) {
        guard autoFiles,connected,!demo,!loginRequired,runID==nil,!browser,!removing,
              issue==nil || issue == .calendar else {return}
        let now=Date().timeIntervalSince1970
        guard force || RefreshWindow.canStart(last:lastFilePass,now:now,automatic:true) else {return}
        let pending=pendingFiles(days)
        attachments.failures=[]
        fileIssue=nil
        fileQueue=pending
        fileTotal=pending.count
        if !pending.isEmpty {lastFilePass=now}
    }
    private func portalDismissed(){
        if loginRequired {issue = .login}
        refresh(reselect:true,files:!loginRequired)
    }
    @ViewBuilder private var fileStatus:some View {
        if autoFiles && !demo && runID==nil && !loginRequired {
            if let item=fileQueue.first {
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Image(systemName:"arrow.down.doc").foregroundStyle(palette.accent)
                        Text(item.row.title).lineLimit(1)
                        Spacer()
                        Text("\(fileTotal-fileQueue.count+1) из \(fileTotal)").monospacedDigit()
                    }.font(.subheadline)
                    ProgressView(value:Double(fileTotal-fileQueue.count),total:Double(max(1,fileTotal)))
                        .accessibilityLabel("Загрузка вложений")
                }
            } else if !attachments.failures.isEmpty {
                VStack(alignment:.leading,spacing:6) {
                    if let fileIssue {Text("Загрузка файлов · "+fileIssue.label).font(.footnote)}
                    Label("Не удалось получить все файлы. Заданий для проверки — \(attachments.failures.count).",systemImage:"paperclip").font(.footnote)
                    Button("Повторить загрузку файлов"){queueFiles(taskDays,force:true)}.orbitAction()
                }
            }
        }
    }
    @ViewBuilder private var syncNote:some View {
        if let issue, runID==nil {
            switch issue {
            case .login:
                Button {openPortal(manual:false)} label: {
                    Label("Войти и продолжить",systemImage:"person.crop.circle.badge.exclamationmark")
                }.orbitAction()
                Button("Проверить сессию ещё раз",action:launchSync).font(.footnote)
            case .portal:
                Button {openPortal(manual:false)} label:{
                    Label("Открыть Госуслуги и проверить вход",systemImage:"person.crop.circle")
                }.orbitAction()
                Text("Переход не завершён. Если сайт попросит выбрать профиль, выбери свой.").font(.footnote).foregroundStyle(.secondary)
            case .differentProfile:
                VStack(alignment:.leading,spacing:8) {
                    Label(issue.label,systemImage:"person.crop.circle.badge.exclamationmark")
                    Text("Импорт остановлен. Проверь выбранный профиль и раздел «Отчёт» в настройках. Не очищай дневник и сеанс входа из-за этой ошибки.").font(.footnote)
                    Button("Открыть дневник"){openPortal(manual:false)}.orbitAction()
                }.panel()
            case .connection,.vpn:
                VStack(alignment:.leading,spacing:9) {
                    Label(issue.label,systemImage:"wifi.exclamationmark").font(.subheadline.bold())
                    Text("Данные на iPhone сохранены. Попробуй ещё раз при стабильном соединении.").font(.footnote).foregroundStyle(.secondary)
                    Button("Повторить обновление",action:launchSync).orbitAction()
                }.panel()
            case .calendar:
                Button {openPortal(manual:true,week:true)} label: {
                    Label(scripts ? "Проверить ДЗ с открытым сайтом" : "Обновить ДЗ через API",systemImage:"calendar")
                }.orbitAction()
            case .retry:
                Text("Обновление прервалось. Чтобы проверить данные сейчас, потяни список вниз.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private func refresh(reselect:Bool=false, partial:Bool=false, files:Bool=false) {
        let id=UUID()
        refreshID=id
        cacheTask?.cancel()
        cacheTask = Task { @MainActor in
            defer {if refreshID==id {readingCache=false;cacheTask=nil} }
            do {
                // Coalesce bursts of preview callbacks. Final data is always immediate.
                if partial {try await Task.sleep(nanoseconds:350_000_000)}
                try Task.checkCancellation()
                let worker = Task.detached(priority:.userInitiated){
                    let (loaded,saved,log,events)=try Vault.snapshot()
                    try Task.checkCancellation()
                    let today=SchoolTime.key(Date())
                    let list=saved.filter{$0.kind=="tasks" && (!$0.rows.isEmpty || $0.confirmedEmpty==true) && WeeklyPlan.weekday($0.key) != nil}
                    let ordered=list.filter{$0.key>=today}+Array(list.filter{$0.key<today}.reversed())
                    let prepared=try ordered.map { page -> HomeworkDay in
                        try Task.checkCancellation()
                        return HomeworkDay(page)
                    }
                    return (loaded,saved,log,FeedBuilder.lines(events,loaded,saved),prepared)
                }
                let snapshot=try await withTaskCancellationHandler(operation: {
                    try await worker.value
                }, onCancel: {worker.cancel()})
                guard refreshID==id, !Task.isCancelled else {return}
                cacheDay=SchoolTime.key(Date())
                let (loaded,saved,log,lines,prepared)=snapshot
                taskDays=prepared
                let firstImport=records.isEmpty && !loaded.isEmpty
                pages=saved
                report=log
                records=loaded
                feedLines=lines
                if (firstImport || (reselect && demo)), available { quarter=SchoolRules.current }
                demo = (!available && !connected)
                if available {connected=true}
                if !partial && (files || autoOpen) {queueFiles(prepared,force:files)}
                warning=""
            } catch is CancellationError {
                return
            } catch {
                OrbitLog.shared.add(.cacheRead,Int((error as? Vault.Failure)?.code ?? -1))
                if refreshID==id {warning="Не удалось прочитать данные на iPhone. Попробуй снова после разблокировки."}
            }
        }
    }
    private var diaryTabs:some View {
        TabView(selection:$tab) {
            page("Главная"){ dashboard }.tabItem {Label("Главная",systemImage:"house.fill")}.tag(0)
            page("Оценки"){ gradeList }.tabItem {Label("Оценки",systemImage:"chart.bar.fill")}.tag(1)
            screen("Расписание") {
                if readingCache && connected {
                    ProgressView()
                } else if demo {
                    Timetable { scheduleNotice }
                } else {
                    LiveSchedule(pages:plans,homework:pages.filter { $0.kind=="tasks" },updating:runID != nil,update:launchSync,readWeek:{ next in
                        openPortal(manual:true,week:true,next:next)
                    },jump:$scheduleTarget) { scheduleNotice }
                }
            }.tabItem {Label("Расписание",systemImage:"calendar")}.tag(2)
            page("Задания"){
                if demo { taskList } else {
                    let currentTasks=taskDays
                    if currentTasks.isEmpty {empty("Нет загруженных заданий",icon:"checklist")} else {LiveTasks(days:currentTasks)}
                }
            }.tabItem {Label("Задания",systemImage:"checklist")}.tag(3)
            page("Итоги"){ if demo {totals} else {LiveResults(pages:pages.filter{$0.kind=="results"},subjects:data,quarter:$quarter)} }.tabItem {Label("Итоги",systemImage:"graduationcap.fill")}.tag(4)
        }
    }

    var body:some View {
        let visible=runID != nil && loginPresentation == .visible
        ZStack {
            reader.zIndex(visible ? 1 : -1)
            diaryTabs
                .allowsHitTesting(!visible)
                .accessibilityHidden(visible)
                .safeAreaInset(edge:.top,spacing:0) {
                    if runID != nil && loginPresentation == .offered {
                        HStack {
                            Button("Продолжить в Госуслугах"){loginPresentation = .requested}
                                .orbitAction()
                            Spacer()
                            Button {
                                loginPresentation = .hidden
                                runID=nil
                                recordCheck(.portal)
                            } label:{Image(systemName:"xmark").frame(width:44,height:44)}
                            .accessibilityLabel("Отложить вход")
                        }.padding(.horizontal).background(palette.ground)
                    }
                }
        }
        .sensoryFeedback(.selection,trigger:tab){_,_ in fx.feedback}
        .environmentObject(attachments)
        .onReceive(NotificationCenter.default.publisher(for:AttachmentCache.changed)){ note in
            attachments.reload(note.object as? String)
        }
        .background { palette.ground.ignoresSafeArea() }
        .onAppear {entered()}
        .onChange(of:scripts){ _,enabled in
            fileQueue=[]
            fileIssue=nil
            attachments.failures=[]
            APIMaterials.clear()
            if !enabled {DiaryTab.discard()}
        }
        .onReceive(Timer.publish(every:600,on:.main,in:.common).autoconnect()){ now in
            if lifecycle == .active {AttachmentCache.purge(now:now)}
        }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
            OrbitLog.shared.add(.memory)
            DiaryTab.discard()
        }
        .onChange(of:lifecycle) { _,phase in
            if phase == .background {
                OrbitLog.shared.add(.background)
                returned=true
                // Switching to a code or confirmation app must not dismiss a visible sign-in.
                if runID != nil && loginPresentation == .visible {return}
                if runID != nil {
                    needsReload=true
                    issue = .retry
                }
                runID=nil
            } else if phase == .active {entered()}
        }
        .sheet(isPresented:$settings,onDismiss:{
            reportOpen=false
            if openLogin {
                openLogin=false
                openPortal(manual:false)
            } else if openPlan {
                openPlan=false
                openPortal(manual:true,plan:true)
            } else if openManual {
                openManual=false
                openPortal(manual:true)
            }
        }) {connection}
        .fullScreenCover(isPresented:$browser,onDismiss:portalDismissed) {
            PortalScreen(automatic:startNow,weekOnly:weekOnly,planOnly:planOnly,nextOnly:nextOnly,resumeLogin:resumeLogin,connected:{issue=nil;loginRequired=false;connected=true;search=""}){
                result,stored in
                recordCheck(result)
                guard stored else {return}
                connected=true
                        search=""
            }
        }
    }

    @ViewBuilder private var scheduleNotice:some View {
        if !warning.isEmpty { Text(warning).font(.footnote).foregroundStyle(Color.orbitWarning).panel() }
        if demo { Text("Пример данных").font(.caption.bold()).foregroundStyle(palette.detail) }
        if issue != .calendar {syncNote}
    }

    private func screen<Content:View>(_ title:String,@ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background { OrbitBackdrop(phase:tab).ignoresSafeArea() }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) {
                    Button { settings=true } label: { Image(systemName:"gearshape") }.accessibilityLabel("Настройки")
                }
            }
            .refreshable { if !demo {launchSync()} else {refresh()} }
        }
    }

    private func page<Content:View>(_ title:String,@ViewBuilder content: () -> Content) -> some View {
        screen(title) {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if !warning.isEmpty { Text(warning).font(.footnote).foregroundStyle(Color.orbitWarning).panel() }
                    if readingCache && connected {
                        ProgressView().padding(.top,40)
                    } else {
                        if demo && title != "Главная" {
                            Text("Пример данных").font(.caption.bold()).foregroundStyle(palette.detail)
                        }
                        if issue?.requiresInteraction == true || title == "Главная" || title == "Задания" {syncNote}
                        if title=="Задания" {fileStatus}
                        content()
                    }
                }.padding(.horizontal,18).padding(.bottom,32).padding(.top,6)
            }
        }
    }

    private var periods: some View {
        OrbitSegments(labels:(1...4).map{($0,"\($0) четв.")},selection:$quarter)
    }

    private var dashboard: some View {
        VStack(alignment:.leading,spacing:14) {
            if demo {
                VStack(alignment:.leading,spacing:10) {
                    Label("Пример данных",systemImage:"sparkles").font(.caption.bold()).foregroundStyle(palette.detail)
                    Text("Твой дневник в одном месте").font(.title3.bold())
                    Button(action:launchSync){
                        Label(connected ? "Обновить дневник":"Подключить Мою школу",systemImage:"book.closed.fill")
                            .font(.headline).frame(maxWidth:.infinity).padding(.vertical,6)
                    }.buttonStyle(.borderedProminent).foregroundStyle(palette.ground)
                }.panel()
            } else {
                HStack {
                    VStack(alignment:.leading,spacing:4){
                        Text("Моя школа").font(.headline)
                        if let stamp=[AccessEvent.recent(checksLog).first?.time,report?.updated].compactMap({$0}).max() {
                            Text(stamp,format:.dateTime.hour().minute())
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .accessibilityLabel("Последняя проверка " + stamp.formatted(date:.abbreviated,time:.shortened))
                        }
                    }
                    Spacer()
                    if runID != nil {
                        ProgressView().controlSize(.small).accessibilityLabel("Обновление дневника")
                    } else if issue != .login && issue != .connection && issue != .vpn {
                        Button(action:launchSync){Label("Обновить",systemImage:"arrow.clockwise")}.orbitAction()
                    }
                }
            }
            if scoreFirst {scoreCard}
            if homeLesson && !demo && !plans.isEmpty {
                LessonSummary(plans:plans,days:taskDays,done:done){ key in
                    scheduleTarget=key
                    tab=2
                }
            }
            if !scoreFirst {scoreCard}
            DayFeed(lines:demo ? FeedBuilder.sample:feedLines.filter { $0.subject == nil || $0.subject?.period == quarter },demo:demo,tab:$tab,checks:$checks,done:$done)
        }
    }

    @ViewBuilder private var scoreCard:some View {
            if homeScore && !data.isEmpty {
                let score=self.score
                Button {tab=1} label:{
                    HStack(spacing:16) {
                        VStack(alignment:.leading,spacing:3){
                            Text("Средний балл").font(.subheadline)
                            Text(score.weighted).font(.system(size:34,weight:.bold,design:.rounded)).foregroundStyle(palette.accent).orbitDigits(score.weighted)
                        }
                        Spacer()
                        VStack(alignment:.trailing,spacing:4){
                            Text("\(quarter) четверть").font(.subheadline.bold())
                            Text("Работ · \(score.count)").font(.footnote).foregroundStyle(.secondary)
                        }
                        Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    }.orbitHighlight()
                }.buttonStyle(OrbitPress())
            }
    }

    private func row(_ subject:Subject) -> some View {
        NavigationLink {
            SubjectScreen(subject:subject,demo:demo)
        } label: {
            VStack(alignment:.leading,spacing:11) {
                HStack {
                    Text(subject.title).font(.headline)
                    Spacer()
                    Text(subject.score.weighted).font(.title3.bold().monospacedDigit()).foregroundStyle(palette.accent).orbitDigits(subject.score.weighted)
                    Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
                HStack(spacing:6) {
                    ForEach(Array(subject.grades.prefix(5).indices),id:\.self) { idx in Badge(n:subject.grades[idx].value) }
                    if subject.grades.count>5 { Text("+\(subject.grades.count-5)").font(.caption).foregroundStyle(.secondary) }
                }
            }.panel()
        }.buttonStyle(OrbitPress())
    }

    private var missingTitles:[String] {
        guard !demo,showMissing || !search.isEmpty else {return []}
        let names=pages.flatMap { $0.rows.map { SchoolRules.name($0.title) } } + records.map(\.title)
        let known=Set(data.map { $0.title.lowercased() })
        return Set(names).filter { !known.contains($0.lowercased()) &&
            (search.isEmpty || $0.localizedCaseInsensitiveContains(search)) }.sorted()
    }

    private var gradeList: some View {
        let missingTitles=self.missingTitles
        let list=data.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }.sorted { a,b in
            if gradeOrder != 0, a.score.ratio != b.score.ratio {
                return gradeOrder==1 ? a.score.ratio < b.score.ratio : a.score.ratio > b.score.ratio
            }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        return Group {
            periods
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Найти предмет",text:$search)
                if !search.isEmpty { Button("Сбросить"){search=""}.font(.caption) }
                Menu {
                    Picker("Сортировка",selection:$gradeOrder) {
                        Text("По алфавиту").tag(0)
                        Text("Сначала низкий балл").tag(1)
                        Text("Сначала высокий балл").tag(2)
                    }
                    Toggle("Предметы без оценок",isOn:$showMissing)
                } label:{Image(systemName:"arrow.up.arrow.down").frame(width:44,height:36)}
                .accessibilityLabel("Порядок предметов")
            }.padding(.horizontal,15).padding(.vertical,5).orbitControlSurface()
            if !data.isEmpty && search.isEmpty {
                let score=self.score
                VStack(alignment:.leading,spacing:6){
                    Text(SchoolRules.captions[quarter-1]).font(.subheadline.bold())
                    HStack {
                        Text(score.weighted).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(palette.accent).orbitDigits(score.weighted)
                        Spacer()
                        VStack(alignment:.trailing,spacing:4) {
                            Text("Средний балл").font(.subheadline.bold())
                            Text("Предметов \(data.count) · работ \(score.count)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.orbitHighlight()
            }
            ForEach(list) { row($0).orbitScroll() }
            if !missingTitles.isEmpty {
                Heading("Пока без оценок")
                Text("За выбранную четверть нет работ.").font(.caption).foregroundStyle(.secondary)
                ForEach(missingTitles,id:\.self) { name in
                    HStack { Text(name); Spacer(); Text("—").foregroundStyle(.secondary) }.panel()
                }
            }
            if list.isEmpty && missingTitles.isEmpty { empty(search.isEmpty ? "Нет данных за четверть" : "Ничего не найдено",icon:"magnifyingglass") }
        }
    }

    private func empty(_ text:String,icon:String) -> some View {
        VStack(alignment:.leading,spacing:14) {
            Image(systemName:icon).font(.title).foregroundStyle(palette.detail)
            Text(text).font(.headline)
            Button("Обновить дневник",action:launchSync)
        }.panel()
    }

    private var taskList: some View {
        Group {
            ProgressView(value:Double(Example.tasks.count-taskCount),total:Double(Example.tasks.count)) {
                Text("Выполнено \(Example.tasks.count-taskCount) из \(Example.tasks.count)").font(.headline)
            }.panel()
            ForEach(Example.tasks) { item in
                let bit=1 << item.id
                let done=(checks & bit) != 0
                Button {
                    withAnimation(fx.change){ checks ^= bit }
                } label: {
                    HStack(alignment:.top,spacing:14) {
                        CompletionMark(done:done).font(.title2)
                        VStack(alignment:.leading,spacing:6) {
                            Text(item.title).bold()
                            Text(item.body).strikethrough(done).foregroundStyle(.secondary)
                            Text(Date.now.addingTimeInterval(Double(item.days)*86400),format:.dateTime.day().month(.wide)).font(.caption.bold()).foregroundStyle(palette.detail)
                        }
                    }.panel()
                }.buttonStyle(OrbitPress()).orbitScroll().accessibilityValue(done ? "Готово":"Не выполнено")
            }
        }
    }

    private var totals: some View {
        let rows=Example.subjects.indices.map { i in
            SchoolRow(title:Example.subjects[i],value:String(Example.finalMarks[i]),status:"official",annualColumn:true)
        }
        return LiveResults(pages:[SchoolPage(kind:"results",key:"1",rows:rows)],subjects:data,quarter:$quarter)
    }

    private func erase(){
        removing=true
        attachments.failures=[]
        lastFilePass=0
        checksLog=Data()
        OrbitLog.shared.clear()
        APIMaterials.clear()
        fileIssue=nil
        loginRequired=false
        fileQueue=[]
        DiaryTab.discard()
        runID=nil
        issue=nil
        readingCache=false
        refreshID=UUID()
        cacheTask?.cancel()
        cacheTask=nil
        Task { @MainActor in
            autoOpen=true
            await WKWebsiteDataStore.default().removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast)
            do {
                AttachmentCache.clear()
                try Vault.clear()
                RefreshWindow.reset()
                needsReload=false
                records=[]; pages=[]; taskDays=[]; feedLines=[]; report=nil
                done="";checks=0;connected=false;demo=true
                quarter=2;search="";tab=0;warning=""
            }catch{warning="Не удалось очистить записи. Повтори попытку."}
            removing=false
        }
    }
    private func remainingDates(_ r:SyncReport) -> [String] {
        let missed=r.uncheckedDates
        guard let time=r.updated else {return missed}
        let recovered=Set(pages.filter { $0.kind=="tasks" && ($0.updated ?? .distantPast)>time }.map { $0.key })
        return missed.filter { !recovered.contains($0) }
    }
    private var connection: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        Form {AppearanceSettings()}.scrollContentBackground(.hidden)
                            .background(OrbitBackdrop().ignoresSafeArea()).navigationTitle("Оформление")
                    } label:{Label("Оформление и управление",systemImage:"paintpalette")}
                    Picker("При запуске",selection:$startTab) {
                        Text("Главная").tag(0)
                        Text("Оценки").tag(1)
                        Text("Расписание").tag(2)
                        Text("Задания").tag(3)
                        Text("Итоги").tag(4)
                    }
                }
                Section("Дневник на iPhone"){
                    Toggle("Обновлять при открытии",isOn:$autoOpen).disabled(!connected)
                        .onChange(of:autoOpen) { _,enabled in
                            if !enabled && runID != nil {runID=nil;refresh()}
                        }
                    if autoOpen && connected {
                        Text("Раз в 20 минут. Для ручной проверки потяни экран вниз.").font(.footnote).foregroundStyle(.secondary)
                    }
                    
                    if runID != nil {
                        Button("Остановить обновление"){OrbitLog.shared.add(.cancelled);runID=nil;refresh()}
                    } else if connected {
                        if loginRequired {
                            Button("Войти и продолжить"){openLogin=true;settings=false}
                        }
                        if scripts {
                            Button("Обновить с открытым сайтом"){openManual=true;settings=false}
                        } else {
                            Button("Обновить через API"){settings=false;launchSync()}
                        }
                        LabeledContent("Расписание на iPhone",value:"\(WeeklyPlan(plans).count) из 5 дней")
                        Button("Загрузить расписание заново"){openPlan=true;settings=false}
                        Text("Расписание сохраняется автоматически при первом обновлении. Вручную загружай его только при изменениях.").font(.caption)
                    }
                }
                SyncOptions(syncing:runID != nil)
                Section {
                    Button {reportOpen=true} label:{
                        Label("Отчёт",systemImage:"doc.text.magnifyingglass")
                    }
                } footer: {
                    Text("Последнее обновление, история подключений, события API и ошибки приложения.")
                }
                Section("Вложения") {
                    Toggle("Скачивать автоматически",isOn:$autoFiles)
                        .onChange(of:autoFiles) { _,on in
                            if on {queueFiles(taskDays,force:true)}
                            else {fileQueue=[];attachments.failures=[]}
                        }
                    fileStatus
                    LabeledContent("На iPhone",value:String(attachments.counts.values.reduce(0,+)))
                    Text(!scripts ? "Вложения до \(AttachmentCache.apiLimitMB) МБ скачиваются по прямым ссылкам API. Поиск на сайте выключен." : "В открытом приложении проверяем задания с признаками вложений. До \(AttachmentCache.apiLimitMB) МБ через API и до \(AttachmentCache.siteLimitMB) МБ через сайт. Открывай через скрепку в расписании или заданиях.").font(.footnote).foregroundStyle(.secondary)
                    Text("Скачанные файлы хранятся на iPhone до 7 дней. Очистка копий не удаляет задания.").font(.footnote)
                    Button("Удалить локальные копии файлов",role:.destructive){fileQueue=[];attachments.failures=[];lastFilePass=Date().timeIntervalSince1970;AttachmentCache.clear()}
                }
                Section("Об Орбите") {
                    LabeledContent("Версия",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—")
                    LabeledContent("Сборка",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—")
                }
                Section("Конфиденциальность"){
                    Text("В режиме API приложение запоминает на iPhone отпечаток первого подтверждённого профиля. Перед сменой ученика очисти дневник и сеанс входа. В режиме «Только WebKit» профиль проверяй самостоятельно.").font(.footnote)
                    Button("Очистить дневник и сеанс входа",role:.destructive){deletion=true}.disabled(runID != nil)
                    if removing {ProgressView()}
                    if !warning.isEmpty {Text(warning).foregroundStyle(Color.orbitWarning)}
                }
            }.scrollContentBackground(.hidden).background(OrbitBackdrop().ignoresSafeArea()).tint(palette.accent).disabled(removing).navigationTitle("Настройки").navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented:$reportOpen) {
                    DiagnosticScreen(last:report,pending:report.map(remainingDates) ?? [])
                }
                .toolbar {ToolbarItem(placement:.topBarTrailing){Button("Готово"){settings=false}.disabled(removing)}}
                .confirmationDialog("Удалить данные приложения и встроенного браузера? Записи в школе сохранятся.",isPresented:$deletion) {
                    Button("Удалить с iPhone",role:.destructive,action:erase)
                }
        }.interactiveDismissDisabled(removing)
    }
}

private struct LessonSummary:View {
    @Environment(\.orbitPalette) private var palette
    let plans:[SchoolPage]
    let days:[HomeworkDay]
    let done:String
    let open:(String)->Void
    var body:some View {
        TimelineView(.periodic(from:.now,by:30)){ tick in
            let plan=WeeklyPlan(plans,now:tick.date)
            if let next=plan.upcoming(at:tick.date),let start=next.lesson.start,let end=next.lesson.end {
                let key=next.key
                let today=SchoolTime.key(tick.date)==key
                let time=SchoolTime.time(start)+"–"+SchoolTime.time(end)
                let dateLabel=today ? "Сегодня" : SchoolTime.date(key,format:"d MMMM, EEEE")
                let caption=plan.usesTemplate(for:key) ? dateLabel+" · по расписанию" : (next.active ? "Сейчас" : (today ? "Дальше" : dateLabel))
                Button {open(key)} label:{
                    HStack(spacing:12) {
                        VStack(alignment:.leading,spacing:6) {
                            Text(caption).font(.subheadline.bold()).foregroundStyle(palette.accent)
                            Text(next.lesson.title).font(.title3.bold())
                            Text(time+(next.lesson.room.map{" · каб. "+$0} ?? "")).font(.subheadline.monospacedDigit())
                            if let day=days.first(where:{$0.page.key==key}) {
                                let completed=Set(done.split(separator:",").map(String.init))
                                let count=day.tokens.filter{completed.contains($0)}.count
                                let total=day.tokens.count
                                Label(total==0 ? "На этот день ДЗ нет" : "ДЗ на день · готово \(count) из \(total)",
                                      systemImage:count==total ? "checkmark.circle.fill":"checklist")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength:4)
                        Image(systemName:"chevron.right").foregroundStyle(.secondary)
                    }.orbitHighlight()
                }.buttonStyle(OrbitPress()).accessibilityHint("Перейти к этому дню в расписании")
            }
        }
    }
}

private struct DiagnosticFile:Transferable {
    let text:String
    let name:String
    static var transferRepresentation:some TransferRepresentation {
        DataRepresentation(exportedContentType:.plainText) { file in
            Data(file.text.utf8)
        }.suggestedFileName { $0.name }
    }
}

private struct DiagnosticScreen:View {
    let last:SyncReport?
    let pending:[String]
    @AppStorage(AccessEvent.key) private var checksLog=Data()
    @State private var log=""
    private var summary:DiaryReport {
        DiaryReport(last:last,pending:pending,history:AccessEvent.recent(checksLog))
    }
    @State private var exporting=false
    @State private var exportFailed=false
    @State private var confirmClear=false
    private var file:DiagnosticFile {
        DiagnosticFile(text:summary.export(log:log),name:"Orbit-report.txt")
    }
    private func refresh(){log=OrbitLog.shared.report()}
    var body:some View {
        List {
            Section {
                Button {exporting=true} label: {
                    Label("Сохранить отчёт в Файлы",systemImage:"folder")
                }.disabled(log.isEmpty)
                ShareLink(item:file,preview:SharePreview(Text(file.name))) {
                    Label("Поделиться отчётом",systemImage:"square.and.arrow.up")
                }.disabled(log.isEmpty)
                Button(action:refresh) {Label("Обновить отчёт",systemImage:"arrow.clockwise")}
            } footer: {
                Text("Отчёт объединяет сводку, 12 последних подключений и журнал с кодами ошибок. За 7 дней храним до 300 событий и отдельно до 4 проверок с запросом входа, отказом в доступе или переходом в ЕСИА. Нет паролей, cookies, адресов страниц и содержимого дневника. Отправка только по твоему выбору.")
            }
            Section("Последнее обновление") {
                if last==nil {Text("Обновлений пока нет").foregroundStyle(.secondary)}
                let fields=summary.fields
                ForEach(fields.indices,id:\.self) { i in
                    LabeledContent(fields[i].title,value:fields[i].value)
                }
            }
            Section("История подключений") {
                if summary.history.isEmpty {Text("Проверок пока нет").foregroundStyle(.secondary)}
                ForEach(summary.history.prefix(12)) { event in
                    VStack(alignment:.leading,spacing:4) {
                        Text(event.time.formatted(date:.abbreviated,time:.standard)).font(.caption).foregroundStyle(.secondary)
                        Text(event.issue?.label ?? "Дневник доступен").font(.subheadline)
                    }
                }
            }
            Section {
                DisclosureGroup("Журнал приложения и API") {
                    Text(verbatim:log).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                }
                Button("Очистить историю и журнал",role:.destructive){confirmClear=true}
            }
        }
        .navigationTitle("Отчёт")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform:refresh)
        .fileExporter(isPresented:$exporting,item:file,contentTypes:[.plainText],defaultFilename:file.name) { result in
            if case .failure = result {exportFailed=true}
        }
        .alert("Не удалось сохранить отчёт",isPresented:$exportFailed) {
            Button("Закрыть",role:.cancel){}
        } message: {Text("Попробуй другую папку или нажми «Поделиться отчётом».")}
        .confirmationDialog("Очистить историю подключений и журнал? Сводка обновления и данные дневника сохранятся.",isPresented:$confirmClear,titleVisibility:.visible) {
            Button("Удалить",role:.destructive) {
                checksLog=Data()
                OrbitLog.shared.clear()
                refresh()
            }
        }
    }
}

private struct SyncOptions:View {
    let syncing:Bool
    @AppStorage(OrbitLog.scriptKey) private var scripts=false
    @AppStorage(OrbitLog.apiKey) private var api=true
    @AppStorage(OrbitLog.fastKey) private var fast=true
    var body:some View {
        Section {
            Group {
                Toggle("Использовать скрипт",isOn:$scripts)
                if scripts {
                    Toggle("Сначала API",isOn:$api)
                    if api {Toggle("Быстрое обновление",isOn:$fast)}
                } else {
                    Label("Только API",systemImage:"checkmark.circle").foregroundStyle(.secondary)
                }
            }.disabled(syncing)
        } header: { Text("Синхронизация") } footer: {
            if !scripts {
                Text("Первый импорт, оценки, итоги, ДЗ и расписание загружаются через API. При неполном ответе сохраняются прежние записи. Вход остаётся в Госуслугах.")
            } else if !api {
                Text("Только WebKit. Дневник читается со страниц сайта.")
            } else if fast {
                Text("После первого импорта обычное обновление использует только API. Для сверки выбери «Обновить с открытым сайтом» в настройках. Вход и файлы остаются в WebKit.")
            } else {
                Text("После запроса API недостающие данные автоматически проверяются на страницах сайта.")
            }
        }
    }
}
