#pragma once
#include "CaseMotion.hpp"
#include <windows.h>
#include <chrono>

namespace cases {
// Each card requests only its next frame. The worker just wakes the UI
// thread, so drawing and all animation state stay on the window thread.
class FrameClock {
    using Clock=std::chrono::steady_clock;
    Clock::time_point start{};
    HWND window=nullptr;
    HANDLE timer=nullptr;
    PTP_WAIT wait=nullptr;
    uint64_t next=0;
    bool fallback=false;
    static void CALLBACK wake(PTP_CALLBACK_INSTANCE,void* context,PTP_WAIT,TP_WAIT_RESULT) {
        PostMessageW(static_cast<HWND>(context),ready,0,0);
    }
    uint64_t elapsedUs() const {
        return uint64_t(std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count());
    }
    bool schedule() {
        if(fallback) return true;
        if(wait) {
            const uint64_t due=motion::frameTimeUs(next),now=elapsedUs();
            LARGE_INTEGER interval;
            interval.QuadPart=-static_cast<LONGLONG>(now>=due ? 1 : (due-now)*10);
            if(SetWaitableTimer(timer,&interval,0,nullptr,nullptr,FALSE)) {
                SetThreadpoolWait(wait,timer,nullptr);
                return true;
            }
        }
        // Keep a low-cost compatibility path if the high-resolution timer
        // is unavailable. Frame selection still uses the monotonic clock.
        fallback=SetTimer(window,2,USER_TIMER_MINIMUM,nullptr)!=0;
        return fallback;
    }
public:
    static constexpr UINT ready=WM_APP+6;
    FrameClock()=default;
    FrameClock(const FrameClock&)=delete;
    FrameClock& operator=(const FrameClock&)=delete;
    ~FrameClock() {stop();}

    bool begin(HWND owner) {
        stop();
        window=owner;
        timer=CreateWaitableTimerExW(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
                                     TIMER_MODIFY_STATE|SYNCHRONIZE);
        if(timer) wait=CreateThreadpoolWait(wake,window,nullptr);
        start=Clock::now();
        next=1; // The initial frame has already been painted.
        if(schedule()) return true;
        stop();
        return false;
    }
    void stop() {
        next=0;
        if(fallback) {KillTimer(window,2);fallback=false;}
        if(wait) {
            SetThreadpoolWait(wait,nullptr,nullptr);
            WaitForThreadpoolWaitCallbacks(wait,TRUE);
            CloseThreadpoolWait(wait);
            wait=nullptr;
        }
        if(timer) {CancelWaitableTimer(timer);CloseHandle(timer);timer=nullptr;}
        window=nullptr;
    }
    bool tick(uint64_t& index,uint64_t& elapsedMs) {
        if(!next) return false;
        const uint64_t us=elapsedUs();
        index=motion::frameAtUs(us);
        elapsedMs=us/1000;
        const bool changed=index>=next;
        if(changed) next=index+1;
        // Arm before drawing. A slow draw cannot permanently delay the
        // next frame, and the one-shot wait cannot flood the message queue.
        if(!schedule()) {
            stop();
            index=elapsedMs=UINT32_MAX;
            return true;
        }
        return changed;
    }
};
}
