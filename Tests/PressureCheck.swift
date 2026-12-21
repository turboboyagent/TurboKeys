import AppKit
import AVFoundation

@main enum PressureCheck {
    static func main() throws {
        _=NSApplication.shared
        let sound=Sound()
        let assets=URL(fileURLWithPath:"build/Turboboy Keys.app/Contents/Resources/FreePats")
        try sound.prepare(resources:assets,offline:true)
        let model=Studio(sound,automatic:false)
        let m=Instrument(model)
        let layout=Bindings(UserDefaults(suiteName:"local.test."+UUID().uuidString)!)
        let layer=PrintLayer(m,layout)
        let graphics=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1200,pixelsHigh:750,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context=NSGraphicsContext(bitmapImageRep:graphics)!
        let mode=CommandLine.arguments.contains("--long")
        let draws=mode ? 15000 : 1000
        let buffer=AVAudioPCMBuffer(pcmFormat:sound.engine.manualRenderingFormat,frameCapacity:512)!
        var renderTimes:[Double]=[]
        var count=0
        for row in 0..<32 {
            let lane=sound.tracks[row]
            let i=row%Patch.names.count
            lane.configure(Tone(patch:i,values:Patch.initial[i],kit:Clip.kits[row%4],gain:0.22))
        }
        let start=ProcessInfo.processInfo.systemUptime
        for frame in 0..<draws {
            try autoreleasepool {
                if frame%32==0 {
                    for i in 0..<32 {
                        sound.tracks[i].on(i+40,94)
                        sound.tracks[i].hit(i%16,90)
                    }
                }
                if frame%32==20 {for i in 0..<32 {sound.tracks[i].off(i+40)}}
                m.press(frame%17,action:frame%33)
                if frame%4==0 {m.select(frame%5)}
                m.release((frame+4)%17)
                if frame%7==0 {m.strip(frame%2,value:Double(frame%31)/30)}
                if frame%9==0 {m.latchShift()}
                if frame%50==0 {
                    layer.finish=Finish.allCases[(frame/50)%4]
                    layer.names=layout.keys.map(KeyLegend.label)
                    if frame%100==0 {
                        for i in 0..<25 {layer.names[i]=["Я","До♯","Щ","⌘","⌥","Ё","Space","⇥"][i%8]}
                    }
                }
                layer.labelsVisible=frame%25 != 0
                layer.hover=frame%15
                layer.toolsVisible=frame%2==0
                m.adjust(frame%12,to:Double(frame%1007)/1006)
                if frame%2==0 {m.show("Пресет \(frame)", "♩ \(frame) BPM")}
                let t=ProcessInfo.processInfo.systemUptime
                let status=try sound.engine.renderOffline(256,to:buffer)
                let dt=ProcessInfo.processInfo.systemUptime-t
                precondition(status == .success && buffer.frameLength==256)
                renderTimes.append(dt*1000)
                for c in 0...1 {
                    for j in 0..<256 {
                        let x=buffer.floatChannelData![c][j]
                        precondition(x.isFinite && abs(x)<=0.981)
                        if x != 0 {count+=1}
                    }
                }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current=context
                context.cgContext.clear(CGRect(x:0,y:0,width:1200,height:750))
                layer.draw()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        m.panic(false)
        precondition(count>draws)
        renderTimes.sort()
        let ms=1000*(ProcessInfo.processInfo.systemUptime-start)/Double(draws)
        print("PASS draws",draws,"draw+render avg ms",ms,"32 channels, 256 frames/48k, audio median, p99, max ms",renderTimes[draws/2],renderTimes[draws*99/100],renderTimes.last!)
        print("Blocks above 5.33 ms",renderTimes.filter{$0>256.0/48}.count)
    }
}
