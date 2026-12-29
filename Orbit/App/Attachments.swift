import Combine
import SwiftUI
import WebKit
import QuickLook
import UniformTypeIdentifiers

struct FileAssignment:Identifiable {
    let id:String
    let day:String
    let row:SchoolRow
}

// Only the dedicated cache belongs to Orbit. Never touch the site's session.
enum AttachmentCache {
    static let changed=Notification.Name("orbit.attachments.changed")
    static func notify(_ id:String?=nil){NotificationCenter.default.post(name:changed,object:id)}
    static func fileCount(_ dir:URL) -> Int {
        children(dir).reduce(0){ total,group in
            guard FileManager.default.fileExists(atPath:group.appendingPathComponent(".ready").path) else {return total}
            return total+children(group).count
        }
    }
    static func counts() -> [String:Int] {
        var result=[String:Int]()
        for dir in children(root) {
            let count=fileCount(dir)
            if count>0 {result[dir.lastPathComponent]=count}
        }
        return result
    }
    static func complete(_ item:FileAssignment)->Bool {
        let marker=folder(item).appendingPathComponent(".complete")
        guard let data=try? Data(contentsOf:marker),
              let groups=try? JSONDecoder().decode([String].self,from:data),!groups.isEmpty else {return false}
        let current=Set(list(item).map{$0.deletingLastPathComponent().lastPathComponent})
        return groups.allSatisfy{current.contains($0)}
    }
    static func markComplete(_ item:FileAssignment, groups:[String]) {
        let url=folder(item).appendingPathComponent(".complete")
        try? JSONEncoder().encode(groups).write(to:url,options:[.atomic,.completeFileProtection])
    }
    static let week:TimeInterval=7*86400
    static let apiLimitMB=100
    static let siteLimitMB=35
    static let root=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("OrbitHomework",isDirectory:true)
    static func folder(_ item:FileAssignment)->URL {root.appendingPathComponent(item.id,isDirectory:true)}
    static func children(_ dir:URL)->[URL] {
        (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])) ?? []
    }
    static func purge(now:Date=Date()) {
        var removed=false
        for dir in children(root) {
            for group in children(dir) {
                guard let part=group.lastPathComponent.split(separator:"_").first,let stamp=Double(part) else {continue}
                if now.timeIntervalSince1970-stamp>=week {try? FileManager.default.removeItem(at:group);removed=true}
            }
            if children(dir).isEmpty {try? FileManager.default.removeItem(at:dir)}
        }
        if removed {notify()}
    }
    static func clear(){try? FileManager.default.removeItem(at:root);notify()}
    static func list(_ item:FileAssignment)->[URL] {
        children(folder(item)).sorted{$0.lastPathComponent>$1.lastPathComponent}.flatMap { dir -> [URL] in
            guard FileManager.default.fileExists(atPath:dir.appendingPathComponent(".ready").path) else {return []}
            return children(dir)
        }
    }
    static func destination(_ item:FileAssignment,name:String)throws->URL {
        let dir=folder(item).appendingPathComponent("\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString)",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        return dir.appendingPathComponent(name)
    }
}

