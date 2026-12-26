import AppKit
import SwiftUI
import ImageIO

// Load one sheet for both panels. A weak cache avoids reserving the decoded
// texture for the lifetime of a menu bar app. All access is on the UI thread.
final class CaseSheet {
    static let side = 300, columns = 10, count = 90
    private static weak var current: CaseSheet?
    private let image: CGImage

    private init?(bundle:Bundle) {
        guard let path=bundle.url(forResource:"CaseMotion",withExtension:"png"),
              let source=CGImageSourceCreateWithURL(path as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,
                  [kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              image.width == Self.side * Self.columns,
              image.height == Self.side * (Self.count/Self.columns) else {return nil}
        self.image=image
    }
    static func shared() -> CaseSheet? {
        if let current {return current}
        let result=CaseSheet(bundle:.main)
        current=result
        return result
    }
    func frame(_ index:Int) -> CGImage {
        let n=max(0,min(Self.count-1,index))
        let x=Self.side * (n % Self.columns), y=Self.side * (n / Self.columns)
        return image.cropping(to:CGRect(x:x,y:y,width:Self.side,height:Self.side))!
    }
}

// One finite schedule per opening. The same schedule survives live changes
// to the name and percentages. Slow displays can skip obsolete frames.
final class CaseMotion {
    static let rate = 60.0
    static let duration = Double(CaseSheet.count)/rate
    let sheet: CaseSheet
    let start: Date
    let dates: [Date]
    init?(reduce:Bool) {
        guard !reduce, let sheet=CaseSheet.shared() else {return nil}
        self.sheet=sheet
        let now=Date()
        start=now
        dates=(0..<CaseSheet.count).map {now.addingTimeInterval(Double($0)/Self.rate)}
    }
    func index(at time:Date) -> Int {
        let t=max(0,min(Self.duration,time.timeIntervalSince(start)))
        return min(CaseSheet.count-1,Int(t*Self.rate+0.0001))
    }
}

struct MovingCase: View {
    let motion: CaseMotion
    var body: some View {
        TimelineView(.explicit(motion.dates)) { context in
            let n=motion.index(at:context.date)
            Image(decorative:motion.sheet.frame(n),scale:2)
                .resizable().interpolation(.high).scaledToFit()
        }
        .id(motion.start)
    }
}
