import AppKit

let dir=URL(fileURLWithPath:CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for scale in [1,2]{
        let size=n*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)!
        let c=NSGraphicsContext.current!.cgContext
        c.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
        let bg=NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:187,yRadius:187)
        let dark=NSColor(calibratedWhite:0.085,alpha:1)
        NSGradient(starting:NSColor(calibratedWhite:0.28,alpha:1),ending:dark)!.draw(in:bg,angle:-75)
        func ring(_ r:CGFloat,_ color:NSColor) {
            let p=NSBezierPath(ovalIn:NSRect(x:512-r,y:512-r,width:2*r,height:2*r))
            color.setFill();p.fill()
        }
        let palette:[NSColor]=[.white,.systemTeal,.white,.systemPink,.purple,.white,.systemBlue,.white,.systemYellow,.white,.systemMint,.gray,.white]
        c.saveGState()
        c.addEllipse(in:CGRect(x:176,y:176,width:672,height:672));c.clip()
        let grad=NSGradient(colors:palette.map{$0.blended(withFraction:0.43,of:.white)!})!
        c.setShouldAntialias(false)
        for i in 0..<1440 {
            let a=CGFloat(i)*CGFloat.pi/720
            grad.interpolatedColor(atLocation:CGFloat(i)/1440).setFill()
            c.move(to:CGPoint(x:512,y:512))
            for t in [a,a+0.009]{ c.addLine(to:CGPoint(x:512+340*cos(t),y:512+340*sin(t))) }
            c.fillPath()
        }
        c.restoreGState()
        for r in stride(from:175,to:330,by:9){
            let p=NSBezierPath(ovalIn:NSRect(x:512-r,y:512-r,width:2*r,height:2*r))
            NSColor.black.withAlphaComponent(0.16).setStroke();p.lineWidth=1.5;p.stroke()
        }
        ring(158,dark)
        let gold=NSColor(calibratedRed:1,green:0.72,blue:0.34,alpha:1)
        ring(137,gold)
        let tri=NSBezierPath();tri.move(to:NSPoint(x:477,y:447));tri.line(to:NSPoint(x:477,y:577));tri.line(to:NSPoint(x:581,y:512));tri.close()
        dark.set();tri.lineWidth=22;tri.lineJoinStyle = .round;tri.fill();tri.stroke()
        NSGraphicsContext.current=nil
        try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(n)x\(n)"+(scale==2 ? "@2x":"")+".png"))
    }
}
