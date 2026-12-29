import SwiftUI

struct OrbitPalette: Equatable {
    let hue: Double
    let base: Int
    var saturation:Double=OrbitPalette.defaultSaturation
    var light=false
    static let blue=0.592
    static let defaultSaturation=0.62

    static func migrateAccent(_ defaults:UserDefaults) {
        let key="orbit.color.blueDefault.v1"
        guard !defaults.bool(forKey:key) else {return}
        let old=defaults.object(forKey:"orbit.color.hue") as? Double
        if old==0.46 {defaults.set(blue,forKey:"orbit.color.hue")}
        if old==nil || old==0.46 {
            if defaults.double(forKey:"orbit.color.saturation")==0.46 {
                defaults.set(defaultSaturation,forKey:"orbit.color.saturation")
            }
        } else if defaults.object(forKey:"orbit.color.saturation")==nil {
            defaults.set(0.46,forKey:"orbit.color.saturation")
        }
        defaults.set(true,forKey:key)
    }
    static let choices:[(name:String,hue:Double)]=[
        ("Синий",blue),("Небо",0.56),("Сирень",0.72),
        ("Роза",0.93),("Персик",0.055),("Золото",0.12)
    ]
    // Limit perceived brightness on white even for a custom yellow or cyan.
    private func ink(_ h:Double,_ s:Double)->Color {
        let c=UIColor(hue:h,saturation:s,brightness:1,alpha:1)
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0
        c.getRed(&r,green:&g,blue:&b,alpha:nil)
        let level=sqrt(0.213*r*r + 0.715*g*g + 0.072*b*b)
        return Color(hue:h,saturation:s,brightness:min(0.77,0.355/level))
    }
    var accent: Color { light ? ink(hue,0.38+0.68*saturation) : Color(hue:hue,saturation:saturation,brightness:0.98) }
    var detail: Color {
        let h=(hue+0.15).truncatingRemainder(dividingBy:1)
        return light ? ink(h,0.66) : Color(hue:h,saturation:0.28,brightness:1)
    }
    var ground: Color {
        if light {return Color(red:0.965,green:0.974,blue:0.995)}
        switch base {
        case 1:return .black
        case 2:return Color(white:0.085)
        default:return Color(red:0.025,green:0.029,blue:0.045)
        }
    }
    var tile: Color {
        if light {return .white}
        switch base {
        case 1:return Color(white:0.085)
        case 2:return Color(white:0.15)
        default:return Color(hue:hue,saturation:0.18,brightness:0.145)
        }
    }
}
private enum OrbitPaletteKey: EnvironmentKey {
    static let defaultValue=OrbitPalette(hue:OrbitPalette.blue,base:0)
}
extension EnvironmentValues {
    var orbitPalette:OrbitPalette {
        get { self[OrbitPaletteKey.self] }
        set { self[OrbitPaletteKey.self]=newValue }
    }
}

struct ThemedDiary:View {
    private var effects=EffectPreferences()
    @AppStorage("orbit.color.hue") private var hue=OrbitPalette.blue
    @AppStorage("orbit.color.saturation") private var saturation=OrbitPalette.defaultSaturation
    @AppStorage("orbit.color.base") private var base=0
    @AppStorage("orbit.color.light") private var light=false
    var body: some View {
        let palette=OrbitPalette(hue:hue,base:base,saturation:saturation,light:light)
        Diary().preferredColorScheme(light ? .light:.dark)
            .environment(\.orbitEffects,effects.value)
            .environment(\.orbitPalette,palette).tint(palette.accent)
            .environment(\.locale,Locale(identifier:"ru_RU"))
    }
}

