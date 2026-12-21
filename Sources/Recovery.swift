import Foundation

// Each process owns one scratch file. Clean exits remove only that file.
// An interrupted session is offered as a separate project, never written over
// the user's original. The save queue is serial, independent of audio and UI.
final class Recovery {
    let directory:URL
    private let file:URL
    private let io=DispatchQueue(label:"music.recovery",qos:.utility)
    private var pending:DispatchWorkItem?
    var failed:(Error)->Void={_ in}
    init(directory:URL?=nil) {
        let home=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        self.directory=directory ?? home.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Instrument").appendingPathComponent("Recovery")
        file=self.directory.appendingPathComponent(UUID().uuidString+".draft")
    }
    func schedule(_ value:Song?,delay:Double=0.4) {
        pending?.cancel()
        let url=file,folder=directory
        let job=DispatchWorkItem { [weak self] in
            do {
                if let value {
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    try value.save(url)
                } else if FileManager.default.fileExists(atPath:url.path) {
                    try FileManager.default.removeItem(at:url)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.failed(error) }
            }
        }
        pending=job
        io.asyncAfter(deadline:.now()+delay,execute:job)
    }
    func previous()->(Song,URL)? {
        let fm=FileManager.default
        let files=(try? fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
        func date(_ u:URL)->Date {(try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast}
        for item in files.filter({$0.pathExtension=="draft" && $0 != file}).sorted(by:{date($0)>date($1)}) {
            if let song=try? Song.read(item) {return (song,item)}
        }
        return nil
    }
    func finish() {
        pending?.cancel()
        io.sync {try? FileManager.default.removeItem(at:file)}
    }
    func flush(){io.sync{}}
}
