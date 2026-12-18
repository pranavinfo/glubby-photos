import SwiftUI
struct Home:View{
    @EnvironmentObject var m:Model
    @Local var size=172.0
    @Local var sidebar=true
    @Local var purge=Set<String>()
    @Local var undo=false
    @Local var asking=false
    var count:Int {m.clusters.reduce(0){$0+$1.list.count}}
    var disabled:Bool {m.busy || m.meter != nil}
    var first:Bool {m.root==nil}
    var sidebarView:some View{
        VStack(alignment:.leading,spacing:6){
            HStack(spacing:9){
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:32,height:32)
                Text("Glubby Photos").font(.system(size:16,weight:.semibold))
            }.padding(.bottom,26).padding(.leading,5)
            ForEach(SectionID.allCases.filter{$0 != .trash},id:\.self){t in
                let active=m.tab==t || (t == .all && m.tab == .trash)
                Button{m.change(t)}label:{
                    HStack(spacing:11){
                        Image(systemName:t.icon).frame(width:19)
                        Text(t.rawValue)
                        Spacer()
                        if !first{Text("\(m.groups.tabs[t]?.reduce(0){$0+$1.list.count} ?? 0)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)}
                    }.font(.system(size:14,weight:active ? .medium:.regular)).padding(11)
                        .background(.primary.opacity(active ? 0.075:0),in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(first)
            }
            Spacer()
            if let root=m.root{
                Button{NSWorkspace.shared.open(root)}label:{
                    Label(root.lastPathComponent,systemImage:"folder").lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.plain).foregroundStyle(.secondary).padding(12).help(root.path)
            }
        }.padding(.horizontal,12).padding(.vertical,22).frame(width:216).background(.primary.opacity(0.035))
    }
    var tools:some View{
        HStack(spacing:16){
            Button{withAnimation{sidebar.toggle()}}label:{Image(systemName:"sidebar.left")}.help("Toggle sidebar")
            Spacer()
            Button{m.choose()}label:{Label("Choose Folder",systemImage:"folder")}
            Button{if let root=m.root{m.start(root,false)}}label:{Label("Scan Again",systemImage:"arrow.clockwise")}.disabled(first).keyboardShortcut("s")
            Button{m.panel = .rename}label:{Label("Rename Files",systemImage:"pencil")}.disabled(m.library.items.isEmpty)
            Menu{
                Button("Undo Last Rename"){undo=true}.disabled(m.library.history.isEmpty)
                Button("Keyboard Shortcuts"){m.shortcuts=true}
                Button("Show Project in Finder"){project()}
            }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize()
        }.buttonStyle(.plain).disabled(disabled).padding(.top,19)
    }
    func progress(_ p:Meter)->some View{
        VStack(spacing:8){
            HStack{
                Text(p.stage).fontWeight(.medium)
                Spacer()
                Text(p.line).monospacedDigit().foregroundStyle(.secondary)
                Button("Cancel"){m.cancel()}.controlSize(.small)
            }
            if p.total>0 && p.stage=="Analyzing"{ProgressView(value:Double(p.done),total:Double(p.total))}
            else{ProgressView().progressViewStyle(.linear)}
        }.font(.callout)
    }
    var heading:some View{
        VStack(alignment:.leading,spacing:8){
            HStack{
                if m.tab == .trash{Button{m.change(.all)}label:{Image(systemName:"chevron.left")}.buttonStyle(.plain)}
                Text(m.tab.rawValue).font(.system(size:24,weight:.semibold))
                Text("\(count)").foregroundStyle(.secondary)
                Spacer()
                Slider(value:$size,in:108...260).frame(width:84).controlSize(.small).help("Thumbnail size")
                if m.tab == .all{Button{m.change(.trash)}label:{Label("Trash (\(m.library.trash.count))",systemImage:"trash")}}
                if m.tab == .trash && count>0{
                    Button("Restore All"){m.run(.restore(Set(m.flat.map{$0.id})))}.disabled(disabled)
                    Button("Empty Trash"){purge=Set(m.flat.map{$0.id})}.disabled(disabled)
                }
            }
            if count>0{
                HStack{
                    if m.tab == .trash{Text(bytes(m.library.trash.reduce(Int64(0)){$0+$1.stamp.size}))}
                    else if m.tab == .irrelevant{Text("No people or occasions detected. Check before deleting.")}
                    else if m.tab == .review{Text("Compare similar shots and choose your favorites.")}
                    else if m.tab == .duplicates{Text("The oldest original in each group is protected.")}
                    else{Text("Newest first")}
                    Spacer()
                    Button(m.tab == .duplicates ? "Select All Duplicates":"Select All"){selectAll()}.keyboardShortcut("a").buttonStyle(.link).disabled(disabled)
                }.foregroundStyle(.secondary).font(.callout)
            }
        }
    }
    func keys(_ e:NSEvent)->Bool{
        guard !asking,!undo,purge.isEmpty,!m.shortcuts else{return false}
        let key=e.charactersIgnoringModifiers ?? ""
        if e.characters=="?"{m.shortcuts=true;return true}
        guard m.panel==nil,!disabled else{return false}
        if e.modifierFlags.contains(.command){
            if key=="o"{m.choose();return true}
            guard !first else{return false}
            if let number=Int(key),(1...4).contains(number){m.change(SectionID.allCases[number-1]);return true}
            if key=="s",let root=m.root{m.start(root,false);return true}
            if key=="a"{selectAll();return true}
            if !m.selection.isEmpty {
                if e.keyCode==51 && m.tab != .trash{asking=true;return true}
                if key=="k" && ![SectionID.all,.trash].contains(m.tab){m.keep();return true}
            }
        }else if !first{
            if e.keyCode==53{m.clear();return true}
            if [36,76,49].contains(e.keyCode){m.preview();return true}
        }
        return false
    }
    func selectAll(){m.selection=Set(m.flat.map{$0.id}).subtracting(m.blocked)}
    var actions:some View{
        HStack(spacing:12){
            Button{m.clear()}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            Text("\(m.selection.count) selected")
            Spacer()
            Button("Preview"){
                let sel=m.flat.filter{m.selection.contains($0.id)}
                if !sel.isEmpty{m.panel = .preview(sel,0)}
            }.keyboardShortcut(.space,modifiers:[])
            if m.tab == .trash{
                Button("Restore"){m.run(.restore(m.selection))}
                Button("Delete Permanently",role:.destructive){purge=m.selection}.foregroundStyle(.red)
            }else{
                if m.tab != .all {Button("Keep"){m.keep()}.keyboardShortcut("k")}
                Button("Delete",role:.destructive){asking=true}.foregroundStyle(.red)
            }
        }.padding(.bottom,18)
    }
    var welcome:some View{
        VStack(spacing:15){
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:86,height:86)
            Text("Choose your photo folder").font(.system(size:25,weight:.semibold))
            Text("Review photos and videos together. Everything stays on your Mac.").foregroundStyle(.secondary)
            Button("Choose Folder…"){m.choose()}.buttonStyle(.borderedProminent).controlSize(.large).padding(.top,8)
            if resolve("Library") != nil {Button("Reopen Last Library"){m.reopen()}.buttonStyle(.link)}
            Text("Includes subfolders. Changes apply to the original files.").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var base:some View{
        GeometryReader{geo in
            HStack(spacing:0){
                if sidebar{sidebarView}
                VStack(alignment:.leading,spacing:20){
                    if !first {tools}
                    if let p=m.meter {progress(p).padding(.top,first ? 25:0)}
                    if first {
                        if m.meter==nil{welcome}else{Spacer()}
                    }else if let root=m.root{
                        heading
                        if m.clusters.isEmpty {
                            ContentUnavailableView("No items in \(m.tab.rawValue)",systemImage:m.tab.icon,description:Text(m.tab == .trash ? "Deleted items will appear here.":"Choose a folder or scan again after adding files."))
                        }else{
                            Gallery(root:root,size:size,tab:m.tab).id(root.path+m.tab.rawValue).disabled(disabled)
                        }
                        if m.busy{ProgressView("Updating library…").controlSize(.small).padding(.bottom)}
                        else if !m.selection.isEmpty && !disabled{actions}
                        else if !m.status.isEmpty && !disabled{Text(m.status).font(.callout).foregroundStyle(.secondary).padding(.bottom,14)}
                    }
                }.padding(.horizontal,geo.size.width<980 ? 16:32).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.background(.background)
    }
    var body:some View{
        Group{
            if case let  .preview(list,i,pin)=m.panel,let root=m.root{Viewer(list:list,root:root,index:i,fixed:pin)}
            else{base}
        }.frame(minWidth:840,minHeight:590)
        .background(KeySink{event in keys(event)})
        .sheet(isPresented:$m.shortcuts){ShortcutList()}
        .sheet(isPresented:Binding(get:{if case .rename=m.panel{return true};return false},set:{if !$0{m.panel=nil}})){
            if let root=m.root{RenameSheet(root:root)}
        }
        .alert("Glubby Photos",isPresented:Binding(get:{m.message != nil},set:{if !$0{m.message=nil}})){Button("OK"){m.message=nil}}message:{Text(m.message ?? "")}
        .alert("Move \(m.selection.count) items to Trash?",isPresented:$asking){
            Button("Cancel",role:.cancel){}
            Button("Move to Trash",role:.destructive){m.run(.remove(m.selection))}
        }message:{Text("You can restore them from All → Trash.")}
        .alert("Permanently delete \(purge.count) items?",isPresented:Binding(get:{!purge.isEmpty},set:{if !$0{purge=[]}})){
            Button("Cancel",role:.cancel){purge=[]}
            Button("Delete Permanently",role:.destructive){m.run(.purge(purge));purge=[]}
        }message:{Text("These files will be erased from disk. This cannot be undone.")}
        .alert("Undo the last rename?",isPresented:$undo){
            Button("Cancel",role:.cancel){}
            Button("Undo Rename"){m.run(.undo)}
        }
    }
}
@main struct Glubby:App{
    @StateObject private var model=Model()
    var body:some Scene{
        Window("Glubby Photos",id:"library"){
            Home().environmentObject(model).task{
                try? fm.createDirectory(at:support,withIntermediateDirectories:true)
                guard model.root==nil,model.meter==nil else{return}
                if let scan=ScanJournal.current(support),fm.isReadableFile(atPath:scan.root.path){
                    model.start(scan.root,scan.fresh,resume:scan)
                }else{model.reopen()}
            }
        }.defaultSize(width:1150,height:770).commands{
            CommandGroup(replacing:.help){
                Button("Show Project in Finder"){project()}
                Button("Keyboard Shortcuts"){model.shortcuts=true}
                Button("Relink Project…"){project(true)}
            }
        }
    }
}
