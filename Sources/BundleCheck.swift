import AVFoundation
import Foundation

// A read-only installation check. Exercise the exact executable and bundled
// audio on a mounted image without opening user projects or changing settings.
enum BundleCheck {
    static func run() throws {
        guard let root=Bundle.main.resourceURL else {throw CocoaError(.fileNoSuchFile)}
        let demos=try Demo.read(from:root)
        let sound=Sound()
        try sound.prepare(resources:root.appendingPathComponent("FreePats"),offline:true)
        let engine=sound.engine
        defer {engine.stop()}
        guard let pcm=AVAudioPCMBuffer(pcmFormat:engine.manualRenderingFormat,frameCapacity:512),demos.count==Demo.names.count else {throw MusicError.bank}
        func verify() throws {
            var power:Double=0
            for _ in 0..<12 {
                let status=try engine.renderOffline(512,to:pcm)
                guard status == .success,pcm.frameLength==512 else {throw MusicError.bank}
                for j in 0..<512 {
                    let x=Double(pcm.floatChannelData![0][j])
                    guard x.isFinite,abs(x)<1 else {throw MusicError.bank}
                    power+=x*x
                }
            }
            guard power>0.00001 else {throw MusicError.bank}
            sound.silence()
            _=try engine.renderOffline(512,to:pcm)
        }
        for i in Clip.stock.indices {
            var kit=Clip.kits[0];kit[0]=i;sound.kit(kit)
            sound.hit(0,100);try verify()
        }
        for i in Patch.names.indices {
            sound.program(i)
            for (j,v) in Patch.initial[i].enumerated() {sound.change(j,v)}
            for n in 48...72 {sound.on(n,88);try verify()}
        }
        print("PASS \(demos.count) bundled demos, 40 pad sounds, 25 notes x 5 patches")
    }
}
