import Foundation
import AVFoundation
import AudioToolbox

enum Patch {
    static let names = ["FM Piano", "Night Keys", "Glass Bell", "Tape Echo", "Round Bass"]
    // Brightness, presence, echo time, vibrato, drive, air, delay, room, low, mid, treble, volume
    static let initial: [[Double]] = [
        [0.61,0.55,0.31,0,0,0.53,0,0.17,0.53,0.50,0.56,0.66],
        [0.38,0.35,0.55,0.1,0.04,0.25,0.23,0.47,0.67,0.40,0.32,0.66],
        [0.95,0.74,0.24,0,0,0.82,0.12,0.34,0.32,0.50,0.75,0.66],
        [0.55,0.55,0.42,0.22,0.1,0.42,0.54,0.24,0.57,0.62,0.45,0.66],
        [0.40,0.52,0.22,0,0.08,0.35,0,0.03,0.59,0.50,0.44,0.66]
    ]
    static var titles:[String] { LanguageSettings.shared.resolved == .ru ? russianControls : englishControls }
    private static let russianControls = ["Яркость","Присутствие","Время эха","Вибрато","Перегруз","Воздух","Эхо","Реверб.","Низкие","Средние","Высокие","Громкость"]
    private static let englishControls = ["Brightness","Presence","Echo time","Vibrato","Drive","Air","Delay","Reverb","Bass","Mid","Treble","Volume"]
    static func cutoff(_ v:Double) -> Double { 250 * pow(48,v) }
    static func format(_ i:Int, _ v:Double) -> String {
        switch i {
        case 0: return "\(Int(cutoff(v))) Hz"
        case 2: return "\(Int((0.07 + 0.63*v)*1000)) ms"
        case 1,5,8,9,10: return String(format:"%+.1f dB",(v-0.5)*18)
        default: return "\(Int((v * 100).rounded())) %"
        }
    }
}

protocol VoiceOutput: AnyObject {
    func on(_ note:Int, _ velocity:Int)
    func off(_ note:Int)
    func hit(_ index:Int, _ velocity:Int)
    func change(_ index:Int, _ value:Double)
    func bend(_ amount:Double)
    func program(_ patch:Int)
    func silence()
}

extension VoiceOutput {func program(_ patch:Int) {}}

struct Tone:Codable,Equatable {
    var patch=0
    var values=Patch.initial[0]
    var depth=0.0
    var kit=Array(0..<16)
    var gain=1.0
    func valid(_ clips:Int)->Bool {
        Patch.names.indices.contains(patch) && values.count==12 && values.allSatisfy{(0...1).contains($0)}
            && (0...1).contains(depth) && (0...1.5).contains(gain)
            && kit.count==16 && kit.allSatisfy{(0..<(Clip.stock.count+clips)).contains($0)}
    }
}

