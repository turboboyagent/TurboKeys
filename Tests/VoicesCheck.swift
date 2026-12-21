import AVFoundation
import Foundation

@main enum VoicesCheck {
    static func main() throws {
        let sound=Sound()
        try sound.prepare(resources:URL(fileURLWithPath:"build/Turboboy Keys.app/Contents/Resources/FreePats"),offline:true)
        let engine=sound.engine
        let buffer=AVAudioPCMBuffer(pcmFormat:engine.manualRenderingFormat,frameCapacity:512)!
        func rms(_ duration:Double) throws -> Double {
            var left=Int(48000*duration)
            var power=0.0
            while left>0 {
                let status=try engine.renderOffline(AVAudioFrameCount(min(512,left)),to:buffer)
                if status == .cannotDoInCurrentContext {continue}
                precondition(status == .success && buffer.frameLength>0)
                for i in 0..<Int(buffer.frameLength) {
                    let x=Double(buffer.floatChannelData![0][i])
                    precondition(x.isFinite && abs(x) < 1)
                    power+=x*x
                }
                left -= Int(buffer.frameLength)
            }
            return sqrt(power/(48000*duration))
        }
        sound.change(7,0)
        sound.change(6,0)
        for note in 48...72 {
            sound.on(note,90)
            let level=try rms(0.13)
            print("Note",note,level)
            precondition(level>0.00005)
            sound.off(note)
            sound.silence()
            _=try rms(0.03)
        }
        for pad in 0...15 {
            sound.hit(pad,100)
            let level=try rms(0.14)
            print("Pad",pad,level)
            precondition(level>0.00005)
            sound.silence()
            _=try rms(0.02)
        }
        sound.change(0,0.0)
        sound.on(72,115)
        _=try rms(0.08)
        let dull=try rms(0.2)
        sound.change(0,1.0)
        _=try rms(0.04)
        let bright=try rms(0.2)
        print("Closed, open RMS on one sustained high C",dull,bright)
        precondition(bright > 1.2*dull)
        sound.silence()
        _=try rms(0.4)
        let quiet=try rms(0.15)
        print("After panic",quiet)
        precondition(quiet<0.0001)
    }
}
