#pragma once
#include <array>
#include <cstdint>

namespace motion {
enum class Clip {opening,closing};
constexpr int frameCount=90, closeCount=36, fps=60, columns=10, closeColumns=6, tile=300;
constexpr int width=columns*tile, height=frameCount/columns*tile;
constexpr int closeWidth=closeColumns*tile, closeHeight=closeCount/closeColumns*tile;
constexpr uint64_t duration=frameCount*1000/fps, fadeDuration=260;
struct Frame {
    int index=0;
    Clip clip=Clip::opening;
    constexpr int stride() const {return clip==Clip::opening?columns:closeColumns;}
    constexpr int x() const {return (index%stride())*tile;}
    constexpr int y() const {return (index/stride())*tile;}
    constexpr bool operator==(Frame b) const {return clip==b.clip && index==b.index;}
};

// A fixed route lets both cards reverse direction at any visible pose.
// The late opening frames already lower the buds, so finish that descent
// before closing the lid. Never play the lift twice.
struct Track {
    std::array<Frame,frameCount> frames{};
    int size=0;
    bool opening=false,closing=false;
    void append(int n,Clip clip) {
        frames[size++]={n,clip};
        if(clip==Clip::opening) opening=true;
        else closing=true;
    }
    void start(Clip target,Frame previous) {
        size=0;
        opening=closing=false;
        const int n=previous.index;
        if(previous.clip==target) {
            for(int i=n;i<(target==Clip::opening?frameCount:closeCount);++i) append(i,target);
        } else if(target==Clip::opening) {
            if(n==closeCount-1) {
                for(int i=0;i<frameCount;++i) append(i,target);
            } else {
                for(int i=n;i>=0;--i) append(i,Clip::closing);
            }
        } else if(n<=50) {
            const int steps=n<closeCount?n:closeCount-1;
            append(n,Clip::opening);
            for(int i=1;i<=steps;++i) append(n-(i*n+steps/2)/steps,Clip::opening);
        } else {
            const int remaining=frameCount-1-n, steps=(remaining+1)/2;
            for(int i=0;i<steps;++i) append(n+(i*remaining+steps/2)/steps,Clip::opening);
            for(int i=0;i<closeCount;++i) append(i,Clip::closing);
        }
    }
    // A delayed WM_TIMER message must never extend the gesture.
    uint64_t length() const {return (size*1000+fps-1)/fps;}
    Frame at(uint64_t ms) const {
        return size==0 ? Frame{frameCount-1} : frames[ms>=length()?size-1:int(ms*fps/1000)];
    }
};

inline float fadeProgress(uint64_t elapsed) {
    if(elapsed>=fadeDuration) return 1.f;
    float p=elapsed/float(fadeDuration);
    return p*p*(3.f-2.f*p);
}
}
