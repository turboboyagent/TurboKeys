import Foundation
import AVFoundation

private func stereoFile(_ url:URL) throws -> AVAudioFile {
    let settings=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:48000,channels:2,interleaved:true)!.settings
    return try AVAudioFile(forWriting:url,settings:settings,commonFormat:.pcmFormatFloat32,interleaved:false)
}

// A separate writer owns each file. The tap hands off a copy of the mixer
// buffer because AVAudioEngine reuses its memory after the callback returns.
private final class WaveWriter {
    private let queue=DispatchQueue(label:"io.github.turboboyagent.keys.wav",qos:.userInitiated)
    private var file:AVAudioFile?
    var failure:(Error)->Void = {_ in}
    init(_ url:URL) throws {file=try stereoFile(url)}
    func append(_ buffer:AVAudioPCMBuffer) {
        let n=buffer.frameLength
        guard n>0,let copy=AVAudioPCMBuffer(pcmFormat:buffer.format,frameCapacity:n),
              let dest=copy.floatChannelData,let src=buffer.floatChannelData else {return}
        copy.frameLength=n
        for c in 0..<2 {dest[c].update(from:src[c],count:Int(n))}
        queue.async { [self] in
            guard let file else {return}
            do {try file.write(from:copy)}
            catch {self.file=nil; DispatchQueue.main.async{self.failure(error)}}
        }
    }
    func close() {queue.sync {file=nil}}
}

final class LiveCapture {
    private var writer:WaveWriter?
    private var master:AVAudioMixerNode?
    private var limit:Timer?
    var failure:(Error)->Void={_ in}
    var timeout:()->Void={}
    static var directory:URL {
        FileManager.default.urls(for:.musicDirectory,in:.userDomainMask)[0].appendingPathComponent("Turboboy Keys",isDirectory:true)
    }
    func start(_ sound:Sound,in folder:URL=directory) throws ->URL {
        guard writer==nil,sound.engine.isRunning else {throw CocoaError(.fileWriteUnknown)}
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let formatter=DateFormatter()
        formatter.dateFormat="yyyy-MM-dd HH.mm.ss"
        let name="TurboboyKeys "+formatter.string(from:Date())+" "+String(UUID().uuidString.prefix(6))
        let url=folder.appendingPathComponent(name+".wav")
        let writer=try WaveWriter(url)
        self.writer=writer
        writer.failure={ [weak self,weak writer] error in
            guard let self,let writer,self.writer===writer else {return}
            self.failure(error)
        }
        let node=sound.master
        master=node
        node.installTap(onBus:0,bufferSize:1024,format:nil){ buffer,_ in writer.append(buffer) }
        // Stay well below the classic WAV file size ceiling.
        limit=Timer.scheduledTimer(withTimeInterval:4*3600,repeats:false){[weak self] _ in self?.timeout()}
        return url
    }
    func stop() {
        limit?.invalidate();limit=nil
        master?.removeTap(onBus:0);master=nil
        writer?.close();writer=nil
    }
}

enum Bounce {
    // Render a warm-up cycle before the saved round to retain delay tails.
    static func write(_ song:Song,resources:URL,to url:URL) throws {
        let sound=Sound()
        try sound.prepare(resources:resources,offline:true)
        defer {sound.engine.stop()}
        sound.clips(song.clips ?? [])
        let tmp=url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).wav")
        defer {try? FileManager.default.removeItem(at:tmp)}
        var file:AVAudioFile?=try stereoFile(tmp)
        let engine=sound.engine
        let buffer=AVAudioPCMBuffer(pcmFormat:engine.manualRenderingFormat,frameCapacity:512)!
        let player=Playback(sound)
        let perBeat=48000*60.0/Double(song.bpm)
        let frames=Int((song.beats*perBeat).rounded())
        let schedule=song.cues.map{(Int(($0.beat*perBeat).rounded()),$0)}

        for cycle in 0...1 {
            player.configure(song)
            var frame=0,retries=0
            func render(to end:Int) throws {
                while frame<end {
                    let n=AVAudioFrameCount(min(end-frame,384))
                    let status=try engine.renderOffline(n,to:buffer)
                    if status == .cannotDoInCurrentContext && retries<32 {retries+=1;continue}
                    guard status == .success,buffer.frameLength>0 else {throw CocoaError(.fileWriteUnknown)}
                    if cycle==1 {try file?.write(from:buffer)}
                    frame+=Int(buffer.frameLength)
                }
            }
            for (target,cue) in schedule {try render(to:target);player.send(cue)}
            try render(to:frames)
            player.clear()
        }
        file=nil
        if FileManager.default.fileExists(atPath:url.path) {
            _=try FileManager.default.replaceItemAt(url,withItemAt:tmp)
        } else {try FileManager.default.moveItem(at:tmp,to:url)}
    }
}
