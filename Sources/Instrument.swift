import Foundation

enum Action {
    static let shift = 33, hold = 34, down = 35, up = 36, sustain = 37
    static let bank = 38, arp = 39, velocity = 40, patch = 41, chord = 42
    static let codes:[Int] = [6,1,7,2,8,9,5,11,4,45,38,46, 12,19,13,20,14,15,23,17,22,16,26,32,34,
                              49,0,3,40,37,41,39,44, 48,31,27,24,36,35,33,30,42,50]
    static var names:[String] { ["Shift","Hold",L("Octave −", "Октава −"),L("Octave +", "Октава +"),L("Sustain", "Сустейн"),L("Bank A / B", "Банк A / B"),"Arp",L("Velocity", "Динамика"),L("Preset", "Тембр"),L("Chord", "Аккорд")] }
    static let notes = ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"]
    static func pitchName(_ n:Int) -> String {notes[n%12]+String(n/12-1)}
    static func title(_ index:Int) -> String {
        switch index {
        case 0...24: return pitchName(48+index)
        case 25...32: return L("Pad \(index-24)", "Пэд \(index-24)")
        default: return names[index-shift]
        }
    }
}

final class Bindings {
    private let defaults:UserDefaults
    private let key = "physicalKeys1"
    private(set) var keys:[Int]
    init(_ defaults:UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.array(forKey:key) as? [Int], saved.count == Action.codes.count,
           Set(saved).count == saved.count, saved.allSatisfy({ (0..<128).contains($0) && $0 != 53 }) {
            keys = saved
        } else {keys = Action.codes}
    }
    func assign(_ action:Int, code:Int) {
        if let other = keys.firstIndex(of:code) { keys.swapAt(action,other) }
        else {keys[action] = code}
        defaults.set(keys,forKey:key)
    }
    func reset() {keys = Action.codes;defaults.removeObject(forKey:key)}
}

struct Strike {
    let action:Int
    let notes:[Int]
    let velocity:Int
}

