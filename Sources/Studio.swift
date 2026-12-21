import Foundation
import Combine

enum Feel:Int,Codable,CaseIterable {
    case original,soft,tight
    var title:String {[L("As Played", "Как сыграно"),L("Soft", "Мягко"),L("Exact", "Точно")][rawValue]}
    var amount:Double {[0,0.65,1][rawValue]}
}
enum Division:Int,Codable,CaseIterable {
    case quarter,eighth,sixteenth,triplet
    var title:String {["1/4","1/8","1/16",L("Triplets", "Триоли")][rawValue]}
    var step:Double {[1,0.5,0.25,1.0/3][rawValue]}
}
struct Take:Codable,Equatable {
    struct Event:Codable,Equatable {
        var beat:Double
        var end:Double?
        let index:Int
        let velocity:Int
        var raw:Double?
        var rawEnd:Double?
    }
    struct Change:Codable,Equatable {
        let beat:Double
        let control:Int
        let value:Double
    }
    var events:[Event]
    var muted=false
    var tone:Tone?
    var changes:[Change]?
    var feel:Feel?
    var division:Division?
    var hasKeys:Bool {events.contains{$0.end != nil}}
    var name:String {
        let drums=events.contains{$0.end==nil}
        return hasKeys ? (drums ? L("Mix", "Микс") : L("Keys", "Клавиши")) : L("Drums", "Ударные")
    }
    mutating func align(_ mode:Feel,_ grid:Division,beats:Double) {
        feel=mode;division=grid
        for i in events.indices {
            var e=events[i]
            let original=e.raw ?? e.beat
            let stop=e.rawEnd ?? e.end
            e.raw=original;e.rawEnd=stop
            let target=(original/grid.step).rounded()*grid.step
            var b=original+(target-original)*mode.amount
            if b>=beats-0.0000001 {b=0}
            if let stop {
                b=min(beats-0.00001,b)
                e.end=min(beats,b+(stop-original))
            }
            e.beat=b
            events[i]=e
        }
    }
}

struct Song:Codable,Equatable {
    var version=2
    var bpm=110
    var bars=2
    var tracks:[Take]=[]
    var patch=0
    var values=Patch.initial[0]
    var depth=0.0
    var kit:[Int]?
    var clips:[Clip]?
    var beats:Double {Double(bars*4)}
    var tone:Tone {Tone(patch:patch,values:values,depth:depth,kit:kit ?? Clip.kits[0])}
    static func read(_ url:URL) throws -> Song {
        let bad=CocoaError(.fileReadCorruptFile)
        guard let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<96_000_000 else {throw bad}
        var song=try JSONDecoder().decode(Song.self,from:Data(contentsOf:url))
        let clips=song.clips ?? []
        guard (1...2).contains(song.version), (30...240).contains(song.bpm), [1,2,4,8].contains(song.bars),
              clips.count<=128,clips.reduce(0,{$0+$1.pcm.count})<=48*1024*1024,
              clips.allSatisfy({ (4...Clip.maxBytes).contains($0.pcm.count) && $0.pcm.count%2==0 && $0.name.count<=96 }),
              song.tone.valid(clips.count),song.tracks.count<=32 else {throw bad}
        for i in song.tracks.indices {
            let track=song.tracks[i]
            guard !track.events.isEmpty, track.events.count<=8192, (track.tone ?? song.tone).valid(clips.count),
                  (track.changes?.count ?? 0)<=8192 else {throw bad}
            for c in track.changes ?? [] {
                guard (0..<song.beats).contains(c.beat),(0...14).contains(c.control) else {throw bad}
                if c.control==14 {
                    guard c.value.rounded()==c.value,c.value>=0,c.value<Double(Patch.names.count) else {throw bad}
                } else if c.value<(c.control==12 ? -1 : 0) || c.value>1 {throw bad}
            }
            for e in track.events {
                let b=e.raw ?? e.beat
                guard (0..<song.beats).contains(b),e.beat>=0,e.beat<song.beats,(1...127).contains(e.velocity) else {throw bad}
                if let end=e.end {
                    let rawEnd=e.rawEnd ?? end
                    guard (27...98).contains(e.index),end>e.beat,end<=song.beats,rawEnd>b,rawEnd<=song.beats else {throw bad}
                } else if !(0..<16).contains(e.index) || e.rawEnd != nil {throw bad}
            }
            if song.version==1 {song.tracks[i].tone=song.tone}
        }
        song.version=2
        return song
    }
    func save(_ url:URL) throws {
        let data=try JSONEncoder().encode(self)
        guard data.count<96_000_000 else {throw CocoaError(.fileWriteOutOfSpace)}
        try data.write(to:url,options:.atomic)
    }
    struct Cue {
        let beat:Double
        let lane:Int
        let index:Int
        let velocity:Int
        var change:Take.Change?
    }
    var cues:[Cue] {
        var all:[Cue]=[]
        for (i,track) in tracks.enumerated() where !track.muted {
            for c in track.changes ?? [] {all.append(Cue(beat:c.beat,lane:i,index:0,velocity:-1,change:c))}
            for e in track.events {
                all.append(Cue(beat:e.beat,lane:i,index:e.index,velocity:e.velocity))
                if let end=e.end {all.append(Cue(beat:end,lane:i,index:e.index,velocity:0))}
            }
        }
        return all.sorted{ $0.beat == $1.beat ? $0.velocity < $1.velocity : $0.beat < $1.beat }
    }
}

