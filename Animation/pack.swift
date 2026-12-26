import Foundation
import CoreGraphics
import ImageIO

// 90 RGBA renders -> a single 10 by 9 sheet and an exact final still.
// The inset around every render stays transparent, including the hinge turn.
precondition(CommandLine.arguments.count == 3, "pack <frames> <Artwork>")
let src = URL(fileURLWithPath:CommandLine.arguments[1])
let dst = URL(fileURLWithPath:CommandLine.arguments[2])
let tile = 300, cols = 10, rows = 9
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
for frame in 0..<(rows*cols) {
    autoreleasepool {
        let path=src.appendingPathComponent(String(format:"%03d.png",frame))
        let file=CGImageSourceCreateWithURL(path as CFURL,nil)!
        let image=CGImageSourceCreateImageAtIndex(file,0,nil)!
        precondition(image.width==image.height && image.width>=tile)
        let x=frame%cols,y=rows-1-frame/cols
        sheet.draw(image,in:CGRect(x:x*tile,y:y*tile,width:tile,height:tile))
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
write("CaseMotion.png",atlas)
write("OpenCase.png",atlas.cropping(to:CGRect(x:tile*(cols-1),y:tile*(rows-1),width:tile,height:tile))!)
print("All 90 frames are populated, in bounds and packed into a 3000 × 2700 sheet.")
