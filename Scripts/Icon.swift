import AppKit

let dest = URL(fileURLWithPath:".build/TurboboyKeys.iconset")
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
func draw(_ n:Int) throws -> Data {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    ctx.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
    func color(_ rgb:Int)->NSColor {
        NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
    func plate(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ rad:Int,_ palette:[Int],angle:CGFloat=90) {
        let r=CGFloat(rad)
        let path=NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
        NSGradient(colors:palette.map(color))!.draw(in:path,angle:angle)
    }
    plate(72,64,880,878,192,[0x201c17,0x89654c,0xdda465])
    plate(72,93,880,854,192,[0x132d30,0x305155,0x436a68])
    plate(114,136,796,417,111,[0x1d1b20,0x373a43])
    for i in 0..<5 {
        let x=126+i*155
        plate(x,155,149,389,62,[0xbfc4ce,0xffffff,0xedece9,0xcac9c8],angle:15)
        plate(x,228,149,316,5,[0xf7f8fa,0xdbd9d4,0xe5e4df])
    }
    for i in [1,2,4] {
        let x=76+i*155
        plate(x,293,98,253,16,[0x14151a,0x34383b])
        plate(x+5,315,88,231,10,[0x515254,0x242428,0x080a10],angle:0)
    }
    for (i,c) in [0x21d8be,0x21d8be,0xff9967,0xff9967].enumerated() {
        let x=152+i*184
        plate(x,616,165,165,28,[c,c])
        plate(x+10,628,145,143,20,[0x161a22,0x373942])
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using:.png,properties:[:])!
}
for px in [16,32,128,256,512] {
    for s in 1...2 {
        let name="icon_\(px)x\(px)"+(s==2 ? "@2x" : "")+".png"
        try draw(px*s).write(to:dest.appendingPathComponent(name))
    }
}
