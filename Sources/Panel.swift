import AppKit
import SceneKit

final class FloatingCase:NSWindow {
    weak var keyboard:PlayingSurface?
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
    override func sendEvent(_ event:NSEvent) {
        if isKeyWindow, let keyboard, keyboard.input(event) {return}
        super.sendEvent(event)
    }
    // A borderless case has no standard close button for AppKit to press.
    // Ask the delegate directly so the regular save / cancel flow still runs.
    override func performClose(_ sender:Any?) {
        guard attachedSheet == nil else {return}
        if delegate?.windowShouldClose?(self) != false {close()}
    }
    private func limits(_ screen:NSScreen) -> (CGFloat,CGFloat) {
        let r=screen.visibleFrame
        let maximum=min(1760, r.width-24, (r.height-24)*1.6)
        return (min(920,maximum),maximum)
    }
    func resizeCase(width:CGFloat, anchored:Bool=false, centered:Bool=false) {
        guard let display=screen ?? NSScreen.main else {return}
        let (lo,hi)=limits(display)
        let visible=display.visibleFrame
        let w=min(hi,max(lo,width)).rounded(.down),h=w/1.6
        var x = anchored ? frame.minX : frame.midX-w/2
        var y = anchored ? frame.maxY-h : frame.midY-h/2
        if centered {x=visible.midX-w/2;y=visible.midY-h/2}
        x=min(visible.maxX-w,max(visible.minX,x))
        y=min(visible.maxY-h,max(visible.minY,y))
        setFrame(NSRect(x:x.rounded(),y:y.rounded(),width:w,height:h),display:true)
    }
}

// Own the mouse and accessibility action, keeping typing focus on the keys.
private final class CaseTool:NSButton {
    let backdrop:NSView
    let icon:NSImageView
    init(_ index:Int) {
        let config=NSImage.SymbolConfiguration(pointSize:11.5,weight:.semibold)
        let symbol=["xmark","minus","stop.fill","gearshape.fill"][index]
        let image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)!.withSymbolConfiguration(config)!
        icon=NSImageView(image:image)
        icon.imageAlignment = .alignCenter
        icon.imageScaling = .scaleProportionallyDown
        icon.contentTintColor=index==0 ? .white : .labelColor
        if #available(macOS 26.0,*) {
            let glass=NSGlassEffectView(frame:.zero)
            glass.style = .regular
            glass.tintColor=index==0 ? NSColor.systemRed.withAlphaComponent(0.82) : nil
            glass.contentView=icon
            backdrop=glass
        } else {
            let blur=NSVisualEffectView(frame:.zero)
            blur.blendingMode = .withinWindow
            blur.material = .hudWindow
            blur.state = .active
            blur.wantsLayer=true
            if index==0 {blur.layer?.backgroundColor=NSColor.systemRed.cgColor}
            blur.addSubview(icon)
            backdrop=blur
        }
        super.init(frame:.zero)
        tag=index
        title=""
        isBordered=false
        focusRingType = .none
        refusesFirstResponder=true
        setButtonType(.momentaryChange)
        addSubview(backdrop)
        localize()
        isHidden=true
    }
    required init?(coder:NSCoder){fatalError()}
    func localize() {
        let titles=[L("Close instrument","Закрыть инструмент"),L("Minimize","Свернуть"),
                    L("Stop all notes, playback and recording","Остановить все ноты, воспроизведение и запись"),
                    L("Settings","Настройки")]
        setAccessibilityLabel(titles[tag])
        toolTip=titles[tag]+"  "+["⌘W","⌘M","Esc","⌘,"][tag]
    }
    override var isHighlighted:Bool {
        didSet {backdrop.alphaValue=isHighlighted ? 0.62 : 1}
    }
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {super.hitTest(point) == nil ? nil : self}
    override func layout() {
        super.layout()
        backdrop.frame=bounds
        let r=bounds.width/2
        if #available(macOS 26.0,*),let glass=backdrop as? NSGlassEffectView {
            glass.cornerRadius=r
        } else {
            backdrop.layer?.cornerRadius=r;backdrop.layer?.masksToBounds=true
            icon.frame=backdrop.bounds
        }
    }
}

