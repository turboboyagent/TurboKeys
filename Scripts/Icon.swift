import AppKit

// Recreate the artwork at each pixel size. Keep the keyboard and wordmark
// independent so the type can be optically enlarged in the Dock.
let metadata = try Data(contentsOf:URL(fileURLWithPath:"Info.plist"))
let info = try PropertyListSerialization.propertyList(from:metadata,format:nil) as? [String:Any]
guard let title = info?["CFBundleName"] as? String, title == "TurboKeys" else {
    fatalError("Expected TurboKeys in CFBundleName")
}
let dest = URL(fileURLWithPath:".build/\(title).iconset")
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
func draw(_ n:Int) throws -> Data {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    let cg=ctx.cgContext
    let scale=CGFloat(n)/1024
    cg.scaleBy(x:scale,y:scale)
    func color(_ rgb:Int,_ alpha:CGFloat=1)->NSColor {
        NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)
    }
    func plate(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ rad:Int,_ palette:[Int],angle:CGFloat=90) {
        let r=CGFloat(rad)
        let path=NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
        NSGradient(colors:palette.map{color($0)})!.draw(in:path,angle:angle)
    }
    func shadow(_ rgb:Int,_ alpha:CGFloat,_ blur:CGFloat,_ dy:CGFloat,_ paint:()->Void) {
        cg.saveGState()
        cg.setShadow(offset:CGSize(width:0,height:dy*scale),blur:blur*scale,color:color(rgb,alpha).cgColor)
        cg.beginTransparencyLayer(auxiliaryInfo:nil)
        paint()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }
    // Deep petrol enamel, turned metal edge and a narrow reflected sky.
    plate(65,62,894,896,199,[0x052128,0x114547,0x50cbbf,0xabeedc])
    plate(70,80,884,871,195,[0x041619,0x074340,0x051e26,0x085558,0x299e91],angle:66)
    plate(82,91,860,849,186,[0x071921,0x0d5255,0x062128,0x0b4349,0x13796e],angle:67)
    plate(102,106,820,441,130,[0x29706b,0x03111a,0x00080d])
    plate(104,114,816,418,126,[0x070b12,0x02060d])
    // Keys share a continuous radius at the outside corners of the keybed.
    cg.saveGState()
    NSBezierPath(roundedRect:NSRect(x:116,y:125,width:792,height:405),xRadius:120,yRadius:120).addClip()
    for i in 0..<5 {
        let x=118+i*158
        plate(x,124,156,428,24,[0x6a8292,0xdbe8eb,0x8a9eae],angle:7)
        plate(x+2,144,151,408,20,[0xacbcc7,0xf5ffff,0xcacdd2,0x747f8f],angle:2)
        plate(x+5,158,145,392,15,[0xffffff,0xf2f9fa,0xd9e2e8,0x8996a9])
        plate(x+8,160,139,8,4,[0xe0edf3,0xffffff])
    }
    cg.restoreGState()
    for i in [1,2,4] {
        let x=64+i*158
        shadow(0x001222,0.65,19,-15) {
            plate(x,257,105,279,17,[0x010407,0x102034,0x040608])
            plate(x+2,265,101,267,14,[0x222935,0x04070c,0x11151c],angle:32)
            plate(x+4,291,97,240,12,[0x6d818b,0x222b37,0x171c24,0x000105],angle:12)
            plate(x+10,297,85,236,9,[0x303d49,0x13181c,0x070911])
        }
    }
    // Four backlit pads. Their color coding stays legible at small sizes.
    let pads=[
        [0x00b7cb,0x28fafa,0xabffff],
        [0x00be87,0x18f2bf,0xc5fff2],
        [0xe34425,0xff7840,0xffc19b],
        [0xe48512,0xffbf39,0xffeb9b]
    ]
    for (i,p) in pads.enumerated() {
        let x=141+i*189
        plate(x,557,175,131,32,[0x436d69,0x031516,0x040808])
        shadow(p[1],0.51,27,0) {
            plate(x+8,568,159,112,25,[p[0],p[1],p[2]])
            plate(x+13,579,149,96,20,[p[1],p[0],p[1]])
            plate(x+18,659,139,12,6,[p[1],p[2]])
        }
    }
    // Large two-tone lettering sits in the darkest part of the panel.
    func wordmark(_ title:String,_ width:CGFloat,_ midY:CGFloat) {
        let font=NSFont.systemFont(ofSize:160,weight:.black)
        let rounded=NSFont(descriptor:font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor,size:160) ?? font
        let label=NSMutableAttributedString(string:title,attributes:[.font:rounded,.foregroundColor:color(0xffffff),.kern:-2.3])
        let accent=(title as NSString).range(of:"Keys")
        if accent.location != NSNotFound {label.addAttribute(.foregroundColor,value:color(0xffc55d),range:accent)}
        let size=label.size()
        let ratio=width/size.width
        let baseline=(rounded.ascender+rounded.descender)/2
        cg.saveGState()
        cg.translateBy(x:512,y:midY)
        cg.scaleBy(x:ratio,y:ratio*1.02)
        cg.concatenate(CGAffineTransform(a:1,b:0,c:0.095,d:1,tx:0,ty:0))
        shadow(0x00151a,0.91,12,-7){
            label.draw(at:NSPoint(x:-size.width/2,y:-baseline+rounded.descender))
        }
        cg.restoreGState()
    }
    wordmark(title,n<=64 ? 774 : 747,818)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using:.png,properties:[:])!
}
for px in [16,32,128,256,512] {
    for s in 1...2 {
        let name="icon_\(px)x\(px)"+(s==2 ? "@2x" : "")+".png"
        try draw(px*s).write(to:dest.appendingPathComponent(name))
    }
}
