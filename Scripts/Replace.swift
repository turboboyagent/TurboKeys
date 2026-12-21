import Foundation
import Darwin

let source=URL(fileURLWithPath:CommandLine.arguments[1])
let target=URL(fileURLWithPath:CommandLine.arguments[2])
let fm=FileManager.default
if fm.fileExists(atPath:target.path) {
    guard Bundle(url:target)?.bundleIdentifier == "io.github.turboboyagent.keys" else {
        fatalError("The output folder contains a different application.")
    }
    guard renamex_np(source.path,target.path,UInt32(RENAME_SWAP)) == 0 else {
        throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
    }
    try fm.moveItem(at:source,to:source.deletingLastPathComponent().appendingPathComponent("previous"))
} else {try fm.moveItem(at:source,to:target)}
