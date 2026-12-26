import AppKit
import SwiftUI
import ImageIO

enum CaseClip: String {
    case opening = "CaseMotion"
    case closing = "CaseClose"
    case lift = "CaseLift"
    case apart = "CaseApart"
    var columns:Int { self == .opening ? 10 : 6 }
    var count:Int {self == .opening ? 90 : self == .lift ? 48 : 36}
    var width:Int {self == .lift || self == .apart ? 600 : 300}
}

struct CasePose: Equatable {
    let clip: CaseClip
    let index: Int
    // When the hinge moves, each pod is either seated or outside. During
    // extraction the two sides can occupy any two phases of the same shot.
    let left:Int
    let right:Int
    static let out=CaseClip.lift.count-1
    init(_ clip:CaseClip, _ index:Int, outside:BudsOut = []) {
        self.clip=clip
        self.index=max(0,min(clip.count-1,index))
        left=outside.contains(.left) ? Self.out : 0
        right=outside.contains(.right) ? Self.out : 0
    }
    init(left:Int,right:Int) {
        clip = .lift
        index=0
        self.left=max(0,min(left,Self.out))
        self.right=max(0,min(right,Self.out))
    }
    static func rest(_ outside:BudsOut) -> CasePose {CasePose(.lift,0,outside:outside)}
    var unseated:BudsOut { BudsOut(rawValue:(left > 0 ? 1 : 0) | (right > 0 ? 2 : 0)) }
    var held:BudsOut {
        var mask:BudsOut=[]
        if left == Self.out {mask.insert(.left)}
        if right == Self.out {mask.insert(.right)}
        return mask
    }
    func source(rightSide:Bool)->(CaseClip,Int) {
        let n=rightSide ? right : left
        if clip == .lift {return (.lift,n)}
        return (n==Self.out ? .apart : clip,index)
    }

    private static func transfer(from start:CasePose,to outside:BudsOut,fast:Bool=false)->[CasePose] {
        let goal=rest(outside)
        var path:[CasePose]=[]
        // Finish a running lid movement before crossing the rim.
        if start.clip == .opening {
            for i in stride(from:start.index,to:89,by:3) {path.append(CasePose(.opening,i))}
        } else if start.clip == .closing {
            for i in stride(from:start.index,to:0,by:-2) {path.append(CasePose(.closing,i,outside:start.held))}
        }
        let together=start.left==start.right && goal.left==goal.right &&
            (start.left==0 || start.left==out) && start.left != goal.left
        let lag=together && !fast ? 3 : 0
        let step=fast ? 2 : 1
        func progress(_ a:Int,_ b:Int,_ tick:Int)->Int {
            let d=max(0,tick)*step
            return a<b ? min(b,a+d) : max(b,a-d)
        }
        for tick in 0...out+lag {
            let p=CasePose(left:progress(start.left,goal.left,tick-(goal.left==0 ? lag : 0)),
                           right:progress(start.right,goal.right,tick-(goal.right==out ? lag : 0)))
            path.append(p)
            if p==goal {break}
        }
        return path
    }

    static func route(to target:CaseClip, from previous:CasePose?, outside:BudsOut = []) -> [CasePose] {
        if target == .lift {return transfer(from:previous ?? rest([]),to:outside)}
        if target == .closing {
            let start=previous ?? CasePose(.closing,0,outside:outside)
            if start.clip == .lift || start.held != outside {
                let approach=start == rest(outside) ? [] : transfer(from:start,to:outside,fast:true)
                return approach + (0..<36).map {CasePose(.closing,$0,outside:outside)}
            }
            if !outside.isEmpty {
                return (start.index..<36).map {CasePose(.closing,$0,outside:outside)}
            }
            return hinge(to:target,from:start)
        }
        let start=previous ?? (outside.isEmpty ? CasePose(.opening,0) : CasePose(.closing,35,outside:outside))
        if start.clip == .lift || start.held != outside {return transfer(from:start,to:outside)}
        if !outside.isEmpty {
            return (0...start.index).reversed().map {CasePose(.closing,$0,outside:outside)}
        }
        return hinge(to:target,from:start)
    }

    // Round to the nearest source pose when skipping frames. Never
    // interpolate images of the lid or change its pivot.
    private static func hinge(to target:CaseClip, from start:CasePose) -> [CasePose] {
        if start.clip==target {
            return (start.index..<target.count).map { CasePose(target,$0) }
        }
        let n=start.index
        if target == .opening {
            // Reversing an interrupted close keeps its current hinge angle.
            if n==CaseClip.closing.count-1 { return route(to:.opening,from:nil) }
            return (0...n).reversed().map {CasePose(.closing,$0)}
        }
        if n<=50 {
            // While opening or lifting, return the pods to their wells
            // along the path already taken. Never lift them a second time.
            let steps=min(n,CaseClip.closing.count-1)
            guard steps>0 else {return [start]}
            return (0...steps).map { i in
                CasePose(.opening,n-(i*n+steps/2)/steps)
            }
        }
        // Pods already descending: finish seating them, then close the lid.
        let remaining=CaseClip.opening.count-1-n
        let steps=(remaining+1)/2
        var route:[CasePose]=[]
        for i in 0..<steps {
            route.append(CasePose(.opening,n+(i*remaining+steps/2)/steps))
        }
        route += (0..<CaseClip.closing.count).map {CasePose(.closing,$0)}
        return route
    }
}

