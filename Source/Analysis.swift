import AppKit
import AVFoundation
import Vision
import CoreImage
import Accelerate
import CryptoKit
import UniformTypeIdentifiers

func picture(_ u:URL,_ size:Int)->CGImage?{
    guard let source=CGImageSourceCreateWithURL(u as CFURL,nil) else{return nil}
    return picture(source,size)
}
private func picture(_ source:CGImageSource,_ size:Int)->CGImage?{
    CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary)
}
func frames(_ u:URL,_ size:Int,_ sample:Bool)->[CGImage] {
    let asset=AVURLAsset(url:u),g=AVAssetImageGenerator(asset:asset)
    g.appliesPreferredTrackTransform=true;g.maximumSize=CGSize(width:size,height:size)
    let t=asset.duration.seconds
    guard t.isFinite else{return []}
    let positions=sample ? [0.1,0.5,0.9]:[0.1]
    let decoded=positions.compactMap{try? g.copyCGImage(at:CMTime(seconds:t*$0,preferredTimescale:600),actualTime:nil)}
    guard decoded.isEmpty,let track=asset.tracks(withMediaType:.video).first,
          let format=track.formatDescriptions.first,
          CMFormatDescriptionGetMediaSubType(format as! CMFormatDescription)==kCMVideoCodecType_JPEG else{return decoded}
    // Some Macs can demux legacy Motion JPEG but cannot decode it through VideoToolbox.
    return positions.compactMap{ fraction in
        guard let reader=try? AVAssetReader(asset:asset) else{return nil}
        reader.timeRange=CMTimeRange(start:CMTime(seconds:t*fraction,preferredTimescale:600),duration:.positiveInfinity)
        let output=AVAssetReaderTrackOutput(track:track,outputSettings:nil)
        guard reader.canAdd(output) else{return nil}
        reader.add(output)
        guard reader.startReading() else{return nil}
        defer{reader.cancelReading()}
        while let sample=output.copyNextSampleBuffer(){
            guard let block=sample.dataBuffer,block.dataLength>0,block.dataLength<64*1024*1024 else{continue}
            var data=Data(count:block.dataLength)
            let status=data.withUnsafeMutableBytes{CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:block.dataLength,destination:$0.baseAddress!)}
            guard status==noErr,let source=CGImageSourceCreateWithData(data as CFData,nil) else{return nil}
            return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary)
        }
        return nil
    }
}
func previewImage(_ u:URL,_ video:Bool,_ size:Int)->CGImage?{
    video ? frames(u,size,false).first:picture(u,size)
}
func sharpness(_ img:CGImage)->Double{
    let n=192
    var a=[UInt8](repeating:0,count:n*n)
    a.withUnsafeMutableBytes{buf in
        let ctx=CGContext(data:buf.baseAddress,width:n,height:n,bitsPerComponent:8,bytesPerRow:n,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)
        ctx?.draw(img,in:CGRect(x:0,y:0,width:n,height:n))
    }
    var edges=0,lit=0
    for i in n..<(a.count-n){
        let x=Int(a[i])
        edges+=abs(4*x-Int(a[i-1])-Int(a[i+1])-Int(a[i-n])-Int(a[i+n]))
        if x>15 && x<242 {lit+=1}
    }
    return min(1,Double(edges)/Double(n*n*22))+Double(lit)/Double(n*n)
}
// Compact RGB thumbnail for systems where Vision cannot create a feature print.
func visualFallback(_ img:CGImage)->Data{
    let side=16
    var bytes=[UInt8](repeating:0,count:side*side*4)
    bytes.withUnsafeMutableBytes{b in
        let ctx=CGContext(data:b.baseAddress,width:side,height:side,bitsPerComponent:8,bytesPerRow:side*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        ctx?.interpolationQuality = .high
        ctx?.draw(img,in:CGRect(x:0,y:0,width:side,height:side))
    }
    let v=bytes.enumerated().compactMap{i,b in i%4==3 ? nil:Float(b)/1150}
    return v.withUnsafeBytes{Data($0)}
}
final class Analyzer {
    lazy var detector=CIDetector(ofType:CIDetectorTypeFace,context:nil,options:[CIDetectorAccuracy:CIDetectorAccuracyHigh])
    func process(_ x:inout Media,_ url:URL,verifiedCopy:(String)->Media?)throws{
        let handle=try FileHandle(forReadingFrom:url)
        defer{try? handle.close()}
        var sha=SHA256()
        while true {
            try Task.checkCancellation()
            let more=try autoreleasepool{ () throws -> Bool in
                guard let data=try handle.read(upToCount:1024*1024),!data.isEmpty else{return false}
                sha.update(data:data)
                return true
            }
            if !more{break}
        }
        x.hash=Data(sha.finalize()).base64EncodedString()
        // Exact copies of the same type share immutable results. Never copy file identity.
        if let source=verifiedCopy(x.hash),!source.failed,source.video==x.video,
           source.name.lowercased().hasSuffix("."+url.pathExtension.lowercased()),x.matches(url){
            x.format=source.format;x.width=source.width;x.height=source.height
            x.quality=source.quality;x.event=source.event;x.vector=source.vector
            return
        }
        var images=[CGImage]()
        if let source=CGImageSourceCreateWithURL(url as CFURL,nil),let type=CGImageSourceGetType(source),let img=picture(source,1024){
            x.video=false;x.format=type as String
            let p=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any]
            x.width=p?[kCGImagePropertyPixelWidth as String] as? Int ?? img.width
            x.height=p?[kCGImagePropertyPixelHeight as String] as? Int ?? img.height
            images=[img]
        }else if x.video{
            images=frames(url,800,true)
            let a=AVURLAsset(url:url)
            if let tr=a.tracks(withMediaType:.video).first{
                let s=tr.naturalSize.applying(tr.preferredTransform)
                x.width=Int(abs(s.width));x.height=Int(abs(s.height))
            }
            try handle.seek(toOffset:0)
            let header=try handle.read(upToCount:12) ?? Data()
            let brand=String(decoding:header.dropFirst(8),as:UTF8.self)
            x.format=["isom","mp41","mp42","avc1","iso2","M4V "].contains(brand) ? "public.mpeg-4":"video"
        }
        guard !images.isEmpty else{throw Problem("Unreadable")}
        for img in images{
            try Task.checkCancellation()
            let people=VNDetectHumanRectanglesRequest(),faces=VNDetectFaceCaptureQualityRequest(),labels=VNClassifyImageRequest(),fp=VNGenerateImageFeaturePrintRequest()
            people.upperBodyOnly=true
            let handler=VNImageRequestHandler(cgImage:img)
            var requests:[VNRequest]=[people,faces,labels]
            if !x.video {fp.revision=VNGenerateImageFeaturePrintRequestRevision2;requests.append(fp)}
            do {try handler.perform(requests)}
            catch {
                // Retry independently so one unsupported model does not hide other results.
                for request in requests {
                    do{try VNImageRequestHandler(cgImage:img).perform([request])}
                    catch{if request !== fp{x.failed=true}}
                }
            }
            let cues=["wedding","festival","party","celebrat","concert","ceremony","birthday","parade","graduation","firework","performance","sport_event","anniversary","stage","audience","balloon","cake","crowd"]
            let occasion=labels.results?.contains{r in
                guard r.confidence>0.18 else{return false}
                let label=r.identifier.lowercased()
                return cues.contains{label.contains($0)}
            } ?? false
            let f=faces.results ?? []
            if occasion || !f.isEmpty || !(people.results ?? []).isEmpty {x.event=true}
            if x.video {continue}
            if let obs=fp.results?.first,obs.elementType == .float {x.vector=obs.data}else{x.vector=visualFallback(img)}
            let ci=CIImage(cgImage:img)
            let expressions=f.isEmpty ? [] : detector?.features(in:ci,options:[CIDetectorSmile:true,CIDetectorEyeBlink:true]) as? [CIFaceFeature] ?? []
            var score=0.0
            for face in f {
                let rect=VNImageRectForNormalizedRect(face.boundingBox,img.width,img.height)
                score+=Double(face.faceCaptureQuality ?? 0.5)*2
                if let e=expressions.first(where:{rect.contains(CGPoint(x:$0.bounds.midX,y:$0.bounds.midY))}){
                    if e.hasLeftEyePosition && e.hasRightEyePosition {score += e.leftEyeClosed || e.rightEyeClosed ? -2.5:1.3}
                    if e.hasSmile {score+=0.8}
                    else if e.hasMouthPosition {score+=0.2}
                }
            }
            x.quality=sharpness(img)+score/Double(max(1,f.count))+min(0.6,Double(x.width)*Double(x.height)/24000000)
        }
        guard x.matches(url) else{throw Problem("File changed.")}
    }
}
struct Meter {
    var stage="Finding media",p=0,v=0,photos=0,videos=0,failed=0,reused=0
    var total:Int {photos+videos}
    var done:Int {p+v+failed}
    var line:String{
        if stage=="Finding media"{return "\(photos) photos  ·  \(videos) videos found"}
        if total==0{return reused>0 ? "\(reused) cached":"No files to analyze"}
        return "\(p)/\(photos) photos  ·  \(v)/\(videos) videos"+(reused>0 ? "  ·  \(reused) cached":"")+(failed>0 ? "  ·  \(failed) failed":"")
    }
}
struct Cluster:Identifiable {
    var list:[Media],badge:String?=nil
    var picks=Set<String>()
    var signature:[String]{list.map{$0.key}}
    var id:String{list.first?.id ?? "-"}
}
struct Groups {
    var tabs=[SectionID:[Cluster]](),locked=Set<String>()
    init(){}
    init(_ l:Library,root:URL?=nil,previous:Groups?=nil)throws{
        let all=l.items.sorted{Media.older($1,$0)}
        func plain(_ a:[Media])->[Cluster]{a.isEmpty ? []:[Cluster(list:a)]}
        tabs[.all]=plain(all);tabs[.trash]=plain(l.trash.sorted{Media.older($1,$0)})
        var copies=Set<String>(),dup=[Cluster]()
        // Retain only indices for unique hashes and allocate lists only for actual matches.
        var first=[String:Int](),duplicates=[Int:[Media]]()
        for (index,x) in all.enumerated() where !x.hash.isEmpty{
            if let head=first[x.hash]{duplicates[head,default:[all[head]]].append(x)}
            else{first[x.hash]=index}
        }
        for xs in duplicates.values {
            let original=xs.last!
            locked.insert(original.id);copies.formUnion(xs.dropLast().map{$0.id})
            let shown=xs.filter{l.visible($0,.duplicates)}
            if shown.count>1 {dup.append(Cluster(list:shown,badge:original.id))}
        }
        tabs[.duplicates]=dup.sorted{$0.list[0].stamp.created>$1.list[0].stamp.created}
        let times=all.filter{$0.event}.map{$0.stamp.created}
        var i=0
        tabs[.irrelevant]=plain(all.filter{x in
            while i<times.count && times[i].timeIntervalSince(x.stamp.created)>900 {i+=1}
            return !x.failed && !x.event && l.visible(x,.irrelevant) && (i==times.count || abs(times[i].timeIntervalSince(x.stamp.created))>900)
        })
        // Keep the original greedy ordering, including first-match tie breaking.
        // Unmatched representatives need only their vector and index, not a Media array.
        var representatives=[(index:Int,vector:Data)]()
        var matches=[Int:[Media]]()
        for (i,x) in all.enumerated() where !x.video && !copies.contains(x.id) && !x.vector.isEmpty {
            try Task.checkCancellation()
            var best:Float=0.34,index:Int?
            x.vector.withUnsafeBytes{(a:UnsafeRawBufferPointer) in
                let query=a.bindMemory(to:Float.self).baseAddress!
                let count=vDSP_Length(a.count/4)
                for ref in representatives where ref.vector.count==a.count {
                    var d:Float=0
                    ref.vector.withUnsafeBytes{(b:UnsafeRawBufferPointer) in
                        let candidate=b.bindMemory(to:Float.self).baseAddress!
                        // Squared distances are nonnegative. Reject only definite misses,
                        // and always compute the original full distance for contenders.
                        if count>=256 {
                            vDSP_distancesq(query,1,candidate,1,&d,count/3)
                            if d>best+0.001{return}
                        }
                        vDSP_distancesq(query,1,candidate,1,&d,count)
                        if d<best {best=d;index=ref.index}
                    }
                }
            }
            if let index {matches[index,default:[all[index]]].append(x)}
            else{representatives.append((i,x.vector))}
        }
        let prior=Dictionary(uniqueKeysWithValues:(previous?.tabs[.review] ?? []).map{($0.signature,$0)})
        tabs[.review]=try matches.keys.sorted().compactMap{index in
            guard let g=matches[index] else{return nil}
            let shown=g.filter{l.visible($0,.review)}
            guard !shown.isEmpty else{return nil}
            if let cached=prior[shown.map({$0.key})]{return Cluster(list:shown,badge:cached.badge,picks:cached.picks)}
            let winners=try PeopleRanker.choices(shown,root)
            return Cluster(list:shown,badge:winners.first,picks:Set(winners))
        }
    }
}
func scan(_ root:URL,_ old:Library,_ fresh:Bool,resuming:[String:Media]=[:],journal:FileHandle?=nil,_ tick:(Meter)->Void)throws->Library{
    try checkRoot(root)
    var l=old,m=Meter(),jobs=[Media](),seen=Set<String>()
    var cache=[String:Int]()
    if !fresh{
        cache.reserveCapacity(old.items.count)
        for i in old.items.indices{cache[old.items[i].id]=i}
    }
    l.items=[]
    let rootPrefixLength=root.path.count+1
    var failure:Error?
    guard let it=fm.enumerator(at:root,includingPropertiesForKeys:[.isSymbolicLinkKey,.isRegularFileKey],options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,e in failure=e;return false}) else{throw Problem("Cannot read folder.")}
    let photos=Set("jpg jpeg jpe heif heic png gif tif tiff webp bmp avif dng raw arw cr2 cr3 nef raf orf rw2".split(separator:" ").map(String.init))
    let videos=Set("mp4 mov m4v avi mkv mpg mpeg webm mts m2ts 3gp".split(separator:" ").map(String.init))
    tick(m)
    for case let u as URL in it {
        try Task.checkCancellation()
        let ext=u.pathExtension.lowercased()
        guard videos.contains(ext) || photos.contains(ext) else{continue}
        let info=try u.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true else{continue}
        let s=try Stamp(u)
        guard seen.insert(s.id).inserted else{continue}
        let rel=String(u.path.dropFirst(rootPrefixLength)),video=videos.contains(ext)
        if video {m.videos+=1}else{m.photos+=1}
        if var prev=resuming[s.id] ?? cache[s.id].map({old.items[$0]}),!prev.failed,prev.stamp==s{
            prev.path=rel;l.items.append(prev);m.reused+=1
        }else{jobs.append(Media(stamp:s,path:rel,video:video))}
        if seen.count==1 || seen.count%50==0{tick(m)}
    }
    if let failure {throw failure}
    tick(m)
    m.stage="Analyzing";m.videos=jobs.lazy.filter{$0.video}.count;m.photos=jobs.count-m.videos;tick(m)
    let analyzer=Analyzer()
    var representatives=[String:Int]()
    var verified=Set<Int>()
    for i in l.items.indices where !l.items[i].hash.isEmpty {
        let hash=l.items[i].hash
        if representatives[hash]==nil{representatives[hash]=i}
    }
    l.items.reserveCapacity(seen.count)
    for var x in jobs{
        try Task.checkCancellation()
        let video=x.video
        do{
            let url=x.url(root)
            try autoreleasepool{
                try analyzer.process(&x,url){hash in
                    guard let first=representatives[hash] else{return nil}
                    let source=l.items[first],reference=source.url(root)
                    guard source.matches(reference),fm.contentsEqual(atPath:reference.path,andPath:url.path) else{return nil}
                    verified.insert(l.items.count)
                    return source
                }
            }
            if x.failed{m.failed+=1}else if video{m.v+=1}else{m.p+=1}
        }catch{try Task.checkCancellation();x.failed=true;m.failed+=1}
        if !x.hash.isEmpty && representatives[x.hash]==nil{representatives[x.hash]=l.items.count}
        if let journal,!x.failed{try ScanJournal.append(x,journal)}
        l.items.append(x);tick(m)
    }
    m.stage=m.total==0 ? (m.reused>0 ? "Grouping cached results":"No media found"):"Grouping and ranking";tick(m)
    for i in l.items.indices where !verified.contains(i) {
        try Task.checkCancellation()
        let x=l.items[i]
        guard let ref=representatives[x.hash],ref != i else{continue}
        if !fm.contentsEqual(atPath:l.items[ref].url(root).path,andPath:x.url(root).path){l.items[i].hash=""}
    }
    l.trash.removeAll{seen.contains($0.id)}
    return l
}

