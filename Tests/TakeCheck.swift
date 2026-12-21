import Foundation
import AVFoundation

// Exercise the real-time AVAudioEngine tap without changing the Mac volume.
@main enum TakeCheck {
    static func main() throws {
        let sound=Sound()
        try sound.prepare(resources:URL(fileURLWithPath:"build/Turboboy Keys.app/Contents/Resources/FreePats"))
        defer {sound.engine.stop()}
        sound.engine.mainMixerNode.outputVolume=0
        let live=LiveCapture()
        func wait(_ sec:Double) {RunLoop.main.run(until:Date(timeIntervalSinceNow:sec))}
        for _ in 1...2 {
            let url=try live.start(sound,in:URL(fileURLWithPath:".build/wave-tests"))
            wait(0.18);sound.click(true);wait(0.48)
            sound.hit(0,98);sound.on(60,106)
            wait(0.65);sound.off(60)
            wait(0.39);live.stop()
            sound.silence()
            let file=try AVAudioFile(forReading:url)
            precondition(file.length>47000 && file.processingFormat.channelCount==2)
            let pcm=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length))!
            try file.read(into:pcm)
            let data=UnsafeBufferPointer(start:pcm.floatChannelData![0],count:Int(pcm.frameLength))
            let click=data.prefix(24000).map(abs).max()!
            let peak=data.map(abs).max()!
            print("Capture",file.length,"frames, peak",peak,"click peak",click)
            precondition(peak>0.005 && click<0.0001)
            wait(1.05)
        }
    }
}
