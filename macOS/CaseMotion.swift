import AppKit
import SwiftUI
import ImageIO

enum CaseClip: String {
    case opening = "CaseMotion"
    case closing = "CaseClose"
    var columns:Int { self == .opening ? 10 : 6 }
    var count:Int { self == .opening ? 90 : 36 }
}

struct CasePose: Equatable {
    let clip: CaseClip
    let index: Int
    init(_ clip:CaseClip, _ index:Int) {
        self.clip=clip
        self.index=max(0,min(clip.count-1,index))
    }

    // Round to the nearest source pose when skipping frames. Never
    // interpolate images of the lid or change its pivot.
    static func route(to target:CaseClip, from previous:CasePose?) -> [CasePose] {
        let start=previous ?? CasePose(target,0)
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
    private static weak var opening:CaseSheet?
    private static weak var closing:CaseSheet?
    let clip:CaseClip
    private let image:CGImage

    private init?(_ clip:CaseClip,bundle:Bundle) {
        guard let path=bundle.url(forResource:clip.rawValue,withExtension:"png"),
              let source=CGImageSourceCreateWithURL(path as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,
                  [kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              image.width == Self.side * clip.columns,
              image.height == Self.side * (clip.count/clip.columns) else {return nil}
        self.clip=clip
        self.image=image
    }
    static func shared(_ clip:CaseClip = .opening) -> CaseSheet? {
        if let current=clip == .opening ? opening : closing {return current}
        let result=CaseSheet(clip,bundle:.main)
        if clip == .opening {opening=result} else {closing=result}
        return result
    }
    func frame(_ index:Int) -> CGImage {
        let n=CasePose(clip,index).index
        let x=Self.side * (n % clip.columns), y=Self.side * (n / clip.columns)
        return image.cropping(to:CGRect(x:x,y:y,width:Self.side,height:Self.side))!
    }
}

// One finite schedule for the current gesture. Battery updates keep it intact.
final class CaseMotion {
    static let rate = 60.0
    static let fadeDuration = 0.26
    private let sheets:[CaseClip:CaseSheet]
    let target:CaseClip
    let frames:[CasePose]
    let start:Date
    let dates:[Date]
    var duration:TimeInterval {Double(frames.count)/Self.rate}
    var sheet:CaseSheet {sheets[frames[0].clip]!}

    init?(reduce:Bool,target:CaseClip = .opening,from previous:CasePose? = nil) {
        guard !reduce else {return nil}
        let path=CasePose.route(to:target,from:previous)
        var needed:[CaseClip:CaseSheet]=[:]
        for pose in path where needed[pose.clip] == nil {
            guard let sheet=CaseSheet.shared(pose.clip) else {return nil}
            needed[pose.clip]=sheet
        }
        self.sheets=needed
        self.target=target
        self.frames=path
        let now=Date()
        start=now
        dates=path.indices.map {now.addingTimeInterval(Double($0)/Self.rate)}
    }
    func index(at time:Date) -> Int {
        let t=max(0,min(duration,time.timeIntervalSince(start)))
        return min(frames.count-1,Int(t*Self.rate+0.0001))
    }
    func pose(at time:Date) -> CasePose {frames[index(at:time)]}
    func image(at time:Date) -> CGImage {
        let p=pose(at:time)
        return sheets[p.clip]!.frame(p.index)
    }
}

struct MovingCase: View {
    let motion: CaseMotion
    var body: some View {
        TimelineView(.explicit(motion.dates)) { context in
            Image(decorative:motion.image(at:context.date),scale:2)
                .resizable().interpolation(.high).scaledToFit()
        }
        .id(motion.start)
    }
}