struct AppearanceSettings: View {
    private var effects=EffectPreferences()
    @AppStorage("orbit.homeLesson") private var homeLesson=true
    @AppStorage("orbit.homeScore") private var homeScore=true
    @AppStorage("orbit.scoreFirst") private var scoreFirst=false
    @AppStorage("orbit.color.hue") private var hue=OrbitPalette.blue
    @AppStorage("orbit.color.saturation") private var saturation=OrbitPalette.defaultSaturation
    @AppStorage("orbit.color.base") private var base=0
    @AppStorage("orbit.color.light") private var light=false
    @AppStorage("orbit.density") private var density=1
    @AppStorage("orbit.roundness") private var roundness=22.0
    @AppStorage("orbit.showWeights") private var weights=true
    @AppStorage("orbit.showTeachers") private var teachers=true
    @AppStorage("orbit.lessonHomework") private var homework=true
    @AppStorage("orbit.outline") private var outline=false
    private var palette:OrbitPalette {OrbitPalette(hue:hue,base:base,saturation:saturation,light:light)}
    private var title:String {
        OrbitPalette.choices.first { abs($0.hue-hue)<0.001 }?.name ?? "Свой оттенок"
    }
    var body: some View {
        Section {
            Picker("Тема",selection:$light) {
                Text("Светлая").tag(true)
                Text("Тёмная").tag(false)
            }.pickerStyle(.segmented)
            NavigationLink { EffectsScreen() } label:{
                Label("Стекло и движение",systemImage:"square.3.layers.3d")
            }
        }
        Section("Оформление") {
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Label("Цвет акцента",systemImage:"paintpalette")
                    Spacer()
                    Text(title).font(.subheadline).foregroundStyle(palette.accent)
                }
                HStack(spacing:0) {
                    ForEach(OrbitPalette.choices.indices,id:\.self) { i in
                        let item=OrbitPalette.choices[i]
                        let selected=abs(item.hue-hue)<0.001
                        Button {withAnimation(effects.value.change){hue=item.hue}} label: {
                            Circle().fill(OrbitPalette(hue:item.hue,base:base,saturation:saturation,light:light).accent)
                                .frame(width:31,height:31)
                                .overlay {
                                    if selected {Image(systemName:"checkmark").font(.subheadline.bold()).foregroundStyle(palette.ground)}
                                }.frame(maxWidth:.infinity,minHeight:44)
                        }.buttonStyle(.plain).accessibilityLabel(item.name)
                            .accessibilityValue(selected ? "Выбрано":"")
                    }
                }
                Slider(value:$hue,in:0...1).tint(palette.accent).accessibilityLabel("Свой оттенок")
                HStack {
                    Text("Насыщенность").font(.subheadline)
                    Slider(value:$saturation,in:0.15...0.75,step:0.01)
                        .accessibilityLabel("Насыщенность акцента")
                }
                if !light { Picker("Фон",selection:$base) {
                    Text("Ночь").tag(0)
                    Text("Чёрный").tag(1)
                    Text("Графит").tag(2)
                }.pickerStyle(.segmented) }
            }
        }
        Section("Карточки") {
            Picker("Плотность",selection:$density) {
                Text("Плотно").tag(0)
                Text("Обычно").tag(1)
                Text("Свободно").tag(2)
            }.pickerStyle(.segmented)
            HStack {
                Text("Скругление")
                Slider(value:$roundness,in:6...30,step:2)
            }
            Toggle("Контрастные границы",isOn:$outline)
            HStack(spacing:10) {
                Image(systemName:"calendar").foregroundStyle(palette.accent)
                Text("Расписание").font(.subheadline.bold())
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(palette.detail)
            }.panel().padding(10).background(palette.ground,in:RoundedRectangle(cornerRadius:roundness))
        }
        Section("Главная") {
            Toggle("Ближайший урок и ДЗ",isOn:$homeLesson)
            Toggle("Средний балл",isOn:$homeScore)
            if homeLesson && homeScore {
                Picker("Первая карточка",selection:$scoreFirst) {
                    Text("Урок").tag(false)
                    Text("Средний балл").tag(true)
                }
            }
        }
        Section("Подробности") {
            Toggle("Вес каждой работы",isOn:$weights)
            Toggle("Учителя в расписании",isOn:$teachers)
            Toggle("Текст ДЗ под уроком",isOn:$homework)
        }
        Section {
            Button("Вернуть стандартное оформление") {
                effects.reset();light=false;saturation=OrbitPalette.defaultSaturation;hue=OrbitPalette.blue;base=0;density=1;roundness=22
                weights=true;teachers=true;homework=true;outline=false
                homeLesson=true;homeScore=true;scoreFirst=false
            }
        }
    }
}

