import SwiftUI
import CryptoKit

enum SchoolTime {
    // Configure each format once. Never mutate a formatter while rendering.
    private static func makeFormatter(_ pattern:String, locale:String) -> DateFormatter {
        let f=DateFormatter()
        f.locale=Locale(identifier:locale)
        f.calendar=SchoolRules.calendar
        f.timeZone=SchoolRules.calendar.timeZone
        f.dateFormat=pattern
        return f
    }
    private static let iso=makeFormatter("yyyy-MM-dd",locale:"en_US_POSIX")
    static func apiDate(_ key:String)->Date? {iso.date(from:key)}
    private static let formats: [String:DateFormatter] = {
        let patterns=["d","EE","d MMM","d MMMM","d MMMM yyyy","EEEE, d MMMM","d MMMM, EEEE"]
        return Dictionary(uniqueKeysWithValues:patterns.map { ($0,makeFormatter($0,locale:"ru_RU")) })
    }()
    static func date(_ raw:String, format:String) -> String {
        guard let day=iso.date(from:raw) else {return raw}
        let f=formats[format] ?? makeFormatter(format,locale:"ru_RU")
        return f.string(from:day)
    }
    static func key(_ d: Date) -> String { iso.string(from:d) }
    static func minutes(_ d:Date) -> Int {
        let c=SchoolRules.calendar
        return c.component(.hour,from:d)*60 + c.component(.minute,from:d)
    }
    static func time(_ m:Int)->String { String(format:"%02d:%02d",m/60,m%60) }
}

