#if TESTING
import Foundation
// Three frames of JPEG video in a self-contained QuickTime container.
func testMovie(_ jpeg:Data)->Data{
    func num(_ x:Int)->Data{withUnsafeBytes(of:UInt32(x).bigEndian){Data($0)}}
    func text(_ s:String)->Data{Data(s.utf8)}
    func zero(_ n:Int)->Data{Data(repeating:0,count:n)}
    func box(_ name:String,_ data:Data)->Data{num(data.count+8)+text(name)+data}
    let matrix=num(65536)+zero(12)+num(65536)+zero(12)+num(1<<30)
    let ftyp=box("ftyp",text("qt  ")+zero(4)+text("qt  "))
    let mdat=box("mdat",jpeg+jpeg+jpeg)
    let mvhd=box("mvhd",zero(12)+num(3)+num(3)+num(65536)+num(1<<24)+zero(8)+matrix+zero(24)+num(2))
    let tkhd=box("tkhd",num(7)+zero(8)+num(1)+zero(4)+num(3)+zero(16)+matrix+num(400<<16)+num(300<<16))
    let mdhd=box("mdhd",zero(12)+num(3)+num(3)+zero(4))
    let hdlr=box("hdlr",zero(4)+text("mhlrvide")+zero(13))
    let vmhd=box("vmhd",num(1)+zero(8))
    let dinf=box("dinf",box("dref",num(0)+num(1)+box("url ",num(1))))
    var entry=zero(4)+num(1)+zero(16)+num(400<<16|300)
    entry+=num(72<<16)+num(72<<16)+zero(4)+Data([0,1])+zero(32)+num(0x18ffff)
    var st=box("stsd",num(0)+num(1)+box("jpeg",entry))
    st+=box("stts",num(0)+num(1)+num(3)+num(1))
    st+=box("stsc",num(0)+num(1)+num(1)+num(3)+num(1))
    st+=box("stsz",num(0)+num(jpeg.count)+num(3))
    st+=box("stco",num(0)+num(1)+num(ftyp.count+8))
    let mdia=box("mdia",mdhd+hdlr+box("minf",vmhd+dinf+box("stbl",st)))
    return ftyp+mdat+box("moov",mvhd+box("trak",tkhd+mdia))
}
#endif
