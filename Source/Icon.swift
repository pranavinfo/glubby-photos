import AppKit
let dir=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
for s in [16,32,128,256,512]{
    for scale in [1,2]{
        let n=s*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
        let c=NSGraphicsContext.current!.cgContext
        c.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        func color(_ hex:Int)->NSColor{NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:1)}
        let bg=NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:190,yRadius:190)
        NSGradient(starting:color(0x292744),ending:color(0x131424))!.draw(in:bg,angle:-90)
        c.translateBy(x:512,y:512)
        for hue in [0x9280ff,0x51ccdc,0xffc568,0xff7883]{
            color(hue).setFill()
            NSBezierPath(roundedRect:NSRect(x:-76,y:92,width:338,height:172),xRadius:86,yRadius:86).fill()
            c.rotate(by:.pi/2)
        }
        NSColor.white.setFill();NSBezierPath(ovalIn:NSRect(x:-62,y:-62,width:124,height:124)).fill()
        let name="icon_\(s)x\(s)"+(scale==2 ? "@2x":"")+".png"
        try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
    }
}
