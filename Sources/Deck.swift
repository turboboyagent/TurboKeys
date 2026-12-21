import AppKit
import SwiftUI

// Clicking a transport control must not take keyboard focus away from the keys.
final class DeckPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
}

struct TrackStrip: View {
    let take:Take
    let beats:Double
    let position:Double
    var body:some View {
        Canvas { ctx,size in
            let fg=take.muted ? Color.secondary : Color.teal
            let dx=size.width/beats
            for b in 0..<Int(beats) {
                let r=CGRect(x:Double(b)*dx,y:0,width:1,height:size.height)
                ctx.fill(Path(r),with:.color(.secondary.opacity(b%4==0 ? 0.45 : 0.14)))
            }
            for e in take.events {
                let x=e.beat*dx
                let y:Double=e.end==nil ? Double(e.index%4)*4+3 : 16-Double(e.index%12)*1.1
                let w=max(2,((e.end ?? e.beat)-e.beat)*dx)
                let rect=CGRect(x:x,y:y,width:w,height:e.end==nil ? 5 : 3)
                ctx.fill(Path(roundedRect:rect,cornerRadius:1),with:.color(fg.opacity(0.5+Double(e.velocity)/255)))
            }
            if position>=0 {
                ctx.fill(Path(CGRect(x:position*dx,y:0,width:1.5,height:size.height)),with:.color(.primary))
            }
        }.frame(height:22).background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:4)).clipped()
    }
}

