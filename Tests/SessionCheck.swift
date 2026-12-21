import Foundation
import AVFoundation

@main enum SessionCheck {
    static func main() throws {
        let resources=URL(fileURLWithPath:"build/Turboboy Keys.app/Contents/Resources/FreePats")
        let sound=Sound()
        try sound.prepare(resources:resources,offline:true)
        let engine=sound.engine
        let buffer=AVAudioPCMBuffer(pcmFormat:engine.manualRenderingFormat,frameCapacity:512)!
        func rms(_ frames:Int) throws->Double {
            var n=frames,e=0.0
            while n>0 {
                let status=try engine.renderOffline(AVAudioFrameCount(min(512,n)),to:buffer)
                if status == .cannotDoInCurrentContext {continue}
                precondition(status == .success && buffer.frameLength>0)
                for i in 0..<Int(buffer.frameLength) {
                    let x=Double(buffer.floatChannelData![0][i])
                    precondition(abs(x)<1)
                    e+=x*x
                }
                n-=Int(buffer.frameLength)
            }
            return sqrt(e/Double(frames))
        }
        let kickURL=URL(fileURLWithPath:".build/kick-audition.wav")
        let wav=try AVAudioFile(forWriting:kickURL,settings:AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:48000,channels:2,interleaved:true)!.settings)
        precondition(Clip.stock.count==40 && Clip.titles.count==40)
        for id in Clip.stock.indices {
            sound.silence()
            var kit=Clip.kits[0];kit[0]=id;sound.kit(kit)
            sound.hit(0,104)
            let level=try rms(5500)
            precondition(level>0.0003,"silent pad \(id)")
        }
        for id in [16,17,18,19,20,21] {
            var kit=Clip.kits[0];kit[0]=id;sound.kit(kit);sound.hit(0,105)
            for _ in 0..<75 {
                let status=try engine.renderOffline(512,to:buffer)
                precondition(status == .success)
                try wav.write(from:buffer)
            }
        }
        print("PASS audio from all 40 pad sounds")
        sound.silence()
        var t=0.0
        let studio=Studio(sound,time:{t},automatic:false)
        let model=Instrument(studio)
        for x in [0.0,0.5,1.01,2.01,2.5,3.0] {t=x;studio.tap()}
        precondition(studio.song.bpm==120 && model.bpm==120)
        studio.tempo(120);studio.length(1)
        studio.assignKit(Clip.kits[1])
        studio.record()
        func tick(_ b:Double) {t=5+b/2;studio.tick()}
        tick(0.06);studio.hit(0,98);tick(1.04);studio.hit(2,106)
        tick(4)
        let drums=studio.song.tracks[0]
        precondition(drums.tone?.kit==Clip.kits[1] && abs(drums.events[0].beat-0.021)<0.0001)
        studio.division = .quarter
        studio.retime(0,.tight)
        precondition(studio.song.tracks[0].events.map{$0.beat}==[0,1])
        studio.retime(0,.original)
        precondition(abs(studio.song.tracks[0].events[0].beat-0.06)<0.0001)
        studio.assignKit(Clip.kits[2]);model.select(4);model.adjust(0,to:0.22)
        studio.record();tick(8);tick(8.06)
        model.press(0,action:0);tick(8.5);model.adjust(0,to:0.8)
        tick(9.06);model.release(0);tick(12)
        let bass=studio.song.tracks[1]
        precondition(bass.tone?.patch==4 && bass.tone?.values[0]==0.22 && bass.changes?.last?.value==0.8)
        precondition(abs(bass.events[0].end!-bass.events[0].beat-1)<0.0001)
        model.select(0);model.adjust(11,to:0.1)
        precondition(bass==studio.song.tracks[1] && studio.song.tracks[0].tone?.kit==Clip.kits[1])
        studio.stop()
        try studio.addClips([Clip.read(resources.appendingPathComponent("Snare09.wav"))],at:3)
        let url=URL(fileURLWithPath:".build/multi.tbkeys")
        try studio.save(to:url)
        let saved=try Song.read(url)
        precondition(saved==studio.project && saved.kit?[3]==40)
        studio.load(saved,from:url)
        sound.silence()
        studio.audition(3)
        let level=try rms(6500)
        precondition(level>0.0001)
        var v1=saved
        v1.version=1;v1.clips=nil;v1.kit=nil
        for i in v1.tracks.indices {v1.tracks[i].tone=nil;v1.tracks[i].changes=nil}
        try v1.save(url)
        let legacy=try Song.read(url)
        precondition(legacy.version==2 && legacy.tracks.allSatisfy{$0.tone==legacy.tone})
        print("PASS tap tempo with a missed beat, soft, exact, original timing, duration, independent tone, automation, embedded audio and v1 loading.")
        sound.silence()
        let lane=sound.tracks[0]
        var dry=Tone(patch:4,values:Patch.initial[4])
        dry.values[7]=0
        lane.configure(dry)
        lane.on(48,100)
        let baseline=try rms(24000)
        model.select(2);model.adjust(11,to:0)
        sound.on(48,106);sound.off(48)
        let after=try rms(24000)
        lane.off(48);_=try rms(8000)
        let tail=try rms(8000)
        print("Bass RMS before and after live patch, same-pitch note-off, release",baseline,after,tail)
        precondition(after>0.02 && abs(after-baseline)<0.02 && tail<0.00001)
        var demo=Song()
        demo.bpm=96
        var kit=Take(events:[],tone:Tone(kit:Clip.kits[1]))
        var low=Take(events:[],tone:Tone(patch:4,values:Patch.initial[4],gain:0.74))
        var piano=Take(events:[],tone:Tone(gain:1.04))
        for i in 0..<16 {
            let b=Double(i)*0.5
            if [0,3,6,8,11,14].contains(i){kit.events.append(.init(beat:b,end:nil,index:0,velocity:113))}
            if i%4==2 {kit.events.append(.init(beat:b,end:nil,index:2,velocity:101))}
            kit.events.append(.init(beat:b,end:nil,index:6,velocity:i%2==1 ? 83 : 53))
        }
        for (i,pitches) in [[48,55,59,64],[45,55,60,64],[41,53,57,64],[43,53,59,62]].enumerated() {
            let b=Double(i*2)
            low.events.append(.init(beat:b,end:b+1.17,index:pitches[0],velocity:92))
            low.events.append(.init(beat:b+1.5,end:b+1.9,index:pitches[0]+12,velocity:83))
            for n in pitches.dropFirst() {piano.events.append(.init(beat:b+0.25,end:b+1.56,index:n,velocity:99))}
        }
        demo.tracks=[kit,low,piano]
        let example=URL(fileURLWithPath:".build/trio.tbkeys")
        try demo.save(example)
        let file=URL(fileURLWithPath:".build/trio.wav")
        try Bounce.write(Song.read(example),resources:resources,to:file)
        let rendered=try AVAudioFile(forReading:file)
        precondition(rendered.length==240000)
        for f in [file,example] {
            let dest=URL(fileURLWithPath:"build/Trio Test."+f.pathExtension)
            if !FileManager.default.fileExists(atPath:dest.path) {try FileManager.default.copyItem(at:f,to:dest)}
        }
        print("PASS 3-track 96 BPM demo, 240000 frames")
    }
}
