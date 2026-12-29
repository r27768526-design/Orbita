import SwiftUI

enum FeedFilter: String, CaseIterable {
    case all="Все", grades="Оценки", tasks="Задания"
}

struct FeedLine {
    let event:DiaryEvent
    var subject:Subject?
    var due:String?
    var token:String?
    var sampleTask:Int?
    var day:String {event.day}
}

enum FeedBuilder {
    static func lines(_ events:[DiaryEvent], _ subjects:[Subject], _ pages:[SchoolPage]) -> [FeedLine] {
        // A notification can be published days after the actual work.
        let homework=HomeworkEvents.visible(events,pages:pages)
        var result=homework.map { FeedLine(event:$0) }
        let byCourse=Dictionary(grouping:homework.indices,by:{HomeworkEvents.course(homework[$0].title)})
        for item in HomeGrades.rows(subjects, events:events) {
            result.append(FeedLine(event:item.event,subject:item.subject))
        }
        for page in pages where page.kind=="tasks" {
            let tokens=TaskID.tokens(for:page)
            for (i,row) in page.rows.enumerated() {
                let text=row.text ?? ""
                if text.isEmpty || text.lowercased()=="не задано" {continue}
                let token=tokens[i]
                let index=byCourse[HomeworkEvents.course(row.title)]?.first { k in
                    let item=result[k]
                    return item.token==nil && item.event.kind=="homework" &&
                        HomeworkEvents.flat(item.event.body)==HomeworkEvents.flat(text) && item.day<=page.key
                }
                if let index {
                    result[index].token=token
                    result[index].due=page.key
                } else {
                    let e=DiaryEvent(kind:"homework",day:page.key,title:row.title,body:text)
                    result.append(FeedLine(event:e,due:page.key,token:token))
                }
            }
        }
        for idx in result.indices where result[idx].token==nil && result[idx].event.kind=="homework" {
            let item=result[idx].event
            let row=SchoolRow(title:item.title,text:item.body)
            let key="event-"+item.day+"-"+(item.clock ?? "")
            result[idx].token=TaskID.make(key,row,0)
        }
        return result.sorted { $0.event.sortKey > $1.event.sortKey }
    }

    static var sample:[FeedLine] {
        let data=Example.data(period:2)
        let today=SchoolTime.key(.now)
        let yesterday=SchoolTime.key(Date.now.addingTimeInterval(-86400))
        let tomorrow=SchoolTime.key(Date.now.addingTimeInterval(86400))
        return [
            FeedLine(event:DiaryEvent(kind:"grade",day:today,title:"Алгебра",clock:"14:05",body:"Устный ответ",value:5,weight:20),subject:data[0]),
            FeedLine(event:DiaryEvent(kind:"homework",day:today,title:"Алгебра",clock:"13:50",body:Example.tasks[0].body),due:tomorrow,sampleTask:1),
            FeedLine(event:DiaryEvent(kind:"grade",day:today,title:"Физика",clock:"11:32",body:"Устный ответ",value:4,weight:20),subject:data[2]),
            FeedLine(event:DiaryEvent(kind:"homework",day:yesterday,title:"История",clock:"16:31",body:Example.tasks[1].body),due:tomorrow,sampleTask:2),
            FeedLine(event:DiaryEvent(kind:"grade",day:yesterday,title:"Геометрия",clock:"12:17",body:"Самостоятельная",value:4,weight:15),subject:data[1])
        ]
    }
}

