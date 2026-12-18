#if TESTING
import AppKit
import AVFoundation
@main struct Tests{
    @MainActor static func main() throws{
        let base=URL(fileURLWithPath:CommandLine.arguments[1]).resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let root=base.appendingPathComponent("Library")
        try fm.createDirectory(at:root.appendingPathComponent("Nested"),withIntermediateDirectories:true)
        let db=try Catalog(base.appendingPathComponent("db"))
        let a=root.appendingPathComponent("a.png"),b=root.appendingPathComponent("Nested/b.png"),c=root.appendingPathComponent("c.png")
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:400,pixelsHigh:300,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        for i in 0..<400{for j in 0..<300{let p=rep.bitmapData!+j*rep.bytesPerRow+i*3;p[0]=UInt8(i%256);p[1]=UInt8(j%256);p[2]=100}}
        let original=rep.representation(using:.png,properties:[:])!
        try original.write(to:a)
        try original.write(to:b)
        rep.bitmapData![0]=255
        try rep.representation(using:.png,properties:[:])!.write(to:c)
        var l=try scan(root,Library(),true){print($0.stage,$0.line)}
        let g=try Groups(l)
        print("Review",g.tabs[.review]?.count ?? 0,"vectors",l.items.map{$0.vector.count})
        precondition(l.items.count==3 && g.locked.count==1 && g.tabs[.review]?.count==1)
        let x=l.items.first{$0.path=="Nested/b.png"}!
        l.kept["Duplicates"]=[x.key]
        try db.save(l,root)
        l=try scan(root,db.query(root),false){print($0.line)}
        precondition(!l.visible(x,.duplicates) && l.visible(x,.all))
        l=try perform(.remove([x.id]),l,root,db)
        l=try scan(root,l,true){_ in}
        precondition(l.items.count==2 && l.trash.count==1)
        try original.write(to:b)
        do{_ = try perform(.restore([x.id]),l,root,db);fatalError("overwrite")}catch{print("Collision refused")}
        try fm.removeItem(at:b)
        l=try perform(.restore([x.id]),l,root,db)
        var mock=l.items
        mock[0].video=true;mock[1].video=true
        let test=try Naming(image:"p",movie:"v",first:"005",second:"09").plan(mock)
        precondition(test[0].to.hasSuffix("p005.jpeg") && test[2].to.hasSuffix("v10.mp4"))
        let plan=try Naming().plan(l.items)
        l=try perform(.rename(plan),l,root,db)
        precondition(l.items.filter{$0.matches($0.url(root))}.count==3)
        let refreshed=try scan(root,l,true){_ in}
        precondition(refreshed.items.allSatisfy{$0.format=="public.png"})
        l=try perform(.undo,l,root,db)
        let restored=try Data(contentsOf:b)
        precondition(restored==original)
        l.pending=[Step(id:x.id,from:x.path,to:"staged")]
        try db.save(l,root);try move(b,root.appendingPathComponent("staged"))
        var interrupted=try db.query(root)
        try recover(&interrupted,root,db)
        precondition(x.matches(b))
        l=try perform(.remove([x.id]),interrupted,root,db)
        l=try perform(.purge([x.id]),l,root,db)
        precondition(l.trash.isEmpty && !fm.fileExists(atPath:b.path))
        let journal=ScanJournal(root:root,fresh:true)
        try journal.begin(base)
        let writer=try journal.writer(base)
        for var item in l.items {
            // Simulate completed analysis without needing a GPU for the resume test.
            item.failed=false
            try ScanJournal.append(item,writer)
        }
        try writer.write(contentsOf:Data("partial".utf8))
        try writer.close()
        let saved=ScanJournal.current(base)!
        var progress=Meter()
        let resumed=try scan(root,l,true,resuming:saved.entries(base)){progress=$0}
        precondition(progress.reused==2 && resumed.items.count==2)
        precondition(resumed.sameScanOrder(as:resumed))
        var moved=resumed
        moved.items[0].path="different.png"
        precondition(!resumed.sameScanOrder(as:moved))
        var replaced=resumed
        replaced.items[0].stamp.size+=1
        precondition(!resumed.sameScanOrder(as:replaced))
        var removed=resumed
        removed.items.removeLast()
        precondition(!resumed.sameScanOrder(as:removed))
        // A verified byte copy may reuse the descriptor but must retain its own identity.
        let extra=root.appendingPathComponent("copy.png")
        try original.write(to:extra)
        var source=resumed
        let idx=source.items.firstIndex{$0.path=="a.png"}!
        source.items[idx].quality=42
        let copies=try scan(root,source,false){_ in}
        let copied=copies.items.first{$0.path=="copy.png"}!
        precondition(copied.id != source.items[idx].id && copied.quality==42)
        try fm.removeItem(at:extra)
        saved.finish(base)
        precondition(ScanJournal.current(base)==nil)
        var simulation=resumed
        simulation.items[0].quality=1
        simulation.items[1].quality=3
        simulation.items[0].event=true
        var result=try Groups(simulation)
        precondition(result.tabs[.irrelevant]?.isEmpty==true && result.tabs[.review]?.first?.badge==simulation.items[1].id)
        simulation.items[0].event=false
        simulation.kept["Review"]=[simulation.items[1].key]
        result=try Groups(simulation)
        precondition(result.tabs[.irrelevant]?.first?.list.count==2 && result.tabs[.review]?.first?.list.count==1)
        let movie=root.appendingPathComponent("Nested/sample.mov")
        let content=testMovie(rep.representation(using:.jpeg,properties:[:])!)
        try content.write(to:movie)
        let asset=AVURLAsset(url:movie)
        print("Video duration",asset.duration.seconds,"sampled frames",frames(movie,480,true).count)
        precondition(!frames(movie,480,true).isEmpty)
        let mixed=try scan(root,resumed,false){progress=$0}
        precondition(progress.videos==1 && progress.reused==2 && progress.done==1)
        let steps=try Naming(image:"image",movie:"clip",first:"098",second:"07").plan(mixed.items)
        let renamed=try perform(.rename(steps),mixed,root,db)
        let movieBytes=try Data(contentsOf:root.appendingPathComponent("Nested/clip07.mp4"))
        precondition(movieBytes==content)
        _=try perform(.undo,renamed,root,db)
        precondition(PeopleRanker.distinct([[0.2,1.2],[1.1,0.95]]))
        precondition(!PeopleRanker.distinct([[1.1,0.4],[0.3,1.0]]))
        precondition(!PeopleRanker.distinct([[0.69]]))
        precondition(PeopleRanker.distinct([[0.3,0.9]]))
        let clips=mixed.items
        let grid=GridLayout([Cluster(list:clips)],width:360,size:150)
        precondition(grid.columns==2 && grid.arrow(125,clips[0].id)==clips[2].id)
        let loc=grid.location(21)!
        precondition(loc.offset==21 && loc.surviving(Set([clips[1].id,clips[2].id]))==clips[1].id)
        let model=Model()
        model.anchor=clips[0].id
        model.range(to:clips[2].id,order:grid.ids)
        precondition(model.selection.count==3)
        model.range(to:clips[1].id,order:grid.ids)
        precondition(model.selection.count==2)
        model.compare(Cluster(list:clips,badge:clips[1].id))
        if case let .preview(_,active,pin)=model.panel{precondition(pin==1 && active==0)}else{fatalError()}
        model.compare(Cluster(list:[clips[0]]))
        if case let .preview(_,_,pin)=model.panel{precondition(pin==nil)}else{fatalError()}
        print("PASS",base.path)
    }
}
#endif
