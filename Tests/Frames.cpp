#include "../Windows/FrameQueue.hpp"
#include <cassert>
#include <deque>
#include <random>
#include <cstdio>

int main() {
    // Treat data as opaque byte frames, verify wrap, silence, overflow and uneven read rates.
    std::mt19937 rng(4342);
    for (unsigned stride : {2,4,8}) {
        FrameQueue q(256,stride);
        std::deque<uint8_t> expected;
        std::vector<uint8_t> data(520*stride);
        for (int i=0;i<20000;i++) {
            auto frames=rng()%520;
            if (rng()%2) {
                bool empty=rng()%7==0;
                for (auto& b:data) b=empty?0:uint8_t(rng());
                q.push(empty?nullptr:data.data(),frames);
                expected.insert(expected.end(),data.begin(),data.begin()+frames*stride);
                while (expected.size()>256*stride) expected.pop_front();
            } else {
                auto count=q.pop(data.data(),frames);
                assert(count==std::min<size_t>(frames,expected.size()/stride));
                for(unsigned j=0;j<count*stride;++j) {
                    assert(data[j]==expected.front());
                    expected.pop_front();
                }
            }
            assert(q.size()==expected.size()/stride);
        }
    }
    puts("60,000 randomized FrameQueue operations OK");
}
