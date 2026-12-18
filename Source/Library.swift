import Foundation
import SQLite3
import CryptoKit
import Darwin

let bin = ".GlubbyPhotos-Trash"
struct Problem: LocalizedError {
    var errorDescription:String?
    init(_ message:String){errorDescription=message}
}
let fm = FileManager.default
enum SectionID:String,CaseIterable {
    case duplicates="Duplicates", irrelevant="Irrelevant", review="Review", all="All", trash="Trash"
    var icon:String { switch self {
    case .duplicates:return "square.on.square"
    case .irrelevant:return "eye.slash"
    case .review:return "rectangle.split.2x1"
    case .all:return "photo.on.rectangle"
    case .trash:return "trash"
    }}
}
struct Stamp:Codable,Equatable {
    var id:String, created:Date, modified:Date, size:Int64
    init(_ u:URL)throws{
        let a=try fm.attributesOfItem(atPath:u.path)
        guard a[.type] as? FileAttributeType == .typeRegular, let d=a[.creationDate] as? Date,let m=a[.modificationDate] as? Date,let bytes=a[.size] as? NSNumber,let node=a[.systemFileNumber] as? NSNumber else {throw Problem("Cannot identify this file: "+u.path)}
        id="\(node)-\(d.timeIntervalSince1970)"
        created=d;modified=m;size=bytes.int64Value
    }
}
struct Media:Codable,Identifiable {
    var stamp:Stamp,path:String,video:Bool
    var id:String {stamp.id}
    var restorePath:String?=nil; var hash="", format="", width=0,height=0
    var event=false,quality=0.0,vector=Data(),failed=false
    var name:String {(path as NSString).lastPathComponent}
    var key:String {id+hash}
    func url(_ root:URL)->URL {root.appendingPathComponent(path)}
    func matches(_ url:URL)->Bool {
        guard let s=try? Stamp(url) else{return false}
        return id==s.id && stamp.size==s.size && stamp.modified==s.modified
    }
    static func older(_ a:Self,_ b:Self)->Bool {
        a.stamp.created == b.stamp.created ? a.id<b.id : a.stamp.created<b.stamp.created
    }
}
struct Step:Codable {var id:String,from:String,to:String}
struct Library:Codable {
    var items=[Media](),trash=[Media](),kept=[String:Set<String>](),history=[[Step]]()
    var pending=[Step]()
    // Only valid after a fully cached scan, with no journal entries replayed.
    func sameScanOrder(as other:Library)->Bool{
        guard items.count==other.items.count,trash.count==other.trash.count else{return false}
        return zip(items,other.items).allSatisfy{a,b in
            a.stamp==b.stamp && a.path.utf8.elementsEqual(b.path.utf8) && a.hash==b.hash
        }
    }
    func visible(_ x:Media,_ tab:SectionID)->Bool {kept[tab.rawValue]?.contains(x.key) != true}
}
struct Naming {
    var image="img",movie="vid",first="0001",second="0001",force=true
    func plan(_ items:[Media]) throws->[Step] {
        var result=[Step]()
        for v in [false,true] {
            let list=items.filter{$0.video==v}.sorted(by:Media.older)
            if list.isEmpty {continue}
            let prefix=v ? movie:image, index=v ? second:first
            guard !prefix.isEmpty,!prefix.hasPrefix("."),prefix.rangeOfCharacter(from:CharacterSet(charactersIn:"/:").union(.controlCharacters))==nil, index.count<=16,index.allSatisfy({$0.isASCII && $0.isNumber}),let n=Int(index) else{throw Problem("Enter a visible prefix without / or : and a starting number of up to 16 digits.")}
            for (i,x) in list.enumerated(){
                let seq=String(n+i)
                let ext=force ? (v ? "mp4":"jpeg") : (x.name as NSString).pathExtension
                let name=prefix+String(repeating:"0",count:max(0,index.count-seq.count))+seq+"."+ext
                guard name.utf8.count<=255 else{throw Problem("Shorten the filename prefix.")}
                let dir=(x.path as NSString).deletingLastPathComponent
                result.append(Step(id:x.id,from:x.path,to:dir.isEmpty ? name:dir+"/"+name))
            }
        }
        return result
    }
}
final class Catalog {
    let db:OpaquePointer
    init(_ u:URL)throws{
        try fm.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true)
        var p:OpaquePointer?
        guard sqlite3_open(u.path,&p)==SQLITE_OK,let p else{throw Problem("Cannot open catalog.")}
        db=p
        guard sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS libraries(root TEXT PRIMARY KEY, state BLOB NOT NULL)",nil,nil,nil)==SQLITE_OK else{throw Problem("Cannot initialize catalog.")}
    }
    deinit {sqlite3_close(db)}
    func query(_ root:URL,_ data:Data?=nil)throws->Library{
        var stmt:OpaquePointer?
        let sql=data==nil ? "SELECT state FROM libraries WHERE root=?":"INSERT OR REPLACE INTO libraries VALUES(?,?)"
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK else{throw Problem("Catalog unavailable.")}
        defer{sqlite3_finalize(stmt)}
        let copy=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt,1,root.path,-1,copy)
        if let data {
            // SQLite borrows the encoded catalog only until bindings are cleared.
            try data.withUnsafeBytes { buffer in
                defer {sqlite3_reset(stmt);sqlite3_clear_bindings(stmt)}
                guard sqlite3_bind_blob64(stmt,2,buffer.baseAddress,UInt64(buffer.count),nil)==SQLITE_OK,
                      sqlite3_step(stmt)==SQLITE_DONE else{throw Problem(String(cString:sqlite3_errmsg(db)))}
            }
            return Library()
        }
        switch sqlite3_step(stmt){
        case SQLITE_DONE:return Library()
        case SQLITE_ROW:
            guard let bytes=sqlite3_column_blob(stmt,0) else{throw Problem("Empty catalog record.")}
            return try PropertyListDecoder().decode(Library.self,from:Data(bytes:bytes,count:Int(sqlite3_column_bytes(stmt,0))))
        default:throw Problem(String(cString:sqlite3_errmsg(db)))
        }
    }
    func save(_ l:Library,_ root:URL)throws{_ = try query(root,PropertyListEncoder().encode(l))}
}
func checkRoot(_ root:URL)throws{
    guard !root.pathComponents.contains(where:{$0.lowercased()==bin.lowercased()}),root.path != "/",fm.isReadableFile(atPath:root.path) else{throw Problem("Choose a readable media folder outside Trash.")}
}
func checked(_ path:String,_ root:URL)throws->URL{
    let url=root.appendingPathComponent(path)
    guard !path.hasPrefix("/"),!path.split(separator:"/").contains(".."),url.deletingLastPathComponent().resolvingSymlinksInPath().path==url.deletingLastPathComponent().path else{throw Problem("Folder changed or contains a symbolic link. Scan again.")}
    return url
}
func move(_ a:URL,_ b:URL)throws {
    guard renamex_np(a.path,b.path,UInt32(RENAME_EXCL))==0 else {throw Problem("Could not move \(a.lastPathComponent) to \(b.lastPathComponent): "+String(cString:strerror(errno)))}
}
func recover(_ l:inout Library,_ root:URL,_ db:Catalog)throws {
    guard !l.pending.isEmpty else{return}
    let originals=Dictionary(uniqueKeysWithValues:(l.items+l.trash).map{($0.id,$0)})
    for step in l.pending.reversed(){
        let dest=try checked(step.to,root),src=try checked(step.from,root)
        if originals[step.id]?.matches(dest)==true {try move(dest,src)}
    }
    for id in Set(l.pending.map{$0.id}){
        guard let x=originals[id],x.matches(x.url(root)) else{throw Problem("Recovery needs attention. Check the files in "+root.path)}
    }
    l.pending=[];try db.save(l,root)
}
func validate(_ plan:[Step],_ root:URL)throws{
    let src=Set(plan.map{$0.from})
    var used=Set<String>()
    for s in plan {
        let u=try checked(s.to,root)
        guard used.insert(s.to.lowercased()).inserted,src.contains(s.to) || !fm.fileExists(atPath:u.path) else{throw Problem("Name already in use: "+s.to)}
    }
}
enum Operation {case rename([Step]),undo,remove(Set<String>),restore(Set<String>),purge(Set<String>)}
func perform(_ op:Operation,_ original:Library,_ root:URL,_ db:Catalog)throws->Library{
    var l=original,plan=[Step](),stage=false
    let files=Dictionary(uniqueKeysWithValues:(l.items+l.trash).map{($0.id,$0)})
    switch op {
    case .rename(let steps):
        plan=steps.filter{$0.from != $0.to};stage=true
        if !plan.isEmpty{l.history.append(plan)}
    case .undo:
        guard let last=l.history.popLast() else{return l}
        plan=last.map{Step(id:$0.id,from:$0.to,to:$0.from)};stage=true
    case .remove(let ids):
        let folder=root.appendingPathComponent(bin)
        if !fm.fileExists(atPath:folder.path){try fm.createDirectory(at:folder,withIntermediateDirectories:false)}
        guard try fm.attributesOfItem(atPath:folder.path)[.type] as? FileAttributeType == .typeDirectory else{throw Problem("Unsafe Trash folder.")}
        for var x in l.items where ids.contains(x.id) {
            let target=bin+"/"+UUID().uuidString+"."+(x.name as NSString).pathExtension
            plan.append(Step(id:x.id,from:x.path,to:target))
            x.restorePath=x.path
            x.path=target;l.trash.append(x)
        }
        l.items.removeAll{ids.contains($0.id)}
    case .restore(let ids):
        for var x in l.trash where ids.contains(x.id){
            guard let dest=x.restorePath else{throw Problem("Original location unknown.")}
            plan.append(Step(id:x.id,from:x.path,to:dest));x.path=dest;x.restorePath=nil;l.items.append(x)
        }
        l.trash.removeAll{ids.contains($0.id)}
    case .purge(let ids):
        for x in original.trash where ids.contains(x.id){
            let u=try checked(x.path,root)
            guard x.path.hasPrefix(bin+"/"),x.matches(u),unlink(u.path)==0 else{throw Problem("Could not delete a changed or missing Trash item. Scan again.")}
            l.trash.removeAll{$0.id==x.id}
            for i in l.history.indices {l.history[i].removeAll{$0.id==x.id}}
            l.history.removeAll{$0.isEmpty}
            try db.save(l,root)
        }
        return l
    }
    try validate(plan,root)
    var first=[Step](),second=[Step](),updated=[String:String]()
    for s in plan {
        let src=try checked(s.from,root)
        guard let x=files[s.id],x.path==s.from,x.matches(src) else{throw Problem("Restore any trashed files in this batch and scan again. File unavailable or changed: "+s.from)}
        if stage {
            let temp=src.deletingLastPathComponent().appendingPathComponent(".glubbyphotos-"+UUID().uuidString)
            let rel=String(temp.path.dropFirst(root.path.count+1))
            first.append(Step(id:s.id,from:s.from,to:rel));second.append(Step(id:s.id,from:rel,to:s.to));updated[s.id]=s.to
        } else{first.append(s)}
    }
    for i in l.items.indices {if let path=updated[l.items[i].id]{l.items[i].path=path}}
    var journal=original;journal.pending=first+second
    try db.save(journal,root)
    do {
        for step in journal.pending{
            let src=try checked(step.from,root)
            guard files[step.id]?.matches(src)==true else{throw Problem("File changed during operation.")}
            try move(src,checked(step.to,root))
        }
        try db.save(l,root);return l
    }catch{try recover(&journal,root,db);throw error}
}

