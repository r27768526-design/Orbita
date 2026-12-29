import SwiftUI
import Charts

struct SubjectScreen: View {
    @Environment(\.orbitPalette) private var palette
    @AppStorage("orbit.showWeights") private var showWeights=true
    let subject: Subject
    let demo: Bool
    @State private var calculator = false
    private struct Sample: Identifiable {
        let id: Int
        let y: Double
    }
    private var line: [Sample] {
        let history=Array(subject.grades.filter(\.validWeight).reversed())
        var p=0, w=0
        let factor=subject.score.scale
        return history.enumerated().map { index,g in
            let weight=g.validWeight ? g.weight*(factor/g.scale) : 0
            p += weight*g.value
            w += weight
            return Sample(id:index+1,y:Double(p)/Double(max(1,w)))
        }
    }
    private var s:Score {subject.score}
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                Text("\(demo ? "Пример":"Моя школа")   •   \(subject.period) четверть   •   Работ \(s.count)").font(.subheadline).foregroundStyle(.secondary)
                if !demo {Text("Прочитано \(subject.updated.formatted(date:.numeric,time:.shortened)). Сверь список с сайтом.").font(.caption).foregroundStyle(palette.detail)}
                if subject.grades.contains(where:{$0.weightMissing==true}) {
                    Text("Работы без указанного веса видны в списке и не участвуют в среднем балле.").font(.footnote).foregroundStyle(palette.detail)
                }
                metric("Средний балл",s.weighted,s.weights==0 ? "Нет данных о весах" : "\(Grade.display(s.points,scale:s.scale)) ÷ \(Grade.display(s.weights,scale:s.scale))",palette.accent)
                Button { calculator=true } label: {
                    Label("Калькулятор оценок", systemImage:"plus.forwardslash.minus").font(.headline)
                        .padding(.vertical,8).frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).tint(palette.accent).foregroundStyle(palette.ground)
                VStack(alignment:.leading,spacing:12) {
                    Text("Средний после каждой работы").font(.headline)
                    Chart(line) { point in
                        LineMark(x:.value("Работа",point.id), y:.value("Средний",point.y))
                            .foregroundStyle(palette.accent)
                        PointMark(x:.value("Работа",point.id), y:.value("Средний",point.y))
                            .foregroundStyle(palette.accent).symbolSize(24)
                    }.chartYScale(domain:1...5.1).chartXAxis(.hidden).frame(height:135)
                    Text("Слева ранние работы, справа последние.").font(.caption).foregroundStyle(.secondary)
                }.panel()
                Heading("Работы")
                ForEach(subject.grades.indices,id:\.self) { i in
                    let g=subject.grades[i]
                    HStack(spacing:13) {
                        Badge(n:g.value)
                        VStack(alignment:.leading,spacing:4){
                            if let work=Grade.visibleWork(g.work) {
                                Text(work).font(.subheadline.bold())
                                if let date=g.date {Text(date).font(.caption).foregroundStyle(.secondary)}
                            } else {
                                Text(g.date ?? "Работа № \(subject.grades.count-i)").font(.subheadline.bold())
                            }
                        }
                        Spacer()
                        if showWeights {Text(g.weightMissing==true ? "Вес не указан" : "Вес \(Grade.display(g.weight,scale:g.scale))").font(.subheadline).foregroundStyle(palette.detail)}
                    }.panel().orbitScroll()
                }
            }.padding(18)
        }.background(OrbitBackdrop().ignoresSafeArea()).navigationTitle(subject.title)
            .navigationBarTitleDisplayMode(.inline).sheet(isPresented:$calculator){Calculator(subject:subject)}
    }
    private func metric(_ label:String,_ number:String,_ formula:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).font(.subheadline)
            Text(number).font(.system(size:32,weight:.bold,design:.rounded)).foregroundStyle(color)
            Text(formula).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }.orbitHighlight()
    }
}