// One independently configured voice group for each track. Live input never
// shares note ownership with those tracks, even on the same MIDI pitch.
final class Playback {
    let sink:VoiceOutput
    private var outputs:[VoiceOutput]=[]
    private var active:[Int:[Int:Int]]=[:]
    private(set) var notes:[Int:Int]=[:]
    var live=Set<Int>()
    var flash:(Int)->Void={_ in}
    init(_ sink:VoiceOutput) {self.sink=sink}
    func configure(_ song:Song) {
        if let sound=sink as? Sound {
            outputs=song.tracks.indices.map{sound.tracks[$0]}
            for (i,t) in song.tracks.enumerated() {
                sound.tracks[i].configure(t.tone ?? song.tone)
            }
        } else {outputs=Array(repeating:sink,count:song.tracks.count)}
    }
    func detachLast() {
        guard !outputs.isEmpty else {return}
        clear(outputs.count-1,reset:true)
        outputs.removeLast()
    }
    func attachNew(_ song:Song) {
        guard let track=song.tracks.last else {return}
        guard outputs.count+1==song.tracks.count else {configure(song);return}
        if let sound=sink as? Sound {
            let output=sound.tracks[outputs.count]
            output.configure(track.tone ?? song.tone)
            outputs.append(output)
        } else {outputs.append(sink)}
    }
    func send(_ cue:Song.Cue) {
        let i=cue.lane,k=cue.index,out=outputs[i]
        if let c=cue.change {
            switch c.control {
            case 14:out.program(Int(c.value))
            case 12:out.bend(c.value)
            default:out.change(c.control,c.value)
            }
            return
        }
        if k<16 {out.hit(k,cue.velocity);flash(k);return}
        let count=active[i]?[k] ?? 0
        if cue.velocity==0 {
            if count>1 {active[i]?[k]=count-1}
            else if count>0 {active[i]?[k]=nil;out.off(k);remove(k)}
        } else {
            if count==0 {out.on(k,cue.velocity);notes[k,default:0]+=1}
            active[i,default:[:]][k]=count+1
        }
    }
    private func remove(_ k:Int) {
        if let n=notes[k] {notes[k]=n==1 ? nil : n-1}
    }
    func clear(_ lane:Int?=nil,reset:Bool=false) {
        for i in outputs.indices where lane==nil || lane==i {
            if let held=active.removeValue(forKey:i) {
                for k in held.keys {outputs[i].off(k);remove(k)}
            }
            if reset && outputs[i] !== sink {outputs[i].silence()}
        }
    }
}

struct Demo {
    static let names = ["After Hours", "Glass Garden", "Neon Run", "Redline", "Iron Tide"]
    let name:String
    let song:Song
    static func read(from folder:URL) throws -> [Demo] {
        try names.map { name in
            let song=try Song.read(folder.appendingPathComponent(name+".tbkeys"))
            guard !song.tracks.isEmpty, song.clips?.isEmpty != false, song.tracks.allSatisfy({ take in
                take.events.allSatisfy { $0.end == nil ? (0..<8).contains($0.index) : (48...72).contains($0.index) }
            }) else {throw CocoaError(.fileReadCorruptFile)}
            return Demo(name:name,song:song)
        }
    }
}