struct PadLibrary:View {
    @ObservedObject private var language = LanguageSettings.shared
    @ObservedObject var studio:Studio
    private var pad:Int {studio.selectedPad}
    @State private var category=0
    private var ids:[Int] {
        switch category {
        case 0:return [0,8,16,17,18,19,20,21]
        case 1:return [2,9,22,23,24,25,3,26,38]
        case 2:return [4,6,10,7,15,27,28,29,30,31]
        case 3:return [1,5,11,12,13,14,32,33,34,35,36,37,39]
        default:return (studio.song.clips ?? []).indices.map{Clip.stock.count+$0}
        }
    }
    private func select(_ i:Int) {
        studio.assign(pad,to:i)
        studio.audition(pad)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(L("Pad  ", "Пэд  ")+(pad<8 ? "A" : "B")+String(pad%8+1)).bold()
                Text(studio.clipName(studio.mapping[pad])).lineLimit(1)
                Spacer()
                Menu(L("Kits", "Наборы")) {
                    ForEach(Clip.kits.indices,id:\.self) { i in
                        Button(["FreePats","808 · Studio","808 · Deep",L("Eight Kicks", "Восемь бочек")][i]) {
                            studio.focusPad(0);studio.assignKit(Clip.kits[i]);studio.audition(0)
                        }
                    }
                }.frame(width:100)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:8),spacing:5) {
                ForEach(0..<16,id:\.self){ i in
                    Button {
                        studio.focusPad(i);studio.audition(i)
                    } label:{
                        Text((i<8 ? "A" : "B")+String(i%8+1)).font(.system(size:12,weight:.semibold,design:.rounded))
                            .frame(maxWidth:.infinity,minHeight:26)
                            .foregroundStyle(i==pad ? Color.white : .primary)
                            .background(i==pad ? Color.accentColor : Color.primary.opacity(0.08),in:RoundedRectangle(cornerRadius:6))
                    }.buttonStyle(.plain).help(studio.clipName(studio.mapping[i]))
                }
            }
            Picker("",selection:$category) {
                ForEach(0..<5,id:\.self){i in Text([L("Kicks", "Бочки"),L("Snares", "Малые"),L("Hats", "Хэты"),L("Other", "Прочие"),L("Custom", "Свои")][i]).tag(i)}
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView {
                if ids.isEmpty {
                    Text(L("Import up to 16 files at once. They fill consecutive pads starting at the selected pad.", "Можно добавить до 16 файлов за раз. Они займут соседние пэды, начиная с выбранного.")).foregroundStyle(.secondary).padding()
                }
                VStack(spacing:3) {
                    ForEach(ids,id:\.self){ id in
                        Button {select(id)} label:{
                            HStack {
                                Image(systemName:"play.fill").font(.caption2).foregroundStyle(Color.accentColor)
                                Text(studio.clipName(id)).lineLimit(1)
                                Spacer()
                                if studio.mapping[pad]==id {Image(systemName:"checkmark").foregroundStyle(Color.accentColor)}
                            }.padding(.horizontal,9).frame(height:25)
                                .background(Color.primary.opacity(studio.mapping[pad]==id ? 0.10 : 0.035),in:RoundedRectangle(cornerRadius:6))
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(height:147)
            HStack {
                Button(L("Import…", "Свои файлы…")){studio.importSounds(pad);category=4}
                Button(L("Reset Pad", "Вернуть пэд")){select(pad)}
                Spacer()
                Text(L("Select a sound to assign it", "Выбери звук, чтобы назначить")).font(.caption).foregroundStyle(.secondary)
            }.controlSize(.small)
        }.disabled(studio.phase == .count || studio.phase == .armed || studio.recording)
    }
}

struct RecordedRow:View {
    @ObservedObject private var language = LanguageSettings.shared
    @ObservedObject var studio:Studio
    let i:Int
    var body:some View {
        if studio.song.tracks.indices.contains(i) {
            let track=studio.song.tracks[i]
            let tone=track.tone ?? studio.song.tone
            HStack(spacing:7) {
                Button {studio.toggleMute(i)} label:{
                    Image(systemName:track.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width:20)
                }.buttonStyle(.plain).disabled(studio.recording).help(L("Mute or unmute track", "Приглушить или вернуть дорожку"))
                Menu {
                    if track.hasKeys {
                        Section(L("Track instrument", "Тембр этой дорожки")) {
                            ForEach(Patch.names.indices,id:\.self){ index in
                                Button(Patch.names[index]){studio.revoice(i,live:false,patch:index)}
                            }
                        }
                    }
                    Section(L("Sound", "Звук")) {
                        Button(L("Apply Current Sound and Pads", "Применить звук и пэды с панели")){studio.revoice(i,live:true)}
                        if track.changes?.isEmpty==false {Text(L("Changing the sound clears automation", "Смена звука сбросит движения ручек"))}
                    }
                    Section(L("Timing · ", "Ритм · ")+studio.division.title) {
                        ForEach(Feel.allCases,id:\.self) { mode in
                            Button(mode.title){studio.retime(i,mode)}
                        }
                    }
                } label:{
                    VStack(alignment:.leading,spacing:2) {
                        Text("\(i+1)  "+(track.hasKeys ? Patch.names[tone.patch] : L("Drums", "Ударные"))).font(.system(size:12,weight:.semibold))
                        Text((track.feel ?? .original).title+(track.feel == .original ? "" : " "+(track.division?.title ?? ""))).font(.caption2).foregroundStyle(.secondary)
                    }.lineLimit(1)
                }.menuStyle(.borderlessButton).frame(width:116).disabled(studio.recording)
                TrackStrip(take:track,beats:studio.song.beats,position:studio.playing ? studio.position : -1)
                Slider(value:Binding(get:{tone.gain},set:{studio.mix(i,gain:$0)}),in:0...1.5)
                    .controlSize(.small).frame(width:74).help(L("Track volume  \(Int(tone.gain*100))%", "Громкость дорожки  \(Int(tone.gain*100))%"))
            }.opacity(track.muted ? 0.57 : 1)
        }
    }
}

struct DemoPlayer:View {
    @ObservedObject private var language = LanguageSettings.shared
    @ObservedObject var studio:Studio
    let demo:Demo

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(L("Demo mode","Деморежим"),systemImage:"waveform").foregroundStyle(.teal).font(.headline)
                Spacer()
                Button {studio.stop()} label:{
                    Label(L("Stop","Стоп"),systemImage:"stop.fill")
                }.keyboardShortcut(.cancelAction)
            }
            HStack(alignment:.firstTextBaseline) {
                Text(demo.name).font(.system(size:24,weight:.bold,design:.rounded))
                Spacer()
                Text(String(format:"%.1f BPM",studio.demoBPM)).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value:min(1,max(0,studio.position/demo.song.beats))).tint(.teal)
            HStack {
                Text(L("Speed","Скорость"))
                Picker("",selection:Binding(get:{studio.demoSpeed},set:studio.setDemoSpeed)) {
                    ForEach([50,75,100],id:\.self) { Text(String($0)+"%").tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            VStack(alignment:.leading,spacing:6) {
                Text(L("Keys to play","Клавиши для игры")).font(.caption).foregroundStyle(.secondary)
                HStack(spacing:4) {
                    let keys=studio.player.notes.keys.sorted()
                    if keys.isEmpty {Text("—").foregroundStyle(.secondary)}
                    ForEach(keys,id:\.self) {note in
                        Text(studio.demoKeys(note)).font(.system(size:15,weight:.bold,design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .frame(width:keys.count>8 ? 25 : 35,height:31)
                            .background(.teal.opacity(0.23),in:RoundedRectangle(cornerRadius:7))
                    }
                    Spacer()
                    Text(studio.beatLabel).monospacedDigit().foregroundStyle(.secondary)
                }.frame(height:34)
            }.padding(9).background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
            HStack {
                Text(L("Playlist","Мелодии")).font(.headline)
                Spacer()
                Toggle(isOn:Binding(get:{studio.cycleDemos},set:{_ in studio.toggleDemoCycle()})) {
                    Label(L("Loop all","Все по кругу"),systemImage:"repeat")
                }.toggleStyle(.button).tint(.teal)
            }
            VStack(spacing:5) {
            ForEach(studio.demos.indices,id:\.self) { i in
                let entry=studio.demos[i]
                let current=entry.name==demo.name
                Button {studio.playDemo(i,cycle:false)} label:{
                    HStack(spacing:9) {
                        Image(systemName:current ? "waveform" : "play.fill").frame(width:22).foregroundStyle(.teal)
                        Text(entry.name).font(.headline)
                        Spacer()
                        Text(L("\(entry.song.tracks.count) tracks","Дорожек · \(entry.song.tracks.count)")).font(.callout).foregroundStyle(.secondary)
                        Text(String(entry.song.bpm)).monospacedDigit().frame(width:32,alignment:.trailing)
                    }.padding(.horizontal,10).frame(height:34)
                        .background(current ? .teal.opacity(0.15) : .primary.opacity(0.04),in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain)
            }
            }
            Text(L("Select a title to repeat just that tune. Play along or choose Demos → Open as Project to edit the tracks. Esc stops playback.",
                   "Нажми на название, чтобы повторять одну мелодию. Играй вместе с ней или выбери «Демо → Открыть как проект» для работы с дорожками. Esc останавливает игру."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
        }.padding(18).frame(width:440,height:548,alignment:.topLeading)
    }
}

struct Deck:View {
    @ObservedObject private var language = LanguageSettings.shared

    @ObservedObject var studio:Studio
    var wave:()->Void
    var save:()->Void
    var bounce:()->Void
    var help:()->Void
    private var waiting:Bool {studio.phase == .count || studio.phase == .armed}
    private var recording:Bool {studio.recording || waiting}
    private func transport(_ title:String,_ icon:String,_ color:Color,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Label(title,systemImage:icon)
                .font(.system(size:12,weight:.semibold)).foregroundStyle(.white)
                .frame(maxWidth:.infinity,minHeight:31)
                .background(color,in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(.plain)
    }
    var body:some View {
        if let demo=studio.demo {
            DemoPlayer(studio:studio,demo:demo)
        } else {
            recorder
        }
    }
    private var recorder:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Circle().fill(recording ? Color.red : (studio.playing ? .green : .secondary)).frame(width:8,height:8)
                Text(studio.info).font(.system(size:16,weight:.semibold,design:.rounded)).monospacedDigit()
                Spacer()
                Text("\(studio.song.bpm) BPM").monospacedDigit()
                Stepper("",value:Binding(get:{studio.song.bpm},set:{studio.tempo($0)}),in:30...240)
                    .labelsHidden().disabled(recording)
                Button {studio.playDemo(0,cycle:true)} label:{
                    Image(systemName:"music.note.list")
                }.buttonStyle(.plain).disabled(!studio.canDemo || studio.demos.isEmpty)
                    .help(L("Play all demos   ⇧⌘D","Играть все демо по кругу   ⇧⌘D"))
                Button(action:help){Image(systemName:"questionmark.circle")}.buttonStyle(.plain).help(L("How to record a track", "Как записать партию"))
            }
            HStack(spacing:3) {
                ForEach(0..<Int(studio.song.beats),id:\.self) { i in
                    let active=studio.playing && studio.position>=0 && i==Int(studio.position)
                    RoundedRectangle(cornerRadius:2)
                        .fill(active ? (recording ? Color.red : .green) : .secondary.opacity(i%4==0 ? 0.45 : 0.17))
                        .frame(height:6)
                }
            }
            HStack {
                transport(waiting ? L("Cancel", "Отмена") : studio.recording ? L("Finish", "Готово") : L("+ Track", "+ Дорожка"),"record.circle",Color(red:0.80,green:0.18,blue:0.24)){studio.record()}
                    .disabled(studio.song.tracks.count>=32 && !recording).help(L("Record one loop   ⌘R", "Запись одного круга   ⌘R"))
                transport(studio.playing ? L("Stop", "Стоп") : L("Play", "Играть"),studio.playing ? "stop.fill" : "play.fill",Color(red:0.07,green:0.49,blue:0.38)){studio.play()}
                    .disabled(!studio.playing && studio.song.tracks.isEmpty).help(L("Play or stop   ⌘↩", "Запуск или остановка   ⌘↩"))
                Button {studio.repeatLoop.toggle()} label:{
                    Image(systemName:"repeat").font(.title3).foregroundStyle(studio.repeatLoop ? Color.accentColor : .secondary)
                        .frame(width:28,height:26)
                }.help(L("Repeat loop", "Повторять круг"))
            }
            HStack {
                Text(L("Instrument", "Инструмент"))
                Picker("",selection:Binding(get:{studio.currentPatch},set:{studio.livePatch($0)})) {
                    ForEach(Patch.names.indices,id:\.self){ Text(Patch.names[$0]).tag($0) }
                }.labelsHidden().frame(width:131)
                Spacer()
                Picker("",selection:$studio.showSounds) {
                    Text(L("Tracks", "Дорожки")).tag(false);Text(L("Sounds", "Звуки")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:163)
            }
            if studio.showSounds {
                PadLibrary(studio:studio)
            } else {
                HStack(spacing:8) {
                    Text(L("Bars", "Такты"))
                    Picker("",selection:Binding(get:{studio.song.bars},set:{studio.length($0)})) {
                        ForEach([1,2,4,8],id:\.self){Text("\($0)").tag($0)}
                    }.labelsHidden().pickerStyle(.segmented).frame(width:112)
                        .disabled(studio.playing || !studio.song.tracks.isEmpty)
                    Spacer()
                    Toggle(L("Click", "Клик"),isOn:$studio.click).help(L("Metronome during playback", "Метроном при воспроизведении"))
                    Button(studio.tapCount>0 && studio.tapCount<4 ? L("\(4-studio.tapCount) more", "Ещё \(4-studio.tapCount)") : L("Tap Tempo", "Отбить темп")){studio.tap()}
                        .disabled(recording).help(L("Tap four or more times at the desired tempo", "Нажми четыре раза или больше в нужном ритме"))
                }
                HStack(spacing:8) {
                    Text(L("Timing", "Ритм"))
                    Picker("",selection:$studio.feel) {
                        ForEach(Feel.allCases,id:\.self){Text($0.title).tag($0)}
                    }.labelsHidden().pickerStyle(.segmented)
                    Picker("",selection:$studio.division) {
                        ForEach(Division.allCases,id:\.self){Text($0.title).tag($0)}
                    }.labelsHidden().frame(width:83).disabled(studio.feel == .original)
                }
                Divider()
                if studio.song.tracks.isEmpty {
                    VStack(alignment:.leading,spacing:10) {
                        Text(L("Your first track", "Первая дорожка")).font(.headline)
                        Text(L("Click “+ Track”. Wait for four clicks, then play a beat. After \(studio.song.bars*4) beats it will loop. Select Round Bass and record another part.", "Нажми «+ Дорожка». После четырёх щелчков набей ритм. Через \(studio.song.bars*4) долей он заиграет по кругу. Выбери Round Bass и запиши следующую партию."))
                        Text(L("Soft moves notes and hits 65% closer to the grid. You can restore the original timing on each track.", "«Мягко» подтягивает ноты и удары к сетке на 65%. У каждой дорожки можно вернуть исходный ритм."))
                    }.foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,minHeight:195,alignment:.leading)
                } else {
                    ScrollView {
                        VStack(spacing:7) {
                            ForEach(studio.song.tracks.indices,id:\.self){ i in RecordedRow(studio:studio,i:i) }
                        }
                    }.frame(height:195)
                }
                HStack {
                    Button(L("Remove Last", "Убрать последнюю")){studio.undo()}
                        .disabled(studio.song.tracks.isEmpty || recording)
                    Spacer()
                    Button(L("Save As…", "Сохранить как…"),action:save).disabled(recording).help(L("Save a copy of this project   ⇧⌘S", "Сохранить копию проекта   ⇧⌘S"))
                    Button(studio.writing ? L("Exporting…", "Экспорт…") : L("Loop to WAV", "Круг в WAV"),action:bounce)
                        .disabled(studio.writing || recording || !studio.song.tracks.contains(where:{!$0.muted}))
                }.controlSize(.small)
            }
            Divider()
            HStack {
                Button(action:wave) {
                    Label(studio.recordingURL==nil ? L("Record WAV", "Запись в WAV") : L("Stop WAV", "Завершить WAV"),
                          systemImage:studio.recordingURL==nil ? "waveform" : "stop.circle.fill")
                        .foregroundStyle(studio.recordingURL==nil ? Color.primary : .red)
                }.help(L("Record the whole performance   ⇧⌘R", "Записать всё исполнение   ⇧⌘R"))
                Spacer()
                if let url=studio.lastURL {
                    Button(L("Show in Finder", "Показать в Finder")){NSWorkspace.shared.activateFileViewerSelecting([url])}
                        .controlSize(.small).help(url.lastPathComponent)
                }
            }
            Text(studio.recordingURL==nil ? L("Live recordings are saved in Music / TurboKeys.", "Живая запись сохраняется в Музыка / TurboKeys.") : L("●  Recording performance to WAV", "●  Идёт запись исполнения в WAV"))
                .font(.caption).foregroundStyle(studio.recordingURL==nil ? Color.secondary : .red)
        }.padding(16).frame(width:440,height:548)
    }
}

struct Guide:View {
    @ObservedObject private var language = LanguageSettings.shared
    let keys:[Int]
    private var labels:[String] { keys.map(KeyLegend.label) }
    var open:()->Void
    private func entry(_ title:String,_ body:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.headline)
            Text(body).fixedSize(horizontal:false,vertical:true).lineSpacing(2).foregroundStyle(.secondary)
        }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        let labels=self.labels
        return VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(L("Playing and Recording", "Игра и запись")).font(.title.bold())
                Spacer()
                Button(L("Open Tracks  ⌘L", "Открыть дорожки  ⌘L"),action:open).buttonStyle(.borderedProminent)
            }
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    entry(L("1   Play a beat", "1   Набей ритм"), L(
                        "Open Recording → Tracks. Pick a loop length before recording. The default is two bars of 4/4. Click “+ Track” or press ⌘R. Count four clicks and start on the next beat. In bank A, alternate the kick (\(labels[25])) and snare (\(labels[27])). Choose 1/16 to align hits to the nearest sixteenth note.",
                        "Открой «Запись → Дорожки». Выбери длину до первой записи. По умолчанию это два такта 4/4. Нажми «+ Дорожка» или ⌘R. Отсчитай четыре щелчка и начинай на следующую долю. В банке A чередуй бочку (\(labels[25])) и малый барабан (\(labels[27])). «1/16» притягивает удары к ближайшей шестнадцатой."))
                    entry(L("2   Layer a part", "2   Сыграй поверх"), L(
                        "After one pass, the track starts looping. Hold \(labels[0]) + \(labels[4]) + \(labels[7]) to play a chord. To record it separately, press ⌘R again and wait for the next loop. Press ⌘R during the count-in to cancel or while recording to finish the track early.",
                        "Через один круг запись сама переключится на повтор. Зажми \(labels[0]) + \(labels[4]) + \(labels[7]). Хочешь сохранить аккорды отдельной дорожкой — нажми ⌘R ещё раз и дождись начала следующего круга. Повторное нажатие во время отсчёта отменит старт, во время записи завершит дорожку раньше."))
                    entry(L("3   Control playback", "3   Управляй дорожками"), L(
                        "⌘↩ starts and stops playback. Click ↻ to toggle looping. Click the speaker to mute a track. Remove Last deletes the last take. Turn on “Click” to hear the metronome during playback. You always hear it when recording a track. Esc stops playback and recording.",
                        "⌘↩ запускает и останавливает круг. Кнопка ↻ переключает повтор. Динамик у дорожки приглушает её. «Убрать последнюю» удаляет последний дубль. «Клик» оставляет метроном при воспроизведении. Во время записи дорожки он включён всегда. Esc останавливает игру и запись."))
                    entry(L("Window controls", "Кнопки окна"),L(
                        "Move to the top edge. The square Stop button (Esc) releases held notes and stops loops, demos and WAV recording. The next note plays normally. The speaker on a track only mutes that track. Use × or ⌘W to close. You can save or cancel if the project has changes.",
                        "Подведи курсор к верхнему краю. Квадрат «Стоп» (Esc) снимает удержанные ноты, останавливает луп, демо и запись WAV. Следующая нота прозвучит как обычно. Динамик у дорожки приглушает только её. Крестик или ⌘W закрывает окно. Если в проекте есть изменения, можно сохранить их или отменить закрытие."))
                    entry(L("Listen and play along","Послушай и сыграй вместе"),L(
                        "Choose Demos → Play All on Repeat (⇧⌘D) or choose a single tune. The keys and pads light up in time. Open Tracks (⌘L) for key hints and a speed of 50%, 75% or 100%. Esc stops playback. Your project stays open. Use Demos → Open as Project to edit a copy or mute a part and play it yourself.",
                        "Выбери «Демо → Играть все по кругу» (⇧⌘D) или одну мелодию. Клавиши и пэды подсвечиваются в ритм. В окне дорожек (⌘L) видны буквы клавиш и выбор скорости 50%, 75% или 100%. Esc остановит игру. Твой проект остаётся открытым. Через «Демо → Открыть как проект» можно изменить копию, заглушить одну из партий и сыграть её самому."))
                    entry(L("Give each track its own sound", "У каждой дорожки свой звук"), L(
                        "Choose Round Bass under Instrument, record a bass line, then switch to FM Piano. Recorded tracks keep their instruments, settings, knob movements and pads. Adjust volume on the right of each track. Click its name to pick another instrument or apply the current panel settings. Changing the sound clears the existing automation on that track.",
                        "Выбери тембр в «Инструменте», запиши бас на Round Bass, затем переключись на FM Piano. У записанных партий останутся свои инструменты, параметры, движения ручек и пэды. Справа у каждой дорожки есть громкость. Нажми на её имя, чтобы выбрать другой тембр или применить текущие настройки с панели. Замена тембра удалит прежние движения ручек этой дорожки."))
                    entry(L("Choose your drums", "Свои барабаны"), L(
                        "Press ⌘D or Option-click a pad. Select A1–B8, then click sounds to assign and hear them. Try Kits → Eight Kicks. Import your own WAV, AIFF or CAF files up to 12 seconds long. Arp, Pad and Prog are Shift functions.",
                        "Нажми ⌘D или щёлкни по пэду с ⌥, выбери пэд A1–B8 и нажимай на звуки в списке. Каждый щелчок сразу заменяет звук и даёт его послушать. Попробуй «Наборы → Восемь бочек». Можно загрузить свои WAV, AIFF или CAF длительностью до 12 секунд. Arp, Pad и Prog на пэдах относятся к Shift."))
                    entry(L("Tighten your timing", "Помощь с ритмом"), L(
                        "Use Tap Tempo to tap at least four beats. Soft moves each onset 65% closer to the grid. Exact snaps to the grid. Try 1/4 for a simple beat, 1/16 for faster hits or Triplets for groups of three. Click a track name and choose As Played to restore the original timing.",
                        "Отбей четыре или больше долей кнопкой «Отбить темп». «Мягко» переносит начало звука на 65% ближе к делению, «Точно» ставит на сетку. Для простого бита выбери 1/4, для частых ударов 1/16, для триолей есть своя сетка. Нажми имя дорожки и выбери «Как сыграно», чтобы вернуть исходные нажатия."))
                    entry(L("Save your project   ⌘S", "Сохранить для доработки   ⌘S"), L(
                        "A .tbkeys project stores hits, notes, durations, tempo, mute states, track settings and imported sounds. Reopen it with ⌘O. To use a different loop length, choose File → New Project.",
                        "Проект .tbkeys хранит удары, ноты, длительности, темп, приглушение, настройки партий и собственные сэмплы. ⌘O откроет его снова. Чтобы начать с другой длиной круга, выбери «Файл → Новый проект»."))
                    entry(L("Save your music   ⇧⌘R  or  ⌘E", "Сохранить музыку   ⇧⌘R  или  ⌘E"), L(
                        "Press ⇧⌘R to record your whole performance for up to four hours, including improvisations over a loop. Press ⇧⌘R again to finish. Find the WAV in Music / TurboKeys. Switching apps ends the recording. The microphone and metronome are excluded. Use ⌘E to export one cycle of the unmuted tracks.",
                        "⇧⌘R включает запись всего исполнения. Играй сколько хочешь до четырёх часов, меняй звук и запускай круги. Нажми ⇧⌘R ещё раз. WAV появится в папке «Музыка / TurboKeys». При переходе в другое приложение запись завершится. Микрофон и метроном в файл не попадают. ⌘E отдельно сохранит один ровный круг из слышимых дорожек с текущим звуком. Чтобы записать всю импровизацию поверх круга, используй ⇧⌘R."))
                    Divider()
                    entry(L("Panel", "Панель"), L(
                        "Scroll over a knob or fader to adjust it. Hold ⌥ for finer control, drag vertically or double-click to reset. The black dial selects a preset. The strips on the right control pitch bend and vibrato. Click the display or press ⌘K to remap the keys.",
                        "Колёсико над любой ручкой или фейдером меняет значение. С ⌥ шаг мельче. Можно тянуть вверх и вниз. Двойной щелчок возвращает исходное значение. Чёрная ручка меняет тембр. Справа находятся высота тона с возвратом и глубина вибрато. Нажми на дисплей или ⌘K, чтобы изменить назначения."))
                    entry(L("Knobs and faders", "Ручки и фейдеры"), L(
                        "Knobs 1–4 control brightness, presence, echo time and vibrato. Knobs 5–8 control drive, air, delay and reverb. From left to right, the faders adjust bass, midrange, treble and volume.",
                        "1–4 управляют яркостью, присутствием, временем эха и вибрато. 5–8 добавляют перегруз, высокие частоты, эхо и реверберацию. Четыре фейдера слева направо регулируют низкие, средние, высокие частоты и громкость."))
                    entry(L("Keys", "Клавиши"), L(
                        "Octave  \(labels[35]) / \(labels[36])    ·    Hold Shift for semitones\nSustain  \(labels[37])    ·    Hold  \(labels[34])    ·    Bank  \(labels[38])\nArp  \(labels[39])    ·    Velocity  \(labels[40])    ·    Preset  \(labels[41])    ·    Major  \(labels[42])",
                        "Октава  \(labels[35]) / \(labels[36])    ·    с Shift по полутону\nСустейн  \(labels[37])    ·    Hold  \(labels[34])    ·    Банк  \(labels[38])\nПеребор  \(labels[39])    ·    Сила  \(labels[40])    ·    Тембр  \(labels[41])    ·    Мажор  \(labels[42])"))
                    entry(L("Shift and pads", "Shift и пэды"), L(
                        "Hold Shift or click the on-screen Shift button before hitting a pad. Pads 1–3 switch the arpeggiator, bank and preset. Pads 4–7 toggle looping, stop, play and record a track. Tap pad 8 at least four times to set the tempo.",
                        "Удерживай Shift или нажми экранную кнопку Shift перед пэдом. Пэды 1–3 переключают перебор, банк и тембр. 4–7 управляют повтором, остановкой, запуском и записью дорожки. На восьмом отбей четыре доли для установки темпа."))
                    entry(L("Appearance", "Корпус"), L(
                        "Choose Appearance to change the panel and sides. Drag any blank area to move the instrument. Resize it using the lower-right corner, ⌘− or ⌘=. Hover near the top edge to reveal the window controls.",
                        "Меню «Оформление» меняет панель и боковины. Перетаскивай инструмент за свободное место. Изменить размер можно за правый нижний угол или сочетаниями ⌘− и ⌘=. Кнопки окна появляются у верхнего края."))
                }.padding(.trailing,10)
            }
        }.padding(22).frame(width:580,height:574)
    }
}
