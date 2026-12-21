import AppKit
import SceneKit
@main enum Preview {
    static func main() throws {
        _=NSApplication.shared
        let h=Hardware(NSRect(x:0,y:0,width:1200,height:750))
        let studio=Studio(Sound())
        let m=Instrument(studio)
        let pr=PrintLayer(m, Bindings())
        pr.names=Action.codes.map(KeyLegend.label)
        // Keep the published English screenshot on the default QWERTY layout.
        if LanguageSettings.shared.resolved == .en {
            pr.names.replaceSubrange(0..<25, with:Array("ZSXDCVGBHNJMQ2W3ER5T6Y7UI").map(String.init))
            pr.names.replaceSubrange(25..<33, with:["Space","A","F","K","L",";","'","/"])
        }
        for (name,theme) in zip(["ready","malachite","walnut","maple","chord"],Finish.allCases+[.ivory]) {
            if name=="chord" {for n in [0,4,7] {m.press(n,action:n)};m.adjust(0,to:0.87)}
            h.apply(theme);pr.finish=theme
            h.sync(m,dial:0)
            h.hover(name=="ready" ? nil : (theme == .maple ? 8 : 0))
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.2))
            let photo=h.view.snapshot()
            let img=NSImage(size:CGSize(width:1200,height:750))
            img.lockFocusFlipped(true)
            photo.draw(in:NSRect(x:0,y:0,width:1200,height:750), from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            pr.draw()
            img.unlockFocus()
            try NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/"+name+".png"))
        }
    }
}