struct ReadStamp: View {
    let page: SchoolPage
    var body: some View {
        if let stamp=page.updated {
            Text("Прочитано " + stamp.formatted(date:.numeric,time:.shortened))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct LiveSchedule<Notice:View>: View {
    @Environment(\.orbitEffects) private var fx
    @AppStorage(OrbitLog.scriptKey) private var scripts=false
    @Environment(\.orbitPalette) private var palette
    @Namespace private var daysGroup
    let pages: [SchoolPage]
    let homework: [SchoolPage]
    let updating: Bool
    let update: () -> Void
    let readWeek: (Bool) -> Void
    var sample=false
    var jump:Binding<String?> = .constant(nil)
    @AppStorage("orbit.showTeachers") private var teachers=true
    @AppStorage("orbit.lessonHomework") private var showHomework=true
    @ViewBuilder let notice: () -> Notice
    @State private var date:Date?
    @ScaledMetric(relativeTo:.body) private var stripHeight:CGFloat=105

    private func rangeLabel(_ keys:[String]) -> String {
        let compact=keys[0].prefix(7)==keys[6].prefix(7)
        let a=SchoolTime.date(keys[0],format:compact ? "d":"d MMM")
        return a+" – "+SchoolTime.date(keys[6],format:"d MMMM")
    }

    var body: some View {
        TimelineView(.periodic(from:.now,by:30)) { tick in
            let first=pages.map(\.key).min().flatMap(SchoolTime.apiDate)
            let window=ScheduleWindow(now:tick.date,earliest:first)
            let selected=date.flatMap {window.days.contains($0) ? $0:nil} ?? window.today
            let plan=WeeklyPlan(pages,now:tick.date)
            VStack(spacing:4) {
                calendar(window,selected:selected,plan:plan)
                    .padding(.horizontal,18).padding(.top,6)
                TabView(selection:Binding(get:{selected},set:{date=$0})) {
                    ForEach(window.days,id:\.self) { day in
                        dayPage(day,window:window,plan:plan,now:tick.date).tag(day)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode:.never))
            }
            .sensoryFeedback(.selection,trigger:selected){_,_ in fx.feedback}
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of:jump.wrappedValue,initial:true){ _,target in
            guard let target else {return}
            date=SchoolTime.apiDate(target)
            jump.wrappedValue=nil
        }
    }

    private func calendar(_ window:ScheduleWindow,selected:Date,plan:WeeklyPlan)->some View {
        let week=Binding<Date>(get:{ScheduleWindow.monday(selected)},set:{ monday in
            date=window.selection(in:monday,selected:selected)
        })
        let position=Binding<Date?>(get:{week.wrappedValue},set:{ value in
            if let value,value != week.wrappedValue {week.wrappedValue=value}
        })
        return ScrollView(.horizontal) {
            LazyHStack(spacing:0) {
                ForEach(window.mondays,id:\.self) { monday in
                    let days=ScheduleWindow.week(monday)
                    let keys=days.map(SchoolTime.key)
                    let label=rangeLabel(keys)
                    VStack(spacing:9) {
                        Text(label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Неделя " + label)
                            .accessibilityAdjustableAction { direction in
                                adjust(direction,in:window.mondays,selection:week)
                            }
                        dayStrip(days,plan:plan,selected:window.selection(in:monday,selected:selected))
                    }.padding(.horizontal,8).containerRelativeFrame(.horizontal).id(monday)
                }
            }.scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id:position,anchor:.center)
        .frame(height:max(105,min(154,stripHeight)))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.vertical,6).orbitControlSurface()
    }

    private func adjust(_ direction:AccessibilityAdjustmentDirection,in dates:[Date],selection:Binding<Date>) {
        guard let i=dates.firstIndex(of:selection.wrappedValue) else {return}
        let target=i+(direction == .increment ? 1 : -1)
        guard dates.indices.contains(target) else {return}
        withAnimation(fx.change){selection.wrappedValue=dates[target]}
    }

    private func dayPage(_ day:Date,window:ScheduleWindow,plan:WeeklyPlan,now:Date)->some View {
        let key=SchoolTime.key(day)
        let monday=ScheduleWindow.monday(day)
        let current=monday==window.currentMonday
        let label=SchoolTime.date(key,format:"EEEE, d MMMM")
        return ScrollView {
            VStack(alignment:.leading,spacing:14) {
                notice()
                HStack {
                    Heading(label.prefix(1).uppercased()+label.dropFirst())
                        .accessibilityAdjustableAction { direction in
                            adjust(direction,in:window.days,selection:Binding(get:{day},set:{date=$0}))
                        }
                    if day != window.today {
                        Button("Сегодня"){withAnimation(fx.change){date=nil}}
                            .font(.subheadline.bold()).orbitAction()
                    }
                }
                dayDetails(key,today:SchoolTime.key(window.today),now:now,plan:plan,current:current)
                if monday>=window.currentMonday && !updating && !sample {
                    Button {readWeek(!current)} label:{
                        Label(!current ? "Проверить ДЗ на следующую неделю" : (scripts ? "Проверить ДЗ с открытым сайтом" : "Обновить ДЗ через API"),systemImage:"calendar.badge.clock")
                    }.orbitAction()
                }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,18).padding(.top,10).padding(.bottom,32)
        }
    }

    @ViewBuilder private func dayDetails(_ selected:String,today:String,now:Date,plan:WeeklyPlan,current:Bool) -> some View {
        if WeeklyPlan.weekday(selected)==nil {
            Label("Выходной · уроков нет",systemImage:"sun.max.fill").panel()
        } else if let page=plan.page(for:selected) {
            let mins=SchoolTime.minutes(now)
            let isToday=today==page.key
            let projected = !sample && plan.usesTemplate(for:selected)
            let day=homework.first(where:{$0.key==selected}).map {HomeworkDay($0)}
            if !sample {
                if projected {
                    Label("Обычное расписание. Уроки на эту дату не подтверждены.",systemImage:"calendar")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let tasks=homework.first(where:{$0.key==selected}) {
                    if tasks.confirmedEmpty==true {
                        Text("На этот день заданий нет").font(.subheadline)
                    }
                    else if let stamp=tasks.updated {
                        Text("ДЗ проверено " + stamp.formatted(date:.abbreviated,time:.shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("ДЗ на этот день ещё не загружено").font(.caption).foregroundStyle(.secondary)
                }
            }
            if isToday,!projected, let next=page.rows.compactMap({$0.start}).filter({$0>mins}).min() {
                Text("До следующего урока \(next-mins) мин").font(.subheadline.bold()).foregroundStyle(palette.accent)
            }
            ForEach(page.rows.indices,id:\.self) { i in
                let row=page.rows[i]
                if let a=row.start, let b=row.end {
                    let items=day.map { d in page.assignmentIndices(at:i,from:d.page).map {d.item($0)} } ?? []
                    LessonLine(row:row,start:a,end:b,active:isToday && !projected && mins>=a && mins<b,
                               assignments:items,sample:sample,showHomework:showHomework,teachers:teachers)
                }
            }
            if let day {
                let scheduled=Set(page.rows.map {SchoolRules.name($0.title).lowercased()})
                let extra=day.page.rows.indices.filter{!scheduled.contains(SchoolRules.name(day.page.rows[$0].title).lowercased())}
                if !extra.isEmpty {
                    Heading("Другие задания на этот день")
                    ForEach(extra,id:\.self){ i in assignmentCard(day.item(i)) }
                }
            }
        } else {
            VStack(alignment:.leading,spacing:10) {
                Text(sample ? "В этот день уроков нет" : "На этот день нет сохранённых уроков").font(.headline)
                if updating {ProgressView("Обновляю расписание…").font(.footnote)}
                else if current && !sample {Button("Обновить дневник",action:update).orbitAction()}
            }.panel()
            if let tasks=homework.first(where:{$0.key==selected}), !tasks.rows.isEmpty {
                Heading("Задания на этот день")
                let day=HomeworkDay(tasks)
                ForEach(tasks.rows.indices,id:\.self) { i in assignmentCard(day.item(i)) }
            }
        }
    }

    private func assignmentCard(_ item:FileAssignment)->some View {
        HStack {
            VStack(alignment:.leading,spacing:5) {
                Text(item.row.title).font(.headline)
                Text(item.row.text ?? "").font(.subheadline).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading)
            ScheduleAttachment(item:item).id(item.id)
        }.panel()
    }
    private func dayStrip(_ days:[Date],plan:WeeklyPlan,selected:Date) -> some View {
        HStack(spacing:4) {
            ForEach(days,id:\.self) { day in
                let key=SchoolTime.key(day)
                Button {withAnimation(fx.change){date=day}} label: {
                    VStack(spacing:6) {
                        Text(SchoolTime.date(key,format:"EE")).font(.caption)
                        Text(SchoolTime.date(key,format:"d")).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                        Circle().frame(width:5,height:5).opacity(plan.contains(key) ? 1:0)
                    }.frame(maxWidth:.infinity).padding(.vertical,9)
                        .foregroundStyle(selected==day ? palette.ground : Color.primary)
                        .background {
                            if selected==day {
                                Capsule().fill(palette.accent.gradient)
                                    .matchedGeometryEffect(id:days[0],in:daysGroup)
                            }
                        }.contentShape(Capsule())
                }.accessibilityLabel(SchoolTime.date(key,format:"EEEE, d MMMM")).buttonStyle(.plain).accessibilityAddTraits(selected==day ? .isSelected:[])
            }
        }
    }

}
private struct ScheduleAttachment: View {
    @EnvironmentObject private var attachments:AttachmentIndex
    let item:FileAssignment

    var body:some View {
        if item.row.hasAttachment(savedCount:attachments.counts[item.id] ?? 0) {
            AttachmentButton(item:item)
        }
    }
}

private struct LessonLine: View {
    @Environment(\.orbitPalette) private var palette
    let row:SchoolRow
    let start:Int
    let end:Int
    let active:Bool
    let assignments:[FileAssignment]
    let sample:Bool
    let showHomework:Bool
    let teachers:Bool
    var body: some View {
        HStack(alignment:.top,spacing:12) {
            VStack(spacing:4) {
                Text(SchoolTime.time(start)).bold()
                Text(SchoolTime.time(end)).foregroundStyle(.secondary)
                if active {Text("Сейчас").font(.caption2.bold()).foregroundStyle(palette.accent)}
            }.font(.subheadline.monospacedDigit())
            Divider()
            VStack(alignment:.leading,spacing:5) {
                Text(row.title).font(.headline)
                if let room=row.room {Text("Кабинет "+room).font(.caption).foregroundStyle(.secondary)}
                if teachers,let teacher=row.teacher {
                    Text(teacher).font(.caption).foregroundStyle(.secondary)
                }
                if !assignments.isEmpty {
                    VStack(alignment:.leading,spacing:6) {
                        Label("ДЗ",systemImage:"book.closed.fill")
                            .font(.caption.bold()).foregroundStyle(palette.accent)
                            .accessibilityLabel("Домашнее задание")
                        ForEach(assignments) { item in
                            HStack(alignment:.top,spacing:6) {
                                if showHomework {
                                    Text(item.row.text ?? "")
                                        .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                        .fixedSize(horizontal:false,vertical:true)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                } else {
                                    Text("Задание").font(.subheadline)
                                }
                                if !sample {ScheduleAttachment(item:item).id(item.id)}
                            }
                        }
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(10)
                    .background(palette.accent.opacity(0.10),in:RoundedRectangle(cornerRadius:12))
                    .padding(.top,4)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.panel(active ? palette.accent.opacity(palette.light ? 0.095:0.3) : nil).orbitScroll()
    }
}
enum TaskID {
    private static let hex=Array("0123456789abcdef".utf8)
    static func tokens(for page:SchoolPage) -> [String] {
        var seen=[SchoolRow:Int]()
        return page.rows.map { row in
            let n=seen[row,default:0]
            seen[row]=n+1
            return make(page.key,row,n)
        }
    }
    static func make(_ day:String,_ row:SchoolRow,_ nth:Int)->String {
        let raw=[day,row.title,row.text ?? "",String(nth)].joined(separator:"|")
        let digest=SHA256.hash(data:Data(raw.utf8))
        var bytes=[UInt8]()
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hex[Int(byte >> 4)])
            bytes.append(hex[Int(byte & 15)])
        }
        return String(decoding:bytes,as:UTF8.self)
    }
}
struct HomeworkDay: Identifiable {
    let page:SchoolPage
    let tokens:[String]
    let alphabetical:[Int]
    var id:String {page.id}
    func item(_ i:Int)->FileAssignment {FileAssignment(id:tokens[i],day:page.key,row:page.rows[i])}
    init(_ page:SchoolPage) {
        self.page=page
        tokens=TaskID.tokens(for:page)
        alphabetical=page.rows.indices.sorted {
            page.rows[$0].title.localizedStandardCompare(page.rows[$1].title) == .orderedAscending
        }
    }
}

struct LiveTasks: View {
    @Environment(\.orbitEffects) private var fx
    @Environment(\.orbitPalette) private var palette
    @EnvironmentObject private var attachments:AttachmentIndex
    let days:[HomeworkDay]
    @State private var limit=14
    @AppStorage("orbit.done.v7") private var done = ""
    @AppStorage("orbit.tasksByName") private var byName=false
    @State private var filter=0
    private var marked:Set<String> { Set(done.split(separator:",").map(String.init)) }
    private func indices(_ day:HomeworkDay,_ completed:Set<String>)->[Int] {
        let all=byName ? day.alphabetical : Array(day.page.rows.indices)
        if filter==1 {return all.filter{!completed.contains(day.tokens[$0])}}
        if filter==2 {return all.filter{day.page.rows[$0].attachment==true || attachments.counts[day.tokens[$0]] != nil}}
        return all
    }
    var body: some View {
        let completed=marked
        let visible=days.filter {filter==0 || !indices($0,completed).isEmpty}
        VStack(alignment:.leading,spacing:12) {
            HStack {
                OrbitSegments(labels:[(0,"Все"),(1,"Осталось"),(2,"Файлы")],selection:$filter)
                Menu {
                    Picker("Порядок",selection:$byName){
                        Text("Как в дневнике").tag(false)
                        Text("По алфавиту").tag(true)
                    }
                } label:{Image(systemName:"arrow.up.arrow.down").frame(width:44,height:44)}
                .accessibilityLabel("Порядок заданий")
            }
            if visible.isEmpty {
                Label(filter==1 ? "Всё выполнено" : "Нет заданий с вложениями",systemImage:filter==1 ? "checkmark.circle":"paperclip").panel()
            }
            ForEach(visible.prefix(limit)) { day in
                let page=day.page
                let tokens=day.tokens
                HStack {
                    Heading(SchoolTime.date(page.key,format:"d MMMM, EEEE"))
                    if !tokens.isEmpty {
                        Text("\(tokens.filter{completed.contains($0)}.count)/\(tokens.count)")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(palette.detail)
                            .orbitDigits(String(tokens.filter{completed.contains($0)}.count))
                            .accessibilityLabel("Выполнено \(tokens.filter{completed.contains($0)}.count) из \(tokens.count)")
                    }
                }
                if page.confirmedEmpty==true && page.rows.isEmpty {
                    Label("Ничего не задано",systemImage:"checkmark.circle").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(indices(day,completed),id:\.self) { i in
                    let row=page.rows[i]
                    let token=tokens[i]
                    let checked=completed.contains(token)
                    HStack(alignment:.top,spacing:4) {
                    Button {
                        var set=marked
                        if checked {set.remove(token)} else {set.insert(token)}
                        withAnimation(fx.change){done=set.sorted().joined(separator:",")}
                    } label:{
                        HStack(alignment:.top,spacing:12) {
                            CompletionMark(done:checked).font(.title2)
                            VStack(alignment:.leading,spacing:7) {
                                Text(row.title).font(.headline)
                                Text(row.text ?? "").strikethrough(checked).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)

                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(OrbitPress()).accessibilityValue(checked ? "Выполнено":"Не выполнено")
                    AttachmentButton(item:day.item(i)).id(token)
                    }.panel().orbitScroll()
                }
            }
            if visible.count>limit {
                Button("Показать ещё дни") {limit+=14}.orbitAction()
                    .frame(maxWidth:.infinity)
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .animation(fx.change,value:byName)
        .onChange(of:filter){_,_ in limit=14}
    }
}
struct LiveResults:View {
    @Environment(\.orbitEffects) private var fx
    @Environment(\.orbitPalette) private var palette
    let pages:[SchoolPage]
    let subjects:[Subject]
    @Binding var quarter:Int
    @State private var year=false
    @State private var unresolvedOnly=false
    private var period:Binding<Int> {
        Binding(get:{year ? 5 : quarter},set:{ value in
            year=value==5
            if !year {quarter=value}
        })
    }
    private var titles:[String] {
        let relevant=pages.filter{$0.kind=="results"}
        let names=relevant.flatMap(\.rows).filter{$0.status != "forecast"}.map{SchoolRules.name($0.title)} + subjects.map{SchoolRules.name($0.title)}
        return Set(names).sorted{$0.localizedStandardCompare($1) == .orderedAscending}
    }
    private func cell(_ name:String,_ part:Int)->ResultCell {
        ResultCell(pages,subject:name,period:part==5 ? "year":String(part))
    }
    @ViewBuilder private func value(_ result:ResultCell) -> some View {
        if result.official,let raw=result.mark?.value,let n=Int(raw) {
            Badge(n:n).accessibilityLabel("Выставлено \(n)")
        } else if result.official,let raw=result.mark?.value {
            Text(raw).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
        } else if let mark=result.mark {
            VStack(spacing:2) {
                Text(mark.value ?? "—").font(.headline.monospacedDigit())
                Text(result.conflict != nil ? "Сверить" : "Уточнить")
                    .font(.caption2).minimumScaleFactor(0.65).lineLimit(1)
            }.foregroundStyle(result.conflict != nil ? Color.orbitWarning : palette.detail)
        } else {
            Text("—").foregroundStyle(.secondary).accessibilityLabel("Нет оценки")
        }
    }
    private func quarterCard(_ name:String)->some View {
        let result=cell(name,quarter)
        let subject=subjects.first{SchoolRules.name($0.title)==name}
        return VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6){
                Text(name).font(.headline).frame(maxWidth:.infinity,alignment:.leading)
                Text(subject?.score.weighted ?? "—").font(.body.monospacedDigit()).frame(width:74)
                value(result).frame(width:66)
            }
            if let alt=result.conflict {
                Text("В таблице года \(result.mark?.value ?? "—"), в четверти \(alt). Сверь с дневником.").font(.caption).foregroundStyle(Color.orbitWarning)
            }
        }.panel()
    }
    private func annualCard(_ name:String)->some View {
        VStack(alignment:.leading,spacing:12) {
            Text(name).font(.headline)
            HStack(alignment:.top,spacing:3) {
                ForEach(1...5,id:\.self){ part in
                    let result=cell(name,part)
                    VStack(spacing:7){
                        Text(part==5 ? "Год":"\(part) четв.").font(.caption).foregroundStyle(part==5 ? palette.accent : Color.secondary)
                        value(result)
                    }.frame(maxWidth:.infinity)
                }
            }
            ForEach(1...5,id:\.self) { part in
                if let other=cell(name,part).conflict {
                    Text("\(part==5 ? "Год":"\(part) четв.") · В другом разделе \(other). Сверь с дневником.").font(.caption).foregroundStyle(Color.orbitWarning)
                }
            }
        }.panel()
    }
    var body:some View {
        let names=titles
        let part=year ? 5:quarter
        let pending=names.filter{!cell($0,part).official}
        let count=names.count-pending.count
        let visible=unresolvedOnly ? pending:names
        VStack(alignment:.leading,spacing:12){
            OrbitSegments(labels:(1...4).map{($0,"\($0) четв.")}+[(5,"Год")],selection:period)
            if names.isEmpty {
                Label("За этот период данных пока нет",systemImage:"calendar").panel()
            } else {
                VStack(alignment:.leading,spacing:7){
                    Text(year ? "Годовые оценки" : "\(quarter) четверть").font(.title3.bold())
                    HStack {
                        Text("Выставлено \(count) из \(names.count)").font(.subheadline).foregroundStyle(palette.accent)
                        Spacer()
                        Button(unresolvedOnly ? "Показать все":"Без итога · \(pending.count)") {withAnimation(fx.change){unresolvedOnly.toggle()}}
                            .font(.caption.bold()).orbitAction().disabled(pending.isEmpty && !unresolvedOnly)
                    }
                    ProgressView(value:Double(count),total:Double(names.count))
                    Text("Цветом выделены выставленные оценки. «Уточнить» — статус неизвестен. Прочерк — нет данных.")
                        .font(.caption).foregroundStyle(.secondary)
                }.orbitHighlight()
                if visible.isEmpty {Label("Все итоги выставлены",systemImage:"checkmark.circle.fill").panel()}
                else if !year {
                    HStack(spacing:6) {
                        Text("Предмет").frame(maxWidth:.infinity,alignment:.leading)
                        Text("Средний").frame(width:74)
                        Text("Итог").frame(width:66)
                    }.font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal,16)
                }
                ForEach(visible,id:\.self){ name in
                    if year {annualCard(name).orbitScroll()} else {quarterCard(name).orbitScroll()}
                }
            }
        }
    }
}