// Keep the preferences separate from the effective values imposed by iOS.
private struct EffectPreferences:DynamicProperty {
    @AppStorage("orbit.fx.glass") var glass=2
    @AppStorage("orbit.fx.tint") var tint=0.16
    @AppStorage("orbit.fx.light") var light=0.55
    @AppStorage("orbit.fx.motion") var motion=true
    @AppStorage("orbit.fx.speed") var speed=1.0
    @AppStorage("orbit.fx.bounce") var bounce=0.20
    @AppStorage("orbit.fx.scroll") var scroll=true
    @AppStorage("orbit.fx.press") var press=true
    @AppStorage("orbit.fx.selection") var selection=true
    @AppStorage("orbit.fx.numbers") var numbers=true
    @AppStorage("orbit.fx.feedback") var feedback=true
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.accessibilityReduceTransparency) var opaque
    var value:OrbitEffects {
        OrbitEffects(glass:opaque ? 0:glass,tint:tint,light:opaque ? 0:light,
                     enabled:motion && !reduced,speed:speed,bounce:bounce,
                     scroll:scroll,press:press,selection:selection,numbers:numbers,feedback:feedback)
    }
    func reset(){
        glass=2;tint=0.16;light=0.55;motion=true;speed=1;bounce=0.20
        scroll=true;press=true;selection=true;numbers=true;feedback=true
    }
}

struct OrbitEffects:Equatable {
    let glass:Int
    let tint,light:Double
    let enabled:Bool
    let speed,bounce:Double
    let scroll,press,selection,numbers,feedback:Bool
    func spring(_ duration:Double=0.32) -> Animation? {
        enabled ? .spring(duration:duration/max(0.5,speed),bounce:bounce) : nil
    }
    var change:Animation? {selection ? spring():nil}
    var tick:Animation? {numbers ? spring(0.36):nil}
}
private enum EffectsKey:EnvironmentKey {
    static let defaultValue=OrbitEffects(glass:0,tint:0,light:0,enabled:false,speed:1,bounce:0,
                                        scroll:false,press:false,selection:false,numbers:false,feedback:false)
}
extension EnvironmentValues {
    var orbitEffects:OrbitEffects {
        get {self[EffectsKey.self]}
        set {self[EffectsKey.self]=newValue}
    }
}

