import SwiftUI
import WebKit

// Keep the confirmed school tab, with no reader bridge or navigation
// while detached. Never park an ESIA page or persist session secrets.
@MainActor
private final class ParkedNavigation: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(.cancel)
    }
}

@MainActor
enum DiaryTab {
    private static let idleDelegate=ParkedNavigation()
    private static var parked: WKWebView?
    private(set) static var generation = UUID()

    static func take() -> WKWebView {
        generation = UUID()
        if let tab = parked {
            parked = nil
            tab.stopLoading()
            return tab
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        return WKWebView(frame:.zero,configuration:config)
    }

    static func park(_ tab: WKWebView, generation owner: UUID) {
        guard owner == generation, PortalPolicy.school(tab.url) else {return}
        tab.navigationDelegate=idleDelegate
        tab.isUserInteractionEnabled=false
        tab.accessibilityElementsHidden=true
        parked = tab
    }

    static func discard() {
        generation = UUID()
        parked?.stopLoading()
        parked = nil
    }
}

@MainActor
final class SchoolBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    private let channel=Int.random(in:10000...99999)
    private var apiOnly=false
    private var useAPI=false
    private var fastAPI=false
    private var profileAccepted=false
    private var sources=SyncSources()
    private var lastPhase:DiagnosticKind?
    private var lastLocation:DiagnosticKind?
    func trace(_ event:DiagnosticKind,_ code:Int?=nil) {
        OrbitLog.shared.add(event,code,channel:channel)
    }
    var fileSession:AttachmentSession?
    @Published var host="www.gosuslugi.ru"
    @Published var hint="Открываю дневник…"
    @Published var ready=false
    @Published var busy=false
    @Published var completed=false
    @Published var failed=false
    @Published var didSave=false
    @Published private(set) var revision=0
    private(set) var issue:ReaderIssue?
    private var quiet=false
    @Published private(set) var missing: [String] = []
    private var onlyDates: [String] = []
    private var weekOnly=false
    private var nextOnly=false
    private var planOnly=false
    weak var web: WKWebView?
    private var automatic=false
    private var resumeLogin=false
    private var retrying=false
    private var retried=false
    private var checkingSession=false
    private var apiDenied=false
    private var recovery:Task<Void,Never>?
    private var formCheck:Task<Void,Never>?
    private var resumePending=false
    private var waitingForUser=false
    private var checkingReturn=false
    private var courses:[String]?
    var fileArmed=false
    var autoFile:Bool {quiet && fileSession != nil}
    private var itinerary=""
    private var deadline=Date.distantPast
    private var timeout:Task<Void,Never>?
    private var watcher:Task<Void,Never>?
    private var warmStart:Task<Void,Never>?
    private var hasLoaded=false
    private var tabGeneration=UUID()
    private var redirectWait=PortalTransition()
    var waitingOnPortal:Bool {redirectWait.pending}
    @Published private(set) var offersLogin=false
    private(set) var continuingLogin=false

    func continueLogin() -> Bool {
        guard live,quiet,offersLogin,!failed,!completed,let web,
              redirectWait.canContinue(at:ProcessInfo.processInfo.systemUptime,url:web.url,
                                       loading:web.isLoading,attachment:fileSession != nil) else {return false}
        continuingLogin=true
        offersLogin=false
        resumePending=true
        automatic=false
        host=web.url?.host ?? ""
        web.isUserInteractionEnabled=true
        web.accessibilityElementsHidden=false
        web.scrollView.scrollsToTop=true
        trace(.loginContinued)
        return true
    }
    private var parked=false
    private var live=true
    private var feedCount=0
    private lazy var source: String? = {
        guard let core=Bundle.main.url(forResource:"core",withExtension:"js"),
              let sync=Bundle.main.url(forResource:"sync",withExtension:"js"),
              let a=try? String(contentsOf:core,encoding:.utf8),
              let b=try? String(contentsOf:sync,encoding:.utf8) else {return nil}
        return """
        (() => {
          if (!['https://www.gosuslugi.ru','https://gosuslugi.ru'].includes(location.origin) ||
              !location.pathname.startsWith('/school/')) return 'outside';
          if (document.querySelector('input[type=password],input[autocomplete=one-time-code],input[autocomplete=current-password],form[action*="login"]')) return 'form';
          \(a)
          ;
          \(b)
          ;
          return true;
        })()
        """
    }()

