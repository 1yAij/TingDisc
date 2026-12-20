// Run only for a new cddafs mount. No persistent process, keystrokes or forced termination.
import AppKit
import Darwin

func mountName<T>(_ x:inout T)->String {
    withUnsafeBytes(of:&x){String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)}
}
func stillMounted(_ device:String)->Bool {
    var info:UnsafeMutablePointer<statfs>?
    let count=getmntinfo(&info,MNT_NOWAIT)
    guard let info,count>0 else{return false}
    for i in 0..<Int(count) {
        var row=info[i]
        if mountName(&row.f_fstypename)=="cddafs" && mountName(&row.f_mntfromname)==device{return true}
    }
    return false
}
func inWindow(_ launch:Date?,start:Date)->Bool {
    guard let launch else{return false}
    return (-8.0...1.8).contains(launch.timeIntervalSince(start))
}
let args=CommandLine.arguments
let start=Date()
if args.count==2 && args[1]=="--test"{
    precondition(inWindow(start.addingTimeInterval(-3),start:start))
    precondition(inWindow(start.addingTimeInterval(1),start:start))
    precondition(!inWindow(start.addingTimeInterval(-45),start:start))
    precondition(!inWindow(nil,start:start))
    precondition(!stillMounted("/dev/invalid"))
    print("launch window and non-CD guard OK")
    exit(0)
}
guard args.count==2,args[1].hasPrefix("/dev/disk"),stillMounted(args[1]) else{exit(0)}
let deadline=ProcessInfo.processInfo.systemUptime+1.7
var requested=false
repeat {
    guard stillMounted(args[1]) else{break}
    let players=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music")
    if !requested,let player=players.first(where:{inWindow($0.launchDate,start:start) && !$0.isTerminated}){
        if player.terminate() {
            print("新插盘时已向 Apple 音乐发送正常退出请求。")
            requested=true
        }
    }
    RunLoop.current.run(until:Date().addingTimeInterval(0.12))
}while ProcessInfo.processInfo.systemUptime<deadline
if requested && NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").contains(where:{!$0.isTerminated}){
    print("Apple 音乐尚未退出，未强制结束。")
}
