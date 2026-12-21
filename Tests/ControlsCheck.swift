import Foundation

private final class Fake: VoiceOutput {
    var held = Set<Int>()
    var attacks:[Int]=[], hits:[Int]=[]
    var pitch=0.0, controls:[Int:Double]=[:]
    func on(_ note:Int,_ velocity:Int){precondition(held.insert(note).inserted);attacks.append(note)}
    func off(_ note:Int){precondition(held.remove(note) != nil)}
    func hit(_ index:Int,_ velocity:Int){hits.append(index)}
    func change(_ index:Int,_ value:Double){controls[index]=value}
    func bend(_ amount:Double){pitch=amount}
    func silence(){held=[];pitch=0}
}
@main enum ControlsCheck {
    static func main() {
        let defaults=UserDefaults(suiteName:"io.github.turboboyagent.keys.test."+UUID().uuidString)!
        let map=Bindings(defaults)
        precondition(Set(map.keys).count==43)
        precondition([6,8,11].compactMap{map.keys.firstIndex(of:$0)} == [0,4,7])
        map.assign(0,code:8)
        precondition(map.keys[4]==6 && Bindings(defaults).keys[0]==8)
        map.assign(26,code:47)
        precondition(Bindings(defaults).keys[26]==47)
        map.reset()
        precondition(Bindings(defaults).keys==Action.codes)
        let fake=Fake(), m=Instrument(fake)
        func tap(_ a:Int){m.press(100,action:a);m.release(100)}
        for n in 0..<25 {m.press(n,action:n)}
        precondition(fake.held==Set(48...72))
        for n in 0..<25 {m.release(n)}
        precondition(fake.held.isEmpty)
        for n in [0,4,7,4] {m.press(n,action:n)}
        precondition(fake.held==[48,52,55] && fake.attacks.count==28)
        m.adjust(0,to:0.83);m.release(4);tap(25)
        precondition(fake.held==[48,55] && fake.controls[0]==0.83 && fake.hits==[0])
        tap(Action.up);m.release(0);m.release(7)
        precondition(fake.held.isEmpty && m.base==60)
        tap(Action.down)
        m.press(0,action:0);m.press(-1,action:0);m.release(0)
        precondition(fake.held==[48]);m.release(-1);precondition(fake.held.isEmpty)
        tap(Action.hold);tap(0);precondition(fake.held==[48])
        tap(2);precondition(fake.held==[50]);tap(Action.hold);precondition(fake.held.isEmpty)
        m.press(55,action:Action.sustain);tap(0);tap(4);tap(7)
        precondition(fake.held==[48,52,55]);m.release(55);precondition(fake.held.isEmpty)
        tap(Action.chord);m.press(1,action:0);m.press(2,action:7);m.release(1)
        precondition(fake.held==[55,59,62]);m.release(2);tap(Action.chord)
        m.latchShift();tap(26)
        precondition(m.bank==1 && fake.hits==[0]);tap(32);precondition(fake.hits==[0,15])
        m.strip(0,value:1);m.returnPitch()
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
        precondition(fake.pitch==0)
        m.toggleArp();m.press(1,action:0);m.press(2,action:7)
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.4))
        precondition(fake.attacks.suffix(2)==[48,55])
        m.panic(false)
        precondition(m.presses.isEmpty && fake.held.isEmpty && m.sounding.isEmpty)
        print("PASS 25 positions, 43 unique actions, swap/persistence, polyphony, repeats, octave, mouse ownership, Hold, sustain, chord, banks, pitch, arpeggio and panic.")
    }
}
