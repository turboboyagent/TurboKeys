import AppKit
import SwiftUI

final class Editor: ObservableObject {
    let bindings:Bindings
    @Published var names:[String]
    @Published var selection:Int?
    @Published var conflict:(other:Int,code:Int)?
    @Published var velocity:Int
    @Published var labels:Bool
    weak var surface:PlayingSurface?
    init(_ panel:PlayingSurface) {
        surface=panel;bindings=panel.bindings
        velocity=panel.model.velocity
        labels=panel.printLayer.labelsVisible
        names=panel.printLayer.names
    }
    func update() {
        names=bindings.keys.map(KeyLegend.label)
        surface?.reloadLabels()
        selection=nil;conflict=nil
    }
    func capture(_ code:Int) {
        guard let i=selection else {return}
        if code==53 {selection=nil;conflict=nil;return}
        if let other=bindings.keys.firstIndex(of:code),other != i {
            conflict=(other,code)
        } else {
            bindings.assign(i,code:code);update()
        }
    }
    func swap() {
        if let c=conflict, let i=selection {bindings.assign(i,code:c.code);update()}
    }
    func changeVelocity(_ value:Int) {
        velocity=value

        surface?.model.setVelocity(value)
    }
    func toggleLabels() {
        UserDefaults.standard.set(!labels,forKey:"hideLetters")
        surface?.printLayer.labelsVisible=labels
        surface?.needsDisplay=true
    }
}

final class MapWindow:NSWindow {
    var editor:Editor?
    override func sendEvent(_ e:NSEvent) {
        if let editor,editor.selection != nil,e.type == .keyDown,
            e.modifierFlags.intersection([.command,.control,.option]).isEmpty {
            if !e.isARepeat {editor.capture(Int(e.keyCode))}
            return
        }
        super.sendEvent(e)
    }
}

struct Assignments:View {
    @ObservedObject var editor:Editor
    @ObservedObject private var language = LanguageSettings.shared
    @State private var confirm=false
    private func group(_ title:String,_ range:Range<Int>,columns:Int) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:columns),spacing:6) {
                ForEach(range,id:\.self) { i in
                    Button {
                        editor.conflict=nil
                        editor.selection=editor.selection==i ? nil : i
                    } label: {
                        HStack(spacing:3) {
                            Text((25...32).contains(i) ? String(i-24) : Action.title(i)).foregroundStyle(.secondary)
                            Spacer(minLength:0)
                            Text(editor.selection == i ? "…" : editor.names[i])
                                .font(.system(size:12,weight:.bold,design:.rounded))
                        }.lineLimit(1).minimumScaleFactor(0.7)
                         .padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:31)
                         .background(editor.selection==i ? Color.accentColor.opacity(0.3) : Color.primary.opacity(0.06),
                                     in:RoundedRectangle(cornerRadius:6))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(L("Keyboard and Controls", "Клавиши и управление")).font(.title2.bold())
                Spacer()
                Picker(L("Language", "Язык"),selection:Binding(get:{language.choice},set:language.select)) {
                    ForEach(AppLanguage.allCases,id:\.self) { Text($0.name).tag($0) }
                }.frame(width:205)
                Divider().frame(height:18)
                Toggle(L("Key Labels", "Подписи"),isOn:$editor.labels).onChange(of:editor.labels) { _,_ in editor.toggleLabels() }
            }
            HStack {
                Text(L("Velocity", "Сила удара"))
                Picker("",selection:Binding(get:{editor.velocity},set:{editor.changeVelocity($0)})) {
                    Text(L("Soft", "Тихо")).tag(60);Text(L("Medium", "Средне")).tag(90);Text(L("Loud", "Громко")).tag(115)
                }.pickerStyle(.segmented).frame(width:268)
                Spacer()
                Text(L("Esc releases all notes", "Esc снимает все ноты")).foregroundStyle(.secondary)
            }
            group(L("Notes", "Ноты"),0..<25,columns:8)
            group(L("Pads", "Пэды"),25..<33,columns:8)
            group(L("Panel", "Панель"),33..<Action.codes.count,columns:5)
            HStack {
                if let i=editor.selection {
                    if let c=editor.conflict {
                        Text(L("“\(editor.names[c.other])” is assigned to “\(Action.title(c.other))”.", "«\(editor.names[c.other])» уже играет «\(Action.title(c.other))»."))
                        Button(L("Swap Keys", "Поменять местами")) {editor.swap()}
                    } else {Text(L("Press a new key for “\(Action.title(i))”.", "Нажми новую кнопку для «\(Action.title(i))»."))}
                    Button(L("Cancel", "Отмена")) {editor.selection=nil;editor.conflict=nil}
                } else {
                    Text(L("Select an action, then press a key on your keyboard. Changes are saved automatically.", "Выбери назначение и нажми кнопку на клавиатуре. Изменения сохраняются сразу."))
                }
                Spacer()
            }.padding(.horizontal,12).frame(height:43)
                .background(Color.accentColor.opacity(0.10),in:RoundedRectangle(cornerRadius:9))
            Text(L("Scroll over a knob to adjust it. Hold ⌥ for finer control or double-click to reset. Press ⌘D for pad sounds or ⌘L for tracks. Option-click a pad to choose a sound for it.", "Колесо над ручкой меняет звук, с ⌥ шаг меньше. Двойной щелчок сбрасывает параметр. ⌘D открывает звуки пэдов, ⌘L — дорожки. Щёлкни по пэду с ⌥, чтобы подобрать ему звук."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(L("Reset Key Bindings…", "Сбросить назначения…")) {confirm=true}
                    .alert(L("Restore the default key bindings?", "Вернуть начальную раскладку?"),isPresented:$confirm) {
                        Button(L("Cancel", "Отмена"),role:.cancel){}
                        Button(L("Restore", "Вернуть"),role:.destructive){editor.bindings.reset();editor.update()}
                    }
                Spacer()
                Button(L("Back to Instrument", "К инструменту")) {NSApp.keyWindow?.close()}.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:732)
    }
}
