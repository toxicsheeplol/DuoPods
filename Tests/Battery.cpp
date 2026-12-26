#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../Windows/Battery.hpp"
#include <cassert>
#include <cstdio>

int main() {
    using namespace battery;
    // Both possible senders, all eight combinations of charging flags,
    // the reserved status bit, and every valid or unavailable capacity.
    unsigned tests=0;
    for(unsigned flags=0;flags<8;++flags) {
        for(unsigned tx=0;tx<2;++tx) {
            for(unsigned unknown=0;unknown<2;++unknown) {
                for(unsigned values=0;values<4096;++values) {
                    unsigned left=values&15, right=(values>>4)&15, box=(values>>8)&15;
                    uint8_t sample[27]={7,25,1,0x24,0x20};
                    sample[5]=tx?0x20:0;
                    sample[6]=uint8_t(tx?left|(right<<4):right|(left<<4));
                    sample[7]=uint8_t(box | (unknown?0x80:0) |
                        ((flags&1)?(tx?0x10:0x20):0) |
                        ((flags&2)?(tx?0x20:0x10):0) |
                        ((flags&4)?0x40:0));
                    auto actual=decode(sample,sizeof sample);
                    assert(actual.left==(left<=10?int(left)*10:-1));
                    assert(actual.right==(right<=10?int(right)*10:-1));
                    assert(actual.box==(box<=10?int(box)*10:-1));
                    assert(actual.leftCharging==((flags&1)!=0 && left<=10));
                    assert(actual.rightCharging==((flags&2)!=0 && right<=10));
                    assert(actual.boxCharging==((flags&4)!=0 && box<=10));
                    ++tests;
                }
            }
        }
    }
    std::printf("%u charge, side, capacity and missing-value combinations OK\n",tests);
    uint8_t b[27]={7,25,1,0x14,0x20,0x20,0x73,0x8A};
    auto a=decode(b,sizeof b);
    assert(a.left==30 && a.right==70 && a.box==100);
    assert(!a.leftCharging && !a.rightCharging && !a.boxCharging);
    b[7]=0xd5;
    a=decode(b,sizeof b);
    assert(a.leftCharging && !a.rightCharging && a.boxCharging);
    b[5]=0;
    b[7]=0x9F;
    auto c=decode(b,sizeof b);
    assert(c.left==70 && c.right==30 && c.box==-1);
    assert(!c.leftCharging && c.rightCharging && !c.boxCharging);
    b[6]=0xF0;
    auto missing=decode(b,sizeof b);
    assert(missing.left==-1 && missing.right==0 && missing.box==-1);
    b[6]=0xBC;
    assert(!decode(b,sizeof b).any());
    b[6]=0x99;
    assert(!decode(nullptr,27).any() && !decode(b,26).any());
    b[3]=0xFF;
    assert(!decode(b,27).any());
    b[3]=0x0E; b[0]=0x10;
    assert(!decode(b,27).any());

    Nearby scanner;
    Signal first{11,0x14,-67,a,100}, other{22,0x14,-48,c,1000};
    scanner.put(first);scanner.put(other);
    Links links;
    const auto both=scanner.snapshot(1000);
    assert(both.size()==2 && both.front().address==22);
    assert(!links.read(L"one",both).any());
    assert(links.assign(L"one",first) && links.assign(L"two",other));
    assert(!links.assign(L"one",other));
    assert(links.read(L"one",both).left==30 && links.read(L"two",both).left==70);
    assert(links.read(L"one",both).leftCharging && links.read(L"two",both).rightCharging);
    assert(!links.read(L"one",both).rightCharging && !links.read(L"two",both).boxCharging);
    std::wstring active[]={L"one",L"two"};
    links.arrange(active);
    active[0]=L"two"; active[1]=L"";
    links.arrange(active);
    assert(links.standby(1)==L"one" && links.read(links.standby(1),both).boxCharging);
    active[0]=L"";
    links.arrange(active);
    assert(links.standby(0)==L"two" && links.standby(1)==L"one");
    Signal done=first; done.time=2000;
    done.charge.leftCharging=done.charge.boxCharging=false;
    scanner.put(done); scanner.put(first); // a late older packet cannot relight the bolt
    auto latest=scanner.snapshot(2000);
    assert(!links.read(L"one",latest).leftCharging && !links.read(L"one",latest).boxCharging);
    assert(links.read(L"two",latest).rightCharging);
    scanner.put({11,0x14,-67,a,3000});
    scanner.put({22,0x14,-48,c,4000});
    assert(!links.read(L"one",scanner.snapshot(33000)).any());
    assert(!links.read(L"one",scanner.snapshot(33000)).leftCharging);
    assert(links.read(L"two",scanner.snapshot(33000)).right==30);
    first.address=33; first.time=33500;
    scanner.put(first);
    assert(!links.read(L"one",scanner.snapshot(33500)).any());
    assert(links.assign(L"one",first));
    first.charge={};first.time=33700;scanner.put(first);
    assert(!links.read(L"one",scanner.snapshot(33700)).any());
    links.forget(L"two");
    assert(!links.read(L"two",both).any() && links.assign(L"one",other));
    active[0]=L"three";active[1]=L"four";
    links.arrange(active);
    assert(!links.address(L"one") && !links.read(L"three",both).any());
    active[0]=L"";
    assert(links.assign(L"battery-row-0",other,L"AirPods Pro",0,true));
    links.arrange(active);
    assert(links.temporary(links.standby(0)) && links.read(links.standby(0),both).rightCharging);
    active[0]=L"new audio endpoint";
    links.arrange(active);
    assert(links.standby(0).empty() && !links.read(active[0],both).rightCharging);
    std::puts("Battery decoding, missing values, manual matching, expiry and rotation OK");
}
