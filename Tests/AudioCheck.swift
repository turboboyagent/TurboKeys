import AVFoundation
import Foundation

@main enum AudioCheck {
    static func main() throws {
        let sound = Sound()
        try sound.prepare(resources:URL(fileURLWithPath:"references/vendor/FreePats"),offline:true)
        let engine = sound.engine
        let format = engine.manualRenderingFormat
        let pcm = AVAudioPCMBuffer(pcmFormat:format, frameCapacity:512)!
        let wav = try AVAudioFile(forWriting:URL(fileURLWithPath:"build/First-Chord.wav"),settings:AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:48000,channels:2,interleaved:true)!.settings)
        func render(_ n:Int) throws -> Double {
            var energy = 0.0
            var remaining = n
            var retries = 0
            while remaining>0 {
                let status = try engine.renderOffline(AVAudioFrameCount(min(512,remaining)),to:pcm)
                if status == .cannotDoInCurrentContext && retries<16 {retries+=1;continue}
                precondition(status == .success && pcm.frameLength>0, "offline render failure")
                try wav.write(from:pcm)
                let l=pcm.floatChannelData![0]
                for i in 0..<Int(pcm.frameLength) {energy += Double(l[i]*l[i])}
                remaining -= Int(pcm.frameLength)
            }
            return sqrt(energy/Double(n))
        }
        let triads = [[48,52,55],[45,48,52],[41,45,48],[43,47,50]]
        for (i,chord) in triads.enumerated() {
            for k in chord { sound.on(k,96) }
            for step in 0..<120 {
                let t = Double(step)/120
                sound.change(0,i%2 == 0 ? 0.18+0.78*t : 0.96-0.78*t)
                if step == 0 || step == 75 {sound.hit(0,104)}
                if step == 60 {sound.hit(2,89)}
                if step%30 == 15 {sound.hit(6,76)}
                if step == 90 {sound.off(chord[1])}
                _ = try render(600)
            }
            sound.off(chord[0]);sound.off(chord[2])
        }
        _ = try render(48000)
        print("Rendered 7 seconds",format)
        sound.silence()
    }
}
