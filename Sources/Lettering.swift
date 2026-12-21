import AppKit
import CoreText
import Carbon.HIToolbox

enum KeyLegend {
    private static let special = [36:"↩",48:"⇥",51:"⌫",53:"Esc",76:"⌤",123:"←",124:"→",125:"↓",126:"↑"]
    static func label(_ code:Int) -> String {
        if code==49 {return L("Space", "Пробел")}
        if let key = special[code] {return key}
        let keyboard = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        guard let raw = TISGetInputSourceProperty(keyboard,kTISPropertyUnicodeKeyLayoutData) else {return "#\(code)"}
        let data = unsafeBitCast(raw,to:CFData.self)
        guard let ptr = CFDataGetBytePtr(data) else {return "#\(code)"}
        let layout = UnsafeRawPointer(ptr).assumingMemoryBound(to:UCKeyboardLayout.self)
        var dead:UInt32=0, len=0
        var chars=[UniChar](repeating:0,count:8)
        let status=UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0,
                                    UInt32(LMGetKbdType()),OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                    &dead,8,&len,&chars)
        guard status==noErr,(1...chars.count).contains(len) else {return "#\(code)"}
        let translated=String(utf16CodeUnits:chars,count:len).uppercased()
        if status==noErr, !translated.isEmpty, translated.unicodeScalars.allSatisfy({$0.value>=32 && $0.value<0xf700}) {return translated}
        return "#\(code)"
    }
}

