#pragma once
#include <cstdint>

namespace motion {
constexpr int frameCount=90, fps=60, columns=10, tile=300;
constexpr int width=columns*tile, height=frameCount/columns*tile;
constexpr uint64_t duration=frameCount*1000/fps;
struct Frame {
    int index;
    constexpr int x() const { return (index%columns)*tile; }
    constexpr int y() const { return (index/columns)*tile; }
};
// From elapsed time, not the callback count. A delayed WM_TIMER message must
// never slow down the action or bring back a frame after the final still.
inline constexpr Frame at(uint64_t elapsed,bool animate=true) {
    return {(!animate || elapsed>=duration)?frameCount-1:int(elapsed*fps/1000)};
}
}
