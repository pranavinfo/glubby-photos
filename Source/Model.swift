import SwiftUI
import AppKit

let support=fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Glubby Photos")
func bookmark(_ u:URL,_ key:String) {
    if let data=try? u.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil){try? data.write(to:support.appendingPathComponent(key),options:.atomic)}
}
func resolve(_ key:String)->URL?{
    var stale=false
    guard let data=try? Data(contentsOf:support.appendingPathComponent(key)) else{return nil}
    return try? URL(resolvingBookmarkData:data,options:[.withoutUI,.withoutMounting],relativeTo:nil,bookmarkDataIsStale:&stale)
}
func folder(_ prompt:String)->URL?{
    let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true;p.prompt=prompt
    guard p.runModal() == .OK else{return nil}
    return p.url?.resolvingSymlinksInPath()
}
func project(_ relink:Bool=false){
    let path=Bundle.main.url(forResource:"Project",withExtension:"txt").flatMap{try? String(contentsOf:$0,encoding:.utf8)}
    var u=resolve("Project") ?? path.map{URL(fileURLWithPath:$0)}
    if relink || u==nil || !fm.fileExists(atPath:u!.path) {u=folder("Link Project")}
    if let u {bookmark(u,"Project");NSWorkspace.shared.open(u)}
}
enum Panel:Identifiable{case rename,preview([Media],Int,Int?=nil)
    var id:Int{switch self{case .rename:return 0;case .preview:return 1}}
}
@MainActor final class Model:ObservableObject{
    @Published var root:URL?; @Published var tab=SectionID.all; @Published var library=Library(); @Published var groups=Groups()
    @Published var selection=Set<String>(); @Published var meter:Meter?; @Published var busy=false; @Published var message:String?; @Published var panel:Panel?
    @Published var status=""
    func reopen(){
        if let u=resolve("Library"),fm.isReadableFile(atPath:u.path){
            start(u.resolvingSymlinksInPath(),false)
        }
    }
    @Published var focus:String?
    @Published var shortcuts=false
    var anchor:String?
    var locations=[SectionID:Location]()
    func clear(){focus=nil;anchor=nil;selection=[]}
    func badge(_ id:String)->String?{
        if tab == .duplicates && groups.locked.contains(id){return "Original"}
        if tab == .review && clusters.contains(where:{$0.picks.contains(id)}){return "Recommended"}
        return nil
    }
    var task:Task<Void,Never>?,token=UUID()
    // A completed catalog can be shared copy-on-write until the backing file changes.
    private var catalogStamp:Stamp?
    let dbURL=support.appendingPathComponent("Catalog.sqlite")
    var clusters:[Cluster]{groups.tabs[tab] ?? []}
    var flat:[Media]{clusters.flatMap{$0.list}}
    var blocked:Set<String>{tab == .duplicates ? groups.locked:[]}
    func change(_ t:SectionID){tab=t;clear();status=""}
    func toggle(_ x:Media){if !blocked.contains(x.id){if !selection.insert(x.id).inserted{selection.remove(x.id)}}}
    func choose(){if let u=folder("Choose Folder"){start(u,true)}}
    func cancel(){ScanJournal.current(support)?.finish(support);token=UUID();task?.cancel();meter=nil;status="Scan canceled"}
    func start(_ u:URL,_ fresh:Bool,resume:ScanJournal?=nil){
        guard !busy else{return}
        let checkpoint=resume ?? ScanJournal(root:u,fresh:fresh)
        do{try checkpoint.begin(support)}catch{message=error.localizedDescription;return}
        let prior=task
        prior?.cancel()
        let id=UUID(),dbURL=self.dbURL,previous = (!fresh && root==u) ? groups:nil
        let snapshot = root==u ? library : nil
        let savedStamp=catalogStamp
        token=id;meter=Meter();status="";clear()
        task=Task.detached(priority:.userInitiated){
            await prior?.value
            do{
                try Task.checkCancellation()
                try checkRoot(u)
                let db=try Catalog(dbURL)
                let canReuse=snapshot != nil && savedStamp != nil && savedStamp == (try? Stamp(dbURL))
                    && !fm.fileExists(atPath:dbURL.path+"-journal") && !fm.fileExists(atPath:dbURL.path+"-wal")
                var old:Library
                if canReuse,let snapshot{old=snapshot}else{old=try db.query(u)}
                try recover(&old,u,db)
                var last=Date.distantPast,stage="",needsAnalysis=true
                let partial=checkpoint.entries(support)
                let handle=try checkpoint.writer(support)
                defer{try? handle.close()}
                let l=try scan(u,old,fresh,resuming:partial,journal:handle){p in
                    needsAnalysis=p.total>0
                    if stage != p.stage || Date().timeIntervalSince(last)>0.07 || p.done==p.total && p.stage != "Finding media" {
                        stage=p.stage;last=Date()
                        DispatchQueue.main.async{if self.token==id && self.meter != nil {self.meter=p}}
                    }
                }
                // The scan still traverses the entire tree and verifies duplicate contents.
                // Reuse the finished groups only if every input came from this exact snapshot.
                let unchanged=canReuse && !fresh && resume==nil && !needsAnalysis &&
                    old.sameScanOrder(as:l)
                let g:Groups
                if unchanged,let previous{g=previous}else{g=try Groups(l,root:u,previous:previous)}
                try Task.checkCancellation()
                try await MainActor.run{
                    guard self.token==id else{return}
                    if !unchanged{
                        try db.save(l,u)
                        self.catalogStamp=try? Stamp(dbURL)
                        self.library=l;self.groups=g
                    }
                    if self.root != u{self.locations=[:];self.change(.all)}
                    self.root=u;bookmark(u,"Library");checkpoint.finish(support)
                    self.meter=nil
                    let bad=l.items.lazy.filter{$0.failed}.count
                    self.status=bad>0 ? "\(bad) with incomplete analysis. Look for ⚠ in All.":(l.items.isEmpty ? "No media found":"Scan complete")
                }
            }catch{
                let text=error.localizedDescription
                await MainActor.run{if self.token==id{checkpoint.finish(support);self.meter=nil;self.message=text}}
            }
        }
    }
    func keep(){
        guard let root else{return}
        var next=library
        for x in flat where selection.contains(x.id){next.kept[tab.rawValue,default:[]].insert(x.key)}
        update(nil,next,root)
    }
    func run(_ action:Operation){
        if let root{update(action,library,root)}
    }
    func update(_ op:Operation?,_ base:Library,_ u:URL){
        guard !busy,meter==nil else{return}
        busy=true;status=""
        let url=dbURL,previous=groups
        Task.detached(priority:.userInitiated){
            do{
                let db=try Catalog(url)
                let stored=try db.query(u)
                guard stored.pending.isEmpty else{throw Problem("Scan again to recover the interrupted operation.")}
                let l:Library
                if let op {l=try perform(op,base,u,db)}
                else{l=base;try db.save(l,u)}
                let g=try Groups(l,root:u,previous:previous)
                await MainActor.run{self.catalogStamp=try? Stamp(url);self.library=l;self.groups=g;self.busy=false;self.clear()}
            }catch{
                let msg=error.localizedDescription
                await MainActor.run{self.catalogStamp=nil;self.busy=false;self.message=msg;self.start(u,false)}
            }
        }
    }
}