// Only the winning file IDs survive ranking. Descriptors never leave this group.
struct PeopleRanker {
    typealias Faces=[VNFeaturePrintObservation]
    static func describe(_ x:Media,_ root:URL)->Faces?{
        guard x.event,!x.failed,let image=picture(x.url(root),1600) else{return nil}
        let request=VNDetectFaceRectanglesRequest()
        do{
            try VNImageRequestHandler(cgImage:image).perform([request])
            guard let faces=request.results,!faces.isEmpty else{return nil}
            var prints=Faces()
            for face in faces {
                var rect=VNImageRectForNormalizedRect(face.boundingBox,image.width,image.height)
                guard face.confidence>=0.7,min(rect.width,rect.height)>=40 else{return nil}
                rect.origin.y=CGFloat(image.height)-rect.maxY
                guard let crop=image.cropping(to:rect.insetBy(dx:-rect.width*0.08,dy:-rect.height*0.08)) else{return nil}
                let feature=VNGenerateImageFeaturePrintRequest()
                feature.revision=VNGenerateImageFeaturePrintRequestRevision2
                try VNImageRequestHandler(cgImage:crop).perform([feature])
                guard let print=feature.results?.first else{return nil}
                prints.append(print)
            }
            return prints
        }catch{return nil}
    }
    // Require clear evidence of a new face. Ambiguous matches favor the higher quality shot.
    static func distinct(_ distances:[[Float]])->Bool{
        guard let width=distances.first?.count,width>0 else{return false}
        if distances.count != width{return true}
        return distances.contains{$0.allSatisfy{$0>0.87}} ||
            (0..<width).contains{j in distances.allSatisfy{$0[j]>0.87}}
    }
    static func different(_ a:Faces,_ b:Faces)->Bool{
        if a.count != b.count{return true}
        return distinct(a.map{f in b.map{other in
            var d:Float=0
            do{try f.computeDistance(&d,to:other);return d}catch{return 0}
        }})
    }
    static func choices(_ items:[Media],_ root:URL?)throws->[String]{
        let ranked=items.sorted{$0.quality == $1.quality ? Media.older($1,$0):$0.quality>$1.quality}
        guard let best=ranked.first else{return []}
        var ids=[best.id]
        guard ranked.count>1,let root,let first=describe(best,root) else{return ids}
        var sets=[first]
        for x in ranked.dropFirst(){
            try Task.checkCancellation()
            guard let faces=autoreleasepool(invoking:{describe(x,root)}) else{continue}
            if sets.allSatisfy({different(faces,$0)}){sets.append(faces);ids.append(x.id)}
        }
        return ids
    }
}