    func attach(_ view:WKWebView, automatic:Bool, quiet:Bool, weekOnly:Bool, planOnly:Bool, nextOnly:Bool, resumeLogin:Bool) {
        trace(fileSession != nil ? .fileTab : (quiet ? .quietTab : .visibleTab))
        trace(view.url == nil ? .freshTab : .reusedTab)
        self.resumeLogin=resumeLogin
        self.resumePending=resumeLogin
        self.nextOnly=nextOnly
        self.weekOnly=weekOnly
        self.planOnly=planOnly
        self.quiet=quiet
        tabGeneration=DiaryTab.generation
        web=view
        self.automatic=automatic
        view.navigationDelegate=self
        if (quiet || automatic) && !resumeLogin, fileSession==nil, PortalPolicy.school(view.url) {
            resumeTab(view)
        } else {
            view.load(URLRequest(url:PortalPolicy.feed))
        }
        watcher=Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds:500_000_000)
                guard !Task.isCancelled, let self, self.live else {return}
                self.checkLocation()
            }
        }
    }

    private func returnToFeed(_ view:WKWebView,checkOnly:Bool=false) async -> Bool {
        let script=checkOnly ? "globalThis.OrbitSync?.canResume?.() === true" : "globalThis.OrbitSync?.returnToFeed() === true"
        return await withCheckedContinuation { continuation in
            view.evaluateJavaScript(script,in:nil,in:.defaultClient) { result in
                if case .success(let value)=result {
                    continuation.resume(returning:value as? Bool == true)
                } else {continuation.resume(returning:false)}
            }
        }
    }

    private var quickRead:Bool {
        let prefs=UserDefaults.standard
        return quiet && !weekOnly && !planOnly && fileSession==nil &&
            prefs.bool(forKey:OrbitLog.apiKey) && prefs.bool(forKey:OrbitLog.fastKey) &&
            (try? Vault.report()) != nil
    }

    private func resumeTab(_ view:WKWebView) {
        // Wait for attachment to the window. A normal page load remains the
        // fallback for an expired, discarded or unrecognised web document.
        warmStart=Task { @MainActor [weak self,weak view] in
            try? await Task.sleep(nanoseconds:180_000_000)
            guard !Task.isCancelled,let self,let view,self.live,!self.hasLoaded else {return}
            if !UserDefaults.standard.bool(forKey:OrbitLog.scriptKey) || self.quickRead {
                // A verified, parked school page already has the correct origin.
                // Navigating to the feed first can trigger an unnecessary sign-in.
                if !view.isLoading,PortalPolicy.school(view.url) {
                    self.hasLoaded=true
                    self.showDiary()
                } else {view.load(URLRequest(url:PortalPolicy.feed))}
                return
            }
            if view.url?.path == PortalPolicy.feed.path, !view.isLoading,
               UserDefaults.standard.bool(forKey:OrbitLog.apiKey),
               await self.returnToFeed(view,checkOnly:true), !Task.isCancelled, self.live, !self.hasLoaded, !view.isLoading,
               PortalPolicy.school(view.url) {
                self.hasLoaded=true
                self.showDiary()
                return
            }
            guard !Task.isCancelled,self.live,!self.hasLoaded else {return}
            if await self.returnToFeed(view) {
                for _ in 0..<18 {
                    try? await Task.sleep(nanoseconds:180_000_000)
                    guard !Task.isCancelled,self.live,!self.hasLoaded,!self.busy,!self.failed,
                          !self.retrying,!self.waitingOnPortal else {return}
                    guard PortalPolicy.school(view.url), !view.isLoading else {continue}
                    if view.url?.path == PortalPolicy.feed.path {
                        self.hasLoaded=true
                        self.showDiary()
                        return
                    }
                }
            }
            guard !Task.isCancelled,self.live,!self.hasLoaded,!self.busy,!self.failed,
                  !self.retrying,!self.waitingOnPortal,!view.isLoading else {return}
            view.load(URLRequest(url:PortalPolicy.feed))
        }
    }

    private func checkLocation() {
        guard live, let web, let u=web.url, PortalPolicy.allowed(u) else {return}
        if let location=DiagnosticKind.location(u),location != lastLocation {
            trace(location)
            lastLocation=location
        }
        let currentHost=u.host?.lowercased() ?? ""
        if currentHost != host {host=currentHost}
        guard !failed, !completed, !retrying else {return}
        if !PortalPolicy.school(u) {
            if quiet && !continuingLogin {
                pauseForPortal()
            } else {
                if busy || automatic {waitForSignIn()}
                if ready {ready=false}
            }
            return
        }
        if waitingForUser, !web.isLoading, !checkingReturn {
            if apiOnly {
                // In API-only mode, let the user resume after signing in.
                waitingForUser=false
                resumePending=false
                hasLoaded=true
                ready=true
                hint="После входа в дневник нажми «Загрузить»."
                return
            }
            // Some portal versions return from the profile picker without a
            // navigation callback. Only detect that the diary navigation is back.
            checkingReturn=true
            let check="""
            (() => {
              if(!['https://www.gosuslugi.ru','https://gosuslugi.ru'].includes(location.origin) ||
                 !location.pathname.startsWith('/school/') ||
                 document.querySelector('input[type=password],input[autocomplete=one-time-code],input[autocomplete=current-password],form[action*="login"]'))return false;
              const labels=new Set(Array.from(document.querySelectorAll('h1,h2,h3,[role=heading],[role=dialog] *,nav *,[role=tab],footer *,a,button,[role=button],[role=navigation] *'))
                .filter(el=>el.getClientRects().length).map(el=>(el.innerText||el.textContent||'').trim()));
              return ['Оценки','Задания','Расписание'].every(t=>labels.has(t)) &&
                     ![...labels].some(t=>/^(войти через госуслуги|выберите профиль|выберите ученика|подтвердите вход|подтвердите, что вы не робот|отключите vpn)[.!]?$/i.test(t));
            })()
            """
            web.evaluateJavaScript(check,in:nil,in:.defaultClient) { [weak self] result in
                guard let self else {return}
                self.checkingReturn=false
                guard self.live,self.waitingForUser,case .success(let value)=result,value as? Bool == true,
                      PortalPolicy.school(self.web?.url) else {return}
                self.waitingForUser=false
                self.hasLoaded=true
                self.showDiary()
            }
            return
        }
        if !ready && hasLoaded && !web.isLoading && !waitingForUser {showDiary()}
    }

    // Only the website handles the sign-in flow. Let short redirects
    // complete, never run the diary reader outside /school/.
    private func pauseForPortal(){
        guard quiet,live,!failed,!completed,!retrying else {return}
        ready=false
        if busy {
            busy=false
            timeout?.cancel()
            itinerary=""
            deadline = .distantPast
        }
        automatic=true
        let loading=web?.isLoading != false || !hasLoaded
        let now=ProcessInfo.processInfo.systemUptime
        let waiting=redirectWait.shouldWait(at:now,loading:loading)
        let offer=redirectWait.canContinue(at:now,url:web?.url,loading:loading,attachment:fileSession != nil)
        if offersLogin != offer {
            offersLogin=offer
            if offer {trace(.loginOffered)}
        }
        if !waiting && !offer {
            let reason=ReaderIssue.redirectEnded(loading:loading)
            interrupt(reason)
        }
    }

    private func waitForSignIn(){
        if busy || automatic {trace(.waiting)}
        timeout?.cancel()
        resumePending=resumePending || resumeLogin || automatic || busy
        busy=false
        ready=false
        automatic=false
        itinerary=""
        hint="Подтверди вход на сайте Госуслуг."
    }

    private func interrupt(_ reason:ReaderIssue) {
        guard live,!completed,!failed,!retrying else {return}
        trace(.problem(reason))
        issue=reason
        if reason.requiresInteraction && !quiet {
            waitForSignIn()
            waitingForUser=true
            hasLoaded=false
            hint=reason.label+". После подтверждения вернись в дневник."
            return
        }
        stop(reason.label+". Сохранённые данные доступны.")
    }

    // Only retry a read of the official feed. Never reload an ESIA page,
    // a form submission, a file transfer or an interrupted login challenge.
    private func checkSessionAfterDenial() {
        // Only a quiet read can restart. Keep the same persistent WebKit
        // store and never replay a request to the sign-in service.
        guard fastAPI,canRetry,!checkingSession,!retrying,let web,
              !web.isLoading,PortalPolicy.school(web.url) else {
            if checkingSession {trace(.apiSessionDenied)}
            interrupt(.portal)
            return
        }
        checkingSession=true
        trace(.apiSessionCheck)
        retryRead()
    }

    private func retryRead() {
        trace(.retryRead)
        retried=true
        retrying=true
        timeout?.cancel()
        warmStart?.cancel()
        busy=false
        ready=false
        itinerary=""
        automatic=true
        hasLoaded=false
        hint="Восстанавливаю соединение…"
        web?.stopLoading()
        recovery=Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds:1_800_000_000)
            guard !Task.isCancelled,let self,self.live,self.retrying,!self.failed else {return}
            self.retrying=false
            guard let web=self.web, web.url==nil || PortalPolicy.school(web.url) else {
                self.interrupt(.portal)
                return
            }
            if self.checkingSession && (web.isLoading || !PortalPolicy.school(web.url)) {
                self.interrupt(.portal)
                return
            }
            web.load(URLRequest(url:PortalPolicy.feed,cachePolicy:.reloadIgnoringLocalCacheData))
        }
    }
    private func showDiary(){
        guard live,!completed,!retrying,PortalPolicy.school(web?.url) else {return}
        if continuingLogin && redirectWait.pending {trace(.loginReturned)}
        offersLogin=false
        redirectWait.returned()
        waitingForUser=false
        ready=true
        if busy { inject();return }
        if resumePending {
            resumePending=false
            automatic=false
            start()
            return
        }
        if automatic { automatic=false;start();return }
        hint="Когда появится твоя лента, нажми «Загрузить»."
    }

    func confirmDiary() -> Bool {
        guard !quiet,ready,!busy,web?.isLoading==false,PortalPolicy.school(web?.url) else {return false}
        return true
    }

    func releaseTab(_ view:WKWebView) {
        guard !parked, web === view else {return}
        parked=true
        close()
        // Never keep an open authorization screen or a failed sign-in.
        guard fileSession == nil, completed, didSave, (issue == nil || issue == .calendar), !failed else {return}
        trace(.parked)
        DiaryTab.park(view,generation:tabGeneration)
    }
    func readWeek(retry: Bool = false){
        guard live,!busy,PortalPolicy.school(web?.url) else {
            hint="Открой дневник в своей учётной записи."
            return
        }
        onlyDates = retry && !planOnly ? missing : []
        weekOnly = !planOnly
        automatic=false
        issue=nil
        ready=true
        start()
    }
    func start(){
        guard live,ready,!busy,PortalPolicy.school(web?.url) else {return}
        // Quiet runs reserve their slot before mounting the web view.
        // An explicitly opened full check also starts a fresh interval.
        issue=nil
        if !quiet && !weekOnly && !planOnly {
            _ = RefreshWindow.begin(automatic:false)
        }
        completed=false
        failed=false
        profileAccepted=false
        apiDenied=false
        apiOnly = !UserDefaults.standard.bool(forKey:OrbitLog.scriptKey)
        if apiOnly && fileSession != nil {stop("Поиск файлов на сайте выключен.");return}
        fastAPI=apiOnly
        sources=SyncSources()
        useAPI = apiOnly || (!planOnly && fileSession == nil && UserDefaults.standard.bool(forKey:OrbitLog.apiKey))
        if !useAPI && !weekOnly && !planOnly && fileSession == nil {trace(.apiDisabled)}
        trace(.start)
        if apiOnly {trace(.apiOnly)}
        if !planOnly && !weekOnly {APIMaterials.clear()}
        lastPhase=nil
        feedCount=0
        busy=true
        hint=apiOnly ? "Обновляю через API" : planOnly ? "Сохраняю школьную неделю" : (weekOnly ? "Открываю задания":"Читаю ленту")
        itinerary=""
        deadline=Date().addingTimeInterval(310)
        timeout?.cancel()
        timeout=Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds:310_000_000_000)
            if !Task.isCancelled {self?.trace(.timeout,310);self?.stop("Обновление заняло слишком много времени. Сохранилась доступная часть.")}
        }
        #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
        // Exercise the reload path without invalidating the user's session.
        if OrbitLog.diagnosticRun,apiOnly,quiet,!retried,
           ProcessInfo.processInfo.arguments.contains("--orbit-test-session-reload") {
            trace(.apiSessionTest)
            checkSessionAfterDenial()
            return
        }
        #endif
        inject()
    }
    private func inject(confirmForm:Bool=false){
        formCheck?.cancel()
        guard live,busy,PortalPolicy.school(web?.url),let web else {return}
        guard let source else {stop("Не хватает файлов чтения. Проверь сборку проекта.");return}
        web.evaluateJavaScript(source,in:nil,in:.defaultClient) { [weak self] result in
            guard let self, self.busy,self.live,PortalPolicy.school(self.web?.url) else {return}
            switch result {
            case .success(let value):
                guard (value as? Bool) != true, self.web?.isLoading != true else {return}
                guard value as? String == "form" else {self.interrupt(.portal);return}
                self.trace(confirmForm ? .confirmedForm : .form)
                if confirmForm {self.interrupt(.login);return}
                // The school page can briefly show the sign-in form while restoring a session.
                // Wait without reading the form or clicking anything.
                self.formCheck=Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds:1_800_000_000)
                    guard !Task.isCancelled,let self,self.live,self.busy,self.web?.isLoading==false else {return}
                    self.inject(confirmForm:true)
                }
            case .failure(let error):
                self.trace(.scriptError,(error as NSError).code)
                if self.web?.isLoading != true { self.stop("Не удалось прочитать страницу. Открой ленту заново.") }
            }
        }
    }
    func stop(_ message:String){
        trace(.stopped)
        timeout?.cancel()
        busy=false
        automatic=false
        itinerary=""
        deadline = .distantPast
        hint=message
        failed=true
        ready=false
        if PortalPolicy.school(web?.url) {
            web?.evaluateJavaScript("globalThis.OrbitSync?.stop(); true",in:nil,in:.defaultClient,completionHandler:nil)
        }
    }
    func reload(){
        guard !busy else {return}
        completed=false
        failed=false
        waitingForUser=false
        resumePending=resumeLogin
        hasLoaded=false
        ready=false
        hint="Открываю дневник…"
        web?.load(URLRequest(url:PortalPolicy.feed,cachePolicy:.reloadIgnoringLocalCacheData))
    }
    func close(){
        guard live else {return}
        trace(.closed)
        fileSession?.stopDownload()
        live=false
        busy=false
        itinerary=""
        timeout?.cancel()
        watcher?.cancel()
        recovery?.cancel()
        formCheck?.cancel()
        warmStart?.cancel()
        web?.stopLoading()
        web?.navigationDelegate=nil
        web?.configuration.userContentController.removeScriptMessageHandler(forName:"orbit",contentWorld:.defaultClient)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if fileSession != nil, !busy, (!autoFile || fileArmed), PortalPolicy.school(webView.url),
           navigationAction.sourceFrame.isMainFrame, navigationAction.request.httpMethod=="GET",
           PortalPolicy.school(navigationAction.sourceFrame.request.url),
           let url=navigationAction.request.url, AttachmentSession.allowed(url),
           ((autoFile && fileArmed && navigationAction.request.httpMethod=="GET") || navigationAction.shouldPerformDownload || url.scheme=="blob" ||
            navigationAction.targetFrame==nil || AttachmentSession.supports(url.pathExtension) ||
            (!PortalPolicy.allowed(url) && navigationAction.navigationType == .linkActivated)) {
            decisionHandler(.download)
            return
        }
        if autoFile && completed {
            decisionHandler(.cancel)
            return
        }
        if navigationAction.targetFrame?.isMainFrame==false {
            decisionHandler(navigationAction.request.url?.scheme=="https" ? .allow:.cancel)
            return
        }
        let url=navigationAction.request.url
        if url?.absoluteString=="about:blank" {
            decisionHandler(.cancel)
            return
        }
        guard PortalPolicy.allowed(url) else {
            decisionHandler(.cancel)
            if fileSession != nil {hint="Источник файла не поддерживается: " + (url?.host ?? "нет адреса")}
            else {stop("Переход остановлен. Для файлов нажми скрепку у урока или задания.")}
            return
        }
        if navigationAction.targetFrame==nil {
            decisionHandler(.cancel)
            hint="Отдельное окно не поддерживается. Вернись в ленту."
            return
        }
        if !PortalPolicy.school(url) {
            if quiet && !continuingLogin {
                hasLoaded=false
                pauseForPortal()
                decisionHandler(failed || completed ? .cancel : .allow)
                return
            }
            if busy || automatic || resumeLogin {waitForSignIn()}
            automatic=false
            ready=false
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        let response=navigationResponse.response
        if navigationResponse.isForMainFrame, !PortalPolicy.allowed(response.url),
           !(fileSession != nil && !busy && (!autoFile || fileArmed) &&
             AttachmentSession.allowed(response.url) && AttachmentSession.isDocument(response)) {
            decisionHandler(.cancel)
            return
        }
        if navigationResponse.isForMainFrame, !completed, !fileArmed,
           let http=response as? HTTPURLResponse, PortalPolicy.allowed(http.url),
           let problem=ReaderIssue.http(http.statusCode,school:PortalPolicy.school(http.url)) {
            trace(PortalPolicy.school(http.url) ? .httpSchool : .httpPortal,http.statusCode)
            if quiet {
                decisionHandler(.cancel)
                interrupt(problem)
            } else {
                issue=problem
                // Leave the actual site message visible to the user.
                waitForSignIn()
                waitingForUser=true
                hint=problem.label+". Когда сайт станет доступен, нажми ↻."
                decisionHandler(.allow)
            }
            return
        }
        if fileSession != nil, !busy, (!autoFile || fileArmed), navigationResponse.isForMainFrame, PortalPolicy.school(webView.url),
           AttachmentSession.allowed(response.url),
           AttachmentSession.isDocument(response) {
            decisionHandler(.download)
        } else {decisionHandler(.allow)}
    }
    func webView(_ webView:WKWebView,navigationAction:WKNavigationAction,didBecome download:WKDownload) {
        if let files=fileSession, live, (!autoFile || fileArmed) {fileArmed=false;files.accept(download)} else {download.cancel { _ in }}
    }
    func webView(_ webView:WKWebView,navigationResponse:WKNavigationResponse,didBecome download:WKDownload) {
        if let files=fileSession, live, (!autoFile || fileArmed) {fileArmed=false;files.accept(download)} else {download.cancel { _ in }}
    }
    func webView(_ webView: WKWebView,didStartProvisionalNavigation navigation: WKNavigation!){
        formCheck?.cancel()
        hasLoaded=false
        ready=false
        if !busy {hint="Загрузка страницы…"}
    }
    func webView(_ webView: WKWebView,didCommit navigation: WKNavigation!){
        host=webView.url?.host ?? ""
        if let location=DiagnosticKind.location(webView.url),location != lastLocation {
            trace(location)
            lastLocation=location
        }
    }
    func webView(_ webView: WKWebView,didFinish navigation: WKNavigation!){
        guard live, PortalPolicy.allowed(webView.url) else {return}
        if retrying || (quiet && (failed || completed)) {return}
        hasLoaded=true
        if quiet && !continuingLogin && !PortalPolicy.school(webView.url) {pauseForPortal();return}
        host=webView.url?.host ?? ""
        if PortalPolicy.school(webView.url) {
            failed=false
            if !completed {
                if waitingForUser {checkLocation()} else {showDiary()}
            } else if fileSession != nil {hint="Нажми на название файла или значок скачивания."}
        } else {
            automatic=false
            ready=false
            failed=false
            hint="Проверь адрес сайта. Входом управляют Госуслуги."
        }
    }
    private var canRetry:Bool {
        ReaderIssue.canRetry(quiet:quiet,retried:retried,didSave:didSave,completed:completed,
                             attachment:fileSession != nil,redirecting:waitingOnPortal,url:web?.url)
    }
    private func networkIssue(_ error: Error){
        if !live || failed || retrying || (error as NSError).code==NSURLErrorCancelled || (error as NSError).domain=="WebKitErrorDomain" && (error as NSError).code==102 && fileSession != nil {return}
        let info=error as NSError
        trace(info.domain==NSURLErrorDomain ? .network : .webKit,info.code)
        if canRetry,ReaderIssue.transient(error as NSError) {
            retryRead()
            return
        }
        interrupt(.connection)
    }
    func webView(_ webView: WKWebView,didFail navigation: WKNavigation!,withError error: Error){ networkIssue(error) }
    func webView(_ webView: WKWebView,didFailProvisionalNavigation navigation: WKNavigation!,withError error: Error){ networkIssue(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView){
        guard live else {return}
        trace(.processLost)
        if fileSession == nil {DiaryTab.discard()}
        if canRetry,!failed,!retrying,PortalPolicy.school(webView.url) {
            retryRead()
        } else {stop("Страница закрылась. Повтори загрузку.")}
    }

    // Available only to our isolated client world. Never installed as a page-world bridge.
    func userContentController(_ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        var answer:[String:Any]=["ok":false]
        defer { replyHandler(answer,nil) }
        guard live,busy,Date()<deadline,message.name=="orbit",
              let web, message.webView === web, message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.protocol=="https",
              PortalPolicy.acceptsBridge(page:web.url,frame:message.frameInfo.request.url,
                                         host:message.frameInfo.securityOrigin.host,
                                         port:message.frameInfo.securityOrigin.port),
              let obj=message.body as? [String:Any], let command=obj["command"] as? String,
              let text=obj["payload"] as? String, text.utf8.count <= (["apiPage","snapshot","apiGrades","apiAnnual","apiPartialGrades","apiPartialAnnual"].contains(command) ? 524288 : 64000) else { return }
        // Guard the native store as well as the JS routing decision.
        if apiOnly && ["route","feed","snapshot","save","page","locateFile"].contains(command) {return}
        let data=Data(text.utf8)
        let decoder=JSONDecoder()
        do {
            if let files=fileSession {
                if command=="locateFile" || command=="report" {
                    busy=false; completed=true; timeout?.cancel(); itinerary=""
                    hint="Открой нужное задание и нажми на файл."
                    if command=="locateFile", let page=try? decoder.decode(SchoolPage.self,from:data),
                       page.valid, page.kind=="tasks",page.key==files.item.day {
                        let found=page.rows.indices.filter { page.rows[$0].title==files.item.row.title && page.rows[$0].text==files.item.row.text }
                        if found.count==1,let index=found.first {
                            answer=["ok":true,"index":index,"auto":autoFile]
                            hint="Нажми на файл. Если карточка закрыта, нажми на предмет."
                        }
                    }
                    return
                }
                guard ["resume","route","progress","refresh","login","portal","connection","vpn"].contains(command) else {return}
            }
            switch command {
            case "resume":
                answer=["ok":true,"run":true,"route":itinerary,"quiet":quiet,"weekOnly":weekOnly]
                if courses==nil {courses=(try? Vault.courseTitles()) ?? []}
                answer["courses"]=courses ?? []
                answer["resumeLogin"]=resumeLogin || !quiet
                if let files=fileSession {answer["fileDay"]=files.item.day}
                #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
                answer["inspectShape"]=OrbitLog.diagnosticRun && useAPI
                #endif
                answer["apiOnly"]=apiOnly
                answer["useAPI"]=useAPI
                answer["planOnly"]=planOnly
                answer["nextOnly"]=nextOnly
                if weekOnly && itinerary.isEmpty {answer["onlyDates"]=onlyDates}
                if itinerary.isEmpty && !weekOnly && !planOnly {
                    let days=try Vault.savedWeekdays()
                    // Initial setup and an explicitly opened diary retain the full web fallback.
                    if !apiOnly && useAPI && quickRead {
                        fastAPI=true
                        trace(.apiFast)
                    }
                    answer["fastAPI"]=fastAPI
                    sources.cachedLessons=days.count
                    answer["savedDays"]=days
                }
            case "profileCheck":
                guard useAPI,!profileAccepted,data.count<=70,let digest=try? decoder.decode(String.self,from:data) else {return}
                profileAccepted=try Vault.acceptsProfile(digest)
                answer=["ok":profileAccepted]
            case "differentProfile":
                guard useAPI else {return}
                interrupt(.differentProfile)
                answer=["ok":true]
            #if targetEnvironment(simulator) && ORBIT_SIM_DIAGNOSTICS
            case "simShape":
                guard OrbitLog.diagnosticRun,useAPI,profileAccepted,data.count<512,
                      let tags=try? decoder.decode([String].self,from:data) else {return}
                OrbitLog.shared.recordShape(tags)
                answer=["ok":true]
            #endif
            case "apiEvent":
                guard useAPI, data.count<=128,let signal=try? decoder.decode(APISignal.self,from:data),signal.valid else {return}
                if signal.event == .apiUnauthorized {apiDenied=true}
                trace(signal.event,signal.code)
                answer=["ok":true]
            case "apiAccessDenied":
                guard fastAPI,useAPI,apiDenied else {return}
                answer=["ok":true]
                checkSessionAfterDenial()
            case "apiGrades","apiPartialGrades":
                let partial=command=="apiPartialGrades"
                guard !partial || fastAPI else {return}
                guard useAPI,profileAccepted,!weekOnly,!planOnly,
                      let entries=try? decoder.decode([Incoming].self,from:data),
                      try Vault.reconcile(entries,fromAPI:true,partial:partial) else {return}
                sources.partialGrades=partial
                sources.grades = .api
                didSave=true
                answer=["ok":true]
            case "apiAnnual","apiPartialAnnual":
                let partial=command=="apiPartialAnnual"
                guard !partial || fastAPI else {return}
                guard useAPI,profileAccepted,!weekOnly,!planOnly,
                      let pages=try? decoder.decode([SchoolPage].self,from:data),
                      try Vault.saveAnnualAPI(pages) else {return}
                sources.partialAnnual=partial
                sources.annual = .api
                didSave=true
                answer=["ok":true]
            case "apiPage":
                guard useAPI,profileAccepted,let page=try? decoder.decode(SchoolPage.self,from:data),
                      ["tasks","lessons"].contains(page.kind),page.valid,
                      page.rows.isEmpty ? (fastAPI && page.kind=="tasks" && page.confirmedEmpty==true) : page.confirmedEmpty != true,
                      let day=WeeklyPlan.weekday(page.key),
                      let date=SchoolTime.apiDate(page.key) else {return}
                let cal=SchoolRules.calendar
                let today=cal.startOfDay(for:Date())
                let diff=cal.dateComponents([.day],from:today,to:date).day ?? 100
                let offset=(cal.component(.weekday,from:today)+5)%7
                if page.kind=="lessons" {
                    let earliest = fastAPI ? -offset-7 : -offset
                    guard !weekOnly,(earliest ... (4-offset)).contains(diff),SchoolRules.year(today)==SchoolRules.year(date) else {return}
                    if !planOnly,try Vault.savedWeekdays().contains(day) {return}
                } else {
                    guard !planOnly,(0 ... (11-offset)).contains(diff),page.parsedCards==true,
                          !nextOnly || diff >= 7-offset,onlyDates.isEmpty || onlyDates.contains(page.key) else {return}
                }
                if try Vault.store(page,replace:planOnly && page.kind=="lessons") {
                    if page.kind=="lessons" {courses=nil;sources.apiLessons+=1}
                    else {
                        sources.apiTasks+=1
                        APIMaterials.remember(data,page:page,host:web.url?.host)
                    }
                    didSave=true
                    answer=["ok":true]
                }
            case "refresh":
                if quiet && didSave { revision += 1 }
                answer=["ok":true]
            case "login","portal","connection","vpn":
                interrupt(ReaderIssue(rawValue:command) ?? .retry)
                answer=["ok":true]
            case "route":
                guard data.count<=8192 else {return}
                if let phase=DiagnosticKind.phase(data),phase != lastPhase {
                    trace(phase)
                    lastPhase=phase
                }
                itinerary=text=="null" ? "":text
                answer=["ok":true]
            case "progress":
                let s=try decoder.decode(String.self,from:data)
                if s.count<=100 {hint=s}
                answer=["ok":true]
            case "snapshot":
                guard !weekOnly,!planOnly else {return}
                let entries=try decoder.decode([Incoming].self,from:data)
                if try Vault.reconcile(entries) {
                    sources.grades = .web
                    didSave=true
                    answer=["ok":true]
                }
            case "save":
                guard !weekOnly,!planOnly else {return}
                let s=try decoder.decode(Incoming.self,from:data)
                let stored=try Vault.accept(s)
                if stored {sources.grades = .web}
                didSave=true
                answer=["ok":stored,"shorter":!stored]
            case "page":
                let page=try decoder.decode(SchoolPage.self,from:data)
                guard !planOnly || page.kind=="lessons", !weekOnly || page.kind=="tasks" else {return}
                if page.kind=="lessons" || page.kind=="tasks" {
                    guard WeeklyPlan.weekday(page.key) != nil else {return}
                }
                let clearTasks=page.kind=="tasks" && page.confirmedEmpty==true && page.rows.isEmpty
                let stored=try Vault.store(page,replace:planOnly || clearTasks)
                if stored {
                    didSave=true
                    switch page.kind {
                    case "lessons":courses=nil;sources.webLessons+=1
                    case "tasks":sources.webTasks+=1
                    case "results":sources.annual = .web
                    default:break
                    }
                }
                answer=["ok":stored,"shorter":!stored]
            case "feed":
                guard !weekOnly,!planOnly else {return}
                let items=try decoder.decode([DiaryEvent].self,from:data)
                try Vault.saveEvents(items)
                didSave=true
                feedCount+=items.count
                answer=["ok":true]
            case "report":
                var r=try decoder.decode(SyncReport.self,from:data)
                // Never replace a successful sync summary with a failed API-only read.
                if fastAPI && !didSave {
                    trace(.interrupted)
                    issue = .retry
                    stop("Не удалось обновить данные. Сохранённые записи доступны.")
                    answer=["ok":true]
                    return
                }
                if checkingSession && !r.stopped && didSave && profileAccepted {
                    trace(.apiSessionResumed)
                }
                trace(r.stopped ? .interrupted : .completed)
                if r.skipped>0 {trace(.skipped,r.skipped)}
                if !r.uncheckedDates.isEmpty {trace(.missedDays,r.uncheckedDates.count)}
                missing = Array(r.uncheckedDates.prefix(10))
                if !weekOnly && !planOnly {
                    r.sources=sources
                    r.apiOnly=apiOnly
                    r.fastAPI=fastAPI
                    if fastAPI {r.calendarHelp=false;r.taskIssue=nil}
                    r.reused=sources.cachedLessons
                    try Vault.log(r)
                    trace(.apiPlanCached,sources.cachedLessons)
                    trace(.apiPlanScript,sources.webLessons)
                    trace(.apiTasksScript,sources.webTasks)
                    if sources.grades == .web {trace(.apiMarksScript)}
                    if sources.annual == .web {trace(.apiAnnualScript)}
                    if !r.stopped && didSave {
                        _ = RefreshWindow.begin(automatic:false)
                    }
                }
                if r.stopped || !didSave {issue = .retry}
                else if r.calendarHelp==true && !missing.isEmpty {issue = .calendar}
                let head=r.stopped ? "Чтение прервано" : "Обновление завершено"
                hint="\(head) · событий \(feedCount), предметов \(r.subjects), дней \(r.days), заданий \(r.tasks), итогов \(r.results), пропусков \(r.skipped)."
                if planOnly {
                    hint="Сохранено будней — \(r.days) из 5."
                    if let message=r.planMessage {hint+=" "+message}
                } else if weekOnly {
                    let checked = Set((r.taskDates ?? []) + (r.noTasks ?? [])).count
                    let total = checked + missing.count
                    hint = total > 0 ? "Проверено дней — \(checked) из \(total). Сохранено заданий — \(r.tasks)." : "Нет дат для проверки."
                }
                if !missing.isEmpty {
                    let dates = missing.map {SchoolTime.date($0,format:"d MMM")}.joined(separator:", ")
                    hint += " Не обновлено — \(dates)."
                }
                if let empty = r.noTasks, !empty.isEmpty {
                    hint += " Без ДЗ — " + empty.map {SchoolTime.date($0,format:"d MMM")}.joined(separator:", ") + "."
                }
                if !missing.isEmpty,let message=r.taskMessage {hint+=" "+message}
                if weekOnly && !missing.isEmpty,let status=r.calendarStatus {hint+=" "+status}
                timeout?.cancel()
                itinerary=""
                busy=false
                completed=true
                answer=["ok":true]
            default:break
            }
        } catch {trace(.storage,Int((error as? Vault.Failure)?.code ?? -1));stop("Ошибка записи раздела. Проверь ранее загруженные данные.")}
    }
}

struct PortalWebView:UIViewRepresentable {
    let owner:SchoolBrowser
    let automatic:Bool
    var quiet=false
    var weekOnly=false
    var planOnly=false
    var nextOnly=false
    var resumeLogin=false
    func makeCoordinator() -> SchoolBrowser {owner}
    func makeUIView(context:Context)->WKWebView {
        let view=owner.fileSession == nil ? DiaryTab.take() : WKWebView(frame:.zero,configuration:WKWebViewConfiguration())
        view.configuration.userContentController.addScriptMessageHandler(owner,contentWorld:.defaultClient,name:"orbit")
        view.allowsBackForwardNavigationGestures=false
        view.allowsLinkPreview=false
        view.isInspectable=false
        view.isUserInteractionEnabled = !quiet
        view.accessibilityElementsHidden=quiet
        view.scrollView.scrollsToTop = !quiet
        view.isOpaque=true
        owner.attach(view,automatic:automatic,quiet:quiet,weekOnly:weekOnly,planOnly:planOnly,nextOnly:nextOnly,resumeLogin:resumeLogin)
        return view
    }
    func updateUIView(_ uiView:WKWebView,context:Context){}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: SchoolBrowser) {
        coordinator.releaseTab(uiView)
    }
}

