import SwiftUI
import AppKit

struct KeySink:NSViewRepresentable {
    let handle:(NSEvent)->Bool
    final class Monitor:NSView {
        var handler:((NSEvent)->Bool)?
        var token:Any?
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            remove()
            if window != nil{
                token=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] e in
                    guard let self,let window=self.window,window.isKeyWindow,e.window===window,
                          window.attachedSheet==nil,!(window.firstResponder is NSTextView) else{return e}
                    return self.handler?(e)==true ? nil:e
                }
            }
        }
        func remove(){if let token{NSEvent.removeMonitor(token)};token=nil}
    }
    func makeNSView(context:Context)->Monitor{let v=Monitor();v.handler=handle;return v}
    func updateNSView(_ view:Monitor,context:Context){view.handler=handle}
    static func dismantleNSView(_ view:Monitor,coordinator:()){view.remove()}
}
struct Location {
    let ids:[String],index:Int,offset:CGFloat
    func surviving(_ available:Set<String>)->String?{
        ids[index...].first(where:available.contains) ?? ids[..<index].reversed().first(where:available.contains)
    }
}
struct GridLayout{
    let columns:Int,side:CGFloat
    var rows=[[String]](),ids=[String](),positions=[String:(row:Int,col:Int,y:CGFloat)]()
    init(_ groups:[Cluster],width:CGFloat,size:CGFloat){
        columns=max(1,Int((width+12)/(size+12)))
        side=max(1,(width+12)/CGFloat(columns)-12)
        var y:CGFloat=0
        for g in groups{
            if g.badge != nil{y+=48}
            for (i,x) in g.list.enumerated(){
                if i%columns==0{
                    if i>0{y+=side+12}
                    rows.append([])
                }
                positions[x.id]=(rows.count-1,i%columns,y)
                ids.append(x.id);rows[rows.count-1].append(x.id)
            }
            y+=side+24
        }
    }
    func arrow(_ key:UInt16,_ id:String?)->String?{
        guard let id,let pos=positions[id] else{return ids.first}
        if key==123 || key==124,let i=ids.firstIndex(of:id){return ids[max(0,min(ids.count-1,i+(key==123 ? -1:1)))]}
        let row=pos.row+(key==126 ? -1:1)
        guard rows.indices.contains(row) else{return id}
        return rows[row][min(pos.col,rows[row].count-1)]
    }
    func location(_ y:CGFloat)->Location?{
        var low=0,high=ids.count
        while low<high{
            let mid=(low+high)/2
            if (positions[ids[mid]]?.y ?? 0)+side>y{high=mid}else{low=mid+1}
        }
        let i=low
        guard i<ids.count,let top=positions[ids[i]]?.y else{return nil}
        return Location(ids:ids,index:i,offset:y-top)
    }
}
extension Model{
    func range(to id:String,order:[String]){
        let start=anchor ?? focus ?? id
        guard let end=order.firstIndex(of:id) else{return}
        let begin=order.firstIndex(of:start) ?? end
        anchor=order[begin];focus=id
        selection=Set(order[min(begin,end)...max(begin,end)]).subtracting(blocked)
    }
    func click(_ x:Media){
        if NSEvent.modifierFlags.contains(.shift){range(to:x.id,order:flat.map{$0.id});return}
        focus=x.id;anchor=x.id
        toggle(x)
    }
    func preview(){
        let all=flat
        let subset=all.filter{selection.contains($0.id)}
        let list=subset.count>1 && (focus==nil || selection.contains(focus!)) ? subset:all
        guard !list.isEmpty else{return}
        let visible=locations[tab].flatMap{$0.surviving(Set(all.map{$0.id}))}
        let target=focus ?? subset.first?.id ?? visible
        panel = .preview(list,list.firstIndex{$0.id==target} ?? 0)
    }
    func compare(_ c:Cluster){
        guard c.list.count>1 else{panel = .preview(c.list,0);return}
        let fixed=c.list.firstIndex{$0.id==c.badge} ?? 0
        panel = .preview(c.list,fixed==0 ? 1:0,fixed)
    }
}
private final class ScrollReading {var top:CGFloat=0}
struct Gallery:View{
    @EnvironmentObject var m:Model
    let root:URL,size:Double,tab:SectionID
    @Local var scroll=ScrollPosition(edge:.top)
    @Local private var reading=ScrollReading()
    @Local var restoring=true
    @Local var revision=UUID()
    func restore(_ layout:GridLayout){
        guard let old=m.locations[tab],let id=old.surviving(Set(layout.ids)),let pos=layout.positions[id] else{restoring=false;return}
        let target=max(0,pos.y+old.offset)
        let ticket=UUID();revision=ticket;restoring=true
        scroll.scrollTo(y:target)
        DispatchQueue.main.async{
            guard ticket==revision else{return}
            scroll.scrollTo(y:target)
            DispatchQueue.main.async{restoring=false}
        }
    }
    func arrows(_ e:NSEvent,_ grid:GridLayout,_ height:CGFloat)->Bool{
        guard !m.busy,m.meter==nil,m.panel==nil,m.tab==tab,
              (123...126).contains(e.keyCode),e.modifierFlags.intersection([.command,.control,.option]).isEmpty else{return false}
        let top=reading.top
        let current=m.focus ?? grid.location(top).map{$0.ids[$0.index]}
        guard let next=grid.arrow(e.keyCode,current),let p=grid.positions[next] else{return true}
        if e.modifierFlags.contains(.shift){
            if m.anchor==nil{m.anchor=current}
            m.range(to:next,order:grid.ids)
        }else{
            m.anchor=next;m.focus=next;m.selection=m.blocked.contains(next) ? []:[next]
        }
        if p.y<top{scroll.scrollTo(y:max(0,p.y-8))}
        else if p.y+grid.side>top+height-52{scroll.scrollTo(y:p.y+grid.side-height+60)}
        return true
    }
    var body:some View{
        GeometryReader{geo in
            let grid=GridLayout(m.clusters,width:geo.size.width,size:size)
            ScrollView{
                LazyVStack(alignment:.leading,spacing:24){
                    ForEach(m.clusters){group in
                        VStack(spacing:0){
                            if group.badge != nil{
                                HStack{
                                    Text(group.list[0].stamp.created.formatted(date:.abbreviated,time:.shortened)).font(.headline)
                                    Text("·  \(group.list.count) items").foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Preview Group"){m.compare(group)}.buttonStyle(.link)
                                }.frame(height:48)
                            }
                            LazyVGrid(columns:Array(repeating:GridItem(.fixed(grid.side),spacing:12),count:grid.columns),spacing:12){
                                ForEach(group.list){x in
                                    let badge=group.picks.contains(x.id) ? "Recommended":group.badge==x.id ? "Original":nil
                                    Tile(x:x,root:root,badge:badge){
                                        m.panel = .preview(group.list,group.list.firstIndex{$0.id==x.id} ?? 0)
                                    }.frame(width:grid.side,height:grid.side)
                                }
                            }
                        }
                    }
                }.padding(.bottom,24)
            }.scrollIndicators(.hidden).scrollPosition($scroll)
            .onScrollGeometryChange(for:CGFloat.self){max(0,$0.contentOffset.y)}action:{_,new in
                reading.top=new
                if !restoring && m.panel==nil && !m.busy && m.tab==tab && m.root==root && m.meter==nil{m.locations[tab]=grid.location(new)}
            }
            .onAppear{DispatchQueue.main.async{restore(grid)}}
            .onChange(of:grid.ids){_,_ in restore(grid)}
            .onChange(of:grid.side){_,_ in restore(grid)}
            .background(KeySink{arrows($0,grid,geo.size.height)})
        }
    }
}
struct ShortcutList:View{
    @Environment(\.dismiss) var dismiss
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            Text("Keyboard shortcuts").font(.title2.bold())
            Grid(alignment:.leading,horizontalSpacing:40,verticalSpacing:9){
                ForEach(["Move through photos|← ↑ ↓ →","Select a range|Shift + arrows or click","Toggle an item|Click or ⌘ click","Select all eligible items|⌘ A","Preview|Return or Space","Back or clear selection|Esc","Keep|⌘ K","Move to Trash|⌘ Delete","Scan again|⌘ S","Choose folder|⌘ O","Switch categories|⌘ 1 – 4","Previous or next preview|← →","Play or pause video|Space","File details|⌘ I","Full screen in preview|F","Keyboard shortcuts|?"],id:\.self){s in
                    let pair=s.components(separatedBy:"|")
                    GridRow{Text(pair[0]);Text(pair[1]).foregroundStyle(.secondary)}
                }
            }
            HStack{Spacer();Button("Done"){dismiss()}.keyboardShortcut(.cancelAction)}
        }.padding(28)
    }
}
