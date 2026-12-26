import Foundation
import CoreGraphics
import ImageIO

// Build the platform icons around the transparent product artwork.
// Coordinates are in points with the origin at top left.
private let rgb = CGColorSpaceCreateDeviceRGB()
typealias P = CGPoint
typealias R = CGRect
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red:CGFloat(hex >> 16 & 255)/255, green:CGFloat(hex >> 8 & 255)/255,
            blue:CGFloat(hex & 255)/255, alpha:alpha)
}
func rect(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat) -> CGPath {
    CGPath(roundedRect:R(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
}
func oval(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat) -> CGPath {
    CGPath(ellipseIn:R(x:x,y:y,width:w,height:h),transform:nil)
}
func png(_ width:Int,_ height:Int,_ designWidth:CGFloat,_ paint: (CGContext)->Void) -> Data {
    let c = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x:0,y:CGFloat(height))
    let scale = CGFloat(width)/designWidth
    c.scaleBy(x:scale,y:-scale)
    paint(c)
    let buffer=NSMutableData()
    let file=CGImageDestinationCreateWithData(buffer,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(file,c.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(file))
    return buffer as Data
}
extension CGContext {
    func grouped(_ f:()->Void) { saveGState(); f(); restoreGState() }
    func solid(_ shape: CGPath,_ fill:CGColor) {
        addPath(shape); setFillColor(fill); fillPath()
    }
    func line(_ shape:CGPath,_ ink:CGColor,_ width:CGFloat) {
        addPath(shape);setStrokeColor(ink);setLineWidth(width);strokePath()
    }
    func gradient(_ shape: CGPath,_ colors:[CGColor],_ at:[CGFloat], _ from:P,_ to:P, radius:CGFloat = 0) {
        grouped {
            addPath(shape);clip()
            let stops = CGGradient(colorsSpace:rgb,colors:colors as CFArray,locations:at)!
            let end:CGGradientDrawingOptions = [.drawsBeforeStartLocation,.drawsAfterEndLocation]
            if radius>0 {
                drawRadialGradient(stops,startCenter:from,startRadius:0,endCenter:to,endRadius:radius,options:end)
            } else { drawLinearGradient(stops,start:from,end:to,options:end) }
        }
    }
    func shine(_ path:CGPath,_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ col:Int,_ alpha:CGFloat) {
        let p=P(x:x,y:y)
        gradient(path,[color(col,alpha),color(col,0)],[0,1],p,p,radius:r)
    }
}
let pictureURL=URL(fileURLWithPath:CommandLine.arguments[1])
let picture=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(pictureURL as CFURL,nil)!,0,nil)!
func product(_ c: CGContext, center: CGPoint,width: CGFloat) {
    let height=width * CGFloat(picture.height)/CGFloat(picture.width)
    c.grouped {
        c.interpolationQuality = .high
        c.translateBy(x:center.x-width/2,y:center.y+height/2)
        c.scaleBy(x:1,y:-1)
        c.draw(picture,in:CGRect(x:0,y:0,width:width,height:height))
    }
}
func icon(_ size: Int, windows: Bool) -> Data {
    png(size,size,1024) { c in
        if windows {c.translateBy(x:-90,y:-90);c.scaleBy(x:1.176,y:1.176)}
        let shape=rect(94,94,836,836,195)
        c.grouped {
            c.setShadow(offset:CGSize(width:0,height:-CGFloat(size)*0.012),blur:CGFloat(size)*0.025,color:color(0x163252,0.27))
            c.solid(shape,color(0x007aff))
        }
        c.gradient(shape,[color(0x72e2ff),color(0x168eff),color(0x0065ef),color(0x264ad9)],
                   [0,0.42,0.73,1],P(x:330,y:92),P(x:636,y:951))
        c.shine(shape,710,275,565,0x78edff,0.48)
        c.shine(shape,340,865,460,0x00b8ff,0.44)
        c.line(rect(100,100,824,824,190),color(0xffffff,0.5),9)
        c.line(rect(111,111,802,802,180),color(0xffffff,0.13),9)
        c.grouped {
            c.setShadow(offset:CGSize(width:0,height:-CGFloat(size)*0.018),blur:CGFloat(size)*0.021,color:color(0x00236b,0.38))
            c.beginTransparencyLayer(auxiliaryInfo:nil)
            product(c,center:P(x:512,y:463),width:838)
            c.endTransparencyLayer()
        }
        for (i,h) in [46,95,147,94,46].enumerated() {
            c.solid(rect(502+CGFloat(i-2)*40,745-CGFloat(h)/2,20,CGFloat(h),10),color(0xffffff,0.97))
        }
    }
}
func save(_ data: Data, _ filename: String) {
    try! data.write(to: URL(fileURLWithPath: filename))
}
try! FileManager.default.createDirectory(atPath: "DuoPods.iconset", withIntermediateDirectories: true)
for i in [16,32,128,256,512] {
    save(icon(i,windows:false),"DuoPods.iconset/icon_\(i)x\(i).png")
    save(icon(i*2,windows:false),"DuoPods.iconset/icon_\(i)x\(i)@2x.png")
}
let sizes = [16,20,24,32,40,48,64,128,256]
var header = Data([0,0,1,0,UInt8(sizes.count),0]), images = Data()
for size in sizes {
    let original = icon(size,windows:true)
    let s = UInt8(size%256)
    header += Data([s,s,0,0,1,0,32,0])
    for n in [original.count,6+sizes.count*16+images.count] {
        withUnsafeBytes(of: UInt32(n).littleEndian) { header.append(contentsOf:$0) }
    }
    images += original
}
save(header+images, "DuoPods.ico")
func big(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
var chunks = Data()
for (type,size) in [("icp4",16),("icp5",32),("icp6",64),("ic07",128),("ic08",256),("ic09",512),("ic10",1024),("ic11",32),("ic12",64),("ic13",256),("ic14",512)] {
    let png = icon(size,windows:false)
    chunks += Data(type.utf8) + big(8+png.count) + png
}
save(Data("icns".utf8)+big(8+chunks.count)+chunks,"DuoPods.icns")
save(png(768,512,768) { product($0,center:P(x:384,y:256),width:768) },"Earbuds.png")
