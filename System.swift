import AppKit
import MediaPlayer
import AVFoundation
import CoreAudio
import IOKit

struct Hardware {
    var name=""
    var errors=0
    var retries=0
    var bytes:Int64=0
    static func read()->Hardware {
        var iterator:io_iterator_t=0
        var info=Hardware()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator)==KERN_SUCCESS else{return info}
        defer{IOObjectRelease(iterator)}
        while true {
            let driver=IOIteratorNext(iterator)
            if driver==0 {break}
            defer{IOObjectRelease(driver)}
            guard IOObjectConformsTo(driver,"IOCDBlockStorageDriver") != 0 ||
                  IOObjectConformsTo(driver,"IODVDBlockStorageDriver") != 0 || IOObjectConformsTo(driver,"IOBDBlockStorageDriver") != 0 else{continue}
            var parent:io_registry_entry_t=0
            guard IORegistryEntryGetParentEntry(driver,kIOServicePlane,&parent)==KERN_SUCCESS else{continue}
            defer{IOObjectRelease(parent)}
            let p=IORegistryEntryCreateCFProperty(parent,"Device Characteristics" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any]
            let vendor=p?["Vendor Name"] as? String ?? ""
            let product=p?["Product Name"] as? String ?? "光驱"
            info.name=(vendor+" "+product).trimmingCharacters(in:.whitespaces)
            if let s=IORegistryEntryCreateCFProperty(driver,"Statistics" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:NSNumber] {
                info.errors=s["Errors (Read)"]?.intValue ?? 0
                info.retries=s["Retries (Read)"]?.intValue ?? 0
                info.bytes=s["Bytes (Read)"]?.int64Value ?? 0
            }
            break
        }
        return info
    }
}
struct Output:Identifiable,Equatable {
    let id:AudioDeviceID
    let name:String
    static func list()->[Output] {
        var result=[Output(id:0,name:"跟随系统")]
        let sys=AudioObjectID(kAudioObjectSystemObject)
        var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDevices,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var size:UInt32=0
        guard AudioObjectGetPropertyDataSize(sys,&a,0,nil,&size)==noErr else{return result}
        var devices=[AudioDeviceID](repeating:0,count:Int(size)/MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sys,&a,0,nil,&size,&devices)==noErr else{return result}
        for id in devices {
            var stream=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyStreams,mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyDataSize(id,&stream,0,nil,&size)==noErr,size>0 else{continue}
            var key=AudioObjectPropertyAddress(mSelector:kAudioObjectPropertyName,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
            var raw:Unmanaged<CFString>?
            size=UInt32(MemoryLayout.size(ofValue:raw))
            if AudioObjectGetPropertyData(id,&key,0,nil,&size,&raw)==noErr,let raw{result.append(Output(id:id,name:raw.takeRetainedValue() as String))}
        }
        return result
    }
    static func apply(_ id:AudioDeviceID,to engine:AVAudioEngine)->Bool {
        guard let unit=engine.outputNode.audioUnit else{return false}
        var selected=id
        let size=UInt32(MemoryLayout<AudioDeviceID>.size)
        if id==0{
            var key=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
            var n=size
            guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&key,0,nil,&n,&selected)==noErr else{return false}
        }
        return AudioUnitSetProperty(unit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&selected,size)==noErr
    }
}
final class Remote {
    var handlers=[(MPRemoteCommand,Any)]()
    var image:MPMediaItemArtwork?
    func bind(_ d:Deck) {
        guard handlers.isEmpty,Bundle.main.bundleIdentifier=="local.tingdisc.player" else{return}
        let center=MPRemoteCommandCenter.shared()
        func handle(_ c:MPRemoteCommand,_ f:@escaping(Deck)->Void) {
            let token=c.addTarget{[weak d] _ in
                DispatchQueue.main.async{if let d,!d.working{f(d)}}
                return .success
            }
            handlers.append((c,token))
        }
        handle(center.playCommand){if !$0.playing{$0.toggle()}}
        handle(center.pauseCommand){if $0.playing{$0.toggle()}}
        handle(center.togglePlayPauseCommand){$0.toggle()}
        handle(center.nextTrackCommand){$0.advance()}
        handle(center.previousTrackCommand){$0.previous()}
        handle(center.stopCommand){$0.stop()}
        let seek=center.changePlaybackPositionCommand
        let token=seek.addTarget{[weak d] event in
            guard let time=(event as? MPChangePlaybackPositionCommandEvent)?.positionTime else{return .commandFailed}
            DispatchQueue.main.async {if let d,!d.working{d.seek(time)}}
            return .success
        }
        handlers.append((seek,token))
    }
    func update(_ d:Deck) {
        guard !handlers.isEmpty,d.chosen != nil else{return}
        let now=MPNowPlayingInfoCenter.default()
        var fields:[String:Any]=[MPMediaItemPropertyTitle:d.title(d.current),MPMediaItemPropertyArtist:d.artist(d.current),MPMediaItemPropertyAlbumTitle:d.albumName,MPMediaItemPropertyAlbumTrackNumber:d.current+1,MPMediaItemPropertyPlaybackDuration:d.duration,MPNowPlayingInfoPropertyElapsedPlaybackTime:d.progress,MPNowPlayingInfoPropertyPlaybackRate:d.playing ? 1.0:0.0]
        if let art=d.cover {
            if image==nil{image=MPMediaItemArtwork(boundsSize:art.size){_ in art}}
            fields[MPMediaItemPropertyArtwork]=image
        }
        now.nowPlayingInfo=fields
        now.playbackState=d.playing ? .playing:.paused
    }
    func clear() {
        guard !handlers.isEmpty else{return}
        for (command,token) in handlers{command.removeTarget(token)}
        handlers=[];image=nil
        let now=MPNowPlayingInfoCenter.default()
        now.playbackState = .stopped;now.nowPlayingInfo=nil
    }
}