struct Calculator: View {
    @Environment(\.orbitEffects) private var fx
    @Environment(\.orbitPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let subject:Subject
    @State private var added:[Grade]=[]
    @State private var value=5
    @State private var weight=15
    @State private var target=470
    private var trial:Score {Score(subject.grades+added)}
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        VStack(alignment:.leading){
                            Text("Сейчас").foregroundStyle(.secondary)
                            Text(subject.score.weighted).font(.title.bold())
                        }
                        Spacer()
                        Image(systemName:"arrow.right")
                        Spacer()
                        VStack(alignment:.trailing){
                            Text("По сценарию").foregroundStyle(.secondary)
                            Text(trial.weighted).font(.title.bold()).foregroundStyle(palette.accent).orbitDigits(trial.weighted)
                        }
                    }.orbitHighlight()
                    VStack(alignment:.leading,spacing:16) {
                        Text("Будущая оценка").font(.headline)
                        Picker("Оценка",selection:$value) {
                            ForEach(1...5,id:\.self){ Text("\($0)").tag($0) }
                        }.pickerStyle(.segmented)
                        Stepper("Вес   \(weight)",value:$weight,in:1...1000)
                        HStack{
                            ForEach([1,5,10,15,20,30],id:\.self) { n in
                                Button("\(n)"){weight=n}.orbitAction().controlSize(.small)
                            }
                        }
                        Button("Добавить в сценарий") {
                            withAnimation(fx.change){added.append(Grade(value:value,weight:weight))}
                        }.buttonStyle(.borderedProminent).foregroundStyle(palette.ground).disabled(added.count>=100)
                        if !added.isEmpty {
                            Text(added.map{"\($0.value)×\($0.weight)"}.joined(separator:"   ")).font(.caption.bold())
                            HStack {
                                Button("Отменить"){_ = added.popLast()}
                                Spacer()
                                Button("Сбросить",role:.destructive){added=[]}
                            }
                        }
                    }.panel()
                    VStack(alignment:.leading,spacing:11) {
                        Text("Цель по среднему").font(.headline)
                        Stepper(Score.format(target,100),value:$target,in:100...500,step:1)
                        HStack {
                            ForEach([400,450,470,500],id:\.self) { n in
                                Button(Score.format(n,100)){target=n}.orbitAction().controlSize(.small)
                            }
                        }
                        Divider()
                        Text(trial.fives(target:target,weight:weight)).font(.headline).foregroundStyle(palette.accent)
                        Text("Вес каждой пятёрки — \(weight). Учитываются добавленные оценки. Сравнение с целью идёт до округления.").font(.caption).foregroundStyle(.secondary)
                    }.panel()
                    Text("Сценарий не меняет школьные данные. После закрытия он сбросится.").font(.footnote).foregroundStyle(.secondary)
                }.padding(18)
            }.background(OrbitBackdrop().ignoresSafeArea()).navigationTitle("Калькулятор").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.topBarTrailing){Button("Готово"){dismiss()}}}
        }
    }
}

struct Timetable<Notice:View>: View {
    @ViewBuilder let notice: () -> Notice
    private let starts=[510,565,625,690,745]
    var body: some View {
        let now=Date()
        LiveSchedule(pages:exampleWeeks(now),homework:exampleTasks(now),updating:false,
                     update:{},readWeek:{ _ in },sample:true,notice:notice)
    }
    private func exampleWeeks(_ now:Date) -> [SchoolPage] {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(identifier:"Europe/Moscow") ?? .current
        let back=(c.component(.weekday,from:now)+5)%7
        return (0..<14).compactMap { offset -> SchoolPage? in
            let subjects=Example.plan[offset%7]
            guard !subjects.isEmpty else {return nil}
            let day=SchoolTime.key(now.addingTimeInterval(Double(offset-back)*86400))
            let rows=subjects.indices.map { index in
                SchoolRow(title:subjects[index],start:starts[index],end:starts[index]+45,room:Example.rooms[index])
            }
            return SchoolPage(kind:"lessons",key:day,rows:rows)
        }
    }
    private func exampleTasks(_ now:Date) -> [SchoolPage] {
        Dictionary(grouping:Example.tasks,by:{ $0.days }).map { offset,items in
            let day=SchoolTime.key(now.addingTimeInterval(Double(offset)*86400))
            let rows=items.map { SchoolRow(title:$0.title,text:$0.body) }
            return SchoolPage(kind:"tasks",key:day,rows:rows)
        }
    }
}
