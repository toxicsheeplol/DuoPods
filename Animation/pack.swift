import Foundation
import CoreGraphics
import ImageIO

// A 2:1 frame keeps the case at its original scale, with a square on each
// side of the centre line. The apps can sample two different instants from
// the same sheet without moving either the case or the battery readings.
enum Clip:String {
    case opening="CaseMotion", closing="CaseClose", lift="CaseLift", apart="CaseApart"
    var wide:Bool {self == .lift || self == .apart}
    var columns:Int {self == .opening ? 10 : 6}
    var count:Int {self == .opening ? 90 : self == .lift ? 48 : 36}
}
let flags:[String:Clip] = ["--closing":.closing,"--lift":.lift,"--apart":.apart]
let args = CommandLine.arguments
precondition(args.count == 3 || (args.count == 4 && flags[args[3]] != nil),
             "pack <frames> <Artwork> [--closing | --lift | --apart]")
let clip:Clip = args.count == 4 ? flags[args[3]]! : .opening
let src=URL(fileURLWithPath:args[1]), dst=URL(fileURLWithPath:args[2])
let tile=300, width=clip.wide ? 600 : 300, cols=clip.columns, rows=clip.count/cols
let space=CGColorSpace(name:CGColorSpace.sRGB)!
func context(_ w:Int,_ h:Int)->CGContext {
    let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                    space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.clear(CGRect(x:0,y:0,width:w,height:h))
    return c
}
let sheet=context(width*cols,tile*rows)
func load(_ path:URL)->CGImage {
    let file=CGImageSourceCreateWithURL(path as CFURL,nil)!
    return CGImageSourceCreateImageAtIndex(file,0,nil)!
}
func write(_ file:String,_ image:CGImage) {
    let path=dst.appendingPathComponent(file)
    let out=CGImageDestinationCreateWithURL(path as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(out,image,nil)
    precondition(CGImageDestinationFinalize(out))
}
func art(_ file:String)->CGImage {load(dst.appendingPathComponent(file+".png"))}
let reference = clip == .closing ? art("CaseMotion") : nil
for frame in 0..<clip.count {
    autoreleasepool {
        let path=src.appendingPathComponent(String(format:"%03d.png",frame))
        var image=load(path)
        precondition(image.width*tile==image.height*width && image.height>=tile)
        let x=frame%cols*width, y=(rows-1-frame/cols)*tile
        var rect=CGRect(x:x,y:y,width:width,height:tile)
        // Reuse the exact contact frames to prevent a flash at either splice.
        if let reference, frame == 0 || frame == clip.count-1 {
            let n=frame == 0 ? 89 : 0
            image=reference.cropping(to:CGRect(x:tile*(n%10),y:tile*(n/10),width:tile,height:tile))!
        } else if clip == .lift && frame == 0 {
            image=art("OpenCase")
            rect=CGRect(x:x+150,y:y,width:tile,height:tile)
        } else if clip == .apart && frame == 0 {
            image=art("CaseRest").cropping(to:CGRect(x:0,y:600,width:600,height:300))!
        }
        sheet.draw(image,in:rect)
    }
}
let raw=sheet.data!.assumingMemoryBound(to:UInt8.self)
for frame in 0..<clip.count {
    let base=(frame/cols)*tile*sheet.bytesPerRow+(frame%cols)*width*4
    var opaque=0
    for y in 0..<tile {
        for x in 0..<width {
            let a=raw[base+y*sheet.bytesPerRow+x*4+3]
            if a>30 {
                precondition(x>1 && y>1 && x<width-2 && y<tile-2,"Artwork clipped in frame \(frame)")
                opaque+=1
            }
        }
    }
    precondition(opaque>tile*tile/3,"Blank frame \(frame)")
}
let atlas=sheet.makeImage()!
write(clip.rawValue+".png",atlas)
if clip == .opening {
    write("OpenCase.png",atlas.cropping(to:CGRect(x:tile*(cols-1),y:tile*(rows-1),width:tile,height:tile))!)
} else if clip == .lift {
    // Resting poses, indexed by which buds are out (1 left, 2 right, 3 both).
    // Only this small image is required in reduced motion or after playback.
    let rest=context(600,900)
    for mask in 1...3 {
        for side in 0...1 {
            let n = mask & (1<<side) == 0 ? 0 : clip.count-1
            let half=atlas.cropping(to:CGRect(x:n%cols*600+side*300,y:n/cols*300,width:300,height:300))!
            rest.draw(half,in:CGRect(x:side*300,y:(3-mask)*300,width:300,height:300))
        }
    }
    write("CaseRest.png",rest.makeImage()!)
}
print(clip.count,"frames in bounds,",atlas.width,"×",atlas.height,"pixels")
