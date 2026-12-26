#pragma once
#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

namespace battery {
struct Levels {
    int left=-1, right=-1, box=-1;
    bool leftCharging=false, rightCharging=false, boxCharging=false;
    bool any() const { return left>=0 || right>=0 || box>=0; }
};
inline const wchar_t* model(uint8_t kind) {
    switch(kind) {
        case 0x02:return L"AirPods";
        case 0x0F:return L"AirPods 2";
        case 0x13:return L"AirPods 3";
        case 0x19:case 0x1B:return L"AirPods 4";
        case 0x0E:return L"AirPods Pro";
        case 0x14:case 0x24:return L"AirPods Pro 2";
        case 0x27:return L"AirPods Pro 3";
        default:return nullptr;
    }
}
// The Windows manufacturer buffer excludes the two-byte Apple company ID.
// Read only the public proximity-pairing battery fields. Reserved nibbles
// (including a closed case's 0xF) do not represent a flat battery.
inline Levels decode(const uint8_t* b,size_t n) {
    if(!b || n<27 || b[0]!=0x07 || b[1]!=0x19 || b[4]!=0x20 || !model(b[3])) return {};
    auto pct=[](int v){return v<=10 ? 10*v : -1;};
    // Both the low percentage nibble and bit 4 describe the transmitting
    // AirPod. It can change sides between consecutive announcements.
    const bool leftTransmits=(b[5]&0x20)!=0;
    const int low=pct(b[6]&15), high=pct(b[6]>>4);
    Levels levels{leftTransmits?low:high,leftTransmits?high:low,pct(b[7]&15)};
    levels.leftCharging=levels.left>=0 && (b[7] & (leftTransmits?0x10:0x20));
    levels.rightCharging=levels.right>=0 && (b[7] & (leftTransmits?0x20:0x10));
    levels.boxCharging=levels.box>=0 && (b[7]&0x40);
    return levels;
}

struct Signal {
    uint64_t address=0;
    uint8_t kind=0;
    int strength=0;
    Levels charge;
    uint64_t time=0;
    int lid=-1;
    int outside=-1; // bit 0 left, bit 1 right, -1 if position is unknown
};
using Signals=std::vector<Signal>;
// Link only by explicit selection, never automatically by model or proximity.
// A rotating address needs a fresh selection. No identities are saved to disk.
class Links {
    struct Link {std::wstring output; uint64_t address; uint8_t kind; std::wstring name; int row; bool powerOnly;};
    std::vector<Link> links;
public:
    uint64_t address(const std::wstring& output) const {
        for(auto& l:links) if(l.output==output) return l.address;
        return 0;
    }
    void forget(const std::wstring& output) {
        links.erase(std::remove_if(links.begin(),links.end(),
            [&](const Link& l){return l.output==output;}),links.end());
    }
    bool assign(const std::wstring& output,const Signal& s,const std::wstring& name={},int row=-1,
                bool powerOnly=false) {
        if(output.empty() || !s.address || !model(s.kind)) return false;
        for(auto& l:links) if(l.output!=output && l.address==s.address) return false;
        forget(output);
        links.push_back({output,s.address,s.kind,name,row,powerOnly});
        return true;
    }
    bool temporary(const std::wstring& id) const {
        for(auto& l:links) if(l.output==id) return l.powerOnly;
        return false;
    }
    // A user-assigned signal can outlive its audio endpoint in the case.
    // Preserve it only in an empty row, never on a new audio output.
    void arrange(const std::wstring (&active)[2]) {
        bool used[]={!active[0].empty(),!active[1].empty()};
        // A manual selection made without an endpoint belongs to its row
        // only. Reconfirm after an audio endpoint appears in that row.
        links.erase(std::remove_if(links.begin(),links.end(),[&](const Link& l){
            return l.powerOnly && (l.row<0 || l.row>1 || used[l.row]);
        }),links.end());
        for(auto& l:links) if(l.powerOnly) used[l.row]=true;
        for(auto& l:links) {
            if(l.powerOnly) continue;
            if(l.output==active[0]) l.row=0;
            else if(l.output==active[1]) l.row=1;
            else {
                if(l.row<0 || l.row>1 || used[l.row]) l.row=!used[0]?0:!used[1]?1:-1;
                if(l.row>=0) used[l.row]=true;
            }
        }
        links.erase(std::remove_if(links.begin(),links.end(),
            [](const Link& l){return l.row<0;}),links.end());
    }
    std::wstring standby(int row) const {
        for(auto& l:links) if(l.row==row) return l.output;
        return {};
    }
    std::wstring label(const std::wstring& output) const {
        for(auto& l:links) if(l.output==output) return l.name;
        return {};
    }
    std::wstring confirmedName(const Signal& signal) const {
        for(const auto& l:links)
            if(l.address==signal.address && l.kind==signal.kind) return l.name;
        return {};
    }
    bool hasModel(uint8_t kind) const {
        for(const auto& l:links) if(l.kind==kind) return true;
        return false;
    }
    Levels read(const std::wstring& output,const Signals& readings) const {
        for(auto& l:links) if(l.output==output)
            for(auto& s:readings) if(l.address==s.address && l.kind==s.kind) return s.charge;
        return {};
    }
};
class Nearby {
    Signals latest;
public:
    void put(Signal s) {
        if(!s.address || !model(s.kind)) return;
        for(auto& entry:latest) if(entry.address==s.address) {
            if(entry.time<=s.time) entry=s;
            return;
        }
        if(latest.size()>=16) {
            auto oldest=std::min_element(latest.begin(),latest.end(),
                [](const Signal& a,const Signal& b){return a.time<b.time;});
            latest.erase(oldest);
        }
        latest.push_back(s);
    }
    Signals snapshot(uint64_t now,bool withLid=false) {
        latest.erase(std::remove_if(latest.begin(),latest.end(),
            [&](const Signal& s){return now>=s.time && now-s.time>=30000;}),latest.end());
        Signals result;
        for(const auto& item:latest)
            if(item.charge.any() || (withLid && item.lid>=8)) result.push_back(item);
        std::sort(result.begin(),result.end(),[](auto& a,auto& b){return a.strength>b.strength;});
        return result;
    }
};
}
