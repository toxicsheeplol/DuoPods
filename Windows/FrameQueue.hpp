#pragma once
#include <vector>
#include <algorithm>
#include <cstring>
#include <cstdint>

// Fixed capacity, interleaved frames. Keep the newest frames on a stalled output.
class FrameQueue {
    std::vector<uint8_t> data;
    uint32_t capacity, stride, head = 0, used = 0;
public:
    FrameQueue(uint32_t n, uint32_t b) : data(n*b), capacity(n), stride(b) {}
    uint32_t size() const { return used; }
    void discard(uint32_t n) {
        n = std::min(n, used);
        head = (head + n) % capacity;
        used -= n;
    }
    void push(const uint8_t* src, uint32_t n) {
        if (n > capacity) {
            if (src) src += (n - capacity) * stride;
            n = capacity;
        }
        if (used + n > capacity) discard(used + n - capacity);
        uint32_t tail = (head + used) % capacity;
        uint32_t first = std::min(n, capacity - tail);
        if (src) {
            std::memcpy(data.data()+tail*stride, src, first*stride);
            std::memcpy(data.data(), src+first*stride, (n-first)*stride);
        } else {
            std::memset(data.data()+tail*stride, 0, first*stride);
            std::memset(data.data(), 0, (n-first)*stride);
        }
        used += n;
    }
    uint32_t pop(uint8_t* dst, uint32_t n) {
        n = std::min(n, used);
        uint32_t first = std::min(n, capacity - head);
        std::memcpy(dst, data.data()+head*stride, first*stride);
        std::memcpy(dst+first*stride, data.data(), (n-first)*stride);
        discard(n);
        return n;
    }
};
