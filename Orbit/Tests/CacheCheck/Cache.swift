import Foundation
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
    static let maxBytes:Int64=35*1024*1024
    static let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("OrbitHomework",isDirectory:true)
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