struct Clip:Codable,Equatable {
    let name:String
    let pcm:Data
    static let maxBytes=48000*2*12
    static let stock=["Kick04","Claves01","Snare09","Clap01","OpenHiHat02-01","LowTom02-01","ClosedHiHat01-01","Cymbal02","Kick06","Snare14","ClosedHiHat02-01","MidTom02-01","HighTom02-01","Shaker04","ShakerLong01","Cymbal01-01",
        "BD0000","BD0075","BD2525","BD5050","BD7500","BD7575","SD0000","SD2575","SD5050","SD7575","CP","CH","OH00","OH75","CY2525","CY7575","LT25","MT50","HT75","CB","CL","MA","RS","LC25"]
    static var titles:[String] { LanguageSettings.shared.resolved == .ru ? russianTitles : englishTitles }
    private static let englishTitles=[
        "Kick 04", "Claves", "Snare 09", "Clap", "Open Hat",
        "Low Tom", "Closed Hat", "Cymbal", "Kick 06", "Snare 14",
        "Hat 02", "Mid Tom", "High Tom", "Shaker", "Long Shaker",
        "Crash", "Kick · Short", "Kick · Long", "Kick · Punchy", "Kick · Warm",
        "Kick · Click", "Kick · Deep", "Snare · Dry", "Snare · Sharp", "Snare · Soft",
        "Snare · Bright", "Clap", "Closed Hat", "Hat · Short", "Hat · Long",
        "Cymbal · Dark", "Cymbal · Bright", "Low Tom", "Mid Tom", "High Tom",
        "Cowbell", "Claves", "Maracas", "Rimshot", "Conga"]
    private static let russianTitles=["Бочка 04","Клавес","Малый 09","Хлопок","Открытый хэт","Низкий том","Закрытый хэт","Тарелка",
        "Бочка 06","Малый 14","Хэт 02","Средний том","Высокий том","Шейкер","Длинный шейкер","Крэш",
        "Бочка · короткая","Бочка · длинная","Бочка · плотная","Бочка · тёплая","Бочка · щелчок","Бочка · глубокая",
        "Малый · сухой","Малый · резкий","Малый · мягкий","Малый · яркий","Хлопок","Закрытый хэт","Хэт · короткий","Хэт · длинный",
        "Тарелка · тёмная","Тарелка · яркая","Низкий том","Средний том","Высокий том","Ковбелл","Клавес","Маракас","Обод","Конга"]
    static let kits=[Array(0..<16),[16,36,22,26,28,32,27,30,18,24,27,33,34,37,35,38],
                     [21,35,25,26,29,39,27,31,17,23,28,33,34,37,38,19],
                     [16,17,18,19,20,21,0,8,22,23,24,25,26,27,28,29]]
    static func read(_ url:URL,stock:Bool=false) throws -> Clip {
        let file=try AVAudioFile(forReading:url)
        let input=file.processingFormat
        let ratio=input.sampleRate/48000
        guard ratio>0.1,ratio<=8,(1...2).contains(input.channelCount),file.length>4,
              Double(file.length)/ratio<=Double(stock ? 48000*60 : maxBytes/2),
              let buf=AVAudioPCMBuffer(pcmFormat:input,frameCapacity:AVAudioFrameCount(file.length)) else {throw MusicError.sample}
        try file.read(into:buf)
        guard let data=buf.floatChannelData,buf.frameLength>4 else {throw MusicError.sample}
        let n=Int(Double(buf.frameLength-1)/ratio)
        let left=data[0],right=data[Int(input.channelCount)-1]
        var mono=[Int16](repeating:0,count:n)
        for i in 0..<n {
            let at=Double(i)*ratio
            let k=min(Int(at),Int(buf.frameLength)-2),t=Float(at-Double(k))
            let x=(left[k]+right[k])*(1-t)+(left[k+1]+right[k+1])*t
            guard x.isFinite else {throw MusicError.sample}
            mono[i]=Int16(max(-32767,min(32767,x*16383.5)))
        }
        guard n>=2 else {throw MusicError.sample}
        return Clip(name:String(url.deletingPathExtension().lastPathComponent.prefix(96)),pcm:mono.withUnsafeBytes{Data($0)})
    }
}
enum MusicError:LocalizedError {
    case sample,library,bank
    var errorDescription:String? {
        switch self {
        case .sample:return L("Choose a mono or stereo WAV, AIFF or CAF file up to 12 seconds long.", "Выбери моно или стерео WAV, AIFF или CAF длительностью до 12 секунд.")
        case .library:return L("A project can hold up to 128 imported sounds totaling up to 48 MiB.", "В проект помещается до 128 своих звуков, суммарно до 48 МиБ.")
        case .bank:return L("Couldn’t read the built-in FM Piano sound bank.", "Не удалось прочитать встроенный банк FM Piano.")
        }
    }
}

private final class RenderCore {
    let ref=mlCreate()!
    deinit {mlDispose(ref)}
    func render(_ n:AVAudioFrameCount,_ buffers:UnsafeMutablePointer<AudioBufferList>)->OSStatus {
        let list=UnsafeMutableAudioBufferListPointer(buffers)
        guard list.count==2,let l=list[0].mData,let r=list[1].mData else {return kAudio_ParamError}
        mlProcess(ref,l.assumingMemoryBound(to:Float.self),r.assumingMemoryBound(to:Float.self),Int32(n))
        return noErr
    }
    // Only the bundled, checksum-pinned FreePats FM Piano 1 has this layout.
    // It contains three velocity layers, each with twelve mono samples.
    func piano(_ url:URL) throws {
        let data=try Data(contentsOf:url,options:.mappedIfSafe)
        guard let audio=data.range(of:Data("smpl".utf8))?.upperBound,
              let header=data.range(of:Data("shdr".utf8),in:(min(data.count,audio+4))..<data.count)?.upperBound,
              header+4+36*46<=data.count else {throw MusicError.bank}
        try data.withUnsafeBytes { bytes in
            func int(_ offset:Int)->Int {Int(bytes.loadUnaligned(fromByteOffset:offset,as:UInt32.self))}
            for i in 0..<36 {
                let p=header+4+i*46
                let a=int(p+20),b=int(p+24),hz=int(p+36)
                guard a+1<b,b*2<=int(audio),audio+4+2*b<=data.count,
                      hz==44100,bytes[p+40]==UInt8(30+i%12*6) else {throw MusicError.bank}
                let samples=bytes.baseAddress!.advanced(by:audio+4+2*a).assumingMemoryBound(to:Int16.self)
                mlSample(ref,Int32(i),samples,Int32(b-a),Int32(hz))
            }
        }
    }
    func clip(_ value:Clip,at slot:Int) {
        value.pcm.withUnsafeBytes { bytes in
            mlSample(ref,Int32(36+slot),bytes.baseAddress?.assumingMemoryBound(to:Int16.self),Int32(bytes.count/2),48000)
        }
    }
}

