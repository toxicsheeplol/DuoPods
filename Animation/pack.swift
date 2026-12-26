import Foundation
import CoreGraphics
import ImageIO

// The two clips have separate sheets so idle cards keep only the still.
// The inset around every render stays transparent, including the hinge turn.
let closing = CommandLine.arguments.last == "--closing"
precondition(CommandLine.arguments.count == (closing ? 4 : 3), "pack <frames> <Artwork> [--closing]")
let src = URL(fileURLWithPath:CommandLine.arguments[1])
let dst = URL(fileURLWithPath:CommandLine.arguments[2])
let tile = 300, cols = closing ? 6 : 10, rows = closing ? 6 : 9
let space = CGColorSpace(name:CGColorSpace.sRGB)!
let sheet = CGContext(data:nil,width:tile*cols,height:tile*rows,bitsPerComponent:8,bytesPerRow:0,
                      space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
sheet.interpolationQuality = .high
func write(_ file:String,_ image:CGImage) {
    let path=dst.appendingPathComponent(file)
    let out = CGImageDestinationCreateWithURL(path as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(out,image,nil)
    precondition(CGImageDestinationFinalize(out))
}
// Match the contact frames pixel for pixel even if the two shots were
// rendered on different hardware. Both are the same poses in the model.
let reference: CGImage? = {
    guard closing else {return nil}
    let path=dst.appendingPathComponent("CaseMotion.png")
    let file=CGImageSourceCreateWithURL(path as CFURL,nil)!
    return CGImageSourceCreateImageAtIndex(file,0,nil)!
}()
for frame in 0..<(rows*cols) {
    autoreleasepool {
        let path=src.appendingPathComponent(String(format:"%03d.png",frame))
        let file=CGImageSourceCreateWithURL(path as CFURL,nil)!
        let image=CGImageSourceCreateImageAtIndex(file,0,nil)!
        precondition(image.width==image.height && image.width>=tile)
        let x=frame%cols,y=rows-1-frame/cols
        var cell = image
        if let reference, frame == 0 || frame == rows*cols-1 {
            let n=frame == 0 ? 89 : 0
            cell=reference.cropping(to:CGRect(x:tile*(n%10),y:tile*(n/10),width:tile,height:tile))!
        }
        sheet.draw(cell,in:CGRect(x:x*tile,y:y*tile,width:tile,height:tile))
    }
}
let raw=sheet.data!.assumingMemoryBound(to:UInt8.self)
for frame in 0..<(rows*cols) {
    let base=(frame/cols)*tile*sheet.bytesPerRow+(frame%cols)*tile*4
    var opaque=0
    for y in 0..<tile {
        for x in 0..<tile {
            let a=raw[base+y*sheet.bytesPerRow+x*4+3]
            if a>30 {
                precondition(x>1 && y>1 && x<tile-2 && y<tile-2,"Artwork clipped in frame \(frame)")
                opaque+=1
            }
        }
    }
    precondition(opaque>tile*tile/3,"Blank frame \(frame)")
}
let atlas=sheet.makeImage()!
write(closing ? "CaseClose.png" : "CaseMotion.png",atlas)
if !closing {
    write("OpenCase.png",atlas.cropping(to:CGRect(x:tile*(cols-1),y:tile*(rows-1),width:tile,height:tile))!)
}
print(rows*cols,"frames in bounds,",atlas.width,"×",atlas.height,"pixels")
