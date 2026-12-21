import Foundation
import AVFoundation

@main enum ReleaseCheck {
    static func main() throws {
        let audio=Sound()
        var t=0.0
        let st=Studio(audio,time:{t},automatic:false)
        let m=Instrument(st)
        var song=try Song.read(URL(fileURLWithPath:"Examples/After Hours.tbkeys"))
        let take=song.tracks[0]
        song.tracks=Array(repeating:take,count:32)
        st.load(song,from:nil)
        st.play()
        for _ in 0..<90 {
            st.undo()
            precondition(st.song.tracks.count==31)
            st.record()
            t+=song.beats*60/Double(song.bpm)
            st.tick()
            precondition(st.recording)
            st.hit(2,106)
            st.record()
            precondition(st.song.tracks.count==32)
            st.record()
            precondition(st.phase == .playing)
        }
        st.stop()
        let root=URL(fileURLWithPath:".build/recovery-test").appendingPathComponent(UUID().uuidString)
        let writer=Recovery(directory:root)
        let reader=Recovery(directory:root)
        writer.schedule(st.project,delay:0)
        writer.flush()
        guard let (snapshot,_)=reader.previous() else {fatalError("missing draft")}
        precondition(snapshot==st.project)
        st.load(snapshot,from:nil,recovered:true)
        precondition(st.dirty && st.fileURL==nil)
        writer.finish()
        precondition(reader.previous()==nil)
        let previous=st.song.tracks
        for i in 0...4095 {
            let code=i%43
            if i%39==0 {m.panic(false)}
            m.press(i,action:code)
            m.release(i-3)
            if i%11==0 {m.adjust(i%12,to:Double(i%51)/50)}
            if i%95==0 {st.stop()}
        }
        m.panic(false)
        precondition(m.presses.isEmpty && m.sounding.isEmpty && st.song.tracks==previous)
        print("PASS 90 replacements at the track limit, crash recovery and 4096 mixed input events")
    }
}