struct PortalScreen: View {
    @Environment(\.orbitPalette) private var palette
    let automatic:Bool
    let weekOnly:Bool
    let planOnly:Bool
    let nextOnly:Bool
    var resumeLogin=false
    let connected:()->Void
    let saved:(ReaderIssue?,Bool)->Void
    @StateObject private var session=SchoolBrowser()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing:0){
            HStack(spacing:12){
                Button {dismiss()} label:{Image(systemName:"xmark").frame(width:40,height:44)}.accessibilityLabel("Закрыть")
                Spacer()
                Text(session.host).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Button {session.reload()} label:{Image(systemName:"arrow.clockwise").frame(width:40,height:44)}
                    .accessibilityLabel("Вернуться в ленту").disabled(session.busy)
            }.padding(.horizontal,8)
            PortalWebView(owner:session,automatic:automatic,weekOnly:weekOnly,planOnly:planOnly,nextOnly:nextOnly,resumeLogin:resumeLogin)
                .overlay {
                    if (!automatic || !UserDefaults.standard.bool(forKey:OrbitLog.scriptKey)) && session.busy && !session.hint.hasPrefix("В календаре") && session.host != "esia.gosuslugi.ru" {
                        ZStack {
                            palette.ground.ignoresSafeArea()
                            ProgressView("Обновляю дневник…")
                        }
                    }
                }
                .onChange(of:session.completed) { _,done in
                    if done && !automatic && session.didSave && session.issue == nil {dismiss()}
                }
            VStack(spacing:10){
                HStack(spacing:10){
                    if session.busy {ProgressView()}
                    Text(session.hint).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                if session.completed {
                    HStack {
                        Button("Готово"){dismiss()}.buttonStyle(.borderedProminent)
                        if (automatic && (planOnly || weekOnly)) || session.issue == .calendar {
                            Button(planOnly ? "Повторить" : (session.missing.isEmpty ? "Загрузить ДЗ" : "Дочитать")) {
                                session.readWeek(retry: !session.missing.isEmpty)
                            }.buttonStyle(.bordered)
                        }
                    }
                } else if session.busy {
                    Button("Остановить",role:.destructive){session.stop("Обновление остановлено.")}.buttonStyle(.bordered)
                } else if session.failed {
                    if (weekOnly || planOnly) && PortalPolicy.portal.contains(session.host) {
                        Button(planOnly ? "Повторить" : "Загрузить ДЗ"){session.readWeek()}.buttonStyle(.borderedProminent)
                    }
                    Button("Вернуться в ленту"){session.reload()}.buttonStyle(.bordered)
                } else if session.ready {
                    Button("Загрузить"){
                        if weekOnly || planOnly {session.readWeek()}
                        else if automatic {session.start()}
                        else if session.confirmDiary() {connected();session.start()}
                    }.buttonStyle(.borderedProminent)
                }
            }.controlSize(.large).padding(14).background(palette.tile)
        }.background(palette.ground).onDisappear {
            session.close()
            if session.didSave || session.issue != nil {
                saved(session.issue ?? (session.completed ? nil : .retry),session.didSave)
            }
        }.interactiveDismissDisabled(session.busy)
    }
}