// A separate journal keeps unfinished scans out of the committed catalog.
// Each line stands alone so a partial write on quit can be discarded.
struct ScanJournal:Codable {
    let root:URL
    let fresh:Bool
    var uuid=UUID()
    func file(_ folder:URL)->URL {folder.appendingPathComponent(uuid.uuidString+".scan")}
    func begin(_ folder:URL)throws{
        try PropertyListEncoder().encode(self).write(to:folder.appendingPathComponent("Scanning"),options:.atomic)
    }
    static func current(_ folder:URL)->Self?{
        guard let data=try? Data(contentsOf:folder.appendingPathComponent("Scanning")) else{return nil}
        return try? PropertyListDecoder().decode(Self.self,from:data)
    }
    func finish(_ folder:URL){
        if Self.current(folder)?.uuid==uuid {try? fm.removeItem(at:folder.appendingPathComponent("Scanning"))}
        try? fm.removeItem(at:file(folder))
    }
    func entries(_ folder:URL)->[String:Media]{
        guard let data=try? Data(contentsOf:file(folder),options:.mappedIfSafe) else{return [:]}
        let decoder=JSONDecoder()
        var result=[String:Media]()
        var start=data.startIndex
        while start<data.endIndex {
            let end=data[start...].firstIndex(of:10) ?? data.endIndex
            if end>start,let x=try? decoder.decode(Media.self,from:data[start..<end]){result[x.id]=x}
            start=end+1
        }
        return result
    }
    func writer(_ folder:URL)throws->FileHandle{
        let url=file(folder)
        if !fm.fileExists(atPath:url.path){try Data().write(to:url)}
        let handle=try FileHandle(forWritingTo:url)
        try handle.seekToEnd()
        try handle.write(contentsOf:Data([10]))
        return handle
    }
    static func append(_ x:Media,_ handle:FileHandle)throws{
        var row=try JSONEncoder().encode(x)
        row.append(10)
        try handle.write(contentsOf:row)
    }
}