@MainActor
final class AttachmentSession:NSObject,ObservableObject,WKDownloadDelegate {
    let item:FileAssignment
    @Published var saved:[URL]=[]
    @Published var preview:URL?
    @Published var status=""
    @Published var downloading=false
    private(set) var finishedGroups:[String]=[]
    var apiHost:String?
    private var limitMB:Int {apiHost == nil ? AttachmentCache.siteLimitMB : AttachmentCache.apiLimitMB}
    private var limitBytes:Int64 {Int64(limitMB)*1024*1024}
    private var limitMessage:String {"Лимит файла — \(limitMB) МБ."}
    private(set) var retryable=false
    private var active:WKDownload?
    private var destination:URL?
    private var monitor:Task<Void,Never>?
    init(_ item:FileAssignment) {
        self.item=item
        super.init()
        refresh()
    }
    func refresh() {
        AttachmentCache.purge()
        saved=AttachmentCache.list(item)
        if let preview,!saved.contains(preview) {self.preview=nil}
    }
    static func allowed(_ url:URL?)->Bool {
        guard let u=url else {return false}
        if u.scheme=="blob" {
            return ["blob:https://www.gosuslugi.ru/","blob:https://gosuslugi.ru/"].contains(where:{u.absoluteString.hasPrefix($0)})
        }
        guard u.scheme=="https",u.user==nil,u.password==nil,u.port==nil || u.port==443,
              let domain=u.host?.lowercased(),domain != "esia.gosuslugi.ru" else {return false}
        return domain=="gosuslugi.ru" || domain.hasSuffix(".gosuslugi.ru")
    }
    static func supports(_ ext:String)->Bool {
        ["pdf","doc","docx","ppt","pptx","xls","xlsx","png","jpeg","jpg","heic","webp","rtf","txt","mp3","mp4","mov"].contains(ext.lowercased())
    }
    static func isDocument(_ response:URLResponse)->Bool {
        let header=(response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Disposition") ?? ""
        if header.lowercased().contains("attachment") {return true}
        guard let mime=response.mimeType else {return false}
        return mime=="application/octet-stream" || supports(UTType(mimeType:mime)?.preferredFilenameExtension ?? "")
    }
    func accept(_ download:WKDownload) {
        guard active==nil else {download.cancel{_ in};return}
        retryable=false
        active=download
        download.delegate=self
        downloading=true
        status="Загрузка…"
        monitor=Task { @MainActor [weak self,weak download] in
            for _ in 0..<(self?.apiHost == nil ? 480 : 1200) {
                try? await Task.sleep(nanoseconds:250_000_000)
                guard !Task.isCancelled,let self,let download,self.active === download else {return}
                if download.progress.completedUnitCount>self.limitBytes {
                    if self.apiHost != nil {OrbitLog.shared.add(.apiFileLimit)}
                    self.stopDownload();self.status=self.limitMessage;return
                }
            }
            if self?.apiHost != nil {OrbitLog.shared.add(.apiFileTimeout)}
            self?.stopDownload();self?.status="Время загрузки истекло."
        }
    }
    func stopDownload() {
        monitor?.cancel()
        let current=active
        active=nil
        current?.cancel { _ in }
        if let url=destination {try? FileManager.default.removeItem(at:url.deletingLastPathComponent())}
        destination=nil;downloading=false
    }
    func download(_ download:WKDownload,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,
                  decisionHandler:@escaping @MainActor @Sendable (WKDownload.RedirectPolicy)->Void) {
        let ok=apiHost==nil && download === active && request.httpMethod=="GET" && Self.allowed(request.url)
        if !ok && download === active {
            if apiHost != nil {OrbitLog.shared.add(.apiFileRedirect)}
            status="Файл перенаправлен на неподдерживаемый сайт."
            monitor?.cancel();active=nil;downloading=false
        }
        decisionHandler(ok ? .allow : .cancel)
    }
    func download(_ download:WKDownload,decideDestinationUsing response:URLResponse,suggestedFilename:String,
                  completionHandler:@escaping @MainActor @Sendable (URL?)->Void) {
        func reject(_ message:String){
            if apiHost != nil {OrbitLog.shared.add(.apiFileRejected)}
            status=message;monitor?.cancel();active=nil;downloading=false;completionHandler(nil)
        }
        guard download === active else {completionHandler(nil);return}
        let code=(response as? HTTPURLResponse)?.statusCode ?? 200
        if apiHost != nil {OrbitLog.shared.add(.apiFileHTTP,(response as? HTTPURLResponse)?.statusCode)}
        let mime=response.mimeType?.lowercased() ?? ""
        guard apiHost==nil || (response.url?.host==apiHost && (response as? HTTPURLResponse)?.statusCode==200),Self.allowed(response.url),(200..<300).contains(code),!mime.hasSuffix("+json"),!mime.hasSuffix("+xml"),!["text/html","application/json","text/javascript","application/javascript","application/xml","text/xml"].contains(mime) else {
            reject("Сайт не выдал файл. Проверь вход и доступ к заданию.");return
        }
        guard response.expectedContentLength<=limitBytes else {
            if apiHost != nil {OrbitLog.shared.add(.apiFileLimit)}
            reject(limitMessage);return
        }
        let name=(suggestedFilename as NSString).lastPathComponent
        var ext=(name as NSString).pathExtension.lowercased()
        if ext.isEmpty || ext=="bin" {ext=UTType(mimeType:mime)?.preferredFilenameExtension ?? ""}
        guard Self.supports(ext) else {reject("Формат файла пока не поддерживается.");return}
        let base=(name as NSString).deletingPathExtension.components(separatedBy:CharacterSet.alphanumerics.union(CharacterSet(charactersIn:" _-()")).inverted).joined(separator:" ").trimmingCharacters(in:.whitespaces)
        let cleanName=(base.isEmpty ? "Задание" : String(base.prefix(50)))+"."+ext
        do {
            let url=try AttachmentCache.destination(item,name:cleanName)
            destination=url
            completionHandler(url)
        } catch {reject("Не удалось создать файл на iPhone.")}
    }
    func downloadDidFinish(_ download:WKDownload) {
        guard download === active,let url=destination else {return}
        active=nil;monitor?.cancel();downloading=false
        do {
            let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard size>0,Int64(size)<=limitBytes else {
                if apiHost != nil {OrbitLog.shared.add(size==0 ? .apiFileEmpty : .apiFileLimit)}
                stopDownload();status="Пустой или слишком большой файл.";return
            }
            try FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:url.path)
            if let same=saved.first(where:{$0.lastPathComponent==url.lastPathComponent && FileManager.default.contentsEqual(atPath:$0.path,andPath:url.path)}) {
                try? FileManager.default.removeItem(at:url.deletingLastPathComponent())
                destination=nil
                finishedGroups.append(same.deletingLastPathComponent().lastPathComponent)
                preview=same
                status="Файл уже сохранён."
                return
            }
            try Data().write(to:url.deletingLastPathComponent().appendingPathComponent(".ready"),options:.atomic)
            finishedGroups.append(url.deletingLastPathComponent().lastPathComponent)
            OrbitLog.shared.add(.fileSaved)
            AttachmentCache.notify(item.id)
            destination=nil;refresh()
            status="Копия сохранена на 7 дней."
            preview=url
        } catch {
            if apiHost != nil {OrbitLog.shared.add(.apiFileStorage,(error as NSError).code)}
            stopDownload();status="Не удалось сохранить файл."
        }
    }
    func download(_ download:WKDownload,didFailWithError error:Error,resumeData:Data?) {
        guard download === active else {return}
        let error=error as NSError
        retryable=error.domain==NSURLErrorDomain && [NSURLErrorTimedOut,NSURLErrorNetworkConnectionLost].contains(error.code)
        OrbitLog.shared.add(apiHost==nil ? .fileError : .apiFileNetwork,error.code)
        active=nil;stopDownload()
        if status=="Загрузка…" {status="Не удалось скачать. Проверь соединение и доступ к файлу."}
    }
}

