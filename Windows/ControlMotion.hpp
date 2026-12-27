#pragma once
#include <cstdint>

namespace motion {
// Visual interpolation only. Never feed an intermediate value to an endpoint.
struct ControlMotion {
    float from=0, to=0;
    uint64_t start=0;
    bool initialized=false;

    float sample(float target,uint64_t now,uint64_t duration,bool animate) {
        if(!initialized || !animate) {
            initialized=true;
            from=to=target;
            start=now;
            return target;
        }
        const auto elapsed=now-start;
        float value=to;
        if(elapsed<duration) {
            const float p=float(elapsed)/float(duration);
            value=from+(to-from)*p*p*(3.f-2.f*p);
        } else from=to;
        if(target!=to) {
            from=value;
            to=target;
            start=now;
        }
        return value;
    }
    bool moving() const {return from!=to;}
};
}