struct OrbitBackdrop:View {
    @Environment(\.orbitPalette) private var palette
    @Environment(\.orbitEffects) private var fx
    var phase=0
    var body:some View {
        ZStack {
            palette.ground
            if palette.light {
                // A fixed blue wash keeps paper white regardless of the chosen dark base.
                LinearGradient(colors:[.white,Color(red:0.949,green:0.965,blue:0.996)],
                               startPoint:UnitPoint(x:0.28,y:0),endPoint:UnitPoint(x:0.72,y:1))
                GeometryReader { proxy in
                    RadialGradient(colors:[Color(red:0.082,green:0.349,blue:0.718).opacity(0.085),.clear],
                                   center:UnitPoint(x:0.08,y:0),startRadius:0,
                                   endRadius:max(340,proxy.size.height*0.62))
                }
            } else if fx.light>0 && palette.base != 1 {
                RadialGradient(colors:[palette.accent.opacity(0.36*fx.light),.clear],
                               center:UnitPoint(x:phase.isMultiple(of:2) ? 0.06:0.94,y:0.04),
                               startRadius:0,endRadius:410)
                RadialGradient(colors:[palette.detail.opacity(0.24*fx.light),.clear],
                               center:UnitPoint(x:phase.isMultiple(of:2) ? 1:0,y:0.64),
                               startRadius:0,endRadius:340)
            }
        }.animation(fx.change,value:phase).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct OrbitSurface:ViewModifier {
    @Environment(\.orbitPalette) private var palette
    @Environment(\.orbitEffects) private var fx
    let radius:Double
    let color:Color?
    let featured:Bool
    let outline:Bool
    @State private var entered=false
    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        let glass=fx.glass == 2 || (featured && fx.glass == 1)
        let tint=(color ?? palette.accent).opacity(fx.tint*(featured ? 1:0.36)*(palette.light ? 0.38:1))
        content.background {
            ZStack {
                if glass {
                    #if compiler(>=6.2)
                    if #available(iOS 26.0,*) {
                        shape.fill(.clear).glassEffect(.regular.tint(tint),in:shape)
                    } else {shape.fill(.thinMaterial).overlay(shape.fill(tint))}
                    #else
                    shape.fill(.thinMaterial).overlay(shape.fill(tint))
                    #endif
                } else {
                    shape.fill(palette.tile)
                    if let color {shape.fill(color)}
                }
                if glass {shape.fill(palette.light ? Color.white.opacity(0.74):Color.black.opacity(featured ? 0.13:0.16))}
                if featured {
                    LinearGradient(colors:[palette.accent.opacity(palette.light ? 0.075:0.14),.clear,palette.detail.opacity(0.08)],
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
                        .clipShape(shape)
                    Canvas { context,size in
                        context.translateBy(x:size.width*0.89,y:size.height*0.35)
                        context.rotate(by:.degrees(-31))
                        for r in [64.0,88.0,112.0] {
                            let path=Path(ellipseIn:CGRect(x:-r,y:-r*0.52,width:2*r,height:r*1.04))
                            context.stroke(path,with:.color(palette.accent.opacity(0.18)),lineWidth:1)
                        }
                        context.fill(Path(ellipseIn:CGRect(x:-4,y:41.76,width:8,height:8)),
                                     with:.color(palette.accent.opacity(0.6)))
                    }
                    .rotationEffect(.degrees(entered || fx.change == nil ? 0:-18),anchor:UnitPoint(x:0.89,y:0.35))
                    .opacity(entered || fx.change == nil ? 1:0)
                    .clipShape(shape)
                    .onAppear {withAnimation(fx.selection ? fx.spring(0.62):nil){entered=true}}
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay {
            shape.strokeBorder(palette.light ? Color.indigo.opacity(outline ? 0.4:0.09):Color.white.opacity(outline ? 0.32 : (glass ? 0.03:0.07)),lineWidth:1)
                .allowsHitTesting(false)
        }
        .contentShape(shape)
    }
}

struct OrbitPanel:ViewModifier {
    @AppStorage("orbit.density") private var density=1
    @AppStorage("orbit.roundness") private var roundness=22.0
    @AppStorage("orbit.outline") private var outline=false
    let color:Color?
    var featured=false
    func body(content:Content)->some View {
        content.padding(density==0 ? 10 : (density==2 ? 20:16)).frame(maxWidth:.infinity,alignment:.leading)
            .modifier(OrbitSurface(radius:roundness,color:color,featured:featured,outline:outline))
    }
}

struct OrbitPress:ButtonStyle {
    @Environment(\.orbitEffects) private var fx
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .scaleEffect(configuration.isPressed && fx.enabled && fx.press ? 0.974:1)
            .opacity(configuration.isPressed ? 0.83:1)
            .animation(fx.press ? fx.spring(configuration.isPressed ? 0.13:0.29):nil,value:configuration.isPressed)
    }
}

private struct OrbitActionStyle:ViewModifier {
    @Environment(\.orbitEffects) private var fx
    @ViewBuilder func body(content:Content)->some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0,*),fx.glass>0 {content.buttonStyle(.glass)}
        else {content.buttonStyle(.bordered)}
        #else
        content.buttonStyle(.bordered)
        #endif
    }
}
private struct OrbitScrolling:ViewModifier {
    @Environment(\.orbitEffects) private var fx
    @ViewBuilder func body(content:Content)->some View {
        if fx.enabled && fx.scroll {
            content.scrollTransition(.interactive(timingCurve:.easeOut),axis:.vertical) { view,phase in
                view.scaleEffect(phase.isIdentity ? 1:0.955).opacity(phase.isIdentity ? 1:0.64)
            }
        } else {content}
    }
}
private struct OrbitDigits:ViewModifier {
    @Environment(\.orbitEffects) private var fx
    let value:String
    func body(content:Content)->some View {
        content.contentTransition(fx.tick == nil ? .identity:.numericText())
            .animation(fx.tick,value:value)
    }
}
struct CompletionMark:View {
    @Environment(\.orbitEffects) private var fx
    @Environment(\.orbitPalette) private var palette
    let done:Bool
    var body:some View {
        Image(systemName:done ? "checkmark.circle.fill":"circle")
            .foregroundStyle(done ? palette.accent:Color.secondary)
            .contentTransition(fx.change == nil ? .identity:.symbolEffect(.replace))
            .symbolEffect(.bounce,options:.speed(fx.speed),value:fx.change == nil ? false:done)
            .accessibilityHidden(true)
            .sensoryFeedback(.selection,trigger:done){_,_ in fx.feedback}
    }
}
extension View {
    func orbitAction()->some View {modifier(OrbitActionStyle())}
    func orbitHighlight()->some View {modifier(OrbitPanel(color:nil,featured:true))}
    func orbitControlSurface()->some View {
        modifier(OrbitSurface(radius:20,color:nil,featured:false,outline:false))
    }
    func orbitScroll()->some View {modifier(OrbitScrolling())}
    func orbitDigits(_ text:String)->some View {modifier(OrbitDigits(value:text))}
}

private struct EffectsScreen:View {
    @Environment(\.orbitPalette) private var palette
    @Environment(\.orbitEffects) private var fx
    private var prefs=EffectPreferences()
    @State private var done=false
    var body:some View {
        VStack(spacing:0) {
            Button {withAnimation(fx.change){done.toggle()}} label:{
                HStack(spacing:12) {
                    CompletionMark(done:done).font(.title)
                    VStack(alignment:.leading,spacing:4) {
                        Text("Алгебра").font(.headline)
                        Text(done ? "Выполнено":"Отметить задание").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(done ? "3/3":"2/3").font(.title2.bold().monospacedDigit())
                        .foregroundStyle(palette.accent).orbitDigits(done ? "3":"2")
                }.orbitHighlight()
            }.buttonStyle(OrbitPress()).padding(.horizontal,18).padding(.vertical,8)
                .accessibilityHint("Предпросмотр. Не меняет задания в дневнике.")
            Form {
                Section {
                    Picker("Стекло",selection:prefs.$glass) {
                        Text("Выкл.").tag(0)
                        Text("Акценты").tag(1)
                        Text("Карточки").tag(2)
                    }.pickerStyle(.segmented)
                    if prefs.glass>0 {
                        slider("Цвет стекла",prefs.$tint,0...0.45,0.01)
                    }
                    if palette.base != 1 {slider("Свечение фона",prefs.$light,0...1,0.05)}
                } header:{ Text("Liquid Glass") } footer:{
                    if prefs.opaque {Text("В iOS включено снижение прозрачности. Стекло и свечение скрыты.")}
                    else if #available(iOS 26.0,*) {Text("В режиме «Акценты» стекло остаётся на основных кнопках и выделенных карточках.")}
                    else {Text("На этой версии iOS вместо Liquid Glass используется матовый материал.")}
                }
                Section {
                    Toggle("Анимации",isOn:prefs.$motion)
                    if prefs.motion {
                        Group {
                            slider("Скорость",prefs.$speed,0.6...1.6,0.1)
                            slider("Упругость",prefs.$bounce,0...0.45,0.05)
                            Toggle("Нажатия на карточки",isOn:prefs.$press)
                            Toggle("Переходы и отметки",isOn:prefs.$selection)
                            Toggle("Прокрутка списков",isOn:prefs.$scroll)
                            Toggle("Смена чисел",isOn:prefs.$numbers)
                        }.disabled(prefs.reduced)
                    }
                } footer:{
                    if prefs.reduced {Text("В iOS включено уменьшение движения. Анимации «Орбиты» отключены.")}
                }
                Section {
                    Toggle("Тактильный отклик",isOn:prefs.$feedback)
                    Button("Сбросить эффекты"){prefs.reset()}
                }
            }.scrollContentBackground(.hidden)
        }.background(OrbitBackdrop(phase:done ? 1:0).ignoresSafeArea())
            .navigationTitle("Стекло и движение").navigationBarTitleDisplayMode(.inline)
    }
    private func slider(_ label:String,_ binding:Binding<Double>,_ range:ClosedRange<Double>,_ step:Double)->some View {
        VStack(spacing:4) {
            HStack {
                Text(label)
                Spacer()
                Text(binding.wrappedValue,format:.percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(palette.accent)
            }
            Slider(value:binding,in:range,step:step).accessibilityLabel(label)
                .accessibilityValue(Text(binding.wrappedValue,format:.percent.precision(.fractionLength(0))))
        }
    }
}

struct OrbitSegments<Value:Hashable>:View {
    @Environment(\.orbitEffects) private var fx
    @Environment(\.orbitPalette) private var palette
    @Namespace private var group
    let labels:[(Value,String)]
    @Binding var selection:Value
    var body:some View {
        HStack(spacing:2) {
            ForEach(labels.indices,id:\.self) { i in
                let selected=selection==labels[i].0
                Button {
                    withAnimation(fx.change) {selection=labels[i].0}
                } label:{
                    Text(labels[i].1).font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center).minimumScaleFactor(0.82)
                        .foregroundStyle(selected ? palette.ground : .primary)
                        .frame(maxWidth:.infinity,minHeight:38)
                        .background {
                            if selected {
                                Capsule().fill(palette.accent.gradient)
                                    .matchedGeometryEffect(id:"selection",in:group)
                            }
                        }.contentShape(Capsule())
                }.buttonStyle(OrbitPress())
                    .accessibilityAddTraits(selected ? .isSelected:[])
            }
        }.padding(4).orbitControlSurface()
            .sensoryFeedback(.selection,trigger:selection){_,_ in fx.feedback}
    }
}
