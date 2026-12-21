import Foundation
import AVFoundation
@main enum GlassCheck {
    static func main() throws {
        let sound=Sound()
        try sound.prepare(resources:URL(fileURLWithPath:"references/vendor/FreePats"),offline:true)
        let model=Instrument(sound)
        model.select(2)
        let engine=sound.engine
        let buffer=AVAudioPCMBuffer(pcmFormat:engine.manualRenderingFormat,frameCapacity:512)!
        let url=URL(fileURLWithPath:CommandLine.arguments.count>1 ? CommandLine.arguments[1] : "build/Glass Bell.wav")
        let format=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:48000,channels:2,interleaved:true)!
        let wav=try AVAudioFile(forWriting:url,settings:format.settings)
        var peak:Float=0, step:Float=0, prev:Float=0,release:Float=0
        var clips=0
        func render(_ n:Int,tail:Bool=false) throws {
            var left=n
            while left>0 {
                let status=try engine.renderOffline(AVAudioFrameCount(min(512,left)),to:buffer)
                if status == .cannotDoInCurrentContext {continue}
                precondition(status == .success && buffer.frameLength>0)
                for i in 0..<Int(buffer.frameLength) {
                    let x=buffer.floatChannelData![0][i]
                    if abs(x)>=1 {clips+=1}
                    peak=max(peak,abs(x));step=max(step,abs(x-prev))
                    if tail {release=max(release,abs(x-prev))}
                    prev=x
                }
                try wav.write(from:buffer)
                left-=Int(buffer.frameLength)
            }
        }
        for notes in [[48],[60],[72],[60,64,67,71],[48,52,55,59,62,69,72]] {
            notes.forEach{sound.on($0,115)}
            try render(13213)
            notes.forEach{sound.off($0)}
            try render(11200,tail:true)
        }
        try render(96000,tail:true)
        print("Glass Bell – peak",peak,"clips",clips,"max step",step,"release step",release,"tail",prev)
        if CommandLine.arguments.count==1 {precondition(peak>0.02 && clips==0 && release<0.08 && abs(prev)<0.001)}
    }
}
