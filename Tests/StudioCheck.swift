import Foundation
import AVFoundation

private final class Fake:VoiceOutput {
    var held=Set<Int>()
    var hits:[Int]=[]
    var starts=0
    private var owners:[Int:Int]=[:]
    func on(_ note:Int,_ velocity:Int){owners[note,default:0]+=1;held.insert(note);starts+=1}
    func off(_ note:Int){owners[note,default:0]-=1;if owners[note]==0 {held.remove(note)}}
    func hit(_ index:Int,_ velocity:Int){hits.append(index)}
    func change(_ index:Int,_ value:Double){}
    func bend(_ amount:Double){}
    func silence(){held=[];owners=[:]}
}

@main enum StudioCheck {
    static func main() throws {
        let audio=Fake()
        var t=0.0
        let st=Studio(audio,time:{t},automatic:false)
        let m=Instrument(st)
        var guide:[Bool]=[]
        st.metronome={guide.append($0)}
        st.length(1);st.tempo(120);st.feel = .tight
        func tick(_ beat:Double) {
            let time=2+beat/2
            while t+0.01<time {t+=0.01;st.tick()}
            t=time;st.tick()
        }
        st.record()
        for i in -4 ... -1 {tick(Double(i))}
        precondition(guide == [true,false,false,false] && st.phase == .count)
        for (i,k) in [25,27,25,27].enumerated() {
            tick(Double(i)+0.06)
            m.press(k,action:k);m.release(k)
        }
        tick(4)
        precondition(st.phase == .playing && st.song.tracks.count==1 && audio.hits==[0,2,0,2,0])
        precondition(st.song.tracks[0].events.map{$0.beat}==[0,1,2,3])
        m.press(1,action:0);tick(5);m.release(1)
        precondition(audio.hits.last==2 && audio.held.isEmpty && st.song.tracks.count==1)
        st.record();precondition(st.phase == .armed)
        tick(8)
        precondition(st.recording)
        for n in [0,4,7] {m.press(n,action:n)}
        tick(9.5);m.release(4)
        tick(10);m.release(0);m.release(7)
        tick(12)
        precondition(st.song.tracks.count==2 && audio.held==[48,52,55])
        tick(12.1)
        let starts=audio.starts
        st.toggleMute(0)
        precondition(audio.starts==starts && audio.held==[48,52,55])
        st.toggleMute(0)
        m.press(1,action:0);tick(14.1)
        precondition(audio.held==[48])
        m.release(1);precondition(audio.held.isEmpty)
        st.stop();st.toggleMute(0)
        let h=audio.hits.count
        st.play();tick(15.1)
        precondition(audio.hits.count==h && audio.held.count==3)
        st.stop();st.toggleMute(0);m.adjust(0,to:0.87)
        let file=URL(fileURLWithPath:".build/tracks.tbkeys")
        precondition(st.dirty)
        try st.save(to:file)
        let saved=try Song.read(file)
        precondition(!st.dirty && saved == st.project)
        st.undo();precondition(st.song.tracks.count==1 && st.dirty)
        st.load(saved,from:file)
        precondition(st.song.tracks.count==2 && !st.dirty && m.values[0]==0.87)
        var bad=saved
        bad.tracks[0].events[0] = .init(beat:0,end:nil,index:72,velocity:90)
        try bad.save(file);let broken=try? Song.read(file);precondition(broken==nil)
        st.record();tick(19.2);m.press(1,action:0);tick(19.7)
        m.panic(false)
        precondition(st.song.tracks.count==3 && !st.playing && audio.held.isEmpty)
        print("PASS count-in, drum grid, repeating playback, overdub, note ownership, mute, undo, project load/save, malformed file and panic.")
        var demo=Song()
        demo.bpm=104
        var kit=Take(events:[]),keys=Take(events:[])
        for i in 0..<16 {
            let b=Double(i)/2
            if i%4==0 || i==7 || i==13 {kit.events.append(.init(beat:b,end:nil,index:0,velocity:110))}
            if i%4==2 {kit.events.append(.init(beat:b,end:nil,index:2,velocity:90))}
            kit.events.append(.init(beat:b,end:nil,index:6,velocity:i%2==1 ? 83 : 53))
        }
        for (i,chord) in [[48,52,55,59],[45,48,52,55],[41,48,52,57],[43,50,53,59]].enumerated() {
            for n in chord {keys.events.append(.init(beat:Double(i*2),end:Double(i*2)+1.62,index:n,velocity:94))}
        }
        demo.tracks=[kit,keys]
        let example=URL(fileURLWithPath:".build/example.tbkeys")
        try demo.save(example)
        let url=URL(fileURLWithPath:".build/example.wav")
        let resources=URL(fileURLWithPath:"build/Turboboy Keys.app/Contents/Resources/FreePats")
        try Bounce.write(Song.read(example),resources:resources,to:url)
        let wav=try AVAudioFile(forReading:url)
        precondition(wav.length==Int64((48000*60.0/104*8).rounded()))
        let pcm=AVAudioPCMBuffer(pcmFormat:wav.processingFormat,frameCapacity:AVAudioFrameCount(wav.length))!
        try wav.read(into:pcm)
        let data=UnsafeBufferPointer(start:pcm.floatChannelData![0],count:Int(pcm.frameLength))
        let peak=data.map(abs).max()!
        precondition(peak>0.02 && peak<0.98)
        for file in [example,url] {
            let dest=URL(fileURLWithPath:"build/First Loop."+file.pathExtension)
            if !FileManager.default.fileExists(atPath:dest.path) {try FileManager.default.copyItem(at:file,to:dest)}
        }
        print("PASS two-track bounce",wav.length,"frames, peak",peak)
    }
}
