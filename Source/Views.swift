import SwiftUI
import AVKit

private let thumbnails:NSCache<NSString,NSImage> = {
    let c=NSCache<NSString,NSImage>();c.totalCostLimit=80*1024*1024;return c
}()
struct Picture:View {
    let file:Media,root:URL
    var large=false
    @Local private var image:NSImage?
    @Local private var done=false
    var body:some View{
        let key=root.path+file.key+String(large)
        ZStack{
            Color.secondary.opacity(0.08)
            if let image{
                Image(nsImage:image).resizable().aspectRatio(contentMode:large ? .fit:.fill)
            }else if done{Image(systemName:"photo.badge.exclamationmark").font(.title)}
        }.task(id:key){
            image=nil;done=false
            if let cached=thumbnails.object(forKey:key as NSString){image=cached;return}
            let worker=Task.detached(priority:large ? .userInitiated:.utility){()->CGImage? in
                if Task.isCancelled{return nil}
                return previewImage(file.url(root),file.video,large ? 3200:540)
            }
            let cg=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard !Task.isCancelled else{return}
            if let cg {
                let img=NSImage(cgImage:cg,size:.zero)
                thumbnails.setObject(img,forKey:key as NSString,cost:cg.bytesPerRow*cg.height);image=img
            }
            done=true
        }
    }
}
@MainActor final class Playback:ObservableObject{
    let player=AVPlayer()
    @Published var loading=false
    @Published var error:String?
    private var observer:NSKeyValueObservation?
    private var failure:NSObjectProtocol?
    private var current:URL?
    func load(_ url:URL) async {
        stop()
        current=url;loading=true
        do{
            let asset=AVURLAsset(url:url)
            guard try await asset.load(.isPlayable),try await !asset.loadTracks(withMediaType:.video).isEmpty else{
                throw Problem("This video format can’t be played on this Mac.")
            }
            guard !Task.isCancelled,current==url else{return}
            let item=AVPlayerItem(asset:asset)
            observer=item.observe(\.status,options:[.initial,.new]){[weak self] item,_ in
                Task{@MainActor in
                    guard let self,self.player.currentItem===item else{return}
                    if item.status != .unknown{self.loading=false}
                    if item.status == .failed{self.error=item.error?.localizedDescription ?? "The video could not be decoded."}
                }
            }
            failure=NotificationCenter.default.addObserver(forName:AVPlayerItem.failedToPlayToEndTimeNotification,object:item,queue:.main){[weak self] _ in
                Task{@MainActor in
                    if self?.player.currentItem===item{self?.error="Playback stopped. The video may be incomplete.";self?.loading=false}
                }
            }
            player.replaceCurrentItem(with:item)
        }catch{
            if !Task.isCancelled,current==url{self.error=error.localizedDescription;loading=false}
        }
    }
    func toggle(){
        guard let item=player.currentItem else{return}
        if player.timeControlStatus == .paused{
            if item.currentTime().seconds>=item.duration.seconds{player.seek(to:.zero)}
            player.play()
        }else{player.pause()}
    }
    func stop(){
        observer=nil
        if let failure{NotificationCenter.default.removeObserver(failure)}
        failure=nil;current=nil;player.pause();player.replaceCurrentItem(with:nil);loading=false;error=nil
    }
}
struct NativePlayer:NSViewRepresentable{
    let player:AVPlayer
    func makeNSView(context:Context)->AVPlayerView{
        let v=AVPlayerView()
        v.controlsStyle = .floating
        v.showsFullScreenToggleButton=true
        v.videoGravity = .resizeAspect
        v.player=player
        return v
    }
    func updateNSView(_ v:AVPlayerView,context:Context){if v.player !== player{v.player=player}}
    static func dismantleNSView(_ v:AVPlayerView,coordinator:()){v.player?.pause();v.player=nil}
}
struct Movie:View{
    let url:URL
    @ObservedObject var playback:Playback
    var body:some View{
        ZStack{
            NativePlayer(player:playback.player)
            if playback.loading{ProgressView("Loading video…").padding().background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))}
            if let problem=playback.error{
                VStack(spacing:12){
                    Text("Unable to play video").font(.headline)
                    Text(problem).multilineTextAlignment(.center)
                    Button("Open in QuickTime Player"){
                        if let qt=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.QuickTimePlayerX"){
                            NSWorkspace.shared.open([url],withApplicationAt:qt,configuration:.init()){_,_ in}
                        }
                    }
                }.padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
            }
        }.task(id:url){await playback.load(url)}
    }
}
struct Viewer:View{
    @EnvironmentObject var m:Model
    let list:[Media],root:URL
    @Local var index:Int
    @Local var fixed:Int?
    @Local var info=false
    @StateObject var leftPlayer=Playback()
    @StateObject var rightPlayer=Playback()
    @Local var leftActive=false
    var current:Media{list[index]}
    func step(_ delta:Int){
        guard list.count>1 else{return}
        var next=index
        repeat{next=(next+delta+list.count)%list.count}while next==fixed
        if next != index{rightPlayer.stop();index=next;leftActive=false}
    }
    func swap(){
        guard let old=fixed else{return}
        leftPlayer.stop();rightPlayer.stop()
        fixed=index;index=old;leftActive=false
    }
    func media(_ pos:Int,_ playback:Playback)->some View{
        let x=list[pos]
        return VStack(spacing:10){
            GeometryReader{geo in
                Group{
                    if x.video {Movie(url:x.url(root),playback:playback)}
                    else {Picture(file:x,root:root,large:true)}
                }.frame(width:geo.size.width,height:geo.size.height)
            }.overlay(alignment:.topLeading){
                if let badge=m.badge(x.id){Text(badge).font(.caption.bold()).padding(8).background(.regularMaterial,in:Capsule()).padding(10)}
            }.simultaneousGesture(TapGesture().onEnded{leftActive=pos==fixed})
            HStack{
                Text(((x.restorePath ?? x.path) as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text("\(pos+1) / \(list.count)").monospacedDigit().foregroundStyle(.secondary)
            }
            if x.failed{Text("Analysis incomplete. Scan Again will retry this file.").font(.caption)}
            if info{
                Text("\(x.stamp.created.formatted())  ·  \(x.width) × \(x.height)  ·  \(bytes(x.stamp.size))  ·  \(x.format)").foregroundStyle(.secondary)
                Text(x.url(root).path).lineLimit(2).textSelection(.enabled)
            }
        }.frame(maxWidth:.infinity)
    }
    var body:some View{
        VStack(spacing:18){
            HStack{
                Button("Done"){m.panel=nil}.keyboardShortcut(.cancelAction)
                Spacer()
                Button{step(-1)}label:{Image(systemName:"chevron.left")}.disabled(list.count <= (fixed==nil ? 1:2))
                if fixed != nil{Button("Swap sides",systemImage:"arrow.left.arrow.right"){swap()}}
                Button{step(1)}label:{Image(systemName:"chevron.right")}.disabled(list.count <= (fixed==nil ? 1:2))
                Spacer()
                Button{info.toggle()}label:{Image(systemName:"info.circle")}.help("File details (⌘I)")
                Button{NSApp.keyWindow?.toggleFullScreen(nil)}label:{Image(systemName:"arrow.up.left.and.arrow.down.right")}.help("Toggle full screen (F)")
            }
            HStack(spacing:18){
                if let fixed{media(fixed,leftPlayer)}
                media(index,rightPlayer)
            }
        }.padding(24).background(.background).onDisappear{leftPlayer.stop();rightPlayer.stop()}.background(KeySink{event in
            if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers=="i"{info.toggle();return true}
            guard event.modifierFlags.intersection([.command,.option,.control]).isEmpty else{return false}
            switch event.keyCode{
            case 123:step(-1)
            case 124:step(1)
            case 53:m.panel=nil
            case 49:
                if leftActive,let fixed,list[fixed].video{leftPlayer.toggle()}
                else if current.video{rightPlayer.toggle()}
                else{m.panel=nil}
            default:
                if event.charactersIgnoringModifiers?.lowercased()=="f"{NSApp.keyWindow?.toggleFullScreen(nil)}
                else{return false}
            }
            return true
        })
    }
}
struct RenameSheet:View{
    @EnvironmentObject var m:Model
    let root:URL
    @Local var n=Naming()
    @Local var confirm=false
    var body:some View{
        let items=m.library.items
        let files=Dictionary(uniqueKeysWithValues:items.map{($0.id,$0)})
        let plan=Result{try n.plan(items)}
        let rows=(try? plan.get()) ?? []
        let warning:String?={
            do{try validate(plan.get(),root);return nil}catch{return error.localizedDescription}
        }()
        let changed=rows.filter{$0.from != $0.to}.count
        VStack(alignment:.leading,spacing:16){
            Text("Rename files").font(.title.bold())
            Text("Entire library  ·  Oldest to newest in each sequence").foregroundStyle(.secondary)
            Grid(alignment:.leading,horizontalSpacing:18,verticalSpacing:8){
                GridRow{Text("");Text("Prefix");Text("Starting index")}
                GridRow{Label("Photos",systemImage:"photo");TextField("img",text:$n.image);TextField("0001",text:$n.first)}
                GridRow{Label("Videos",systemImage:"video");TextField("vid",text:$n.movie);TextField("0001",text:$n.second)}
            }.textFieldStyle(.roundedBorder)
            Toggle("Use .jpeg for photos and .mp4 for videos",isOn:$n.force)
            if n.force{Text("Names only. Files marked ⚠ keep their original encoding and may not open in other apps.").font(.callout).foregroundStyle(.secondary)}
            if let warning{Text(warning).foregroundStyle(.red)}
            List(rows,id:\.id){s in
                HStack{
                    Text(s.from).lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading)
                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    Text((s.to as NSString).lastPathComponent).frame(maxWidth:.infinity,alignment:.leading)
                    if n.force,let x=files[s.id],x.format != (x.video ? "public.mpeg-4":"public.jpeg"){Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange)}
                }
            }
            HStack{
                Button("Cancel"){m.panel=nil}.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Rename \(changed) files"){confirm=true}.buttonStyle(.borderedProminent).disabled(warning != nil || changed==0)
            }
        }.padding(28).frame(width:650,height:550)
        .alert("Apply these names to the original files?",isPresented:$confirm){
            Button("Cancel",role:.cancel){}
            Button("Rename"){m.panel=nil;m.run(.rename(rows))}
        }
    }
}
struct Tile:View{
    @EnvironmentObject var m:Model
    let x:Media,root:URL,badge:String?,open:()->Void
    @Local var hover=false
    var body:some View{
        let selected=m.selection.contains(x.id)
        let locked=m.blocked.contains(x.id)
        Color.clear.aspectRatio(1,contentMode:.fit)
            .overlay{Picture(file:x,root:root)}
            .clipShape(RoundedRectangle(cornerRadius:9))
            .overlay{RoundedRectangle(cornerRadius:9).strokeBorder(selected ? Color.accentColor:.clear,lineWidth:4)}
            .overlay(alignment:.topLeading){
                if let badge {Text(badge).font(.caption.bold()).padding(.horizontal,8).padding(.vertical,5).background(.regularMaterial,in:Capsule()).padding(8)}
            }
            .overlay(alignment:.bottomLeading){
                if x.failed || x.video{Image(systemName:x.failed ? "exclamationmark.triangle.fill":"play.fill").padding(7).background(.regularMaterial,in:Circle()).padding(8)}
            }
            .overlay(alignment:.topTrailing){
                if selected || hover {
                    Image(systemName:locked ? "lock.fill":selected ? "checkmark.circle.fill":"circle").font(.title3).foregroundStyle(.white).padding(3).background(selected ? Color.accentColor:Color.black.opacity(0.4),in:Circle()).padding(7)
                }
            }
            .contentShape(Rectangle())
            .overlay{if m.focus==x.id{RoundedRectangle(cornerRadius:11).stroke(Color.accentColor,style:StrokeStyle(lineWidth:1.5,dash:[4,3])).padding(-3).allowsHitTesting(false)}}
            .gesture(TapGesture(count:2).exclusively(before:TapGesture()).onEnded{result in
                switch result{case .first:open();case .second:if locked{open()}else{m.click(x)}}
            })
            .overlay(alignment:.bottomTrailing){
                if hover{Button(action:open){Image(systemName:"arrow.up.left.and.arrow.down.right").padding(8).background(.regularMaterial,in:Circle())}.buttonStyle(.plain).padding(8).help("Preview")}
            }
            .onHover{hover=$0}.help(x.restorePath ?? x.path)
            .contextMenu{
                Button("Preview",action:open)
                Button("Show in Finder"){NSWorkspace.shared.activateFileViewerSelecting([x.url(root)])}
            }
    }
}
typealias Local<T> = SwiftUI.State<T>

func bytes(_ n:Int64)->String{ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}
