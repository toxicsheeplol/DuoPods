#pragma once
#include <algorithm>
#include <array>
#include <cstdint>

namespace motion {
enum class Clip {opening,closing,lift,apart};
constexpr int frameCount=90, closeCount=36, liftCount=48, out=liftCount-1;
constexpr int fps=60, columns=10, closeColumns=6, tile=300;
constexpr int width=columns*tile, height=frameCount/columns*tile;
constexpr int closeWidth=closeColumns*tile, closeHeight=closeCount/closeColumns*tile;
constexpr uint64_t duration=frameCount*1000/fps, fadeDuration=260;
// Compute every deadline from the same origin. Rounding each interval
// to 16 or 17 ms would accumulate error, especially during a long opening.
constexpr uint64_t frameTimeUs(uint64_t n) {return (n*1000000+fps-1)/fps;}
constexpr uint64_t frameAtUs(uint64_t us) {
    return us/1000000*fps + (us%1000000)*fps/1000000;
}
constexpr int cellWidth(Clip clip) {return clip==Clip::lift || clip==Clip::apart?600:300;}
constexpr int sheetWidth(Clip clip) {return (clip==Clip::opening?columns:closeColumns)*cellWidth(clip);}
constexpr int sheetHeight(Clip clip) {return clip==Clip::opening?height:clip==Clip::lift?2400:closeHeight;}
struct Frame {
    int index=0;
    Clip clip=Clip::opening;
    int left=0,right=0; // 0 seated, 47 outside, 1..46 in motion
    constexpr int stride() const {return clip==Clip::opening?columns:closeColumns;}
    constexpr int x() const {return (index%stride())*cellWidth(clip);}
    constexpr int y() const {return (index/stride())*tile;}
    constexpr bool operator==(Frame b) const {
        return clip==b.clip && index==b.index && left==b.left && right==b.right;
    }
    static constexpr Frame held(int n,Clip clip,int mask) {
        return {n,clip,(mask&1)?out:0,(mask&2)?out:0};
    }
    static constexpr Frame rest(int mask) {return held(0,Clip::lift,mask);}
    constexpr int mask() const {return (left==out?1:0) | (right==out?2:0);}
    constexpr int unseated() const {return (left>0?1:0) | (right>0?2:0);}
    constexpr Frame source(bool rightSide) const {
        const int n=rightSide?right:left;
        if(clip==Clip::lift) return {n,Clip::lift};
        return {index,n==out?Clip::apart:clip};
    }
};

// Reserve space for a 90-frame opening and a close. An interrupted
// gesture can take 30 frames to open, 25 to finish moving, and 36 to close.
struct Track {
    std::array<Frame,frameCount+closeCount> frames{};
    int size=0;
    std::array<bool,4> needed{};
    void add(Frame f) {
        frames[size++]=f;
        needed[int(f.source(false).clip)]=true;
        needed[int(f.source(true).clip)]=true;
    }
    void append(int n,Clip clip) {add({n,clip});}
    void transfer(Frame start,int mask,bool fast=false) {
        if(start.clip==Clip::opening) {
            for(int i=start.index;i<frameCount-1;i+=3) append(i,Clip::opening);
        } else if(start.clip==Clip::closing) {
            for(int i=start.index;i>0;i-=2) add(Frame::held(i,Clip::closing,start.mask()));
        }
        const auto goal=Frame::rest(mask);
        const bool together=start.left==start.right && goal.left==goal.right &&
            (start.left==0 || start.left==out) && start.left!=goal.left;
        const int lag=together && !fast?3:0;
        auto move=[fast](int from,int to,int tick) {
            const int d=std::max(0,tick)*(fast?2:1);
            return from<to?std::min(to,from+d):std::max(to,from-d);
        };
        for(int tick=0;tick<=out+lag;++tick) {
            Frame f{0,Clip::lift,move(start.left,goal.left,tick-(goal.left==0?lag:0)),
                move(start.right,goal.right,tick-(goal.right==out?lag:0))};
            add(f);
            if(f==goal) break;
        }
    }
    void start(Clip target,Frame previous,int mask=0) {
        size=0;
        needed={};
        const int n=previous.index;
        if(target==Clip::lift) {transfer(previous,mask);return;}
        if(previous.clip==Clip::lift || previous.mask()!=mask) {
            if(target==Clip::closing) {
                if(!(previous==Frame::rest(mask))) transfer(previous,mask,true);
                for(int i=0;i<closeCount;++i) add(Frame::held(i,target,mask));
            } else transfer(previous,mask);
        } else if(mask!=0) {
            if(target==Clip::closing) {
                for(int i=n;i<closeCount;++i) add(Frame::held(i,Clip::closing,mask));
            } else {
                for(int i=n;i>=0;--i) add(Frame::held(i,Clip::closing,mask));
            }
        } else if(previous.clip==target) {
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
    // Drop late frames rather than extending a gesture.
    uint64_t length() const {return (size*1000+fps-1)/fps;}
    Frame atFrame(uint64_t index) const {
        return size==0 ? Frame{frameCount-1} : frames[std::min(index,uint64_t(size-1))];
    }
    Frame at(uint64_t ms) const {
        return atFrame(ms>=length()?uint64_t(size):ms*fps/1000);
    }
};

inline float fadeProgress(uint64_t elapsed) {
    if(elapsed>=fadeDuration) return 1.f;
    float p=elapsed/float(fadeDuration);
    return p*p*(3.f-2.f*p);
}
}