final class VoiceLane:VoiceOutput {
    private let index:Int32
    private let core:RenderCore
    fileprivate init(_ core:RenderCore,_ index:Int) {self.core=core;self.index=Int32(index)}
    private func send(_ key:Int,_ value:Double=0) {mlSend(core.ref,index,Int32(key),Float(value))}
    func on(_ note:Int,_ velocity:Int){if (27...98).contains(note) {send(note,Double(velocity))}}
    func off(_ note:Int){if (27...98).contains(note){send(note)}}
    func hit(_ i:Int,_ velocity:Int){if (0..<16).contains(i){send(128+i,Double(velocity))}}
    func bend(_ amount:Double){send(156,amount)}
    func change(_ index:Int,_ value:Double){send(144+index,value)}
    func program(_ patch:Int){send(160,Double(patch))}
    func silence(){send(177)}
    func kit(_ slots:[Int]) {for (i,id) in slots.enumerated(){send(161+i,Double(id))}}
    func configure(_ tone:Tone) {
        program(tone.patch);kit(tone.kit)
        for (i,v) in tone.values.enumerated(){change(i,v)}
        change(13,tone.depth);change(14,tone.gain);bend(0)
    }
}

final class Sound: VoiceOutput {
    let engine=AVAudioEngine()
    let master=AVAudioMixerNode()
    private let core=RenderCore()
    private lazy var keyboard=VoiceLane(core,0)
    lazy var tracks=(1...32).map{VoiceLane(core,$0)}
    private let countPlayer=AVAudioPlayerNode()
    private var ticks:[AVAudioPCMBuffer]=[]
    private var clickVolume=0.66
    private(set) var live=false
    func prepare(resources:URL,offline:Bool=false) throws {
        let format=AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        try core.piano(resources.appendingPathComponent("Piano.sf2"))
        for (i,file) in Clip.stock.enumerated() {
            try core.clip(Clip.read(resources.appendingPathComponent(file+".wav"),stock:true),at:i)
        }
        let source=AVAudioSourceNode(format:format){[core] _,_,frames,list in core.render(frames,list)}
        engine.attach(source);engine.attach(master)
        engine.connect(source,to:master,format:format)
        engine.connect(master,to:engine.mainMixerNode,format:format)
        // Keep the guide click out of the take, including during the count-in.
        engine.attach(countPlayer)
        engine.connect(countPlayer,to:engine.mainMixerNode,format:format)
        for hz in [960.0,1550.0] {
            let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:1800)!
            buffer.frameLength=1800
            for i in 0..<1800 {
                let t=Double(i)/48000
                let sample=Float(sin(2 * .pi*hz*t)*exp(-160*t)*0.14)
                for c in 0...1 {buffer.floatChannelData![c][i]=sample}
            }
            ticks.append(buffer)
        }
        keyboard.configure(Tone())
        if offline {
            try engine.enableManualRenderingMode(.offline, format:format, maximumFrameCount:512)
        }
        try start()
    }
    func start() throws {
        live = false
        engine.prepare()
        try engine.start()
        live = true
    }
    func click(_ accent:Bool) {
        guard live,engine.isRunning else {return}
        countPlayer.stop()
        countPlayer.volume=Float(clickVolume)
        countPlayer.scheduleBuffer(ticks[accent ? 1 : 0])
        countPlayer.play()
    }
    func clips(_ clips:[Clip],from start:Int=0) {for (i,c) in clips.enumerated() where i>=start {core.clip(c,at:Clip.stock.count+i)}}
    func kit(_ mapping:[Int]) {keyboard.kit(mapping)}
    func on(_ n:Int,_ v:Int){keyboard.on(n,v)}
    func off(_ n:Int){keyboard.off(n)}
    func hit(_ n:Int,_ v:Int){keyboard.hit(n,v)}
    func change(_ i:Int,_ value:Double){
        if i==11 {clickVolume=value}
        keyboard.change(i,value)
    }
    func program(_ patch:Int){keyboard.program(patch)}
    func bend(_ amount:Double){keyboard.bend(amount)}
    func silence(){
        mlSend(core.ref,0,178,0);keyboard.bend(0)
        if live {countPlayer.stop()}
    }
}