// Both panels can share a sheet. The cache doesn't keep the textures alive
// once a card settles or goes away. All access happens on the UI thread.
final class CaseSheet {
    static let side=300
    private final class Slot { weak var sheet:CaseSheet? }
    private static var slots:[CaseClip:Slot]=[:]
    static let still:CGImage? = {
        guard let url=Bundle.main.url(forResource:"CaseRest",withExtension:"png"),
              let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,nil),
              image.width==600 && image.height==900 else {return nil}
        return image
    }()
    static func rest(_ outside:BudsOut)->CGImage? {
        guard (1...3).contains(outside.rawValue) else {return nil}
        return still?.cropping(to:CGRect(x:0,y:(outside.rawValue-1)*300,width:600,height:300))
    }
    let clip:CaseClip
    private let image:CGImage

    private init?(_ clip:CaseClip,bundle:Bundle) {
        guard let path=bundle.url(forResource:clip.rawValue,withExtension:"png"),
              let source=CGImageSourceCreateWithURL(path as CFURL,nil),
              let png=CGImageSourceCreateImageAtIndex(source,0,
                  [kCGImageSourceShouldCache:false] as CFDictionary),
              png.width == clip.width * clip.columns,
              png.height == Self.side * (clip.count/clip.columns),
              let pixels=CGContext(data:nil,width:png.width,height:png.height,bitsPerComponent:8,bytesPerRow:0,
                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        // ImageIO may leave the entire PNG decode to the first crop drawn.
        // Copy it once before the playback clock starts. Both cards can then
        // sample the same bitmap without a first-frame stall.
        pixels.setBlendMode(.copy)
        pixels.draw(png,in:CGRect(x:0,y:0,width:png.width,height:png.height))
        guard let image=pixels.makeImage() else {return nil}
        self.clip=clip
        self.image=image
    }
    static func shared(_ clip:CaseClip = .opening) -> CaseSheet? {
        if let current=slots[clip]?.sheet {return current}
        let result=CaseSheet(clip,bundle:.main)
        let slot=Slot()
        slot.sheet=result
        slots[clip]=slot
        return result
    }
    func frame(_ index:Int) -> CGImage {
        let n=CasePose(clip,index).index
        let x=clip.width * (n % clip.columns), y=Self.side * (n / clip.columns)
        return image.cropping(to:CGRect(x:x,y:y,width:clip.width,height:Self.side))!
    }
}

// One finite schedule for the current gesture. Battery updates keep it intact.
final class CaseMotion {
    static let rate = 60.0
    static let fadeDuration = 0.26
    private let sheets:[CaseClip:CaseSheet]
    let target:CaseClip
    let frames:[CasePose]
    // Panel allocation and the first layout can take more than one frame.
    // Start the timeline when the view asks for it, after loading the artwork.
    private(set) lazy var start = Date()
    private(set) lazy var dates:[Date] = frames.indices.map {start.addingTimeInterval(Double($0)/Self.rate)}
    private(set) lazy var playbackDates = dates+[start.addingTimeInterval(duration)]
    // The meters only need another redraw when a stem reaches its slot.
    // With staggered or interrupted returns, each side has its own contact.
    private(set) lazy var contacts:[Date] = frames.indices.dropFirst().compactMap { i in
        let landed=frames[i-1].unseated.subtracting(frames[i].unseated)
        return landed.isEmpty ? nil : dates[i]
    }
    var duration:TimeInterval {Double(frames.count)/Self.rate}
    var sheet:CaseSheet {sheets[frames[0].source(rightSide:false).0]!}

    init?(reduce:Bool,target:CaseClip = .opening,from previous:CasePose? = nil,outside:BudsOut = []) {
        guard !reduce else {return nil}
        let path=CasePose.route(to:target,from:previous,outside:outside)
        var needed:[CaseClip:CaseSheet]=[:]
        for pose in path {
            for side in [false,true] {
                let kind=pose.source(rightSide:side).0
                if needed[kind] == nil {
                    guard let sheet=CaseSheet.shared(kind) else {return nil}
                    needed[kind]=sheet
                }
            }
        }
        self.sheets=needed
        self.target=target
        self.frames=path
    }
    func index(at time:Date) -> Int {
        let t=max(0,min(duration,time.timeIntervalSince(start)))
        return min(frames.count-1,Int(t*Self.rate+0.0001))
    }
    func pose(at time:Date) -> CasePose {frames[index(at:time)]}
    func image(at time:Date) -> CGImage {
        let p=pose(at:time)
        let a=p.source(rightSide:false), b=p.source(rightSide:true)
        let left=sheets[a.0]!.frame(a.1)
        if a==b {return left}
        // Join the two crops before scaling to eliminate subpixel seams.
        let right=sheets[b.0]!.frame(b.1)
        guard let ctx=CGContext(data:nil,width:600,height:300,bitsPerComponent:8,bytesPerRow:0,
              space:CGColorSpace(name:CGColorSpace.sRGB)!,
              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return left}
        ctx.interpolationQuality = .none
        for (image,side) in [(left,0),(right,1)] {
            let w=image.width/2
            let half=image.cropping(to:CGRect(x:side*w,y:0,width:w,height:300))!
            ctx.draw(half,in:CGRect(x:side==0 ? 300-w : 300,y:0,width:w,height:300))
        }
        return ctx.makeImage()!
    }
}

struct MovingCase: View {
    let motion: CaseMotion
    var body: some View {
        // Keep the final pose on the schedule for its full frame interval.
        TimelineView(.explicit(motion.playbackDates)) { context in
            Image(decorative:motion.image(at:context.date),scale:2)
                .resizable().interpolation(.high).scaledToFit()
        }
        .id(motion.start)
    }
}
