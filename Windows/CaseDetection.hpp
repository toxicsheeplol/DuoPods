#pragma once
#include "Battery.hpp"

namespace battery {
// The low three bits count openings modulo eight. Bit 3 is set on closure.
// Once the earbuds leave their wells, the lid byte can be stale.
inline int lidMessage(const uint8_t* b,size_t n) {
    if(!b || n<27 || b[0]!=7 || b[1]!=25 || b[2]!=1 || !model(b[3]) ||
       b[4]!=0x20 || !(b[5]&0x54) || b[5]==255 || b[8]==255) return -1;
    return b[8]&15;
}

// Charging can end with both pods still docked. Resolve the transmitter
// and its peer from the position byte, independent of charging or level.
inline int budsOut(const uint8_t* b,size_t n) {
    if(!b || n<27 || b[0]!=7 || b[1]!=25 || b[2]!=1 || !model(b[3]) ||
       b[4]!=0x20 || b[5]==255) return -1;
    const int status=b[5], sender=(status&0x20)?1:2;
    if(status&4) return 0;
    if(status&0x40) return 3-sender;
    if(status&0x10) return sender;
    switch(status&15) {
        case 2:return sender;
        case 1:case 3:case 9:case 10:case 11:return 3;
        default:return -1;
    }
}

enum class Action {none,show,refresh,move,close};
constexpr uint64_t cardDuration=8000;

// Only the explicit preview may show a nearby unassigned device.
template<class PairedFamily>
std::wstring openCaseTitle(const Signal& item,const Links& links,uint64_t now,PairedFamily pairedFamily,
                           bool automatic=false) {
    if(!item.address || !model(item.kind) || (item.lid<0 && (!automatic || item.outside<0)) || item.lid>=8 ||
        item.strength>=0 || !item.charge.any() || item.time>now || now-item.time>2500) return {};
    const auto assigned=links.confirmedName(item);
    if(!assigned.empty()) return item.strength>=-74?assigned:std::wstring();
    if(automatic) return {};
    const bool pro=item.kind==0x0e || item.kind==0x14 || item.kind==0x24 || item.kind==0x27;
    if(item.strength< -58 || (!links.hasModel(item.kind) && !pairedFamily(pro))) return {};
    return std::wstring(model(item.kind))+L" · In der Nähe";
}

// Keep successive state changes even if the UI is busy drawing a frame.
// Ordinary battery snapshots still need only the most recent signal.
class LidInbox {
    Signals pending;
public:
    bool put(const Signal& value) {
        if((value.lid<0 && value.outside<0) || value.outside>3 || value.lid>15 || !value.address || !model(value.kind) ||
            (value.lid<8 && !value.charge.any())) return false;
        for(auto it=pending.rbegin();it!=pending.rend();++it) {
            if(it->address!=value.address || it->kind!=value.kind) continue;
            if(it->time>=value.time) return false;
            if(it->lid!=value.lid || it->outside!=value.outside) break;
            *it=value;
            return false;
        }
        const bool notify=pending.empty();
        if(pending.size()>=48) pending.erase(pending.begin());
        pending.push_back(value);
        return notify;
    }
    Signals take() {
        Signals result;
        result.swap(pending);
        return result;
    }
};

class LidHistory {
    struct Entry {
        uint64_t address=0;
        uint8_t kind=0;
        int previous=-1;
        int outside=-1;
        uint64_t observed=0, shown=0;
    };
    std::vector<Entry> recent;
    uint64_t enabledAt=0;
public:
    void reset(uint64_t now) {recent.clear();enabledAt=now;}
    Action receive(const Signal& item,uint64_t now,int* from=nullptr) {
        if((item.lid<0 && item.outside<0) || item.outside>3 || item.lid>15 || !item.address || !model(item.kind) ||
            item.time<enabledAt || now<item.time || now-item.time>2500) return Action::none;
        recent.erase(std::remove_if(recent.begin(),recent.end(),
            [&](const Entry& e){return e.previous<8 && now>=e.observed && now-e.observed>90000;}),recent.end());
        auto hit=std::find_if(recent.begin(),recent.end(),[&](const Entry& e) {
            return e.address==item.address && e.kind==item.kind;
        });
        if(hit==recent.end()) {
            // A closed case can stay silent for hours. Bound the cache even
            // if Bluetooth addresses change within the same session.
            if(recent.size()>=24) recent.erase(std::min_element(recent.begin(),recent.end(),
                [](const Entry& a,const Entry& b){return a.observed<b.observed;}));
            recent.push_back({item.address,item.kind});
            hit=recent.end()-1;
        }
        if(item.time<=hit->observed) return Action::none;
        int prior=hit->previous;
        hit->observed=item.time;
        if(item.lid>=8) {
            hit->previous=item.lid;
            hit->shown=0;
            hit->outside=item.outside;
            return prior>=8?Action::none:Action::close;
        }
        if(!item.charge.any() || (prior>=8 && item.lid<0)) return Action::none;
        const int before=hit->outside;
        if(item.outside>=0) hit->outside=item.outside;
        if(item.lid>=0) hit->previous=item.lid;
        // Consume a distant opening even though it cannot display a card.
        // Getting closer later must not replay that transition.
        if(item.strength< -74 || item.strength>=0) return Action::none;
        const bool active=hit->shown && now-hit->shown<cardDuration;
        if(active && prior>=0 && prior<8 && before>=0 && hit->outside!=before) {
            if(from) *from=before;
            hit->shown=item.time;
            return Action::move;
        }
        // Only a closed-to-open transition on this same address and model
        // can start an episode. A counter change or first report is silent.
        if(prior>=8 && item.lid>=0 && item.lid<8 && item.time-enabledAt>=1200) {
            hit->shown=item.time;
            return Action::show;
        }
        return active?Action::refresh:Action::none;
    }
};
}
