import AppKit

enum Finish:Int,CaseIterable {
    case ivory,graphite,walnut,maple
    static var current:Finish {Finish(rawValue:UserDefaults.standard.object(forKey:"finish") as? Int ?? 1) ?? .ivory}
    var title:String {
        [L("Ivory · Walnut", "Белый корпус · орех"),L("Malachite · Walnut", "Малахит · орех"),L("Walnut · Dark Wood", "Орех · тёмное дерево"),L("Light Maple · Caramel", "Светлый клён · карамель")][rawValue]
    }
    var dark:Bool {self == .graphite || self == .walnut}
    var wood:Bool {self == .walnut || self == .maple}
    var panel:Int {[0xf3f2ef,0x233d40,0x80462e,0xe5bc87][rawValue]}
    var edge:Int {[0x955337,0x925c3e,0x4a2d21,0xad6d40][rawValue]}
    var plastic:Int {[0xe5e4df,0x142629,0x362620,0xe9d2ac][rawValue]}
    var knob:Int {[0xe8e8e5,0x3c5858,0x323235,0xf3eadb][rawValue]}
    var accent:Int {[0x18bbaa,0x38efd6,0xffad48,0x48dbc6][rawValue]}
    var side:Int {[0xb6b8bf,0x23252a,0x211d1e,0xbcaa94][rawValue]}
    var mark:Int {dark ? 0xf6e8cd : 0x525965}
    var ink:NSColor {NSColor(rgb:dark ? 0xfcf1e0 : 0x303139)}
    var small:NSColor {NSColor(rgb:dark ? 0xe1d8ce : (wood ? 0x493729 : 0x5d5f66))}
    func grain(onFace:Bool)->NSImage {
        let w=onFace ? 1200 : 52,h=onFace ? 760 : 1024
        let image=NSImage(size:NSSize(width:w,height:h))
        image.lockFocus()
        NSColor(rgb:onFace ? panel : edge).setFill();NSRect(x:0,y:0,width:w,height:h).fill()
        let depth=onFace ? h : w
        let length=Double(onFace ? w : h)
        for i in -28...((depth+14)*2) {
            let f=Double(i)
            let path=NSBezierPath()
            let alpha=onFace ? 0.075 : 0.17
            for j in 0...96 {
                let t=Double(j)/96.0
                let a=sin(t*12+f*0.017)*2.1 + sin(f*0.074+7*t)*1.6
                let b=sin(t*3.1+f*0.009)*(onFace ? 7 : 1.5)
                let narrow=sin(t*26+f*0.035)*0.45+cos(97*t+f)*0.16
                let v=f*0.5+a+b+narrow
                let p=onFace ? NSPoint(x:t*length,y:v) : NSPoint(x:v,y:t*length)
                if j==0 {path.move(to:p)} else {path.line(to:p)}
            }
            let tone=sin(f*13.47)+0.4*sin(f*0.28)+0.4*cos(f*0.059)
            NSColor(rgb:tone>0 ? 0xffdaa1 : 0x2d0e08).withAlphaComponent(alpha*abs(tone)).setStroke()
            path.lineWidth=0.25+0.65*abs(cos(f*2.7));path.stroke()
        }
        image.unlockFocus()
        return image
    }
}