final class Studio:ObservableObject, VoiceOutput {
    enum Phase {case stopped, count, armed, recording, playing}
    // The demo shares the playback engine, never the editable document.
    var demos:[Demo]=[]
    @Published private(set) var demo:Demo?
    @Published private(set) var cycleDemos=false
    @Published private(set) var demoSpeed=100
    var demoKeys:(Int)->String={ Action.pitchName($0) }
    var demoBPM:Double {Double(demo?.song.bpm ?? song.bpm) * Double(demoSpeed) / 100}
    var canDemo:Bool {phase == .stopped || phase == .playing}
    var checkpoint:((Song?)->Void)?
    private var loading=false
    private(set) var song=Song() {
        didSet {if !loading {saveDraft()}}
    }
    private func saveDraft() {
        guard let checkpoint else {return}
        checkpoint(dirty ? project : nil)
    }
    let player:Playback
    @Published private(set) var phase:Phase = .stopped
    @Published private(set) var position=0.0
    @Published var feel=Feel.soft
    @Published var division=Division.sixteenth
    @Published var tapCount=0
    @Published var currentPatch=0
    @Published var showSounds=false
    @Published var selectedPad=0
    private var taps:[Double]=[]
    private var tapReset:Timer?
    private var startTone:Tone?
    private var changes:[Take.Change]=[]
    private var sound:Sound? {player.sink as? Sound}
    var mapping:[Int] {song.kit ?? Clip.kits[0]}
    func tap() {
        guard demo==nil else {return}
        let t=now
        if let last=taps.last {
            if t-last>2.1 {taps=[]}
            else if t-last<0.20 {return}
        }
        taps.append(t)
        if taps.count>8 {taps.removeFirst()}
        tapCount=taps.count
        tapReset?.invalidate()
        if automatic {
            tapReset=Timer.scheduledTimer(withTimeInterval:2.1,repeats:false){[weak self] _ in
                self?.tapCount=0;self?.taps=[]
            }
        }
        guard taps.count>=4 else {activity(L("Tap", "Темп"),"\(taps.count) / 4");return}
        let intervals=zip(taps.dropFirst(),taps).map(-).sorted()
        let center=intervals[intervals.count/2]
        let good=intervals.filter{abs($0-center)<center*0.22}
        let bpm=Int((60*Double(good.count)/good.reduce(0,+)).rounded())
        tempo(bpm)
        activity(L("Tap tempo", "Темп"),"\(song.bpm) BPM")
    }
    func clipName(_ id:Int)->String {
        if Clip.stock.indices.contains(id) {return (id>=16 ? "808  " : "")+Clip.titles[id]}
        let index=id-Clip.stock.count
        guard let clips=song.clips,clips.indices.contains(index) else {return "—"}
        return clips[index].name
    }
    func assignKit(_ kit:[Int]) {
        guard !recording,kit.count==16,kit.allSatisfy({ (0..<(Clip.stock.count+(song.clips?.count ?? 0))).contains($0) }) else {return}
        objectWillChange.send()
        song.kit=kit;sound?.kit(kit)
        update()
    }
    func assign(_ pad:Int,to id:Int) {
        var list=mapping
        list[pad]=id
        assignKit(list)
    }
    func audition(_ pad:Int){player.sink.hit(pad,108)}
    func addClips(_ clips:[Clip],at pad:Int) throws {
        guard !recording,!clips.isEmpty else {return}
        var library=song.clips ?? [],slots=mapping
        let first=library.count
        for (i,c) in clips.prefix(16).enumerated() {
            if !library.contains(c) {library.append(c)}
            slots[(pad+i)%16]=Clip.stock.count+library.firstIndex(of:c)!
        }
        guard library.count<=128,library.reduce(0,{$0+$1.pcm.count})<=48*1024*1024 else {throw MusicError.library}
        song.clips=library
        sound?.clips(library,from:first)
        assignKit(slots)
    }
    func focusPad(_ pad:Int) {
        if demo != nil {stop()}
        selectedPad=pad
        selectBank(pad/8)
        showSounds=true
    }
    func livePatch(_ index:Int){choosePatch(index)}
    var importSounds:(Int)->Void={_ in}
    var selectBank:(Int)->Void={_ in}
    var choosePatch:(Int)->Void={_ in}
    func mix(_ i:Int,gain:Double) {
        guard demo==nil, song.tracks.indices.contains(i) else {return}
        var tone=song.tracks[i].tone ?? song.tone
        tone.gain=max(0,min(1.5,gain))
        objectWillChange.send()
        song.tracks[i].tone=tone
        sound?.tracks[i].change(14,tone.gain)
    }
    func revoice(_ i:Int,live:Bool,patch:Int?=nil) {
        guard demo==nil,!recording,song.tracks.indices.contains(i) else {return}
        objectWillChange.send()
        let old=song.tracks[i].tone ?? song.tone
        var next=live ? project.tone : old
        if let patch {next.patch=patch;next.values=Patch.initial[patch];next.depth=0}
        next.gain=old.gain
        song.tracks[i].tone=next
        song.tracks[i].changes=nil
        sound?.tracks[i].configure(next)
        reschedule()
        update()
    }
    func retime(_ i:Int,_ mode:Feel) {
        guard demo==nil,!recording,song.tracks.indices.contains(i) else {return}
        objectWillChange.send()
        let beats=song.beats
        song.tracks[i].align(mode,division,beats:beats)
        player.clear(i)
        reschedule()
        update()
    }
    private func movement(_ control:Int,_ value:Double) {
        guard recording,changes.count<8192 else {return}
        let at=min(song.beats-0.00001,max(0,(now-origin)*Double(song.bpm)/60))
        if let last=changes.last,last.control==control,at-last.beat<0.008 {changes.removeLast()}
        changes.append(.init(beat:at,control:control,value:value))
    }
    private func startTake() {
        phase = .recording
        startTone=project.tone
        changes=[]
    }

