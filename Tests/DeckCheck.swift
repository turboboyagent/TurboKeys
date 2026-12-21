import AppKit
import SwiftUI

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
        let editor=Editor(surface)
        let original=surface.bindings.keys
        studio.demoKeys={ surface.printLayer.names[$0-48] }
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
            studio.playDemo(0,cycle:true)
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
