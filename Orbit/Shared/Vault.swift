import Foundation
import Security

// App-private, local-only records. No shared keychain entitlement required.
enum Vault {
    struct Failure: Error { let code: OSStatus }
    private static let service = "orbit.ondevice.v7"
    private static var base: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:service,
         kSecAttrSynchronizable as String:false]
    }
    private static func accounts() throws -> [String] {
        var query = base
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var output: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &output)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw Failure(code:status) }
        guard let rows = output as? [[String:Any]] else { throw Failure(code:errSecDecode) }
        return rows.compactMap { $0[kSecAttrAccount as String] as? String }
    }
    static func snapshot() throws -> ([Subject],[SchoolPage],SyncReport?,[DiaryEvent]) {
        try Task.checkCancellation()
        let keys=try accounts()
        let subjects=try all(keys)
        let saved=try pages(keys)
        let titles=Set(saved.filter{$0.kind=="lessons"}.flatMap{$0.rows.map(\.title)})
        let schoolPages=saved.map{$0.repaired(using:titles)}
        try Task.checkCancellation()
        return (subjects,schoolPages,try report(),try events())
    }
    private static func all(_ keys:[String]) throws -> [Subject] {
        let ids = keys.filter { ["1-","2-","3-","4-"].contains(String($0.prefix(2))) }
        let stored = try ids.compactMap { id -> Subject? in
            try Task.checkCancellation()
            guard let data=try read(id) else {return nil}
            return try JSONDecoder().decode(Subject.self,from:data)
        }
        return SchoolRules.byQuarter(stored)
    }
    private static func pages(_ keys:[String]) throws -> [SchoolPage] {
        let ids = keys.filter { $0.hasPrefix("page.") }
        return try ids.compactMap { id -> SchoolPage? in
            try Task.checkCancellation()
            guard let data=try read(id) else {return nil}
            return try JSONDecoder().decode(SchoolPage.self,from:data)
        }.sorted { $0.key < $1.key }
    }
    static func store(_ page: SchoolPage, replace: Bool) throws -> Bool {
        guard page.valid else {throw Failure(code:errSecParam)}
        var copy=page
        if !replace, let raw=try read(page.id) {
            let old=try JSONDecoder().decode(SchoolPage.self,from:raw)
            if page.kind=="tasks" {
                copy=page.preservingMissingTasks(from:old)
                guard copy.valid,copy.rows.count>=old.rows.count else {return false}
            } else if page.fromAnnual {
                // A partially rendered column must not clear other subjects.
                let fresh=Set(page.rows.map {SchoolRules.name($0.title)})
                if let stamp=old.updated, SchoolRules.year(stamp)==SchoolRules.year(Date()) {
                    copy.rows += old.rows.filter { !fresh.contains(SchoolRules.name($0.title)) }
                }
                guard copy.valid else {return false}
            } else if old.rows.count > page.rows.count {return false}
            if page.kind == "results" && !page.fromAnnual {
                for item in old.rows where item.status == "official" {
                    if !page.rows.contains(where: { $0.title == item.title && $0.status == "official" }) { return false }
                }
            }
        }
        copy.updated=Date()
        try write(copy.id,data:JSONEncoder().encode(copy))
        return true
    }
    static func courseTitles() throws -> [String] {
        let year=SchoolRules.year(Date())
        let lessonPages=try pages(accounts().filter{$0.hasPrefix("page.lessons.")})
        let titles=lessonPages.filter{WeeklyPlan.weekday($0.key,year:year) != nil}.flatMap{$0.rows.map(\.title)}
        return Array(Set(titles)).sorted()
    }
    static func savedWeekdays() throws -> [Int] {
        let prefix="page.lessons."
        let year=SchoolRules.year(Date())
        let days=try accounts().compactMap { id -> Int? in
            guard id.hasPrefix(prefix) else {return nil}
            return WeeklyPlan.weekday(String(id.dropFirst(prefix.count)),year:year)
        }
        return Set(days).sorted()
    }
    static func report() throws -> SyncReport? {
        guard let raw=try read("report") else {return nil}
        return try JSONDecoder().decode(SyncReport.self,from:raw)
    }
    static func log(_ report:SyncReport) throws {
        guard report.valid else {throw Failure(code:errSecParam)}
        var copy=report
        copy.updated=Date()
        try write("report",data:JSONEncoder().encode(copy))
    }
    private static func read(_ account: String) throws -> Data? {
        var query = base
        query[kSecAttrAccount as String] = account
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        var output: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &output)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(code:status) }
        guard let data = output as? Data else { throw Failure(code:errSecDecode) }
        return data
    }
    static func events() throws -> [DiaryEvent] {
        guard let data=try read("events") else { return [] }
        return try JSONDecoder().decode([DiaryEvent].self,from:data)
    }
    static func saveEvents(_ incoming:[DiaryEvent]) throws {
        guard !incoming.isEmpty, incoming.count<=100, incoming.allSatisfy({ $0.valid }) else { throw Failure(code:errSecParam) }
        let old=try events()
        var merged=incoming
        let seen=Set(incoming)
        for item in old where !seen.contains(item) { merged.append(item) }
        merged.sort { $0.sortKey > $1.sortKey }
        let latest=Array(merged.prefix(100))
        if old != latest {try write("events",data:JSONEncoder().encode(latest))}
    }
    // Device-only, separate from the account list used for diary pages and grades.
    static func acceptsProfile(_ digest:String) throws -> Bool {
        let key="profile.digest.v1"
        let stored=try read(key)
        guard PortalPolicy.matchesProfile(digest,stored:stored) else {return false}
        if stored==nil {try write(key,data:Data(digest.utf8))}
        return true
    }
    static func saveAnnualAPI(_ pages:[SchoolPage]) throws -> Bool {
        guard (1...5).contains(pages.count),Set(pages.map(\.key)).count==pages.count,
              pages.allSatisfy({ page in
                  page.valid && page.fromAnnual && page.rows.allSatisfy {$0.status=="official"} &&
                  Set(page.rows.map {SchoolRules.name($0.title)}).count==page.rows.count
              }) else {return false}
        let current=SchoolRules.year(Date())
        let old=try self.pages(accounts().filter{$0.hasPrefix("page.results.")})
        for prior in old {
            guard let stamp=prior.updated,SchoolRules.year(stamp)==current else {continue}
            for row in prior.rows where row.status=="official" {
                guard let page=pages.first(where:{$0.key==prior.key}),
                      let cell=page.rows.first(where:{SchoolRules.name($0.title)==SchoolRules.name(row.title)}),
                      cell.value==row.value else {return false}
            }
        }
        for page in pages {
            guard try store(page,replace:false) else {return false}
        }
        return true
    }
    static func reconcile(_ entries:[Incoming],fromAPI:Bool=false,partial:Bool=false) throws -> Bool {
        guard !entries.isEmpty, entries.count<=400,
              entries.allSatisfy({ entry in entry.valid && entry.grades.allSatisfy {
                  SchoolRules.periodForWork($0)==entry.period
              }}),
              let boundary=entries.flatMap({$0.grades}).compactMap(SchoolRules.day).min(),
              entries.contains(where: { entry in entry.grades.contains { (SchoolRules.day($0) ?? 0)>boundary } })
        else {return false}
        let now=Date()
        var updates=[String:Subject]()
        for entry in entries {
            let item=Subject(title:SchoolRules.name(entry.title),period:entry.period,
                             grades:SchoolRules.uniqueWorks(entry.grades),updated:now)
            guard updates[item.id]==nil else {return false}
            updates[item.id]=item
        }
        let previous=try all(accounts())
        if fromAPI && !SchoolRules.coversCache(entries,previous:partial ? [] : previous) {return false}
        for old in previous {
            var next=updates[old.id] ?? Subject(title:old.title,period:old.period,grades:[],updated:now)
            if partial {
                guard updates[old.id] != nil else {continue}
                guard let combined=SchoolRules.merged(next.grades,old.grades) else {return false}
                next.grades=combined
            } else {
                next.grades=SchoolRules.reconciled(next.grades,old.grades,after:boundary)
            }
            guard next.grades.count<=250 else {return false}
            if next.grades==old.grades {updates.removeValue(forKey:old.id)}
            else {updates[old.id]=next}
        }
        if partial {
            // A work that moved to a different day or subject must never
            // survive twice after merging a partial reply with local rows.
            var final=Dictionary(uniqueKeysWithValues:previous.map {($0.id,$0)})
            final.merge(updates) { _,new in new }
            var seen=Set<String>()
            for g in final.values.flatMap(\.grades) {
                if let id=g.workID,id.contains(":"),!seen.insert(id).inserted {return false}
            }
        }
        for item in updates.values {
            try write(item.id,data:JSONEncoder().encode(item))
        }
        return true
    }
    static func accept(_ incoming: Incoming) throws -> Bool {
        guard incoming.valid, incoming.grades.allSatisfy({ SchoolRules.periodForWork($0)==incoming.period }) else {throw Failure(code:errSecParam)}
        let title=SchoolRules.name(incoming.title)
        let key="\(incoming.period)-\(title)"
        var grades=SchoolRules.uniqueWorks(incoming.grades)
        var intact=true
        if let data=try read(key) {
            let previous=try JSONDecoder().decode(Subject.self,from:data)
            if SchoolRules.year(previous.updated)==SchoolRules.year(Date()) {
                guard let combined=SchoolRules.merged(grades,previous.grades),combined.count<=250 else {return false}
                intact=combined.count==grades.count
                grades=combined
            }
        }
        let subject=Subject(title:title,period:incoming.period,grades:grades,updated:Date())
        try write(key,data:JSONEncoder().encode(subject))
        return intact
    }
    private static func write(_ account: String, data: Data) throws {
        var q = base
        q[kSecAttrAccount as String] = account
        let fields: [String:Any] = [kSecValueData as String:data, kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            let code = SecItemAdd(q.merging(fields) { _,r in r } as CFDictionary,nil)
            guard code == errSecSuccess else { throw Failure(code:code) }
        } else if status != errSecSuccess { throw Failure(code:status) }
    }
    static func clear() throws {
        let status = SecItemDelete(base as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw Failure(code:status) }
    }
}