    @Published var click=false
    @Published var repeatLoop=true
    @Published var recordingURL:URL?
    @Published var lastURL:URL?
    @Published var fileURL:URL?
    @Published var writing=false
    var update:()->Void={}
    var metronome:(Bool)->Void={_ in}
    var activity:(String,String)->Void={_,_ in}
    var tempoChanged:(Int)->Void={_ in}

    var restore:((Song)->Void)?
    var snapshot:()->(Int,[Double],Double)={(0,Patch.initial[0],0)}
    private var saved=Song()
    private var origin=0.0
    private var lastTime=0.0
    private var lastPulse = -10
    private var events:[Take.Event]=[]
    private var openNotes:[Int:Int]=[:]
    private var cues:[Song.Cue]=[]
    private var cursor=0
    private var timer:Timer?
    private var flashes:[Int:Double]=[:]
    private let time:()->Double
    private let automatic:Bool
    private var now:Double {time()}
    var playing:Bool {phase != .stopped}
    var recording:Bool {phase == .recording}
    var dirty:Bool {
        if song.tracks != saved.tracks || song.kit != saved.kit || song.clips != saved.clips {return true}
        return (!song.tracks.isEmpty || fileURL != nil) && project != saved
    }
    var project:Song {
        var s=song
        (s.patch,s.values,s.depth)=snapshot()
        return s
    }
    var info:String {
        switch phase {
        case .count:return L("Count-in  \(max(1,Int(ceil(-position))))", "Отсчёт  \(max(1,Int(ceil(-position))))")
        case .armed:return L("Starts in  \(max(1,Int(ceil(song.beats-position))))", "До записи  \(max(1,Int(ceil(song.beats-position))))")
        case .recording:return L("Recording  \(beatLabel)", "Запись  \(beatLabel)")
        case .playing:return L("Playing  \(beatLabel)", "Играет  \(beatLabel)")
        case .stopped:return song.tracks.isEmpty ? L("Ready to record", "Готов к записи") : L("Stopped", "Стоп")
        }
    }
    var beatLabel:String { "\(Int(max(0,position))/4+1).\(Int(max(0,position))%4+1)" }
    func lit(_ pad:Int)->Bool {flashes[demo == nil ? pad : pad%8] != nil}
    init(_ output:VoiceOutput,time:@escaping ()->Double={ProcessInfo.processInfo.systemUptime},automatic:Bool=true) {
        player=Playback(output);self.time=time;self.automatic=automatic
        player.flash={ [weak self] pad in
            guard let self else {return}
            self.flashes[pad]=self.now+0.095
        }
    }
    func load(_ value:Song,from url:URL?,recovered:Bool=false) {
        loading=true
        silence()
        song=value;saved=recovered ? Song() : value;fileURL=url
        tapReset?.invalidate();tapCount=0;taps=[]
        sound?.clips(value.clips ?? [])
        sound?.kit(mapping)
        currentPatch=value.patch
        restore?(value)
        loading=false;saveDraft()
        update()
    }
    func save(to url:URL) throws {
        let s=project
        try s.save(url)
        saved=s;fileURL=url;saveDraft()
    }
    func tempo(_ bpm:Int) {
        guard demo==nil else {return}
        let new=min(240,max(30,bpm))
        if playing {let t=now;origin=t-(t-origin)*Double(song.bpm)/Double(new)}
        objectWillChange.send()
        song.bpm=new
        tempoChanged(new)
    }
    func length(_ bars:Int) {
        guard song.tracks.isEmpty,!playing,[1,2,4,8].contains(bars) else {return}
        objectWillChange.send()
        song.bars=bars
    }
    func toggleMute(_ i:Int) {
        guard demo==nil, song.tracks.indices.contains(i), !recording else {return}
        objectWillChange.send()
        song.tracks[i].muted.toggle()
        if song.tracks[i].muted {player.clear(i,reset:true)}
        reschedule()
        update()
    }
    func undo() {
        guard demo==nil else {return}
        guard !recording,!song.tracks.isEmpty else {return}
        objectWillChange.send()
        player.detachLast()
        song.tracks.removeLast()
        if song.tracks.isEmpty {stop()} else {reschedule()}
        update()
    }
    private func reschedule() {
        cues=song.cues
        cursor=0
        while cursor<cues.count && cues[cursor].beat<=position {cursor+=1}
    }
    func playDemo(_ index:Int,cycle:Bool) {
        guard canDemo,demos.indices.contains(index) else {return}
        let speed=demo == nil ? 100 : demoSpeed
        stop()
        cycleDemos=cycle
        demoSpeed=speed
        demo=demos[index]
        tempoChanged(Int(demoBPM.rounded()))
        begin(countIn:false)
    }
    func toggleDemoCycle() {
        guard demo != nil else {return}
        cycleDemos.toggle()
    }
    func setDemoSpeed(_ percent:Int) {
        guard demo != nil,[50,75,100].contains(percent) else {return}
        let t=now
        origin=t-(t-origin)*Double(demoSpeed)/Double(percent)
        demoSpeed=percent
        tempoChanged(Int(demoBPM.rounded()))
        update()
    }
    private func rebuild() {
        let song=demo?.song ?? self.song
        player.clear()
        player.configure(song)
        cues=song.cues;cursor=0
    }
    private func begin(countIn:Bool) {
        phase=countIn ? .count : .playing
        position=countIn ? -4 : 0
        origin=now-position*60/Double(song.bpm)
        lastTime=now;lastPulse = -10
        rebuild()
        if automatic {
            let t=Timer(timeInterval:0.004,repeats:true){[weak self] t in
                guard let self else {t.invalidate();return};self.tick()
            }
            timer=t;RunLoop.main.add(t,forMode:.common)
        }
        tick();update()
    }
    func play() {
        if playing {stop();return}
        guard !song.tracks.isEmpty else {activity(L("No tracks", "Нет дорожек"),L("Press ⌘R","Нажми ⌘R"));return}
        begin(countIn:false)
    }
    func record() {
        guard demo==nil else {activity(L("Demo","Демо"),L("Stop first","Сначала стоп"));return}
        if phase == .recording {
            let count=song.tracks.count
            finish();phase = .playing
            if count != song.tracks.count {player.attachNew(song)}
            reschedule();update();return
        }
        if phase == .count {stop();return}
        if phase == .armed {phase = .playing;update();return}
        guard song.tracks.count<32 else {activity(L("Track limit", "Лимит"),L("32 tracks","32 дорожки"));return}
        repeatLoop=true
        if playing {phase = .armed;update()} else {begin(countIn:true)}
    }
    private func finish() {
        guard recording else {return}
        for i in openNotes.values {events[i].end=max(events[i].beat+0.001,min(song.beats,position))}
        if !events.isEmpty {
            var take=Take(events:events,tone:startTone,changes:changes.isEmpty ? nil : changes)
            take.align(feel,division,beats:song.beats)
            song.tracks.append(take)
            events=[]
        }
        openNotes=[:];startTone=nil;changes=[]
    }
    func stop() {
        if recording {finish()}
        events=[];openNotes=[:]
        phase = .stopped
        timer?.invalidate();timer=nil
        player.clear(reset:true);flashes=[:];position=0
        if demo != nil {
            demo=nil;cycleDemos=false;demoSpeed=100
            tempoChanged(song.bpm)
        }
        update()
    }
    func tick() {
        guard playing else {return}
        let t=now
        var song=demo?.song ?? self.song
        let rate=demo == nil ? Double(song.bpm) : demoBPM
        var beat=(t-origin)*rate/60
        let stale=t-lastTime>0.25
        lastTime=t
        var redraw=false
        if beat>=song.beats {
            let wasRecording=recording
            position=song.beats
            finish()
            if demo==nil && !repeatLoop && phase != .armed {stop();return}
            let skipped=floor(beat/song.beats)*song.beats
            origin+=skipped*60/rate
            beat-=skipped
            if cycleDemos,let demo,let i=demos.firstIndex(where:{$0.name==demo.name}) {
                let next=demos[(i+1)%demos.count]
                player.clear(reset:true)
                flashes.removeAll()
                self.demo=next
                song=next.song
                cues=song.cues
                tempoChanged(Int(demoBPM.rounded()))
                beat=max(0,(t-origin)*demoBPM/60)
                if beat>=song.beats {origin=t;beat=0}
            }
            position=0;lastPulse = -1
            if phase == .armed {startTake()}
            else {phase = .playing}
            if wasRecording {rebuild()} else {player.clear();player.configure(song);cursor=0}
            redraw=true
        }
        if phase == .count && beat>=0 {startTake();redraw=true}
        let pulse=Int(floor(beat))
        if lastPulse != pulse {
            lastPulse=pulse
            if demo==nil && (phase == .count || click || recording) {metronome(pulse%4==0)}
            redraw=true
        }
        if stale {player.clear()}
        while cursor<cues.count && cues[cursor].beat<=beat {
            if !stale || beat-cues[cursor].beat<0.08 {player.send(cues[cursor])}
            cursor+=1;redraw=true
        }
        if abs(position-beat)>0.025 || redraw {position=beat}
        if flashes.values.contains(where:{$0<=t}) {flashes=flashes.filter{$0.value>t};redraw=true}
        if redraw {update()}
    }
    private func capture(_ i:Int,_ v:Int,drum:Bool) {
        if phase == .count && now>=origin {tick()}
        // A slightly anticipated first hit belongs on the downbeat.
        let pickup=phase == .count && drum && feel != .original && origin-now<=min(0.08,7.5/Double(song.bpm))
        guard recording || pickup,events.count<8192 else {return}
        let b=min(song.beats-0.002,max(0,(now-origin)*Double(song.bpm)/60))
        if !drum {openNotes[i]=events.count}
        events.append(Take.Event(beat:b,end:drum ? nil : song.beats,index:i,velocity:v))
    }
    func on(_ note:Int,_ velocity:Int) {
        if player.live.insert(note).inserted {player.sink.on(note,velocity)}
        capture(note,velocity,drum:false)
    }
    func off(_ note:Int) {
        if player.live.remove(note) != nil {player.sink.off(note)}
        if let i=openNotes.removeValue(forKey:note) {
            let end=(now-origin)*Double(song.bpm)/60
            events[i].end=min(song.beats,max(events[i].beat+0.001,end))
        }
    }
    func hit(_ index:Int,_ velocity:Int) {
        capture(index,velocity,drum:true)
        player.sink.hit(index,velocity)
    }
    func program(_ patch:Int) {
        currentPatch=patch
        movement(14,Double(patch));player.sink.program(patch)
    }
    func change(_ index:Int,_ value:Double) {
        movement(index,value);player.sink.change(index,value)
        if !loading && !song.tracks.isEmpty {saveDraft()}
    }
    func bend(_ amount:Double) {movement(12,amount);player.sink.bend(amount)}
    func silence() {
        stop()
        player.live.removeAll()
        player.sink.silence()
    }
}