// Response links can expire. Keep them out of Keychain, defaults and reports.
@MainActor
enum APIMaterials {
    private struct Links:Decodable {
        struct Row:Decodable {let apiFiles:[String]?}
        let rows:[Row]
    }
    private static var files=[String:[URL]]()
    static func clear(){files.removeAll()}
    static func available(_ item:FileAssignment)->Bool {files[item.id]?.isEmpty==false}
    static func remember(_ data:Data,page:SchoolPage,host:String?) {
        guard let links=try? JSONDecoder().decode(Links.self,from:data),
              links.rows.count==page.rows.count,let host,PortalPolicy.portal.contains(host.lowercased()) else {return}
        let tokens=TaskID.tokens(for:page)
        for (i,row) in links.rows.enumerated() {
            files[tokens[i]]=nil
            guard page.rows[i].attachment==true,let raw=row.apiFiles,(1...8).contains(raw.count) else {continue}
            let urls=raw.compactMap { text -> URL? in
                guard text.utf8.count<=2048,let u=URL(string:text),u.scheme=="https",
                      AttachmentSession.allowed(u),u.fragment==nil,!u.pathComponents.contains(".."),
                      u.path(percentEncoded:true).range(of:#"%(2f|5c|00|2e)"#,options:[.regularExpression,.caseInsensitive])==nil else {return nil}
                if u.host?.lowercased()=="edu.gosuslugi.ru" {
                    guard u.path.lowercased().contains("storage"),u.query?.isEmpty==false else {return nil}
                } else {
                    guard u.host?.lowercased()==host.lowercased(),
                          u.path.range(of:#"^/api/myschool/([A-Za-z0-9._-]+/)*(files?|download|attachments?|materials?|documents?)(/|$)"#,options:[.regularExpression,.caseInsensitive]) != nil else {return nil}
                }
                return u
            }
            if urls.count==raw.count && files.count<160 {files[tokens[i]]=urls}
        }
    }
    static func fetch(_ session:AttachmentSession) async {
        let item=session.item
        guard let urls=files[item.id],!urls.isEmpty else {return}
        let browser=WKWebView(frame:.zero,configuration:WKWebViewConfiguration())
        defer {withExtendedLifetime(browser) {};session.apiHost=nil}
        let start=session.finishedGroups.count
        var failed=false
        for url in urls {
            guard !Task.isCancelled,files[item.id]==urls else {return}
            session.apiHost=url.host
            let before=session.finishedGroups.count
            for attempt in 0...1 {
                guard !Task.isCancelled,files[item.id]==urls else {return}
                OrbitLog.shared.add(.apiFileStart)
                let download:WKDownload = await withCheckedContinuation { continuation in
                    browser.startDownload(using:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:75)) {
                        continuation.resume(returning:$0)
                    }
                }
                guard !Task.isCancelled,files[item.id]==urls else {_ = await download.cancel();return}
                session.accept(download)
                while session.downloading && !Task.isCancelled {try? await Task.sleep(nanoseconds:150_000_000)}
                if Task.isCancelled {session.stopDownload();return}
                if session.finishedGroups.count>before || !session.retryable || attempt==1 {break}
                try? await Task.sleep(nanoseconds:1_000_000_000)
            }
            if session.finishedGroups.count==before {failed=true;OrbitLog.shared.add(.apiFileFailed)}
        }
        guard !failed else {return}
        AttachmentCache.markComplete(item,groups:Array(session.finishedGroups.dropFirst(start)))
        OrbitLog.shared.add(AttachmentCache.complete(item) ? .apiFileSaved : .apiFileFailed)
    }
}

struct AttachmentPanel:View {
    @AppStorage(OrbitLog.scriptKey) private var scripts=false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var files:AttachmentSession
    @StateObject private var portal=SchoolBrowser()
    @State private var online=false
    @State private var fetching=false
    init(item:FileAssignment) {
        _files=StateObject(wrappedValue:AttachmentSession(item))
    }
    var body:some View {
        NavigationStack {
            VStack(spacing:10) {
                if !files.saved.isEmpty {
                    ScrollView {
                        VStack(spacing:8) {
                            ForEach(files.saved,id:\.self) { url in
                                Button {files.refresh();if files.saved.contains(url){files.preview=url}} label:{
                                    Label(url.lastPathComponent,systemImage:"doc.fill").lineLimit(2)
                                        .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                                }.buttonStyle(.bordered)
                            }
                        }
                    }.frame(maxHeight:online ? 104:320)
                }
                if !files.status.isEmpty {Text(files.status).font(.footnote)}
                if !scripts || APIMaterials.available(files.item) {
                    if fetching {ProgressView("Загрузка файла…")}
                    else if APIMaterials.available(files.item) {
                        Button("Скачать через API"){fetching=true}.orbitAction()
                    } else {Text(files.saved.isEmpty ? "Прямая ссылка API недоступна. Обнови дневник и попробуй снова." : "Файлы хранятся на iPhone до 7 дней.")
                        .font(.footnote).foregroundStyle(.secondary)}
                    Spacer()
                } else if online {
                    Text(portal.host).font(.caption.bold())
                    PortalWebView(owner:portal,automatic:true,weekOnly:true)
                        .clipShape(RoundedRectangle(cornerRadius:16))
                    if files.downloading {ProgressView()}
                    else { Text(portal.hint).font(.footnote) }
                    if portal.busy {Button("Остановить поиск"){portal.stop("Открой задание на сайте вручную.")}}
                    else if portal.ready && !portal.completed {Button("Найти задание"){portal.start()}.orbitAction()}
                } else {
                    Text("Копии доступны до 7 дней. На сайте могут быть другие вложения.").font(.footnote).foregroundStyle(.secondary)
                    Button("Открыть задание на сайте"){openSite()}.orbitAction()
                    Spacer()
                }
            }.padding(.horizontal).padding(.bottom,8)
            .navigationTitle(files.item.row.title+" · "+SchoolTime.date(files.item.day,format:"d MMM"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.topBarTrailing){Button("Готово"){dismiss()}}}
        }
        .task(id:fetching) {
            if fetching {await APIMaterials.fetch(files);fetching=false}
        }
        .onAppear {files.refresh();if files.saved.isEmpty && !online && !APIMaterials.available(files.item) {openSite()}}
        .onReceive(NotificationCenter.default.publisher(for:AttachmentCache.changed)){_ in files.saved=AttachmentCache.list(files.item);if let url=files.preview,!files.saved.contains(url){files.preview=nil}}
        .onChange(of:phase) { _,value in if value == .active {files.refresh()} }
        .onReceive(Timer.publish(every:60,on:.main,in:.common).autoconnect()){_ in files.refresh()}
        .quickLookPreview($files.preview)
    }
    private func openSite(){guard scripts else {return};portal.fileSession=files;online=true}
}


// Keep one index for all three lists. A download only changes its own entry.
@MainActor
final class AttachmentIndex:ObservableObject {
    @Published private(set) var counts=[String:Int]()
    @Published var browsing=false
    @Published var failures=Set<String>()
    func reload(_ id:String?=nil) {
        if let id {
            let folder=AttachmentCache.root.appendingPathComponent(id,isDirectory:true)
            let n=AttachmentCache.fileCount(folder)
            counts[id]=n>0 ? n:nil
        } else {
            counts=AttachmentCache.counts()
        }
    }
}

struct AttachmentButton:View {
    @Environment(\.orbitPalette) private var palette
    let item:FileAssignment
    @EnvironmentObject private var index:AttachmentIndex
    private var count:Int {index.counts[item.id] ?? 0}
    @State private var open=false
    var body:some View {
        Button {index.browsing=true;open=true} label:{
            HStack(spacing:4) {
                Image(systemName:count>0 ? "doc.fill":(index.failures.contains(item.id) ? "arrow.down.circle":"paperclip"))
                if count>0 {Text(String(count)).monospacedDigit()}
            }.font(.subheadline.bold()).frame(minWidth:44,minHeight:44)
                .foregroundStyle(count>0 || item.row.attachment==true ? palette.accent : Color.secondary)
                .background(count>0 || item.row.attachment==true ? palette.accent.opacity(0.13) : Color.clear,in:Capsule())
        }.buttonStyle(.plain)
        .accessibilityLabel("Файлы · "+item.row.title)
        .accessibilityValue("На iPhone \(count)")
        .sheet(isPresented:$open,onDismiss:{index.browsing=false}){AttachmentPanel(item:item)}
        .onDisappear {if open {index.browsing=false}}
    }
}

// One foreground job at a time. This browser never takes the parked diary tab,
// changes a task, opens a preview or advances the full-refresh clock.
struct AutoFileReader: View {
    @Environment(\.orbitPalette) private var palette
    @StateObject private var session=SchoolBrowser()
    let item:FileAssignment
    let finish:(ReaderIssue?)->Void
    @State private var mounted=false
    var body:some View {
        ZStack {
            if mounted {PortalWebView(owner:session,automatic:true,quiet:true,weekOnly:true)}
            palette.ground.ignoresSafeArea()
        }.allowsHitTesting(false).accessibilityHidden(true)
        .task {
            if AttachmentCache.complete(item){finish(nil);return}
            let files=AttachmentSession(item)
            if APIMaterials.available(item) || !UserDefaults.standard.bool(forKey:OrbitLog.scriptKey) {
                await APIMaterials.fetch(files)
                if !Task.isCancelled {finish(nil)}
                return
            }
            session.fileSession=files
            mounted=true
            await collect(files)
            guard !Task.isCancelled else {return}
            session.close()
            finish(session.issue)
        }
        .onDisappear {session.close()}
    }
    @MainActor private func evaluate(_ expression:String) async -> Int {
        guard !Task.isCancelled,let web=session.web,PortalPolicy.school(web.url) else {return 0}
        return await withCheckedContinuation { continuation in
            web.evaluateJavaScript(expression,in:nil,in:.defaultClient) { result in
                if case .success(let value)=result, let number=value as? NSNumber {
                    continuation.resume(returning:number.intValue)
                } else {continuation.resume(returning:0)}
            }
        }
    }
    @MainActor private func collect(_ files:AttachmentSession) async {
        for _ in 0..<225 {
            if Task.isCancelled || session.failed {return}
            if session.completed {break}
            try? await Task.sleep(nanoseconds:200_000_000)
        }
        guard session.completed else {return}
        var count=0
        for _ in 0..<24 {
            if Task.isCancelled {return}
            try? await Task.sleep(nanoseconds:300_000_000)
            let found=await evaluate("globalThis.OrbitSync?.prepareFiles() ?? 0")
            if found>0 && count==found {break}
            count=found
        }
        guard (1...8).contains(count) else {return}
        for index in 0..<count {
            guard !Task.isCancelled,!files.downloading else {return}
            session.fileArmed=true
            let previous=files.finishedGroups.count
            let clicked=await evaluate("globalThis.OrbitSync?.clickFile(\(index)) ? 1 : 0")
            if clicked != 1 {session.fileArmed=false;continue}
            // Wait for WebKit to deliver the download, then for the protected
            // file and its ready marker. Do not mix up late callbacks.
            for _ in 0..<50 {
                if Task.isCancelled {return}
                if !session.fileArmed {break}
                try? await Task.sleep(nanoseconds:200_000_000)
            }
            guard !session.fileArmed else {session.fileArmed=false;return}
            while files.downloading && !Task.isCancelled {
                try? await Task.sleep(nanoseconds:200_000_000)
            }
            guard !Task.isCancelled else {return}
            if previous==files.finishedGroups.count {continue}
        }
        if !Task.isCancelled,files.finishedGroups.count==count {
            AttachmentCache.markComplete(item,groups:files.finishedGroups)
        }
    }
}
