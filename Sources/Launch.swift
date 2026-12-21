import AppKit
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

@main final class Launch:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private var casing:FloatingCase!
    private var surface:PlayingSurface!
    private var settings:MapWindow?
    private var sound=Sound()
    private lazy var studio=Studio(sound)
    private let capture=LiveCapture()
    private let recovery=Recovery()
    private var manual:NSWindow?
    private var deck:DeckPanel?
    private var streamWatch:NSObjectProtocol?
    private var restart:DispatchWorkItem?
    private var stopped=false
    private var pending:URL?

    static func main() {
        if CommandLine.arguments.dropFirst().first=="--check-bundle" {
            do {try BundleCheck.run()} catch {print(error.localizedDescription);exit(1)}
            return
        }
        let app=NSApplication.shared
        let owner=Launch()
        app.setActivationPolicy(.regular)
        app.delegate=owner
        withExtendedLifetime(owner){app.run()}
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        LanguageSettings.shared.didChange = { [weak self] in self?.refreshLanguage() }
        menu()
        let display=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1400,height:900)
        var w=UserDefaults.standard.double(forKey:"caseWidth")
        if w<500 {w=min(1440,display.width*0.88,display.height*1.41)}
        let rect=NSRect(x:display.midX-w/2,y:display.midY-w/3.2,width:w,height:w/1.6)
        casing=FloatingCase(contentRect:rect,styleMask:[.borderless,.miniaturizable,.closable],
                            backing:.buffered,defer:false)
        casing.isOpaque=false;casing.backgroundColor = .clear
        casing.hasShadow=true
        casing.title="TurboCase"
        casing.acceptsMouseMovedEvents=true
        casing.isReleasedWhenClosed=false
        casing.collectionBehavior = [.fullScreenNone]
        casing.resizeCase(width:w,centered:true)
        let bounds=NSRect(origin:.zero,size:casing.frame.size)
        let body=NSView(frame:bounds)
        body.wantsLayer=true
        casing.contentView=body
        let hardware=Hardware(bounds)
        hardware.view.autoresizingMask=[.width,.height]
        body.addSubview(hardware.view)
        let model=Instrument(studio)
        studio.importSounds={ [weak self] i in self?.importSounds(i) }
        studio.metronome={ [weak self] strong in self?.sound.click(strong) }
        capture.failure={ [weak self] error in self?.stopWave();self?.showError(error) }
        capture.timeout={ [weak self] in self?.stopWave() }
        surface=PlayingSurface(frame:bounds,model:model,hardware:hardware,bindings:Bindings())
        body.addSubview(surface)
        studio.demoKeys={ [weak self] note in
            guard let surface=self?.surface else {return Action.pitchName(note)}
            let i=note-surface.model.base
            return (0...24).contains(i) ? surface.printLayer.names[i] : Action.pitchName(note)
        }
        surface.openSounds={ [weak self] pad in
            self?.studio.focusPad(pad);self?.showDeck()
        }
        surface.openDeck={ [weak self] in self?.toggleDeck() }
        surface.panic={ [weak self] in self?.finishMusic() }
        surface.apply(Finish.current)
        casing.keyboard=surface
        casing.delegate=self
        surface.openMapping = { [weak self] item in self?.edit(item) }
        surface.printLayer.labelsVisible = !UserDefaults.standard.bool(forKey:"hideLetters")
        model.storeVelocity={UserDefaults.standard.set($0,forKey:"velocity")}
        let strength=UserDefaults.standard.integer(forKey:"velocity")
        if [60,115].contains(strength) {model.setVelocity(strength)}
        casing.makeKeyAndOrderFront(nil)
        casing.makeFirstResponder(surface)
        NSApp.activate(ignoringOtherApps:true)
        do {
            if let resources=Bundle.main.resourceURL {
                do {studio.demos=try Demo.read(from:resources)} catch {showError(error)}
            }
            try sound.prepare(resources:Bundle.main.resourceURL!.appendingPathComponent("FreePats"))
            streamWatch=NotificationCenter.default.addObserver(forName:.AVAudioEngineConfigurationChange,object:sound.engine,queue:.main) { [weak self] _ in
                self?.restartAudio()
            }
        } catch {audioError(error)}
        recovery.failed={ [weak self] _ in self?.surface.model.show(L("Auto-save", "Автосохр."),L("Failed","Ошибка")) }
        studio.checkpoint={ [weak self] song in self?.recovery.schedule(song) }
        if let pending {loadProject(pending);self.pending=nil}
        else if let (draft,file)=recovery.previous() {
            let a=NSAlert()
            a.messageText=L("Restore your last session?", "Восстановить незавершённый проект?")
            a.informativeText=L("A backup is available. Tracks recovered — \(draft.tracks.count). Your original project will stay unchanged.", "Найдена резервная копия. Дорожек в ней — \(draft.tracks.count). Исходный проект останется без изменений.")
            a.addButton(withTitle:L("Restore", "Восстановить"));a.addButton(withTitle:L("Start Empty", "Открыть пустой"))
            let reply=a.runModal()
            let archived=file.deletingPathExtension().appendingPathExtension("tbkeys")
            try? FileManager.default.moveItem(at:file,to:archived)
            if reply == .alertFirstButtonReturn {
                studio.load(draft,from:nil,recovered:true)
                showDeck()
            }
        }
    }
    private func audioError(_ error:Error) {
        surface.printLayer.audioStatus="Offline"
        surface.update()
        let a=NSAlert(error:error)
        a.messageText=L("Couldn’t start audio", "Не удалось включить звук")
        a.informativeText=error.localizedDescription+L("\nCheck your audio output and the FreePats files in the app.", "\nПроверь выход звука и файлы FreePats в приложении.")
        a.beginSheetModal(for:casing)
    }
    @objc private func restartAudio() {
        guard !stopped else {return}
        stopWave()
        surface.resetInput()
        restart?.cancel()
        let item=DispatchWorkItem { [weak self] in
            guard let self, !self.stopped else {return}
            do {
                if !self.sound.engine.isRunning {try self.sound.start()}
                self.surface.printLayer.audioStatus=nil;self.surface.update()
            } catch {self.audioError(error)}
        }
        restart=item
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35,execute:item)
    }
    func applicationDidResignActive(_ notification:Notification) {stopWave();surface?.resetInput()}
    func applicationDidBecomeActive(_ notification:Notification) {surface?.reloadLabels()}
    func applicationDidChangeScreenParameters(_ notification:Notification) {
        if let casing {casing.resizeCase(width:casing.frame.width)}
    }
    func windowDidResignKey(_ notification:Notification) {
        if notification.object as? NSWindow === casing {surface?.resetInput()}
    }
    func windowDidBecomeKey(_ notification:Notification) {
        if notification.object as? NSWindow === casing {surface?.reloadLabels()}
        else if notification.object as? NSWindow === settings {
            settings?.editor?.names=surface.bindings.keys.map(KeyLegend.label)
        }
    }
    func windowWillClose(_ notification:Notification) {
        if notification.object as? NSWindow === settings {
            settings=nil
            casing.makeKeyAndOrderFront(nil)
            casing.makeFirstResponder(surface)
        }
    }
    func applicationWillTerminate(_ notification:Notification) {
        stopped=true
        stopWave()
        restart?.cancel()
        if let streamWatch {NotificationCenter.default.removeObserver(streamWatch)}
        surface?.resetInput()
        sound.engine.stop()
        recovery.finish()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if casing.isMiniaturized {casing.deminiaturize(nil)}
        if !flag || !casing.isKeyWindow {putMusicFirst()}
        return true
    }
    private func edit(_ index:Int?) {
        if let settings {
            settings.editor?.conflict=nil;settings.editor?.selection=index
            settings.makeKeyAndOrderFront(nil);return
        }
        surface.resetInput()
        deck?.orderOut(nil)
        let editor=Editor(surface)
        editor.selection=index
        let win=MapWindow(contentRect:NSRect(x:0,y:0,width:732,height:600),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        win.title=L("TurboCase  ·  Settings", "TurboCase  ·  Настройки")
        win.isReleasedWhenClosed=false
        win.contentViewController=NSHostingController(rootView:Assignments(editor:editor))
        win.editor=editor;win.delegate=self
        let proposed=NSRect(x:casing.frame.midX-win.frame.width/2,y:casing.frame.midY-win.frame.height/2,width:win.frame.width,height:win.frame.height)
        win.setFrame(win.constrainFrameRect(proposed,to:casing.screen),display:false)
        settings=win;win.makeKeyAndOrderFront(nil)
    }
    @objc private func preferences(){edit(nil)}
    private func showError(_ error:Error) {
        let alert=NSAlert(error:error)
        alert.runModal()
    }
    private func putMusicFirst() {
        casing.makeKeyAndOrderFront(nil)
        casing.makeFirstResponder(surface)
    }
    @objc private func guide() {
        deck?.orderOut(nil)
        if let manual,manual.isVisible {manual.makeKeyAndOrderFront(nil);return}
        let win=NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:574),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        win.title=L("TurboCase  ·  Guide", "TurboCase  ·  Инструкция")
        win.isReleasedWhenClosed=false
        let view=Guide(keys:surface.bindings.keys){ [weak self] in
            self?.manual?.close()
            self?.studio.showSounds=false
            self?.showDeck()
        }
        win.contentViewController=NSHostingController(rootView:view)
        manual=win
        win.center()
        win.makeKeyAndOrderFront(nil)
    }
    @objc private func soundList(){
        let pad=surface.model.bank*8+studio.selectedPad%8
        studio.focusPad(pad)
        showDeck()
    }
    @objc private func toggleDeck() {
        if let deck,deck.isVisible,!studio.showSounds {deck.orderOut(nil);return}
        studio.showSounds=false
        showDeck()
    }
    private func showDeck() {
        putMusicFirst()
        if let deck {deck.orderFront(nil);return}
        let win=DeckPanel(contentRect:NSRect(x:0,y:0,width:440,height:548),styleMask:[.titled,.closable,.nonactivatingPanel,.utilityWindow],backing:.buffered,defer:false)
        win.isFloatingPanel=true;win.becomesKeyOnlyIfNeeded=true
        win.isReleasedWhenClosed=false;win.hidesOnDeactivate=true
        win.title=L("TurboCase  ·  Studio", "TurboCase  ·  Студия")
        let view=Deck(studio:studio,wave:{[weak self] in self?.wave()},save:{[weak self] in self?.saveAs()},
                      bounce:{[weak self] in self?.bounce()},help:{[weak self] in self?.guide()})
        win.contentViewController=NSHostingController(rootView:view)
        let area=(casing.screen ?? NSScreen.main)!.visibleFrame
        let x=min(casing.frame.maxX+8,area.maxX-win.frame.width-10)
        win.setFrameOrigin(NSPoint(x:x,y:max(area.minY+5,min(area.maxY-win.frame.height-10,casing.frame.maxY-win.frame.height+15))))
        deck=win;win.orderFront(nil)
    }
    private func importSounds(_ pad:Int) {
        guard !studio.recording else {return}
        let panel=NSOpenPanel()
        panel.title=L("Import Pad Sounds", "Добавить звуки на пэды")
        panel.message=L("Choose up to 16 sounds, each up to 12 seconds long. They will be saved in the project.", "Выбери до 16 звуков длиной до 12 секунд. Они сохранятся внутри проекта.")
        panel.allowedContentTypes=["wav","aiff","aif","caf"].compactMap{UTType(filenameExtension:$0)}
        panel.allowsMultipleSelection=true
        guard panel.runModal() == .OK else {return}
        do {
            guard panel.urls.count<=16 else {throw MusicError.sample}
            let clips=try panel.urls.map {try Clip.read($0)}
            try studio.addClips(clips,at:pad)
            studio.audition(pad)
        } catch {showError(error)}
    }
    @objc private func play(){studio.play()}
    @objc private func record(){putMusicFirst();studio.record()}
    @objc private func repeatLoop(){studio.repeatLoop.toggle();surface.update()}
    @objc private func wave() {
        if studio.recordingURL != nil {stopWave();return}
        do {
            putMusicFirst()
            studio.recordingURL=try capture.start(sound)
            surface.model.show("WAV",L("Recording", "Запись"))
        } catch {showError(error)}
    }
    private func stopWave() {
        guard let url=studio.recordingURL else {return}
        capture.stop()
        studio.lastURL=url;studio.recordingURL=nil
        surface.model.show("WAV",L("Stopped", "Стоп"))
    }
    @objc private func reveal() {
        if let url=studio.lastURL {NSWorkspace.shared.activateFileViewerSelecting([url]);return}
        do {
            try FileManager.default.createDirectory(at:LiveCapture.directory,withIntermediateDirectories:true)
            NSWorkspace.shared.open(LiveCapture.directory)
        } catch {showError(error)}
    }
    private func target(_ ext:String,_ title:String)->URL? {
        let panel=NSSavePanel()
        panel.title=title
        let base=studio.fileURL?.deletingPathExtension().lastPathComponent ?? "TurboCase"
        panel.nameFieldStringValue=base+"."+ext
        panel.allowedContentTypes=[UTType(filenameExtension:ext) ?? .data]
        panel.canCreateDirectories=true
        return panel.runModal() == .OK ? panel.url : nil
    }
    private func writeProject(asNew:Bool)->Bool {
        studio.stop()
        let current=asNew ? nil : studio.fileURL
        guard let url=current ?? target("tbkeys",L("Save Project with Tracks", "Сохранить проект с дорожками")) else {return false}
        do {
            try studio.save(to:url)
            surface.model.show(L("Project", "Проект"),L("Saved","Сохранено"))
            return true
        } catch {showError(error);return false}
    }
    @objc private func save(){_ = writeProject(asNew:false)}
    @objc private func saveAs(){_ = writeProject(asNew:true)}
    @objc private func bounce() {
        guard !studio.writing else {return}
        studio.stop()
        let song=studio.project
        if song.cues.isEmpty {surface.model.show(L("No tracks", "Нет дорожек"),L("Press ⌘R","Нажми ⌘R"));return}
        guard let url=target("wav",L("Export One Loop", "Экспорт одного круга")) else {return}
        if url==studio.recordingURL {NSSound.beep();return}
        let assets=Bundle.main.resourceURL!.appendingPathComponent("FreePats")
        studio.writing=true
        surface.model.show("WAV",L("Export...", "Экспорт…"))
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result=Result {try Bounce.write(song,resources:assets,to:url)}
            DispatchQueue.main.async { [weak self] in
                guard let self else {return}
                self.studio.writing=false
                switch result {
                case .success:self.studio.lastURL=url;self.surface.model.show("WAV",L("Saved", "Сохранено"))
                case .failure(let error):self.showError(error)
                }
            }
        }
    }
    private func mayReplace()->Bool {
        studio.stop()
        if !studio.dirty {return true}
        let a=NSAlert()
        a.messageText=L("Save changes to your project?", "Сохранить изменения в проекте?")
        a.informativeText=L("Your project includes the tracks, instruments, timing, pad assignments and imported sounds.", "В проекте останутся партии, их тембры, ритм, пэды и загруженные звуки.")
        a.addButton(withTitle:L("Save…", "Сохранить…"))
        a.addButton(withTitle:L("Cancel", "Отмена"))
        a.addButton(withTitle:L("Don’t Save", "Не сохранять"))
        switch a.runModal() {
        case .alertFirstButtonReturn:return writeProject(asNew:false)
        case .alertThirdButtonReturn:return true
        default:return false
        }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if studio.writing {
            let a=NSAlert();a.messageText=L("Please wait for the WAV export to finish.", "Дождись завершения экспорта WAV.");a.runModal()
            return .terminateCancel
        }
        return mayReplace() ? .terminateNow : .terminateCancel
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if sender===casing {NSApp.terminate(nil);return false}
        return true
    }
    @objc private func fresh() {
        guard mayReplace() else {return}
        surface.resetInput()
        studio.load(Song(),from:nil)
        surface.model.show(L("New project", "Новый проект"),L("2 bars","2 такта"))
    }
    @objc private func demoPlayback(_ item:NSMenuItem) {
        guard studio.canDemo else {NSSound.beep();return}
        if item.tag == -2 {if studio.demo != nil {studio.stop()};return}
        guard !studio.demos.isEmpty else {NSSound.beep();return}
        putMusicFirst()
        studio.showSounds=false
        studio.playDemo(max(0,item.tag),cycle:item.tag<0)
        showDeck()
    }
    @objc private func editDemo(_ item:NSMenuItem) {
        guard studio.demos.indices.contains(item.tag),let root=Bundle.main.resourceURL else {return}
        loadProject(root.appendingPathComponent(studio.demos[item.tag].name+".tbkeys"),demo:true)
    }
    @objc private func openDemo() {
        guard let root=Bundle.main.resourceURL else {return}
        loadProject(root.appendingPathComponent("After Hours.tbkeys"),demo:true)
    }
    @objc private func openProject() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"tbkeys") ?? .data]
        panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK,let url=panel.url else {return}
        loadProject(url)
    }
    func application(_ sender:NSApplication, open urls:[URL]) {
        guard let url=urls.first(where:{$0.isFileURL && $0.pathExtension.lowercased()=="tbkeys"}) else {return}
        if surface==nil {pending=url} else {loadProject(url)}
    }
    private func loadProject(_ url:URL,demo:Bool=false) {
        do {
            let value=try Song.read(url)
            guard mayReplace() else {return}
            surface.resetInput()
            studio.load(value,from:demo ? nil : url)
            studio.showSounds=false
            showDeck()
            surface.model.show(L("Loaded", "Загружено"),L("Tracks \(value.tracks.count)","Дорожек \(value.tracks.count)"))
        } catch {showError(error)}
    }
    @objc private func closeActiveWindow() {
        NSApp.keyWindow?.performClose(nil)
    }
    @objc private func finishMusic(){stopWave();surface.resetInput(true)}
    @objc private func appearance(_ sender:NSMenuItem) {
        guard let theme=Finish(rawValue:sender.tag) else {return}
        surface.apply(theme)
        for item in sender.menu?.items ?? [] {item.state=item.tag==theme.rawValue ? .on : .off}
        UserDefaults.standard.set(theme.rawValue,forKey:"finish")
    }

    @objc private func size(_ item:NSMenuItem) {
        let v=item.tag==0 ? 1200 : casing.frame.width+CGFloat(item.tag)
        casing.resizeCase(width:v)
        UserDefaults.standard.set(casing.frame.width,forKey:"caseWidth")
    }
    private func refreshLanguage() {
        menu()
        settings?.title=L("TurboCase  ·  Settings", "TurboCase  ·  Настройки")
        manual?.title=L("TurboCase  ·  Guide", "TurboCase  ·  Инструкция")
        deck?.title=L("TurboCase  ·  Studio", "TurboCase  ·  Студия")
        surface.reloadLabels()
        settings?.editor?.names=surface.printLayer.names
    }
    @objc private func changeLanguage(_ sender:NSMenuItem) {
        guard let value=sender.representedObject as? AppLanguage else {return}
        LanguageSettings.shared.select(value)
    }

    private static let profiles = [
        ("GitHub", URL(string:"https://github.com/turboboyagent")!),
        ("Twitter / X", URL(string:"https://x.com/turb0_boy")!)
    ]
    @objc private func profile(_ sender:NSMenuItem) {
        guard Self.profiles.indices.contains(sender.tag) else {return}
        NSWorkspace.shared.open(Self.profiles[sender.tag].1)
    }
    @objc private func about() {
        let credits=NSMutableAttributedString(string:L("Developed by TurboBoy","Разработчик · TurboBoy")+"\n")
        for (index,profile) in Self.profiles.enumerated() {
            if index>0 {credits.append(NSAttributedString(string:"   ·   "))}
            credits.append(NSAttributedString(string:profile.0,attributes:[
                .link:profile.1,.foregroundColor:NSColor.linkColor,
                .underlineStyle:NSUnderlineStyle.single.rawValue
            ]))
        }
        let paragraph=NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing=6
        credits.addAttributes([.paragraphStyle:paragraph,.font:NSFont.systemFont(ofSize:13)],
                              range:NSRange(location:0,length:credits.length))
        NSApp.orderFrontStandardAboutPanel(options:[.credits:credits])
    }

    private func menu() {
        let bar=NSMenu()
        func submenu(_ title:String) -> NSMenu {
            let item=NSMenuItem()
            let menu=NSMenu(title:title);item.submenu=menu;bar.addItem(item)
            return menu
        }
        let app=submenu("TurboCase")
        app.addItem(withTitle:L("About TurboCase", "О программе TurboCase"),action:#selector(about),keyEquivalent:"").target=self
        let profiles=NSMenu(title:L("Developer · TurboBoy","Разработчик · TurboBoy"))
        app.addItem(withTitle:profiles.title,action:nil,keyEquivalent:"").submenu=profiles
        for (index,profile) in Self.profiles.enumerated() {
            let item=profiles.addItem(withTitle:profile.0+"   @"+profile.1.lastPathComponent,
                                      action:#selector(self.profile(_:)),keyEquivalent:"")
            item.tag=index
            item.target=self
            item.toolTip=profile.1.absoluteString
        }
        app.addItem(.separator())
        app.addItem(withTitle:L("Settings…", "Настройки…"),action:#selector(preferences),keyEquivalent:",").target=self
        let languageMenu=NSMenu(title:L("Language", "Язык"))
        let languageItem=app.addItem(withTitle:languageMenu.title,action:nil,keyEquivalent:"")
        languageItem.submenu=languageMenu
        for language in AppLanguage.allCases {
            let item=languageMenu.addItem(withTitle:language.name,action:#selector(changeLanguage(_:)),keyEquivalent:"")
            item.target=self
            item.representedObject=language
            item.state=LanguageSettings.shared.choice == language ? .on : .off
        }
        app.addItem(.separator())
        app.addItem(withTitle:L("Hide TurboCase", "Скрыть TurboCase"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:L("Quit TurboCase", "Завершить TurboCase"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file=submenu(L("File", "Файл"))
        file.addItem(withTitle:L("New Project", "Новый проект"),action:#selector(fresh),keyEquivalent:"n").target=self
        file.addItem(withTitle:L("Open “After Hours” Demo", "Открыть пример «After Hours»"),action:#selector(openDemo),keyEquivalent:"").target=self
        file.addItem(withTitle:L("Open Project…", "Открыть проект…"),action:#selector(openProject),keyEquivalent:"o").target=self
        file.addItem(withTitle:L("Save Project", "Сохранить проект"),action:#selector(save),keyEquivalent:"s").target=self
        file.addItem(withTitle:L("Save Project As…", "Сохранить проект как…"),action:#selector(saveAs),keyEquivalent:"S").target=self
        file.addItem(.separator())
        file.addItem(withTitle:L("Export Loop as WAV…", "Экспортировать круг в WAV…"),action:#selector(bounce),keyEquivalent:"e").target=self
        file.addItem(withTitle:L("Show Recordings in Finder", "Показать записи в Finder"),action:#selector(reveal),keyEquivalent:"").target=self
        let demos=submenu(L("Demos","Демо"))
        func addDemo(_ title:String,_ tag:Int,_ key:String="") {
            let item=demos.addItem(withTitle:title,action:#selector(demoPlayback(_:)),keyEquivalent:key)
            item.tag=tag;item.target=self
        }
        addDemo(L("Play All on Repeat","Играть все по кругу"),-1,"D")
        addDemo(L("Stop Demo","Остановить демо"),-2)
        demos.addItem(.separator())
        let copies=NSMenu(title:L("Open as Project","Открыть как проект"))
        for (i,name) in Demo.names.enumerated() {
            addDemo(name,i)
            let item=copies.addItem(withTitle:name,action:#selector(editDemo(_:)),keyEquivalent:"")
            item.tag=i;item.target=self
        }
        demos.addItem(.separator())
        demos.addItem(withTitle:copies.title,action:nil,keyEquivalent:"").submenu=copies
        let rec=submenu(L("Recording", "Запись"))
        rec.addItem(withTitle:L("Tracks", "Дорожки"),action:#selector(toggleDeck),keyEquivalent:"l").target=self
        rec.addItem(.separator())
        rec.addItem(withTitle:L("Start or Finish Track", "Записать дорожку / завершить"),action:#selector(record),keyEquivalent:"r").target=self
        rec.addItem(withTitle:L("Play or Stop", "Играть / остановить"),action:#selector(play),keyEquivalent:"\r").target=self
        rec.addItem(withTitle:L("Toggle Loop", "Включить / выключить повтор"),action:#selector(repeatLoop),keyEquivalent:"").target=self
        rec.addItem(.separator())
        rec.addItem(withTitle:L("Start or Stop WAV Recording", "Начать / завершить запись в WAV"),action:#selector(wave),keyEquivalent:"R").target=self
        let play=submenu(L("Instrument", "Инструмент"))
        play.addItem(withTitle:L("Stop All Sound and Recording", "Остановить звук и запись"),action:#selector(finishMusic),keyEquivalent:".").target=self
        play.addItem(withTitle:L("Pad Sounds…", "Звуки пэдов…"),action:#selector(soundList),keyEquivalent:"d").target=self
        play.addItem(withTitle:L("Keyboard and Controls…", "Клавиши и управление…"),action:#selector(preferences),keyEquivalent:"k").target=self
        play.addItem(withTitle:L("Check Audio Output", "Проверить аудиовыход"),action:#selector(restartAudio),keyEquivalent:"").target=self
        let themes=submenu(L("Appearance", "Оформление"))
        for theme in Finish.allCases {
            let item=themes.addItem(withTitle:theme.title,action:#selector(appearance(_:)),keyEquivalent:"")
            item.target=self;item.tag=theme.rawValue;item.state=theme==Finish.current ? .on : .off
        }
        let window=submenu(L("Window", "Окно"))
        for (title,key,tag) in [(L("Zoom In", "Увеличить"),"=",100),(L("Zoom Out", "Уменьшить"),"-",-100),(L("Actual Size", "Исходный размер"),"0",0)] {
            let item=window.addItem(withTitle:title,action:#selector(size(_:)),keyEquivalent:key)
            item.tag=tag;item.target=self
        }
        window.addItem(.separator())
        window.addItem(withTitle:L("Minimize", "Свернуть"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        window.addItem(withTitle:L("Close", "Закрыть"),action:#selector(closeActiveWindow),keyEquivalent:"w").target=self
        let help=submenu(L("Help", "Справка"))
        help.addItem(withTitle:L("Playing and Recording Guide", "Инструкция по игре и записи"),action:#selector(guide),keyEquivalent:"?").target=self
        NSApp.mainMenu=bar
        NSApp.helpMenu=help
    }
}
