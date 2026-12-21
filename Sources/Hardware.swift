import AppKit
import SceneKit

extension NSColor {
    convenience init(rgb:Int) {
        self.init(srgbRed:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
}
enum Layout {
    static let width:CGFloat = 1200, height:CGFloat = 750
    static let whites = [0,2,4,5,7,9,11,12,14,16,17,19,21,23,24]
    static let blacks = [1,3,6,8,10,13,15,18,20,22]
    static let blackX:[CGFloat] = [0.87,2.1,3.8,5,6.2,7.87,9.1,10.8,12,13.2]
    static let tilt:CGFloat = 0.195
    static let pitch:CGFloat = 71.2
    static func key(_ n:Int) -> CGRect {
        if let i=whites.firstIndex(of:n) {
            return CGRect(x:66.8+CGFloat(i)*pitch,y:402,width:pitch-1.6,height:310)
        }
        let x=66+blackX[blacks.firstIndex(of:n)!]*pitch
        return CGRect(x:x-19.5,y:403,width:39,height:186)
    }
    static func keyAt(_ p:CGPoint) -> Int? {
        for n in blacks+whites where key(n).contains(p) {return n}
        return nil
    }
    static func knob(_ i:Int) -> CGPoint {
        i==8 ? CGPoint(x:872,y:180) : CGPoint(x:427+CGFloat(i%4)*105,y:75+CGFloat(i/4)*108)
    }
    static func pad(_ i:Int) -> CGPoint {CGPoint(x:110+CGFloat(i)*109.2,y:306)}
    static func button(_ i:Int) -> CGPoint {CGPoint(x:1012+CGFloat(i%2)*77,y:68+CGFloat(i/2)*56)}
    static func rail(_ i:Int) -> CGFloat {110+CGFloat(i)*76}
    static func strip(_ i:Int) -> CGRect {CGRect(x:985+CGFloat(i)*78,y:169,width:54,height:178)}
    static func sliderY(_ v:Double) -> CGFloat {196 - 125*CGFloat(v)}
    static let deck=CGRect(x:816,y:107,width:112,height:32)
    static let oled = CGRect(x:821,y:54,width:102,height:50)
}

// All visible components are independent meshes in an orthographic scene.
// Coordinates are in panel points. Z is height above the face of the case.
final class Hardware {
    let scene = SCNScene()
    let camera = SCNNode()
    let view:SCNView
    private var keys:[Int:SCNNode]=[:], caps:[SCNNode]=[], pads:[SCNNode]=[], lights:[SCNMaterial]=[]
    private var whiteKeys:[Int:SCNMaterial]=[:]
    private var knobs:[SCNNode]=[], sliders:[SCNNode]=[], buttons:[SCNNode]=[]
    private let cosine = sqrt(1-Layout.tilt*Layout.tilt)
    private let bodyColor=0xe6e5e2
    private var previous:[Int:Int]=[:]
    private var lastValues:[Double]=[]
    private var padColors:[Int]=[]
    private var buttonColors:[Int]=[]

    init(_ frame:NSRect) {
        view=SCNView(frame:frame,options:nil)
        view.wantsLayer=true
        view.layer?.isOpaque=false
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously=false
        view.allowsCameraControl=false
        view.autoenablesDefaultLighting=false
        scene.background.contents = NSColor.clear
        let cam=SCNCamera()
        cam.usesOrthographicProjection=true
        cam.orthographicScale=Double(Layout.height/2)
        cam.zNear=10;cam.zFar=3800
        camera.camera=cam
        camera.position=SCNVector3(600,-375*cosine-1800*Layout.tilt,-375*Layout.tilt+1800*cosine)
        camera.eulerAngles.x=asin(Layout.tilt)
        scene.rootNode.addChildNode(camera)
        lighting()
        assemble()
        view.scene=scene
        view.pointOfView=camera
    }
    private func lighting() {
        let sky=SCNLight()
        sky.type = .ambient;sky.color=NSColor(rgb:0xe9efff);sky.intensity=450
        let flat=SCNNode();flat.light=sky;scene.rootNode.addChildNode(flat)
        func lamp(_ p:SCNVector3,_ intensity:CGFloat,_ color:Int,_ shadows:Bool) {
            let node=SCNNode()
            let light=SCNLight();light.type = .directional
            light.intensity=intensity;light.color=NSColor(rgb:color)
            light.castsShadow=shadows
            if shadows {
                light.shadowColor=NSColor(white:0,alpha:0.36)
                light.shadowMode = .forward
                light.shadowRadius=7
                light.shadowSampleCount=24
                light.shadowMapSize=CGSize(width:4096,height:4096)
                light.automaticallyAdjustsShadowProjection=false
                light.orthographicScale=810
                light.zNear=20;light.zFar=3000
                light.shadowBias=0.6
            }
            node.position=p;node.light=light
            node.look(at:SCNVector3(600,-375,0))
            scene.rootNode.addChildNode(node)
        }
        lamp(SCNVector3(-160,350,1370),660,0xfff7ed,true)
        lamp(SCNVector3(1700,-420,500),150,0xe4f0ff,false)
    }
    private func material(_ color:Int,_ gloss:CGFloat=0.095) -> SCNMaterial {
        let m=SCNMaterial();m.lightingModel = .blinn
        m.diffuse.contents=NSColor(rgb:color)
        m.specular.contents=NSColor(white:gloss,alpha:1)
        m.shininess=0.38
        m.locksAmbientWithDiffuse=true
        return m
    }
    @discardableResult private func block(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,
                           _ bottom:CGFloat,_ top:CGFloat,_ edge:CGFloat,_ color:Int,
                           _ gloss:CGFloat=0.08,parent:SCNNode?=nil) -> SCNNode {
        let geom=SCNBox(width:w,height:h/cosine,length:top-bottom,chamferRadius:edge)
        geom.chamferSegmentCount=5
        geom.materials=[material(color,gloss)]
        let node=SCNNode(geometry:geom)
        node.position=SCNVector3(x,-y/cosine,(top+bottom)/2)
        (parent ?? scene.rootNode).addChildNode(node)
        return node
    }
    private func wheel(_ parent:SCNNode, _ r:CGFloat,_ bottom:CGFloat,_ top:CGFloat,
                       _ color:Int,_ facets:Int=64,_ gloss:CGFloat=0.10) -> SCNNode {
        let geom=SCNCylinder(radius:r,height:top-bottom)
        geom.radialSegmentCount=facets
        geom.materials=[material(color,gloss)]
        let node=SCNNode(geometry:geom)
        node.eulerAngles.x = .pi/2;node.position.z=(top+bottom)/2
        parent.addChildNode(node)
        return node
    }
    private var rails:[SCNMaterial]=[],shell:[SCNMaterial]=[],face:[SCNMaterial]=[]
    private var grips:[SCNMaterial]=[],rims:[SCNMaterial]=[],markers:[SCNMaterial]=[]
    private var glows:[Int:SCNNode]=[:]
    private static let backlight:CGFloat = 0.35
    private var hovered:Int?
    private var finish=Finish.ivory
    func apply(_ value:Finish) {
        finish=value
        let timber=value.grain(onFace:false)
        let faceImage=value.wood ? value.grain(onFace:true) : nil
        for rail in rails {rail.diffuse.contents=timber}
        for item in face {
            if let faceImage {item.diffuse.contents=faceImage}
            else {item.diffuse.contents=NSColor(rgb:value.panel)}
        }
        for item in shell {item.diffuse.contents=NSColor(rgb:value.plastic)}
        for item in grips {item.diffuse.contents=NSColor(rgb:value.knob)}
        for item in rims {item.diffuse.contents=NSColor(rgb:value.side)}
        for item in markers {item.diffuse.contents=NSColor(rgb:value.mark)}
        let color=NSColor(rgb:value.accent)
        for node in glows.values {node.geometry?.firstMaterial?.multiply.contents=color}
        buttonColors=[]
        view.needsDisplay=true
    }
    private func glow(_ parent:SCNNode,_ id:Int,_ w:CGFloat,_ h:CGFloat,_ z:CGFloat) {
        let image=NSImage(size:NSSize(width:128,height:128))
        image.lockFocus()
        let stops:[NSColor]=[.white,.white.withAlphaComponent(0.94),.white.withAlphaComponent(0.42),.white.withAlphaComponent(0.09),.clear]
        let gradient=NSGradient(colors:stops,atLocations:[0,0.42,0.58,0.79,1],colorSpace:.deviceRGB)
        gradient?.draw(fromCenter:NSPoint(x:64,y:64),radius:0,toCenter:NSPoint(x:64,y:64),radius:64,options:[])
        image.unlockFocus()
        let geom=SCNPlane(width:w,height:h)
        let mat=SCNMaterial()
        mat.lightingModel = .constant;mat.diffuse.contents=image
        mat.writesToDepthBuffer=false
        mat.multiply.contents=NSColor(rgb:finish.accent)
        geom.materials=[mat]
        let spill=SCNNode(geometry:geom)
        spill.position.z=z
        spill.opacity=0
        parent.addChildNode(spill)
        glows[id]=spill
    }
    func hover(_ id:Int?) {
        guard id != hovered else {return}
        SCNTransaction.begin()
        SCNTransaction.animationDuration=0
        if let old=hovered {glows[old]?.opacity=0}
        hovered=id
        if let id {glows[id]?.opacity=0.98*Self.backlight}
        SCNTransaction.commit()
        view.needsDisplay=true
    }
    private func white(_ rect:CGRect,_ pivot:SCNNode)->SCNNode {
        let cut=186.6/cosine
        let w=rect.width/2
        var left = -w,right=w
        for n in Layout.blacks {
            let other=Layout.key(n)
            guard other.maxX>rect.minX,other.minX<rect.maxX else {continue}
            if other.midX<rect.midX {left=other.maxX-rect.midX+0.95}
            else {right=other.minX-rect.midX-0.95}
        }
        let path=NSBezierPath()
        let bottom = -rect.height/cosine
        path.move(to:.init(x:left,y:0))
        path.line(to:.init(x:left,y:-cut))
        if left != -w {path.line(to:.init(x:-w,y:-cut))}
        path.line(to:.init(x:-w,y:bottom+3))
        path.curve(to:.init(x:-w+3,y:bottom),controlPoint1:.init(x:-w,y:bottom+1.3),controlPoint2:.init(x:-w+1.3,y:bottom))
        path.line(to:.init(x:w-3,y:bottom))
        path.curve(to:.init(x:w,y:bottom+3),controlPoint1:.init(x:w-1.3,y:bottom),controlPoint2:.init(x:w,y:bottom+1.3))
        path.line(to:.init(x:w,y:-cut))
        if right != w {path.line(to:.init(x:right,y:-cut))}
        path.line(to:.init(x:right,y:0));path.close()
        let key=SCNShape(path:path,extrusionDepth:13)
        key.chamferRadius=0.68
        key.materials=[material(0xf6f5f2,0.14)]
        let node=SCNNode(geometry:key)
        node.position.z=6.5
        pivot.addChildNode(node)
        return node
    }
    private func flutedGrip(_ r:CGFloat,_ main:Bool,_ cap:SCNNode) -> SCNMaterial {
        let path=NSBezierPath()
        let teeth=main ? 48 : 36
        for k in 0..<(teeth*4) {
            let a=Double(k)*2*Double.pi/Double(teeth*4)
            let b=r-(k%4==0 ? 0.85 : 0)
            let p=NSPoint(x:cos(a)*b,y:sin(a)*b)
            if k==0 {path.move(to:p)} else {path.line(to:p)}
        }
        path.close()
        let mesh=SCNShape(path:path,extrusionDepth:36)
        let grip=material(main ? 0x23252a : 0xd5d5d4,0.15)
        mesh.materials=[grip]
        let node=SCNNode(geometry:mesh)
        node.position.z=8
        cap.addChildNode(node)
        return grip
    }
    private func assemble() {
        // White shell, thin walnut end cheeks, recessed keyboard tray.

        for x:CGFloat in [12,1188] {
            let rail=block(x,369,24,732,-65,-1,10,0x85513c)
            rails.append(rail.geometry!.firstMaterial!)
        }
        shell.append(block(600,370,1165,738,-68,-1,17,bodyColor).geometry!.firstMaterial!)
        face.append(block(600,205,1166,410,-33,1,16,0xf3f2ef).geometry!.firstMaterial!)
        block(600,556,1086,322,-14,2,6,0x292a30)
        for x:CGFloat in [40,1160] {shell.append(block(x,548,46,375,-47,5,10,0xeeede9).geometry!.firstMaterial!)}
        shell.append(block(600,725,1140,24,-31,-0.5,9,0xcac9c6).geometry!.firstMaterial!)
        for n in Layout.whites+Layout.blacks {
            let rect=Layout.key(n),black=Layout.blacks.contains(n)
            let pivot=SCNNode()
            pivot.position=SCNVector3(rect.midX,-(rect.minY+(black ? 9.3 : 3))/cosine,4)
            scene.rootNode.addChildNode(pivot)
            let key=black ? block(0,90,rect.width,180,14,42,3.8,0x17181c,0.19,parent:pivot) : white(rect,pivot)
            keys[n]=pivot
            whiteKeys[n]=key.geometry!.firstMaterial!
        }
        shell.append(block(600,396,1076,14,-4,23,3,0xe2e1de).geometry!.firstMaterial!)
        block(872,136,127,226,0,6,2.5,0x16181d,0.12)
        block(872,79,108,57,5,8,1.3,0x02060a,0.2)
        for i in 0..<4 {
            let b=Layout.button(i)
            block(b.x,b.y,58,33,1,5,2,0x73767a)
            let cap=block(b.x,b.y,54,30,4,14,4,i==0 ? 0x282b30 : 0xd7dbe0)
            buttons.append(cap)
        }
        for i in 0..<2 {
            let r=Layout.strip(i)
            block(r.midX,r.midY,r.width+3,r.height+3,0.8,3.1,1.1,0x95969a)
            grips.append(block(r.midX,r.midY,r.width,r.height,2,5.3,1.5,0xe0e0df).geometry!.firstMaterial!)
        }
        for i in 0..<9 {
            let p=Layout.knob(i), main=i==8, node=SCNNode()
            node.position=SCNVector3(p.x,-(p.y+6)/cosine,main ? 6 : 1)
            scene.rootNode.addChildNode(node)
            let r:CGFloat=main ? 31 : 25
            glow(node,main ? 14 : i,r*4.05,r*4.05,1.9)
            _=wheel(node,r+1.4,0,1.6,main ? 0x050607 : 0x696b70)
            _=wheel(node,r-1,1.6,8,main ? 0x15151a : 0x9ba0a4)
            let cap=SCNNode();node.addChildNode(cap)
            let grip=flutedGrip(r,main,cap)
            let rim=wheel(cap,r-0.3,43,48,main ? 0x202126 : 0xcccccc,80,0.22)
            let top=wheel(cap,r-1.3,48,50,main ? 0x383a40 : 0xf7f6f1,80,0.14)
            let marker=block(0,-r*0.68,2.6,10,49.8,50.7,0.39,main ? 0xe4e7ea : 0x72787c,parent:cap)
            if !main {
                grips += [top.geometry!.firstMaterial!,grip]
                rims.append(rim.geometry!.firstMaterial!)
                markers.append(marker.geometry!.firstMaterial!)
            }
            knobs.append(cap)
        }
        for i in 0..<4 {
            let x=Layout.rail(i)
            block(x,134,11,141,1,3,1,0x8e8d8a)
            block(x,134,9,139,3,4,0.45,0x19191b)
            let carrier=SCNNode()
            carrier.position.x=x
            scene.rootNode.addChildNode(carrier)
            rims.append(block(0,0,49,26,4,22,4,0xe2e2df,parent:carrier).geometry!.firstMaterial!)
            grips.append(block(0,0,47,24,20,24,1.8,0xf6f6f4,parent:carrier).geometry!.firstMaterial!)
            markers.append(block(0,0,43,4,23.8,24.6,0.35,0x242529,parent:carrier).geometry!.firstMaterial!)
            glow(carrier,8+i,99,63,3.9)
            sliders.append(carrier)
        }
        for i in 0..<8 {
            let p=Layout.pad(i)
            block(p.x,p.y,87,86,0,6,3,0xa9abab)
            let root=SCNNode();root.position=SCNVector3(p.x,-(p.y+2.5)/cosine,0)
            scene.rootNode.addChildNode(root)
            let rim=block(0,0,84,83,3,14,5,0x316fd9,parent:root)
            let cap=block(0,0,76,75,12,19,3.3,0x22262e,0.055,parent:root)
            lights.append(rim.geometry!.firstMaterial!)
            caps.append(cap);pads.append(root)
        }
    }

    func sync(_ state:Instrument, dial:Double) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration=0
        for n in 0...24 {
            let black=Layout.blacks.contains(n)
            let note=n+state.base
            let kind=state.keyLit(n) ? 2 : state.sounding.contains(note) || state.held.contains(note) || state.studio?.player.notes[note] != nil ? 1 : 0
            if previous[n] == kind {continue}
            previous[n]=kind
            keys[n]?.eulerAngles.x = kind==2 ? (black ? 0.052 : 0.034) : 0
            let color = kind==2 ? (black ? 0x036766 : 0x78e4d7) :
                kind==1 ? (black ? 0x306f75 : 0xabefdb) : (black ? 0x17181c : 0xf6f5f2)
            whiteKeys[n]?.diffuse.contents=NSColor(rgb:color)
        }
        for i in 0..<8 {
            let pressed=state.down(25+i) || (state.studio?.lit(state.bank*8+i) ?? false)
            let hues = state.shifted ? [0x428cff,0x428cff,0x428cff,0xff9827,0xdedede,0x34cf73,0xec4337,0xfff5ec]
                : state.bank==0 ? [0x00c5bf,0x00c5bf,0x00c5bf,0x00c5bf,0xf19352,0xf19352,0xf19352,0xf19352]
                                : [0xc969ff,0xa565ff,0x675eff,0x438aff,0x41e0df,0x53d67e,0xb5e848,0xf48347]
            let key=hues[i]+(pressed ? 1<<24 : 0)
            if padColors.count <= i {padColors.append(-1)}
            if padColors[i]==key {continue}
            padColors[i]=key
            let tint=NSColor(rgb:hues[i])
            lights[i].diffuse.contents=tint
            lights[i].emission.contents=tint.withAlphaComponent(0.5)
            lights[i].emission.intensity=0.48*Self.backlight
            caps[i].geometry?.firstMaterial?.diffuse.contents=pressed ? tint : NSColor(rgb:0x1e2229)
            pads[i].position.z=pressed ? -5 : 0
        }
        for i in 0..<4 {
            let lit=[state.shifted,state.hold || state.chord,state.base<48,state.base>48][i]
            let color=lit ? 0x74c3ff : (i==0 ? 0x282b30 : finish.knob)
            if buttonColors.count <= i {buttonColors.append(-1)}
            if buttonColors[i] != color {buttons[i].geometry?.firstMaterial?.diffuse.contents=NSColor(rgb:color);buttonColors[i]=color}
            buttons[i].position.z=state.down(33+i) ? 6 : 9
        }
        if state.values != lastValues {
            lastValues=state.values
            for i in 0..<8 {knobs[i].eulerAngles.z = CGFloat((0.5-state.values[i])*Double.pi*1.6)}
            for i in 0..<4 {sliders[i].position.y = -(Layout.sliderY(state.values[i+8])+4)/cosine}
        }
        knobs[8].eulerAngles.z=CGFloat(-dial*Double.pi/7)
        SCNTransaction.commit()
        view.needsDisplay=true
    }
}
