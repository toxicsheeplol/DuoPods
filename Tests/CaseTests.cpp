#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../Windows/CaseDetection.hpp"
#include "../Windows/CaseMotion.hpp"
#include <cassert>
#include <cstdio>

int main() {
    using namespace battery;
    static_assert(motion::at(0,false).index==89 && motion::duration==1500);
    static_assert(motion::at(0).index==0 && motion::at(750).index==45);
    static_assert(motion::at(1500).index==89 && motion::at(UINT64_MAX).index==89);
    int last=-1;
    for(unsigned ms=0;ms<=motion::duration;++ms) {
        const auto frame=motion::at(ms);
        assert(frame.index==last || frame.index==last+1);
        assert(frame.x()>=0 && frame.x()+motion::tile<=motion::width);
        assert(frame.y()>=0 && frame.y()+motion::tile<=motion::height);
        assert(frame.x()/motion::tile + frame.y()/motion::tile*motion::columns==frame.index);
        last=frame.index;
    }
    assert(last==motion::frameCount-1);
    std::puts("Windows 90 frames, sheet bounds, elapsed time and reduced motion OK");
    uint8_t bytes[27]={7,25,1,0x14,0x20,0x64,0x89,0xb7,0x31};
    assert(lidMessage(bytes,27)==1);
    auto sample=decode(bytes,27);
    assert(sample.left==90 && sample.right==80 && sample.box==70);
    assert(sample.leftCharging && sample.rightCharging && !sample.boxCharging);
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
    assert(events.receive(second,2000)==Action::show);
    assert(at(2100,2)==Action::refresh);
    assert(at(2200,3)!=Action::show); // no duplicate during debounce
    assert(at(2700,3)==Action::refresh);
    assert(events.receive(first,2701)==Action::none); // cached sample
    assert(at(2699,11)==Action::none); // out-of-order close
    assert(at(3000,11)==Action::close);
    assert(at(4000,4)==Action::show);
    for(uint64_t t=4100;t<12000;t+=100) assert(at(t,4)==Action::refresh);
    assert(at(12000,4)==Action::none);
    assert(at(27000,4)==Action::none);
    assert(at(28000,5)==Action::show); // missing close packet
    assert(at(30000,7)==Action::show);
    assert(at(31000,0)==Action::show); // counter wraps
    first.time=32000;first.lid=1;
    assert(events.receive(first,36000)==Action::none); // stale
    events.reset(37000);
    assert(at(37100,0)==Action::none);
    assert(at(39000,0)==Action::none);
    assert(at(40000,8)==Action::close);
    first.charge={};first.time=41000;first.lid=9;
    Nearby nearby;
    nearby.put(first);
    assert(nearby.snapshot(41000).empty() && nearby.snapshot(41000,true).size()==1);
    Links links;
    const auto noPair=[](bool){return false;};
    const auto proOnly=[](bool isPro){return isPro;};
    assert(openCaseTitle(second,links,2000,noPair).empty());
    assert(openCaseTitle(second,links,2000,proOnly)==L"AirPods Pro 2 · In der Nähe");
    assert(openCaseTitle(second,links,4501,proOnly).empty());
    second.strength=-59;
    assert(openCaseTitle(second,links,2000,proOnly).empty());
    assert(links.assign(L"output-1",second,L"AirPods Pro",0));
    assert(links.confirmedName(second)==L"AirPods Pro");
    assert(openCaseTitle(second,links,2000,noPair)==L"AirPods Pro");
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