// Mounted behind a solid native layer while the app is in the foreground.
// Keep the full viewport for the portal's responsive calendar and lazy lists.
enum LoginPresentation {case hidden, offered, requested, visible}

struct QuietReader: View {
    @Environment(\.orbitPalette) private var palette
    @StateObject private var session=SchoolBrowser()
    @Binding var login:LoginPresentation
    let partial: () -> Void
    let finish: (ReaderIssue?) -> Void

    var body: some View {
        VStack(spacing:0) {
            if login == .visible {
                HStack {
                    Button {finish(.portal)} label: {Image(systemName:"xmark").frame(width:44,height:44)}
                        .accessibilityLabel("Закрыть")
                    Spacer()
                    Text(session.host).font(.subheadline.bold()).lineLimit(1)
                    Spacer()
                    if session.busy {ProgressView().frame(width:44)}
                    else {Color.clear.frame(width:44,height:1)}
                }.padding(.horizontal,8)
            }
            // Keep the representable mounted across the transition, including the return to school.
            PortalWebView(owner:session,automatic:true,quiet:true)
                .overlay {
                    if login != .visible || (session.busy && session.host != "esia.gosuslugi.ru") {
                        palette.ground.ignoresSafeArea()
                    }
                }
        }
        .background(palette.ground.ignoresSafeArea())
        .allowsHitTesting(login == .visible)
        .accessibilityHidden(login != .visible)
        .onChange(of:session.offersLogin) { _,offer in
            if login == .hidden || login == .offered {login=offer ? .offered : .hidden}
        }
        .onChange(of:login) { _,phase in
            if phase == .requested {login=session.continueLogin() ? .visible : .hidden}
        }
            .onChange(of:session.revision) { _,_ in partial() }
            .onChange(of:session.failed) { _,failed in
                if failed { finish(session.issue ?? .retry) }
            }
            .onChange(of:session.completed) { _,complete in
                if complete { finish(session.issue) }
            }
            .task {
                try? await Task.sleep(nanoseconds:55_000_000_000)
                guard !Task.isCancelled,!session.continuingLogin,!session.offersLogin, !session.busy, !session.completed, !session.failed else {return}
                session.trace(.timeout,55)
                finish(session.waitingOnPortal ? .portal : .connection)
            }
            .onDisappear {session.close()}
    }
}

