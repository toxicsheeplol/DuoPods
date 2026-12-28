#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../Windows/CaseDetection.hpp"
#include "../Windows/CaseMotion.hpp"
#include "../Windows/ControlMotion.hpp"
#include <cassert>
#include <cstdio>

int main() {
    using namespace battery;
    using motion::Clip;
    using motion::Frame;
    motion::Track path;
    static_assert(motion::fps==60);
    motion::ControlMotion slider;
    assert(slider.sample(0.f,0,180,true)==0.f && !slider.moving());
    assert(slider.sample(1.f,10,180,true)==0.f && slider.moving());
    assert(slider.sample(1.f,100,180,true)==.5f);
    assert(slider.sample(0.f,100,180,true)==.5f); // retarget in place
    assert(slider.sample(0.f,190,180,true)==.25f);
    assert(slider.sample(0.f,280,180,true)==0.f && !slider.moving());
    assert(slider.sample(.7f,290,180,false)==.7f && !slider.moving());
    // Every 60th deadline lands exactly on a second. Delayed wakeups
    // skip to the right source image rather than slowing the gesture.
    for(uint64_t n=1;n<=36000;++n) {
        const auto due=motion::frameTimeUs(n);
        assert(motion::frameAtUs(due)==n);
        assert(motion::frameAtUs(due-1)==n-1);
        const auto gap=due-motion::frameTimeUs(n-1);
        assert(gap==16666 || gap==16667);
        if(n%60==0) assert(due==n/60*1000000);
    }
    const Frame open{89}, shut{0}, seated{0,Clip::closing}, closed{35,Clip::closing};
    assert(path.at(0)==open && path.length()==0);
    path.start(Clip::opening,shut);
    for(int i=0;i<90;++i) {
        assert(path.atFrame(motion::frameAtUs(motion::frameTimeUs(i)+500)).index==i);
    }
    assert(path.atFrame(UINT64_MAX)==open);
    assert(path.length()==motion::duration && path.length()==1500);
    assert(path.at(0)==shut && path.at(750).index==45 && path.at(UINT64_MAX)==open);
    path.start(Clip::closing,open);
    assert(path.length()==600 && path.at(0)==seated && path.at(599)==closed);
    assert(path.at(UINT64_MAX)==closed && !path.needed[0] && path.needed[1]);
    for(auto source:{Clip::opening,Clip::closing}) {
        for(int i=0;i<(source==Clip::opening?90:36);++i) {
            Frame start{i,source};
            for(auto target:{Clip::opening,Clip::closing}) {
                path.start(target,start);
                assert(path.size>0 && path.size<=(target==Clip::opening?90:75));
                const auto first=path.at(0),last=path.at(UINT64_MAX);
                assert(first==start || (start==open && first==seated) || (start==closed && first==shut));
                if(target==Clip::opening) assert(last==open || last==seated);
                else assert(last==closed || last==shut);
                auto prev=first;
                for(uint64_t ms=0;ms<=path.length();++ms) {
                    auto f=path.at(ms);
                    bool a=f.clip==Clip::opening;
                    assert(path.needed[int(f.clip)]);
                    assert(f.x()>=0 && f.x()+motion::tile<=(a?motion::width:motion::closeWidth));
                    assert(f.y()>=0 && f.y()+motion::tile<=(a?motion::height:motion::closeHeight));
                    assert(f.x()/motion::tile + f.y()/motion::tile*f.stride()==f.index);
                    if(f.clip==prev.clip) assert(std::abs(f.index-prev.index)<=1);
                    else assert(f==seated && prev.clip==Clip::opening && prev.index==88);
                    prev=f;
                }
            }
        }
    }
    assert(motion::fadeProgress(0)==0 && motion::fadeProgress(130)==0.5f);
    assert(motion::fadeProgress(260)==1 && motion::fadeProgress(UINT64_MAX)==1);
    path.start(Clip::lift,Frame::rest(3),0);
    assert(path.frames[52].unseated()==3 && path.frames[53].unseated()==1);
    assert(path.frames[55].unseated()==1 && path.frames[56].unseated()==0);
    path.start(Clip::closing,{0,Clip::lift,10,32},0);
    assert(path.frames[10].unseated()==2 && path.frames[32].unseated()==0);
    for(unsigned i=1;i<=260;++i) assert(motion::fadeProgress(i)>motion::fadeProgress(i-1));
    for(int mask=0;mask<=3;++mask) {
        auto rest=Frame::rest(mask);
        for(int left=0;left<motion::liftCount;++left) for(int right=0;right<motion::liftCount;++right) {
            Frame previous{0,Clip::lift,left,right};
            path.start(Clip::lift,previous,mask);
            assert(path.at(0)==previous && path.at(UINT64_MAX)==rest && path.size<=motion::liftCount+3);
            for(int i=1;i<path.size;++i) {
                assert(std::abs(path.frames[i].left-path.frames[i-1].left)<=1);
                assert(std::abs(path.frames[i].right-path.frames[i-1].right)<=1);
            }
            path.start(Clip::closing,previous,mask);
            assert(path.size<=motion::liftCount+3+motion::closeCount-1 && path.at(UINT64_MAX)==Frame::held(35,Clip::closing,mask));
            for(int i=1;i<path.size;++i) {
                assert(std::abs(path.frames[i].left-path.frames[i-1].left)<=1);
                assert(std::abs(path.frames[i].right-path.frames[i-1].right)<=1);
            }
            for(int i=0;i<path.size;++i) for(bool side:{false,true}) {
                const auto f=path.frames[i].source(side);
                assert(path.needed[int(f.clip)]);
                assert(f.x()>=0 && f.x()+motion::cellWidth(f.clip)<=motion::sheetWidth(f.clip));
                assert(f.y()>=0 && f.y()+motion::tile<=motion::sheetHeight(f.clip));
                if(path.frames[i].clip==Clip::closing) assert(path.frames[i].mask()==mask);
            }
        }
        for(int i=0;i<90;++i) {
            path.start(Clip::closing,{i},mask);
            assert(size_t(path.size)<=path.frames.size() && path.at(UINT64_MAX).mask()==mask);
        }
        for(int n=0;n<36;++n) {
            Frame f=Frame::held(n,Clip::closing,mask);
            path.start(Clip::opening,f,mask);
            assert(path.at(UINT64_MAX).mask()==mask);
        }
    }
    std::puts("Windows 216 frames, two independent trajectories, sheet bounds, reversal and fade curve OK");
    uint8_t bytes[27]={7,25,1,0x14,0x20,0x64,0x89,0xb7,0x31};
    assert(lidMessage(bytes,27)==1);
    auto sample=decode(bytes,27);
    assert(sample.left==90 && sample.right==80 && sample.box==70);
    assert(sample.leftCharging && sample.rightCharging && !sample.boxCharging);
    for(auto byte:{0x55,0x75,0x44,0x64,0x31,0x33,0x51,0x53,0x22,0x11,0x13,0x71,0x73,0x02,
                   0x01,0x03,0x0b,0x21,0x23,0x2b,0xff,0}) {
        bytes[5]=uint8_t(byte);
        int mask=-1;
        switch(byte) {
            case 0x55:case 0x75:case 0x44:case 0x64:mask=0;break;
            case 0x31:case 0x33:case 0x51:case 0x53:case 0x22:mask=1;break;
            case 0x11:case 0x13:case 0x71:case 0x73:case 0x02:mask=2;break;
            case 0x01:case 0x03:case 0x0b:case 0x21:case 0x23:case 0x2b:mask=3;break;
        }
        for(int power=0;power<=255;++power) {
            bytes[7]=uint8_t(power);
            assert(budsOut(bytes,27)==mask);
            if(mask==3) assert(lidMessage(bytes,27)==-1);
        }
    }
    bytes[5]=0x64;bytes[7]=0xb7;
    for(size_t n=0;n<27;++n) assert(budsOut(bytes,n)==-1);
    for(size_t n=0;n<27;++n) assert(lidMessage(bytes,n)==-1);
    for(int k: {0,1,2,3,4,5,8}) {
        auto old=bytes[k];
        bytes[k]=0xff;
        assert(lidMessage(bytes,27)==-1);
        bytes[k]=old;
    }
    bytes[5]=0x0b;
    assert(lidMessage(bytes,27)==-1);
    for(int bits: {0x04,0x14,0x40,0x44,0x54,0x64}) {
        bytes[5]=uint8_t(bits);
        for(int count=0;count<8;++count) {
            bytes[8]=uint8_t(0x30+count);
            assert(lidMessage(bytes,27)==count);
            bytes[8]|=8;
            assert(lidMessage(bytes,27)==count+8);
        }
    }
    LidHistory events;
    events.reset(100);
    Signal first{11,0x14,-40,sample,200,1},second{22,0x14,-41,sample,2000,1};
    auto at=[&](uint64_t time,int lid) {
        first.time=time;first.lid=lid;return events.receive(first,time);
    };
    assert(at(200,1)==Action::none); // cold launch
    assert(at(1500,1)==Action::none);
    assert(at(1550,9)==Action::close);
    assert(at(1600,9)==Action::none);
    assert(at(1800,2)==Action::show);
    assert(events.receive(second,2000)==Action::none); // first sight of another open pair
    Signal secondClosed=second;
    secondClosed.time=2010;secondClosed.lid=9;
    assert(events.receive(secondClosed,2010)==Action::close);
    Signal secondOpen=second;secondOpen.time=2020;
    assert(events.receive(secondOpen,2020)==Action::show);
    assert(at(2100,2)==Action::refresh);
    assert(at(2200,3)==Action::refresh); // counter changed without a close
    assert(at(2700,3)==Action::refresh);
    assert(events.receive(first,2701)==Action::none); // cached sample
    assert(at(2699,11)==Action::none); // out-of-order close
    assert(at(3000,11)==Action::close);
    assert(at(4000,4)==Action::show);
    for(uint64_t t=4100;t<12000;t+=100) assert(at(t,4)==Action::refresh);
    assert(at(12000,4)==Action::none);
    assert(at(27000,4)==Action::none);
    assert(at(28000,5)==Action::none); // missing close packet
    assert(at(30000,7)==Action::none);
    assert(at(31000,0)==Action::none); // counter wraps
    first.time=32000;first.lid=1;
    assert(events.receive(first,36000)==Action::none); // stale
    events.reset(37000);
    assert(at(37100,0)==Action::none);
    assert(at(39000,0)==Action::none);
    assert(at(40000,8)==Action::close);
    first.charge={};first.time=41000;first.lid=9;
    LidInbox inbox;
    Signal fast{15,0x14,-40,sample,44000,2};
    assert(inbox.put(fast));
    fast.time+=1;
    assert(!inbox.put(fast)); // repeated level update, one notification
    fast.lid=10;fast.time+=30;
    assert(!inbox.put(fast));
    fast.lid=3;fast.time+=60;
    assert(!inbox.put(fast));
    auto batch=inbox.take();
    assert(batch.size()==3 && inbox.take().empty());
    assert(events.receive(batch[0],44100)==Action::none);
    assert(events.receive(batch[1],44100)==Action::close);
    assert(events.receive(batch[2],44100)==Action::show);
    for(int i=0;i<120;++i) {
        fast.lid=(i%2)?8:1; fast.time+=20;
        assert(inbox.put(fast)==(i==0));
    }
    assert(inbox.take().size()==48);
    LidHistory positions;
    positions.reset(0);
    Signal pod{15,0x14,-39,sample,2000,1,0};
    int from=-1;
    Signal docked=pod;docked.lid=9;docked.time=1500;
    assert(positions.receive(docked,1500)==Action::close);
    assert(positions.receive(pod,2000,&from)==Action::show);
    for(int state:{1,3,2,0}) {
        pod.time+=60;
        pod.outside=state;
        pod.lid=state==3?-1:1;
        inbox.put(pod);
    }
    int prior=0;
    batch=inbox.take();
    assert(batch.size()==4);
    for(const auto& reading:batch) {
        assert(positions.receive(reading,2500,&from)==Action::move && from==prior);
        prior=reading.outside;
    }
    pod.time=3000;
    assert(positions.receive(pod,3000)==Action::refresh);
    pod.time=11000;
    assert(positions.receive(pod,11000)==Action::none);
    pod.time=11100;pod.outside=3;pod.lid=-1;
    assert(positions.receive(pod,11100,&from)==Action::none);
    pod.time=11200;pod.outside=1;pod.lid=9;
    assert(positions.receive(pod,11200)==Action::close);
    pod.time=11300;pod.lid=-1;pod.outside=3;
    assert(positions.receive(pod,11300)==Action::none);
    // A closure only belongs to the same address/model. Long silence or
    // a change in signal strength cannot replay an already consumed opening.
    pod.time=300000;pod.lid=2;pod.outside=0;
    auto different=pod;different.address=16;
    assert(positions.receive(different,300000)==Action::none);
    different=pod;different.kind=0x0e;
    assert(positions.receive(different,300000)==Action::none);
    assert(positions.receive(pod,300000)==Action::show);
    pod.time=600000;
    assert(positions.receive(pod,600000)==Action::none);
    pod.time=600100;pod.lid=10;
    assert(positions.receive(pod,600100)==Action::close);
    pod.time=600200;pod.lid=3;pod.strength=-80;
    assert(positions.receive(pod,600200)==Action::none);
    pod.time=600300;pod.strength=-35;
    assert(positions.receive(pod,600300)==Action::none);
    std::puts("Positions, all charge flags, inbox order, timer and stale lid packets OK");
    Nearby nearby;
    nearby.put(first);
    assert(nearby.snapshot(41000).empty() && nearby.snapshot(41000,true).size()==1);
    Links links;
    const auto noPair=[](bool){return false;};
    const auto proOnly=[](bool isPro){return isPro;};
    assert(openCaseTitle(second,links,2000,noPair).empty());
    assert(openCaseTitle(second,links,2000,proOnly)==L"AirPods Pro 2 · In der Nähe");
    assert(openCaseTitle(second,links,2000,proOnly,true).empty());
    assert(openCaseTitle(second,links,4501,proOnly).empty());
    second.strength=-59;
    assert(openCaseTitle(second,links,2000,proOnly).empty());
    assert(links.assign(L"output-1",second,L"AirPods Pro",0));
    assert(links.confirmedName(second)==L"AirPods Pro");
    assert(openCaseTitle(second,links,2000,noPair)==L"AirPods Pro");
    assert(openCaseTitle(second,links,2000,noPair,true)==L"AirPods Pro");
    second.strength=-75;
    assert(openCaseTitle(second,links,2000,proOnly).empty());
    second.strength=-40;
    second.address=33;
    assert(links.confirmedName(second).empty() && links.hasModel(second.kind));
    assert(openCaseTitle(second,links,2210,noPair)==L"AirPods Pro 2 · In der Nähe");
    second.lid=9;
    assert(openCaseTitle(second,links,2210,proOnly).empty());
    second.lid=1;
    second.kind=0x1b;
    assert(openCaseTitle(second,links,2210,proOnly).empty());
    second.strength=127;
    assert(openCaseTitle(second,links,2210,[](bool){return true;}).empty());
    std::puts("Windows lid detection, two cases, timeout, wake, address change and event ordering OK");
}