final class PlayingSurface:NSView {
    private let caseTools=(0..<4).map(CaseTool.init)
    override func layout() {
        super.layout()
        let d=max(22,min(28,(bounds.width/57).rounded()))
        let margin=max(22,(bounds.width/47).rounded())
        let gap:CGFloat=7
        for (i,key) in caseTools.enumerated() {
            let x=i<2 ? margin+CGFloat(i)*(gap+d) : bounds.width-margin-d-CGFloat(3-i)*(gap+d)
            key.frame=NSRect(x:x,y:9,width:d,height:d)
        }
    }
    private func revealTools(_ visible:Bool) {
        printLayer.toolsVisible=visible
        for key in caseTools {key.isHidden = !visible}
    }
    let model:Instrument
    let hardware:Hardware
    let printLayer:PrintLayer
    let bindings:Bindings
    var openMapping:(Int?)->Void = {_ in}
    private var watch:NSTrackingArea?
    private var dial=0.0
    var openDeck:()->Void={}
    var openSounds:(Int)->Void={_ in}
    var panic:()->Void={}
    private var scrollRemainder=0.0, lastScroll=0.0
    func apply(_ finish:Finish) {
        hardware.apply(finish);printLayer.finish=finish;update()
    }
    private func hover(_ item:Int?) {
        if printLayer.hover != item {
            scrollRemainder=0;printLayer.hover=item;hardware.hover(item);needsDisplay=true
        }
    }
    private enum Drag {
        case note, button, knob(Int,Double), slider(Int,CGFloat), strip(Int), dial(Int), move, resize
    }
    private var drag:Drag?
    private var start=CGPoint.zero
    private var origin=CGPoint.zero
    private var originalFrame=CGRect.zero
    private static let clickID = -1
    private static let modShiftID = -2
    private var noteUnderMouse:Int?
    private var ignoreUp = Set<Int>()
    private var notifyLayout:NSObjectProtocol?
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}

    init(frame:NSRect,model:Instrument,hardware:Hardware,bindings:Bindings) {
        self.model=model;self.hardware=hardware;self.bindings=bindings
        self.printLayer=PrintLayer(model,bindings)
        super.init(frame:frame)
        wantsLayer=true
        layer?.isOpaque=false
        autoresizingMask=[.width,.height]
        for tool in caseTools {
            tool.target=self
            tool.action=#selector(useTool(_:))
            addSubview(tool)
        }
        model.refresh = { [weak self] in self?.update() }
        notifyLayout = NotificationCenter.default.addObserver(forName:NSTextInputContext.keyboardSelectionDidChangeNotification,object:nil,queue:.main) { [weak self] _ in
            self?.reloadLabels()
        }
        update()
    }
    required init?(coder:NSCoder){fatalError()}
    @objc private func useTool(_ sender:NSButton) {
        switch sender.tag {
        case 0:window?.performClose(sender)
        case 1:window?.miniaturize(sender)
        case 2:panic()
        case 3:openMapping(nil)
        default:break
        }
    }
    func reloadLabels() {
        caseTools.forEach{$0.localize()}
        printLayer.names=bindings.keys.map(KeyLegend.label)
        needsDisplay=true
    }
    func update() {
        hardware.sync(model,dial:dial)
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        cg.saveGState()
        cg.scaleBy(x:bounds.width/Layout.width,y:bounds.height/Layout.height)
        printLayer.draw()
        cg.restoreGState()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let watch { removeTrackingArea(watch) }
        let area=NSTrackingArea(rect:.zero,options:[.activeInActiveApp,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self,userInfo:nil)
        watch=area;addTrackingArea(area)
    }
    func resetInput(_ notify:Bool=false) {
        ignoreUp=Set(model.presses.keys.filter{$0>=0})
        drag=nil;noteUnderMouse=nil
        hover(nil);revealTools(false)
        model.panic(notify)
    }
    func input(_ e:NSEvent) -> Bool {
        guard e.type == .keyDown || e.type == .keyUp || e.type == .flagsChanged else {return false}
        let id=Int(e.keyCode)
        if e.type == .flagsChanged {
            if id==56 || id==60 {
                if e.modifierFlags.contains(.shift) {model.press(Self.modShiftID,action:Action.shift)}
                else {model.release(Self.modShiftID)}
            }
            return false
        }
        if e.type == .keyUp {
            if ignoreUp.remove(id) != nil {return true}
            if model.presses[id] != nil {model.release(id);return true}
            return false
        }
        guard e.modifierFlags.intersection([.command,.control,.option]).isEmpty else {return false}
        if id==53 {panic();return true}
        guard let action=bindings.keys.firstIndex(of:id) else {return false}
        if !e.isARepeat {ignoreUp.remove(id);model.press(id,action:action)}
        return true
    }
    override func keyDown(with event:NSEvent) { _ = input(event) }
    override func keyUp(with event:NSEvent) { _ = input(event) }
    private func point(_ event:NSEvent) -> CGPoint {
        let p=convert(event.locationInWindow,from:nil)
        return CGPoint(x:p.x*Layout.width/bounds.width,y:p.y*Layout.height/bounds.height)
    }
    private func inBox(_ p:CGPoint,_ center:CGPoint,_ w:CGFloat,_ h:CGFloat) -> Bool {
        abs(p.x-center.x)<=w/2 && abs(p.y-center.y)<=h/2
    }
    private func control(_ p:CGPoint) -> Int? {
        for i in 0..<8 where inBox(p,Layout.knob(i),64,65) {return i}
        for i in 0..<4 where abs(p.x-Layout.rail(i))<30 && (48...217).contains(p.y) {return i+8}
        for i in 0...1 where Layout.strip(i).insetBy(dx:-3,dy:-4).contains(p) {return i+12}
        if inBox(p,Layout.knob(8),75,75) {return 14}
        return nil
    }
    private func target(_ p:CGPoint) -> Int? {
        if let key=Layout.keyAt(p) {return key}
        for i in 0..<8 where inBox(p,Layout.pad(i),86,86) {return i+25}
        for i in 0..<4 where inBox(p,Layout.button(i),62,39) {return i+33}
        return nil
    }
    override func mouseEntered(with event:NSEvent) {mouseMoved(with:event)}
    override func mouseMoved(with event:NSEvent) {
        let p=point(event)
        let local=convert(event.locationInWindow,from:nil)
        let tools = local.y < max(42,caseTools[0].frame.maxY+5) || (p.x>1140 && p.y>690)
        let item=control(p)
        if tools != printLayer.toolsVisible || item != printLayer.hover {
            revealTools(tools);hover(item);needsDisplay=true
        }
        if p.x>1150 && p.y>695 {NSCursor.crosshair.set()}
        else if item != nil || target(p) != nil || Layout.deck.contains(p) || Layout.oled.contains(p) {NSCursor.pointingHand.set()}
        else {NSCursor.arrow.set()}
    }
    override func mouseExited(with event:NSEvent) {
        revealTools(false);hover(nil);needsDisplay=true;NSCursor.arrow.set()
    }
    override func rightMouseDown(with event:NSEvent) {openMapping(target(point(event)))}
    private func mouseNote(_ p:CGPoint) {
        let n=Layout.keyAt(p)
        if n == noteUnderMouse {return}
        model.release(Self.clickID)
        noteUnderMouse=n
        if let n {
            let r=Layout.key(n)
            let v=Int(min(127,max(25,38+86*(p.y-r.minY)/r.height)))
            model.press(Self.clickID,action:n,velocity:v)
        }
    }
    override func mouseDown(with event:NSEvent) {
        let p=point(event)
        window?.makeFirstResponder(self)
        origin=NSEvent.mouseLocation;start=p;originalFrame=window?.frame ?? .zero
        // The first click on entry may arrive before the first tracking event.
        let local=convert(event.locationInWindow,from:nil)
        if let tool=caseTools.first(where:{$0.frame.contains(local)}) {
            revealTools(true)
            useTool(tool)
            return
        }
        if p.x>1150 && p.y>695 {drag = .resize;return}
        if Layout.deck.contains(p) {openDeck();return}
        if Layout.oled.contains(p) {openMapping(nil);return}
        if let t=target(p) {
            if (25...32).contains(t) && event.modifierFlags.contains(.option) {
                openSounds(model.bank*8+t-25)
            }
            else if t<25 {drag = .note;mouseNote(p)}
            else if t==Action.shift {model.latchShift()}
            else {drag = .button;model.press(Self.clickID,action:t)}
            return
        }
        if let c=control(p) {
            if c==14 {drag = .dial(model.patch);return}
            if c>=12 {drag = .strip(c-12);setStrip(c-12,p);return}
            if event.clickCount>1 {model.adjust(c,to:Patch.initial[model.patch][c]);return}
            if c<8 {
                drag = .knob(c,model.values[c])
                model.adjust(c,to:model.values[c])
            } else {
                let off=p.y-Layout.sliderY(model.values[c])
                let offset = abs(off)<16 ? off : 0
                drag = .slider(c,offset)
                model.adjust(c,to:(196-p.y+offset)/125)
            }
            return
        }
        drag = .move
    }
    private func setStrip(_ i:Int,_ p:CGPoint) {
        let r=Layout.strip(i)
        model.strip(i,value:(r.maxY-p.y-5)/(r.height-10))
    }
    override func mouseDragged(with event:NSEvent) {
        let p=point(event)
        let loc=NSEvent.mouseLocation
        let dx=loc.x-origin.x,dy=loc.y-origin.y
        switch drag {
        case .knob(let i,let value):model.adjust(i,to:value+(start.y-p.y+(p.x-start.x)*0.25)/174)
        case .slider(let i,let offset):model.adjust(i,to:(196-p.y+offset)/125)
        case .strip(let i):setStrip(i,p)
        case .note:mouseNote(p)
        case .dial(let index):
            let amount=Int((start.y-p.y+p.x-start.x)/28)
            let count=Patch.names.count
            let n=(index+amount%count+count)%count
            if model.patch != n {dial=Double(index+amount);model.select(n)}
        case .move:
            window?.setFrameOrigin(CGPoint(x:originalFrame.minX+dx,y:originalFrame.minY+dy))
        case .resize:
            let delta = abs(dx)>abs(dy) ? dx : -dy*1.6
            (window as? FloatingCase)?.resizeCase(width:originalFrame.width+delta,anchored:true)
        default:break
        }
    }
    override func mouseUp(with event:NSEvent) {
        switch drag {
        case .strip(0):model.returnPitch()
        case .button,.note:model.release(Self.clickID)
        case .dial:
            let p=point(event)
            if hypot(p.x-start.x,p.y-start.y)<5 {dial+=1;model.select(model.patch+1)}
        case .resize,.move:
            if let casing=window as? FloatingCase {
                casing.resizeCase(width:casing.frame.width)
                UserDefaults.standard.set(casing.frame.width,forKey:"caseWidth")
            }
        default:break
        }
        drag=nil;noteUnderMouse=nil
        mouseMoved(with:event)
    }
    override func scrollWheel(with event:NSEvent) {
        guard let i=control(point(event)),event.momentumPhase.isEmpty else {return}
        hover(i)
        let delta=event.scrollingDeltaY
        guard delta != 0 else {return}
        if i==14 {
            if event.timestamp-lastScroll>0.35 {scrollRemainder=0}
            lastScroll=event.timestamp
            scrollRemainder += event.hasPreciseScrollingDeltas ? delta/34 : (delta>0 ? 1 : -1)
            let steps=Int(scrollRemainder)
            if steps != 0 {
                scrollRemainder -= Double(steps)
                let step=steps>0 ? 1 : -1
                dial+=Double(step)
                model.select(model.patch+step)
            }
            return
        }
        let speed=(event.hasPreciseScrollingDeltas ? 0.0035 : 0.035)*(event.modifierFlags.contains(.option) ? 0.15 : 1)
        if i<12 {model.adjust(i,to:model.values[i]+delta*speed)}
        else if i==13 {model.strip(1,value:model.mod+delta*speed)}
        else {model.strip(0,value:(model.pitch+1)/2+delta*speed);model.returnPitch()}
    }
}