final class PrintLayer {
    let instrument:Instrument
    var names:[String]
    var hover:Int?
    var toolsVisible=false
    var labelsVisible=true
    var audioStatus:String?
    var dialPosition:Int?
    var finish=Finish.ivory {didSet {if finish != oldValue {icons.removeAll();plate=nil}}}
    private var ink:NSColor {finish.ink}
    private var small:NSColor {finish.small}
    private let lcd = NSColor(rgb:0xbce9ff)
    init(_ state:Instrument, _ map:Bindings) {
        instrument=state
        names=map.keys.map(KeyLegend.label)
    }
    // Avoid NSString.size(withAttributes:) in the playing view. Rebuilding
    // attribute dictionaries here caused an uncaught CoreText exception on
    // macOS 27.3. Keep reusable outlines, with a hard bound for changing OLED text.
    private struct Caption:Hashable {
        let value:String, size:CGFloat, weight:CGFloat, mono:Bool, spacing:CGFloat
    }
    private var outlines:[Caption:CGPath]=[:]
    private var icons:[String:NSImage]=[:]
    private func outline(_ key:Caption) -> CGPath {
        if let result=outlines[key] {return result}
        let weight=NSFont.Weight(rawValue:key.weight)
        let base=(key.mono ? NSFont.monospacedSystemFont(ofSize:key.size,weight:weight)
                           : NSFont.systemFont(ofSize:key.size,weight:weight)) as CTFont
        let result=CGMutablePath()
        var x:CGFloat=0
        for scalar in key.value.unicodeScalars {
            var code=UniChar(exactly:scalar.value) ?? 63
            var font=base, glyph:CGGlyph=0
            if !CTFontGetGlyphsForCharacters(font,&code,&glyph,1) || glyph==0 {
                font=CTFontCreateForString(base,String(scalar) as CFString,CFRange(location:0,length:1))
                if !CTFontGetGlyphsForCharacters(font,&code,&glyph,1) || glyph==0 {
                    font=base;code=63;CTFontGetGlyphsForCharacters(font,&code,&glyph,1)
                }
            }
            if let path=CTFontCreatePathForGlyph(font,glyph,nil) {
                result.addPath(path,transform:CGAffineTransform(translationX:x,y:0))
            }
            x+=CTFontGetAdvancesForGlyphs(font,.horizontal,&glyph,nil,1)+key.spacing
        }
        if outlines.count>=768 {outlines.removeAll(keepingCapacity:true)}
        outlines[key]=result
        return result
    }
    private func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,
                      _ weight:NSFont.Weight = .medium, mono:Bool=false, max:CGFloat=180, kern:CGFloat=0) {
        guard !s.isEmpty,let cg=NSGraphicsContext.current?.cgContext else {return}
        let path=outline(Caption(value:s,size:size,weight:weight.rawValue,mono:mono,spacing:kern))
        let box=path.boundingBoxOfPath
        guard !box.isEmpty,!box.isNull,box.width.isFinite else {return}
        let scale=min(1,max/box.width)
        cg.saveGState()
        cg.translateBy(x:x,y:y)
        cg.scaleBy(x:scale,y:-scale)
        cg.translateBy(x:-box.midX,y:-box.midY)
        cg.addPath(path)
        cg.setFillColor(color.cgColor)
        cg.fillPath()
        cg.restoreGState()
    }
    private func shape(_ rect:NSRect,_ radius:CGFloat,_ c:NSColor,stroke:CGFloat=0) {
        let path=NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius)
        if stroke>0 {c.setStroke();path.lineWidth=stroke;path.stroke()}
        else {c.setFill();path.fill()}
    }
    private func bevel(_ rect:NSRect,_ radius:CGFloat, _ colors:[NSColor],_ angle:CGFloat=0) {
        let path=NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius)
        NSGradient(colors:colors)?.draw(in:path,angle:angle)
    }
    private func line(_ p:CGPoint,_ q:CGPoint,_ c:NSColor,_ width:CGFloat=1) {
        let path=NSBezierPath();path.move(to:p);path.line(to:q);path.lineWidth=width
        c.setStroke();path.stroke()
    }
    private func sym(_ name:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor) {
        let key=name+String(Int(size))+(color == .white ? "w" : "c")
        if icons[key]==nil {
            let config=NSImage.SymbolConfiguration(pointSize:size,weight:.semibold)
                .applying(.init(paletteColors:[color]))
            icons[key]=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(config)
        }
        guard let s=icons[key] else {return}
        let r=NSRect(x:x-s.size.width/2,y:y-s.size.height/2,width:s.size.width,height:s.size.height)
        s.draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    private var plate:CGImage?
    private var plateScale=0
    private func plateArtwork() {
        // Printed markings and reflected light are composited at the actual display scale.
        NSGraphicsContext.saveGraphicsState()
        let cutout=NSBezierPath(rect:NSRect(x:62,y:402,width:1076,height:314))
        cutout.windingRule = .evenOdd
        for n in Layout.blacks {cutout.appendRect(Layout.key(n))}
        cutout.addClip()
        for n in Layout.whites {
            let r=Layout.key(n)
            bevel(NSRect(x:r.minX+1,y:402,width:r.width-2,height:307),2,
                   [.black.withAlphaComponent(0.055),.white.withAlphaComponent(0.08),.clear,.black.withAlphaComponent(0.025)])
            bevel(NSRect(x:r.minX+1,y:402,width:r.width-2,height:38),0,
                   [.black.withAlphaComponent(0.21),.black.withAlphaComponent(0.035),.clear],90)
        }
        NSGraphicsContext.restoreGraphicsState()
        for n in Layout.blacks {
            let r=Layout.key(n)
            let dy:CGFloat=0
            let face=NSRect(x:r.minX+1,y:403,width:r.width-2,height:179+dy)
            bevel(face,3,[.white.withAlphaComponent(0.22),.white.withAlphaComponent(0.06),.clear,.black.withAlphaComponent(0.14),.black.withAlphaComponent(0.42)])
            bevel(NSRect(x:r.minX+3,y:403,width:r.width-6,height:177+dy),2,[.black.withAlphaComponent(0.28),.clear,.white.withAlphaComponent(0.045)],90)
            line(CGPoint(x:r.minX+3,y:582+dy),CGPoint(x:r.maxX-3,y:582+dy),.white.withAlphaComponent(0.24),0.8)
        }
        text("TURBOBOY",139,377,19,ink,.bold,kern:1.55)
        text("KEYS",248,377,19,ink,.regular,kern:2)
        text("25",302,377,14,ink,.bold,mono:true)
        for i in 0..<4 {
            let x:CGFloat=346+CGFloat(i)*9
            line(CGPoint(x:x,y:384),CGPoint(x:x+5,y:370),NSColor(rgb:i<2 ? 0x04baa7 : 0xed874b),4)
        }
        line(CGPoint(x:400,y:377),CGPoint(x:837,y:377),small.withAlphaComponent(0.35),1)
        text("POLY  /  LOOP STUDIO",998,377,11,small,.semibold,kern:2)
        for i in 0..<4 {
            let p=Layout.button(i)
            text(["Shift","Hold","Oct −","Oct +"][i],p.x,p.y-2,12.8,i==0 ? .white : ink,.semibold)
        }
        text("Chord",1089,91,9,small)
        text("←    Transpose    →",1050,150,9.5,small)
        for i in 0...1 {
            let r=Layout.strip(i)
            bevel(r,2,[.black.withAlphaComponent(0.10),.white.withAlphaComponent(0.13),.clear])
            let x=r.midX
            sym("arrow.up",x,i==0 ? 185 : 319,11,ink)
            if i==0 {sym("arrow.down",x,328,11,ink)}
            let y=i==0 ? r.midY : 331
            line(CGPoint(x:x-12,y:y),CGPoint(x:x+12,y:y),ink,1.3)
        }
        for i in 0..<8 {
            let p=Layout.knob(i)
            text(["CUTOFF","PRESENCE","TIME","VIBRATO","DRIVE","AIR","DELAY","ROOM"][i],p.x,p.y+46,9.6,small,.semibold,kern:0.6)
        }
        for i in 0..<4 {text(["LOW","MID","HIGH","LEVEL"][i],Layout.rail(i),230,9.6,small,.semibold,kern:0.6)}
        // Knob caps sit above the plate. The spill of light on hover is
        // rendered in the 3D scene, below the grip and its position marker.
        for i in 0...8 {
            let p=Layout.knob(i)
            let r:CGFloat=i==8 ? 29.5 : 23.6
            let cap=NSRect(x:p.x-r,y:p.y-r-4,width:r*2,height:r*1.96)
            bevel(cap,r,[.white.withAlphaComponent(0.20),.white.withAlphaComponent(0.02),.black.withAlphaComponent(0.12)],45)
            let sheen=NSBezierPath()
            sheen.appendArc(withCenter:CGPoint(x:p.x,y:p.y-4),radius:r-1,startAngle:190,endAngle:309)
            NSColor.white.withAlphaComponent(0.38).setStroke();sheen.lineWidth=0.9;sheen.stroke()
            if i<8 {
                for j in -5...5 {
                    let a=CGFloat(j)*CGFloat.pi*0.16
                    func tick(_ d:CGFloat)->CGPoint {CGPoint(x:p.x+sin(a)*d,y:p.y+1-cos(a)*d)}
                    line(tick(32),tick(j%5==0 ? 37 : 34.6),small.withAlphaComponent(j%5==0 ? 0.6 : 0.36),1.1)
                }
            }
        }
    }
    private func drawPlate() {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let scale=max(1,min(3,Int(abs(cg.ctm.a).rounded(.up))))
        if plate==nil || scale != plateScale {
            let space=CGColorSpace(name:CGColorSpace.sRGB)!
            guard let canvas=CGContext(data:nil,width:1200*scale,height:750*scale,bitsPerComponent:8,
                                      bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            else {plateArtwork();return}
            canvas.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(cgContext:canvas,flipped:true)
            plateArtwork()
            NSGraphicsContext.restoreGraphicsState()
            plate=canvas.makeImage();plateScale=scale
        }
        if let plate {cg.draw(plate,in:CGRect(x:0,y:0,width:1200,height:750))}
    }
    func draw() {
        let s=instrument
        drawPlate()
        for n in Layout.whites where s.keyLit(n) {
            let r=Layout.key(n)
            bevel(NSRect(x:r.minX+1,y:595,width:r.width-2,height:115),3,[.clear,NSColor(rgb:0x04ad99).withAlphaComponent(0.70)],90)
        }
        if labelsVisible {
            for n in 0...24 {
                let r=Layout.key(n),black=Layout.blacks.contains(n)
                let isDown=s.keyLit(n),held=s.held.contains(n+s.base) || s.studio?.player.notes[n+s.base] != nil
                let y:CGFloat=(black ? 545 : 663)+(isDown ? 2 : 0)
                let shade:NSColor=isDown ? .white : (black ? NSColor(rgb:0xededf2) : NSColor(rgb:0x41444b))
                if isDown || held {
                    shape(NSRect(x:r.midX-13,y:y-15,width:26,height:30),6,
                          NSColor(rgb:0x046b63).withAlphaComponent(isDown ? 0.79 : 0.38))
                }
                text(names[n],r.midX,y,black ? 18 : 21,shade,.semibold,max:black ? 28 : 54)
                if n%12==0 {text(Action.pitchName(n+s.base),r.midX,y+23,10,isDown ? .white : NSColor(rgb:0x626368),.medium,mono:true)}
            }
        }
        for i in 0...1 {
            let r=Layout.strip(i),x=r.midX
            let value=i==0 ? (s.pitch+1)/2 : s.mod
            if (i==0 && s.pitch != 0) || (i==1 && s.mod != 0) || hover==i+12 {
                let yy = r.maxY - 5 - value*(r.height-10)
                shape(CGRect(x:x-21,y:yy-2,width:42,height:4),2,NSColor(rgb:0x1678ec))
            }
        }
        for i in 0..<8 {
            let pad=Layout.pad(i)
            let pressed=s.down(25+i) || (s.studio?.lit(s.bank*8+i) ?? false)
            let color:NSColor = pressed ? .white : NSColor(rgb:0xd9e1eb)
            bevel(NSRect(x:pad.x-37.5,y:pad.y-38,width:75,height:74),3,
                  [.white.withAlphaComponent(0.092),.clear,.black.withAlphaComponent(0.12)],67)
            let y = pad.y + (s.down(25+i) ? 1 : 0)
            if labelsVisible && !s.shifted {
                text(names[i+25],pad.x,y-8,16,color,.semibold,max:62)
            }
            let markingY=y+(s.shifted || !labelsVisible ? 0 : 17)
            if (3...6).contains(i) {
                sym(["repeat","stop.fill","play.fill","circle.fill"][i-3],pad.x,markingY,s.shifted ? 15 : 10,color)
            } else {
                text(["Arp","Pad","Prog","","","","","Tap"][i],pad.x,markingY,s.shifted ? 15 : 10,color,.medium)
            }
        }
        display()
        for i in 0..<4 {
            let x=Layout.rail(i),y=Layout.sliderY(s.values[i+8])
            for k in 0...10 {
                let t=196-CGFloat(k)*12.5
                if abs(t-y)>15 {
                    for d:CGFloat in [-1,1] {
                        line(CGPoint(x:x+d*8,y:t),CGPoint(x:x+d*(k%5==0 ? 16 : 12),y:t),small.withAlphaComponent(0.55),0.9)
                    }
                }
            }
            bevel(NSRect(x:x-23,y:y-12,width:46,height:23),2,[.white.withAlphaComponent(0.24),.clear,.black.withAlphaComponent(0.14)],90)
            for k:CGFloat in [-8,-5,5,8] {
                line(CGPoint(x:x-17,y:y+k),CGPoint(x:x+17,y:y+k),NSColor.black.withAlphaComponent(0.13),0.7)
                line(CGPoint(x:x-17,y:y+k+0.9),CGPoint(x:x+17,y:y+k+0.9),NSColor.white.withAlphaComponent(0.29),0.7)
            }
        }
        let st=s.studio
        let isWave=st?.recordingURL != nil
        let rec=st?.recording==true || st?.phase == .armed || st?.phase == .count
        let running=st?.playing==true
        let lamp=NSColor(rgb:isWave || rec ? 0xff5157 : running ? 0x43f4a8 : 0x93a1ae)
        let badge=isWave ? "WAV" : st?.demo != nil ? L("DEMO","ДЕМО") : rec ? L("REC","ЗАП") : running ? L("PLAY","ИГРА") : L("TRACKS", "ДОРОЖКИ")
        let value=st?.phase == .count ? "\(Int(ceil(-(st?.position ?? 0))))" : st?.beatLabel ?? ""
        text(badge+(running ? " "+value : "  ⌘L"),872,122,10.6,lamp,.semibold,mono:true,max:99)
        if toolsVisible {sym("arrow.down.right",1160,722,12,small)}
    }
    private func display() {
        let s=instrument
        let r=Layout.oled
        shape(r,3,NSColor(rgb:0x050a10))
        let shadow=NSShadow();shadow.shadowColor=NSColor(rgb:0x56b6ff).withAlphaComponent(0.62)
        shadow.shadowBlurRadius=3;shadow.shadowOffset = .zero
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        let status = "O\(s.octave>=0 ? "+" : "")\(s.octave)  \(s.bankName)  \(s.arp ? "ARP" : "V\(s.velocity)")"
        let counting=s.studio?.phase == .count || s.studio?.phase == .armed
        let demo=s.studio?.demo
        let detail=demo.map { _ in String(format:"%.1f BPM",s.studio?.demoBPM ?? 0) }
        let top=audioStatus != nil ? L("Audio","Звук") : counting ? L("Ready...", "Отсчёт…") : (s.message?.0 ?? demo?.name ?? Patch.names[s.patch])
        let bottom=audioStatus.map { _ in L("Offline", "Нет связи") } ?? (counting ? s.studio?.info : s.message?.1) ?? detail ?? status
        text(top,r.midX,69,14,lcd,.semibold,mono:true,max:94)
        text(bottom,r.midX,90,12,lcd,.medium,mono:true,max:93)
        NSGraphicsContext.restoreGraphicsState()
    }
}