struct DayFeed: View {
    @Environment(\.orbitEffects) private var fx
    let lines:[FeedLine]
    let demo:Bool
    @Binding var tab:Int
    @Binding var checks:Int
    @Binding var done:String
    @State private var filter=FeedFilter.all
    private var filtered:[FeedLine] {
        switch filter {
        case .all:return lines
        case .grades:return lines.filter{$0.event.kind=="grade"}
        case .tasks:return lines.filter{$0.event.kind=="homework"}
        }
    }
    private func title(_ day:String) -> String {
        let s=SchoolTime.date(day,format:"d MMMM")
        if day==SchoolTime.key(.now) {return "Сегодня, "+s}
        if day==SchoolTime.key(Date.now.addingTimeInterval(-86400)) {return "Вчера, "+s}
        if day==SchoolTime.key(Date.now.addingTimeInterval(86400)) {return "Завтра, "+s}
        return s
    }
    private func isDone(_ line:FeedLine) -> Bool {
        if let n=line.sampleTask {return (checks & (1 << n)) != 0}
        guard let t=line.token else {return false}
        return done.split(separator:",").contains(Substring(t))
    }
    private func toggle(_ line:FeedLine){
        if let id=line.sampleTask {checks ^= (1<<id);return}
        guard let token=line.token else {return}
        var set=Set(done.split(separator:",").map(String.init))
        if set.contains(token){set.remove(token)}else{set.insert(token)}
        done=set.sorted().joined(separator:",")
    }
    @ViewBuilder private func cell(_ line:FeedLine) -> some View {
        if let subject=line.subject {
            NavigationLink { SubjectScreen(subject:subject,demo:demo) } label:{
                FeedCard(line:line,checked:false,link:true)
            }.buttonStyle(OrbitPress())
        } else if line.event.kind=="grade" {
            Button {tab=1} label:{FeedCard(line:line,checked:false,link:true)}.buttonStyle(OrbitPress())
        } else if line.token != nil || line.sampleTask != nil {
            Button {
                withAnimation(fx.change){toggle(line)}
            } label:{FeedCard(line:line,checked:isDone(line),link:false)}
                .buttonStyle(OrbitPress()).accessibilityHint(isDone(line) ? "Вернуть в работу":"Отметить выполненным")
        } else {
            FeedCard(line:line,checked:false,link:false)
        }
    }
    var body: some View {
        let list=filtered
        let groups=Dictionary(grouping:list.indices,by:{list[$0].day})
        let keys=groups.keys.sorted(by:>)
        VStack(alignment:.leading,spacing:12) {
            OrbitSegments(labels:FeedFilter.allCases.map{($0,$0.rawValue)},selection:$filter)
            if list.isEmpty {
                Text("Пока нет записей").font(.subheadline).foregroundStyle(.secondary).padding(.vertical,22)
            }
            LazyVStack(alignment:.leading,spacing:10) {
                ForEach(keys,id:\.self) { day in
                    Text(title(day)).font(.headline).padding(.top,10)
                    ForEach(groups[day] ?? [],id:\.self){ i in cell(list[i]).orbitScroll() }
                }
            }.id(filter)
                .transition(fx.change == nil ? .identity:.opacity.combined(with:.offset(y:8)))
        }
    }
}

private struct FeedCard:View {
    @AppStorage("orbit.showWeights") private var showWeights=true
    @Environment(\.orbitPalette) private var palette
    let line:FeedLine
    let checked:Bool
    let link:Bool
    private var e:DiaryEvent {line.event}
    @ViewBuilder private var glyph:some View {
        if let n=e.value {
            Text(String(n)).font(.system(size:26,weight:.bold,design:.rounded))
                .foregroundStyle(Color.mark(n)).frame(width:48,height:50)
                .background(Color.mark(n).opacity(0.13),in:RoundedRectangle(cornerRadius:15))
                .accessibilityLabel("Оценка \(n)")
        }else{
            Image(systemName:"book.closed.fill")
                .font(.title3).foregroundStyle(checked ? palette.accent : palette.detail)
                .frame(width:48,height:50)
                .background(palette.detail.opacity(0.12),in:RoundedRectangle(cornerRadius:15))
        }
    }
    var body: some View {
        HStack(alignment:.top,spacing:13){
            glyph
            VStack(alignment:.leading,spacing:5){
                HStack(alignment:.firstTextBaseline,spacing:6){
                    Text(e.title).font(.headline)
                    Spacer(minLength:2)
                    if let clock=e.clock {Text(clock).font(.caption.monospacedDigit()).foregroundStyle(.secondary)}
                }
                if let body = e.kind=="grade" ? Grade.visibleWork(e.body) : e.body {
                    Text(body).strikethrough(checked).font(.subheadline).foregroundStyle(Color.primary.opacity(0.82))
                        .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }
                if showWeights, let w=e.weight {
                    Text("Вес \(Grade.display(w,scale:e.weightScale))").font(.caption.bold()).foregroundStyle(Color.mark(e.value ?? 5))
                }else if e.kind=="homework"{
                    Text(checked ? "Выполнено" : line.due.map { "К "+SchoolTime.date($0,format:"d MMMM") } ?? "Домашнее задание")
                        .font(.caption.bold()).foregroundStyle(checked ? palette.accent : palette.detail)
                }
            }
            if link {
                Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.tertiary).padding(.top,5)
            } else if line.token != nil || line.sampleTask != nil {
                CompletionMark(done:checked).padding(.top,2)
            }
        }.panel().opacity(checked ? 0.83:1)
    }
}
