import AppKit
import SwiftUI

private final class CloseGuard:NSObject,NSWindowDelegate {
    var attempted=0
    func windowShouldClose(_ sender:NSWindow)->Bool {
        attempted+=1
        return false
    }
}

@main enum DeckCheck {
    static func main() throws {
        _=NSApplication.shared
        precondition(AppLanguage.resolve(.system,preferred:["ru_RU","en-US"]) == .ru)
        precondition(AppLanguage.resolve(.system,preferred:["ja-JP"]) == .en)
        precondition(AppLanguage.resolve(.system,preferred:["en-GB","ru"]) == .en)
        precondition(AppLanguage.resolve(.en,preferred:["ru"]) == .en)
        let language=LanguageSettings.shared
        let previous=language.choice
        defer {language.select(previous)}
        let example=URL(fileURLWithPath:"Examples/After Hours.tbkeys")
        let song=try Song.read(example)
        let studio=Studio(Sound())
        studio.demos=try Demo.read(from:URL(fileURLWithPath:"Examples"))
        let view=Deck(studio:studio,wave:{},save:{},bounce:{},help:{})
        let surface=PlayingSurface(frame:NSRect(x:0,y:0,width:1200,height:750),
            model:Instrument(studio),hardware:Hardware(NSRect(x:0,y:0,width:1200,height:750)),bindings:Bindings())
        let window=FloatingCase(contentRect:surface.bounds,styleMask:[.borderless,.closable,.miniaturizable],backing:.buffered,defer:false)
        let closeGuard=CloseGuard()
        window.delegate=closeGuard
        window.contentView=surface
        window.keyboard=surface
        let tools=surface.subviews.compactMap{$0 as? NSButton}.sorted{$0.tag<$1.tag}
        precondition(tools.map{$0.tag}==[0,1,2,3])
        var stopped=false,opened=false
        surface.panic={stopped=true}
        surface.openMapping={_ in opened=true}
        for width in [920.0,1200,1760] {
            surface.setFrameSize(NSSize(width:width,height:width/1.6))
            surface.needsLayout=true
            surface.layoutSubtreeIfNeeded()
            for tool in tools {
                tool.isHidden=false
                let center=NSPoint(x:tool.frame.midX,y:tool.frame.midY)
                precondition(surface.hitTest(surface.convert(center,to:surface.superview)) === tool)
                if tool.tag != 1 {precondition(tool.sendAction(tool.action,to:tool.target))}
            }
        }
        precondition(closeGuard.attempted==3 && stopped && opened)
        print("PASS borderless close via delegate, cancel, stop, settings and button hit tests at three sizes")
        let editor=Editor(surface)
        let original=surface.bindings.keys
        let qwerty=Array("ZSXDCVGBHNJMQ2W3ER5T6Y7UI").map(String.init)
        studio.demoKeys={ language.resolved == .en ? qwerty[$0-48] : surface.printLayer.names[$0-48] }
        func snapshot<V:View>(_ screen:V,_ name:String) throws {
            let v=NSHostingView(rootView:screen.background(Color(nsColor:.windowBackgroundColor)))
            let size=v.fittingSize
            print(name,size)
            v.frame=NSRect(origin:.zero,size:size)
            v.layoutSubtreeIfNeeded()
            guard let bitmap=v.bitmapImageRepForCachingDisplay(in:v.bounds) else {return}
            v.cacheDisplay(in:v.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/"+name+".png"))
        }
        for lang in [AppLanguage.en, .ru, .en] {
            language.select(lang)
            surface.reloadLabels()
            precondition(tools[2].toolTip?.contains(lang == .en ? "Stop" : "Остановить") == true)
            precondition(LanguageSettings().choice == lang)
            precondition(Clip.titles.count==40 && Clip.titles[0] == (lang == .ru ? "Бочка 04" : "Kick 04"))
            precondition(Feel.soft.title == (lang == .ru ? "Мягко" : "Soft"))
            precondition(Action.title(25) == (lang == .ru ? "Пэд 1" : "Pad 1"))
            precondition(surface.bindings.keys==original)
            if !studio.song.tracks.isEmpty {precondition(studio.song==song)}
            let suffix="-"+lang.rawValue
            studio.showSounds=false
            studio.load(Song(),from:nil)
            try snapshot(view,"tracks-empty"+suffix)
            studio.load(song,from:example)
            try snapshot(view,"tracks-full"+suffix)
            studio.focusPad(0)
            try snapshot(view,"library"+suffix)
            studio.playDemo(3,cycle:true)
            try snapshot(view,"demo"+suffix)
            studio.stop()
            let labels=original.map(KeyLegend.label)
            try snapshot(Guide(keys:original,open:{}),"manual"+suffix)
            editor.names=labels
            try snapshot(Assignments(editor:editor),"settings"+suffix)
        }
        print("PASS language detection, fallback, live switching, persistence and project integrity")
    }
}