final class Instrument {
    private let output:VoiceOutput
    weak var studio:Studio?
    var refresh:()->Void = {}
    private(set) var presses:[Int:Strike] = [:]
    private var latched:[Int:Int] = [:]
    private var ringing = Set<Int>()
    private(set) var sounding = Set<Int>()
    private(set) var octave = 0, transpose = 0, bank = 0, patch = 0
    private(set) var hold = false, chord = false, arp = false, stickyShift = false
    private(set) var bpm = 110
    private(set) var velocity = 90
    private(set) var values = Patch.initial[0]
    private(set) var pitch = 0.0, mod = 0.0
    private(set) var message:(String,String)?
    private var toast:Timer?, arpTimer:Timer?, modulation:Timer?, gate:Timer?, pitchReturn:Timer?
    private var step = 0
    private var taps:[TimeInterval] = []
    private var lfo = 0.0
    var base:Int {48+octave*12+transpose}
    var shifted:Bool {stickyShift || down(Action.shift)}
    var sustaining:Bool {down(Action.sustain)}
    var bankName:String {bank == 0 ? "A" : "B"}
    private var active:[Int:Int] {
        var result:[Int:Int] = [:]
        for strike in presses.values {
            for n in strike.notes {result[n]=strike.velocity}
        }
        return result
    }
    var held:Set<Int> {Set(latched.keys).union(ringing)}
    func keyLit(_ index:Int)->Bool {
        down(index) || (studio?.demo != nil && studio?.player.notes[index+base] != nil)
    }
    func down(_ action:Int) -> Bool {presses.values.contains{$0.action == action}}
    init(_ output:VoiceOutput) {
        self.output = output
        studio=output as? Studio
        studio?.tempoChanged={ [weak self] value in
            guard let self else {return}
            self.bpm=value
            if self.arp {self.stopArpClock();self.syncSound()}
        }
        studio?.selectBank={ [weak self] value in
            if let self,self.bank != value {self.changeBank()}
        }
        studio?.choosePatch={ [weak self] value in self?.select(value) }
        studio?.activity={ [weak self] a,b in self?.show(a,b) }
        studio?.snapshot={ [weak self] in
            guard let self else {return (0,Patch.initial[0],0)}
            return (self.patch,self.values,self.mod)
        }
        studio?.restore={ [weak self] song in
            guard let self else {return}
            self.arp=false;self.chord=false;self.hold=false;self.octave=0;self.transpose=0;self.bank=0
            self.patch=song.patch; self.values=song.values; self.mod=song.depth
            self.output.program(self.patch)
            self.output.change(13,self.mod)
            self.bpm=song.bpm
            for i in self.values.indices {self.output.change(i,self.values[i])}
            self.updateVibrato()
        }
        studio?.update={ [weak self] in self?.updateVibrato(); self?.refresh() }
    }
    private func timer(_ interval:Double, repeat repeats:Bool = false, _ work:@escaping (Instrument)->Void) -> Timer {
        let t = Timer(timeInterval:interval,repeats:repeats) { [weak self] t in
            if let self {work(self)} else {t.invalidate()}
        }
        RunLoop.main.add(t,forMode:.common)
        return t
    }
    func show(_ title:String,_ detail:String, duration:Double=1.1) {
        message = (title,detail)
        toast?.invalidate()
        toast = timer(duration) { $0.message=nil; $0.refresh() }
        refresh()
    }
    private func start(_ n:Int,_ v:Int) {
        if sounding.insert(n).inserted {output.on(n,v)}
    }
    private func stop(_ n:Int) {
        if sounding.remove(n) != nil {output.off(n)}
    }
    private func syncSound() {
        let current = active.merging(latched){a,_ in a}
        if arp {
            if current.isEmpty { stopArpClock() }
            else if arpTimer == nil {startArpClock()}
        } else {
            for n in sounding where current[n] == nil && !ringing.contains(n) {stop(n)}
            for (n,v) in current {start(n,v)}
        }
        updateVibrato()
    }
    func press(_ id:Int, action:Int, velocity v:Int? = nil) {
        guard presses[id] == nil else {return}
        let vel = v ?? velocity
        let shiftedAtStart = shifted
        if action != Action.shift {stickyShift=false}
        if action < 25 {
            let previous = active
            if hold && previous.isEmpty {latched.removeAll()}
            let ns = (chord ? [0,4,7] : [0]).map { base+action+$0 }.filter{(27...98).contains($0)}
            for n in ns {
                if ringing.remove(n) != nil && previous[n] == nil {stop(n)}
                if hold {latched[n]=vel}
            }
            presses[id] = Strike(action:action,notes:ns,velocity:vel)
            syncSound()
            refresh()
            return
        }
        presses[id] = Strike(action:action,notes:[],velocity:vel)
        switch action {
        case 25...32:
            let pos = action-25
            if shiftedAtStart {
                switch pos {
                case 0: toggleArp()
                case 1: changeBank()
                case 2: select(patch+1)
                case 3: studio?.repeatLoop.toggle(); show(L("Loop", "Повтор"),studio?.repeatLoop==true ? L("On", "Вкл") : L("Off", "Выкл"))
                case 4: studio?.stop()
                case 5: studio?.play()
                case 6: studio?.record()
                case 7: tap()
                default: break
                }
            } else {
                output.hit(bank*8+pos,vel)
                show(L("Pad \(bankName)\(pos+1)", "Пэд \(bankName)\(pos+1)"),L("Vel \(vel)", "Сила \(vel)"),duration:0.6)
            }
        case Action.shift: break
        case Action.hold:
            if shiftedAtStart {toggleChord()}
            else {
                hold.toggle()
                latched = hold ? active : [:]
                syncSound()
                show("Hold",hold ? L("On", "Вкл") : L("Off", "Выкл"))
            }
        case Action.down,Action.up:
            if down(Action.up) && down(Action.down) {octave=0;transpose=0}
            else {
                let d = action == Action.up ? 1 : -1
                let newBase = base + (shiftedAtStart ? d : d*12)
                if newBase < 27 || newBase+24 > 98 {
                    show("FM Piano",L("Range limit", "Предел"))
                    return
                }
                if shiftedAtStart {transpose+=d} else {octave+=d}
            }
            let name = shiftedAtStart ? L("Transpose", "Трансп.") : L("Octave", "Октава")
            show(name,String(format:"%+d",shiftedAtStart ? transpose : octave))
        case Action.bank: changeBank()
        case Action.arp: toggleArp()
        case Action.velocity: setVelocity(velocity == 60 ? 90 : velocity == 90 ? 115 : 60)
        case Action.patch: select(patch+1)
        case Action.chord: toggleChord()
        default: break
        }
        refresh()
    }
    func release(_ id:Int) {
        guard let strike=presses.removeValue(forKey:id) else {return}
        if strike.action==Action.sustain {ringing.removeAll()}
        if sustaining && !arp {ringing.formUnion(strike.notes)}
        if !strike.notes.isEmpty || strike.action==Action.sustain {syncSound()}
        refresh()
    }
    func latchShift() {stickyShift.toggle();refresh()}
    private func changeBank() {bank=1-bank;show(L("Pad bank", "Банк пэдов"),bankName)}
    private func toggleChord() {chord.toggle();show(L("Major", "Мажор"),chord ? L("On", "Вкл") : L("Off", "Выкл"))}
    var storeVelocity:(Int)->Void={_ in}
    func setVelocity(_ v:Int) {velocity=v;storeVelocity(v);show(L("Velocity", "Сила"),"\(v)")}
    func select(_ index:Int) {
        patch = (index+Patch.names.count)%Patch.names.count
        output.program(patch)
        for i in 0..<11 {values[i]=Patch.initial[patch][i];output.change(i,values[i])}
        updateVibrato()
        show(L("Preset \(patch+1)", "Тембр \(patch+1)"),Patch.names[patch])
    }
    func adjust(_ index:Int,to v:Double) {
        let value = min(1,max(0,v))
        values[index]=value
        output.change(index,value)
        if index==3 {updateVibrato()}
        show(Patch.titles[index],Patch.format(index,value))
    }
    private func updateVibrato() {
        if studio?.player.sink is Sound || output is Sound {return}
        if (values[3]+mod)>0.001 && (!sounding.isEmpty || studio?.player.notes.isEmpty==false) {
            if modulation==nil {
                modulation=timer(0.008,repeat:true) { me in
                    me.lfo=sin(ProcessInfo.processInfo.systemUptime * 2 * Double.pi * 5.2)*min(1,me.values[3]+me.mod)*0.20
                    me.output.bend(me.pitch+me.lfo)
                }
            }
        } else {
            modulation?.invalidate();modulation=nil;lfo=0;output.bend(pitch)
        }
    }
    func strip(_ i:Int, value v:Double) {
        if i==0 {
            pitchReturn?.invalidate()
            pitch=min(1,max(-1,v*2-1))
            output.bend(pitch+lfo)
            show(L("Pitch", "Высота"),String(format:"%+.0f%%",pitch*100))
        } else {
            mod=min(1,max(0,v));output.change(13,mod);updateVibrato()
            show(L("Mod", "Вибрато"),"\(Int(mod*100))%")
        }
    }
    func returnPitch() {
        pitchReturn?.invalidate()
        pitchReturn=timer(0.01,repeat:true) { me in
            me.pitch *= 0.51
            if abs(me.pitch)<0.008 {me.pitch=0;me.pitchReturn?.invalidate()}
            me.output.bend(me.pitch+me.lfo)
            me.show(L("Pitch", "Высота"),String(format:"%+.0f%%",me.pitch*100),duration:0.5)
        }
    }
    func toggleArp() {
        arp.toggle()
        ringing.removeAll()
        stopArpClock()
        syncSound()
        show(L("Arp · Up", "Arp · Вверх"),arp ? "\(bpm) BPM" : L("Off", "Выкл"))
    }
    private func stopArpClock() {
        arpTimer?.invalidate();arpTimer=nil;gate?.invalidate();gate=nil
        for n in sounding {stop(n)}
        step=0
    }
    private func startArpClock() {
        arpTick()
        arpTimer=timer(30.0/Double(bpm),repeat:true){$0.arpTick()}
    }
    private func arpTick() {
        let pool=active.merging(latched){v,_ in v}
        let notes=pool.keys.sorted()
        guard !notes.isEmpty else {stopArpClock();return}
        gate?.invalidate()
        for n in sounding {stop(n)}
        let n=notes[step%notes.count]
        start(n,pool[n]!)
        step+=1
        gate=timer(22.5/Double(bpm)) {me in me.stop(n);me.refresh()}
        refresh()
    }
    func tap() {
        if let studio {studio.tap();return}
        let now=ProcessInfo.processInfo.systemUptime
        if now-(taps.last ?? 0)>2 {taps=[]}
        taps.append(now)
        if taps.count>4 {taps.removeFirst()}
        if taps.count == 4 {
            bpm=Int(min(240,max(30,180/max(0.1,now-taps[0]))).rounded())
            if let studio {studio.tempo(bpm)} else if arp {stopArpClock();syncSound()}
            show(L("Tempo", "Темп"),"\(bpm) BPM")
        } else {show(L("Tap", "Темп"),"\(taps.count) / 4")}
    }
    func panic(_ notify:Bool=true) {
        stopArpClock()
        presses.removeAll();ringing.removeAll();latched.removeAll()
        pitchReturn?.invalidate();modulation?.invalidate();modulation=nil
        pitch=0;lfo=0;stickyShift=false;hold=false; taps=[]
        output.silence()
        toast?.invalidate();message=nil
        if notify {show(L("Stopped", "Стоп"),L("All sounds","Все звуки"))} else {refresh()}
    }
}