#if targetEnvironment(simulator)
// Used only by Test-Simulator.command in a fresh, isolated simulator container.
struct OrbitSimulatorCheck: UIViewRepresentable {
    func makeCoordinator() -> Probe { Probe() }
    func makeUIView(context:Context) -> WKWebView {
        let view=DiaryTab.take()
        view.navigationDelegate=context.coordinator
        view.loadHTMLString("<main>Проверка встроенного браузера</main>",baseURL:nil)
        return view
    }
    func updateUIView(_ uiView:WKWebView,context:Context) {}

    @MainActor final class Probe:NSObject,WKNavigationDelegate {
        private func report(_ message:String) {
            let path=FileManager.default.temporaryDirectory.appendingPathComponent("OrbitCheck.txt")
            try? message.write(to:path,atomically:true,encoding:.utf8)
        }
        // Exercise the shipped wire-format parser on a local document. Never
        // contact a portal or use account data in the simulator self-test.
        private func verifyWeeklyParser(_ view:WKWebView,source:String) {
            guard let start=source.range(of:"function weekKey("),
                  let end=source.range(of:"async function readWeeklyAPI("),start.lowerBound<end.lowerBound else {
                report("FAIL • Не найден модуль недельных данных")
                return
            }
            let parser=String(source[start.lowerBound..<end.lowerBound])
            let check="""
            (() => {
              const {course,clean}=globalThis.OrbitCore;
              \(parser)
              const key=weekKey('2026-12-28'), type='student_homeworks_materials';
              if(key!=='532026'||weekKey('2027-01-04')!=='012027')return false;
              const row={homeworks_id:'sample',subject_name:'Физика',description:'§ 3',plan_ready_date:'2027-01-01'};
              const rows=apiRows([{obj_type:type,interval_id:key,data:[row,row]}],type,key,'test');
              const page=apiPage(rows,'2027-01-01','tasks');
              return page.rows.length===1 && page.rows[0].text==='§ 3' &&
                apiPage(rows,'2026-12-31','tasks')===null && apiRows([],type,key,'test')===null;
            })()
            """
            view.evaluateJavaScript(check,in:nil,in:.defaultClient) { result in
                if case .success(let value)=result,value as? Bool==true {
                    self.report("OK • Симулятор запустил Орбиту. WebKit, 5 сценариев доступа и разбор недельного API на локальных данных проверены.")
                } else {self.report("FAIL • Ошибка разбора недельного API")}
            }
        }
        func webView(_ view:WKWebView,didFinish navigation:WKNavigation!) {
            guard view.configuration.websiteDataStore.isPersistent,
                  let core=Bundle.main.url(forResource:"core",withExtension:"js"),
                  let sync=Bundle.main.url(forResource:"sync",withExtension:"js"),
                  let a=try? String(contentsOf:core,encoding:.utf8),
                  let b=try? String(contentsOf:sync,encoding:.utf8) else {
                report("FAIL • Проверь хранилище WebKit и файлы core.js, sync.js")
                return
            }
            let script=b.replacingOccurrences(of:"async function tick()",with:"globalThis.testAccess=accessProblem; async function tick()")
            let probe="""
            \(a)
            ;
            \(script)
            ;
            ['Выберите профиль','Отключите VPN','Вход в Госуслуги','Нет подключения к сети','Лента']
              .map(t=>globalThis.testAccess([t])||'normal').join('|')
            """
            view.evaluateJavaScript(probe,in:nil,in:.defaultClient) { result in
                if case .success(let value)=result, value as? String == "portal|vpn|login|connection|normal" {
                    self.verifyWeeklyParser(view,source:b)
                } else {
                    self.report("FAIL • Ошибка чтения тестовой страницы WebKit")
                }
            }
        }
    }
}
#endif
