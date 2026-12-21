import Foundation
import AVFoundation

@main enum DemoCheck {
    static func main() throws {
        let catalog=try Demo.read(from:URL(fileURLWithPath:"Examples"))
        let assets=URL(fileURLWithPath:"references/vendor/FreePats")
        let out=URL(fileURLWithPath:".build/demos",isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        precondition(catalog.count==5 && Set(catalog.map{$0.name}).count==catalog.count)
        for demo in catalog {
            if ["Redline","Iron Tide"].contains(demo.name) {
                precondition(demo.song.tracks.count>=7 && demo.song.tracks.allSatisfy{!$0.muted && !$0.events.isEmpty})
            }
            let url=out.appendingPathComponent(demo.name+".wav")
            try Bounce.write(demo.song,resources:assets,to:url)
            let file=try AVAudioFile(forReading:url)
            let frames=Int64((48000*60*demo.song.beats/Double(demo.song.bpm)).rounded())
            precondition(file.length==frames && file.processingFormat.channelCount==2)
            let buf=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:4096)!
            var peak:Float=0, energy=0.0
            while file.framePosition<file.length {
                try file.read(into:buf,frameCount:min(4096,AVAudioFrameCount(file.length-file.framePosition)))
                precondition(buf.frameLength>0)
                for c in 0...1 {
                    for i in 0..<Int(buf.frameLength) {
                        let x=buf.floatChannelData![c][i]
                        precondition(x.isFinite && abs(x)<1)
                        energy+=Double(x*x)
                        peak=max(peak,abs(x))
                    }
                }
            }
            let rms=sqrt(energy/Double(2*frames))
            precondition(rms>0.005 && peak>0.07)
            print("PASS demo",demo.name,"frames",frames,"RMS",rms,"peak",peak)
        }
        var time=0.0
        let studio=Studio(Sound(),time:{time},automatic:false)
        let model=Instrument(studio)
        studio.demos=catalog
        studio.load(catalog[1].song,from:out.appendingPathComponent("Test"))
        studio.toggleMute(1)
        let saved=studio.project,url=studio.fileURL
        precondition(studio.dirty)
        func advance(_ seconds:Double) {
            let end=time+seconds
            while time<end {time=min(end,time+0.01);studio.tick()}
        }
        studio.repeatLoop=false
        studio.playDemo(0,cycle:true)
        precondition(studio.demo?.name==catalog[0].name && studio.lit(0) && model.keyLit(0))
        model.press(99,action:0)
        model.release(99)
        precondition(model.keyLit(0))
        advance(1)
        let beat=studio.position
        studio.toggleDemoCycle()
        precondition(!studio.cycleDemos && studio.position==beat)
        studio.toggleDemoCycle()
        studio.setDemoSpeed(50)
        advance(1)
        precondition(abs(studio.position-beat-0.8)<0.04)
        studio.setDemoSpeed(75)
        advance(1)
        precondition(abs(studio.position-beat-2)<0.04)
        studio.setDemoSpeed(100)
        studio.record()
        precondition(!studio.recording && studio.cycleDemos)
        for i in Array(catalog.indices.dropFirst()) + [0] {
            advance((32-studio.position)*60/studio.demoBPM+0.05)
            precondition(studio.demo?.name==catalog[i].name && studio.playing)
        }
        studio.playDemo(catalog.count-1,cycle:false)
        advance(32*60/studio.demoBPM+0.1)
        precondition(studio.demo?.name==catalog.last?.name)
        model.panic()
        precondition(studio.demo==nil && studio.player.notes.isEmpty && !studio.playing)
        precondition(studio.project==saved && studio.fileURL==url && studio.dirty && !studio.repeatLoop)
        studio.record()
        studio.playDemo(0,cycle:true)
        precondition(studio.phase == .count && studio.demo==nil)
        studio.stop()
        studio.play()
        precondition(studio.demo==nil && model.bpm==saved.bpm && studio.playing)
        studio.stop()
        print("PASS playlist wrap, single repeat, speed, live keys, recording protection and unsaved project")
    }
}
