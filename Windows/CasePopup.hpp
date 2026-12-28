#pragma once
#include <bluetoothapis.h>
#include "CaseDetection.hpp"
#include "CaseMotion.hpp"
#include "FrameClock.hpp"
#include <cstring>

// Included after the tray drawing helpers so color, fonts, glyphs and DPI
// behavior are shared. The card never touches the audio engine or activates
// the application.
namespace cases {
constexpr int cardWidth=336, cardHeight=286, pad=20;
constexpr wchar_t className[]=L"DuoPods.CaseCard";
constexpr wchar_t settingsKey[]=L"Software\\DuoPods";
bool enabled=true, suspended=false;
battery::LidHistory history;
uint64_t restartAt=0;
constexpr uint64_t demoID=UINT64_MAX; // outside the Bluetooth address space

// Keep decoded sheets only while a card is playing. Concurrent cards
// share the same pixels, including during a reversal.
struct Sheet {
    std::vector<BYTE> pixels;
    int width=0;
    static std::shared_ptr<Sheet> load(motion::Clip clip) {
        static std::array<std::weak_ptr<Sheet>,4> slots;
        auto& cache=slots[int(clip)];
        if(auto held=cache.lock()) return held;
        ComPtr<IStream> stream;
        std::unique_ptr<Image> png;
        loadArt(GetModuleHandleW(nullptr),103+int(clip),stream,png);
        const int w=motion::sheetWidth(clip);
        const int h=motion::sheetHeight(clip);
        if(!png || png->GetWidth()!=UINT(w) || png->GetHeight()!=UINT(h)) return {};
        auto sheet=std::make_shared<Sheet>();
        sheet->width=w;
        sheet->pixels.resize(w*h*4);
        Bitmap atlas(w,h,w*4,PixelFormat32bppPARGB,sheet->pixels.data());
        Graphics g(&atlas);
        g.SetCompositingMode(CompositingModeSourceCopy);
        if(g.DrawImage(png.get(),0,0,w,h)!=Ok) return {};
        cache=sheet;
        return sheet;
    }
    void copyHalf(BYTE* row,motion::Frame f,int side) const {
        const int half=motion::cellWidth(f.clip)/2;
        const BYTE* src=pixels.data()+4*(f.y()*width+f.x()+side*half);
        BYTE* dst=row+4*(side?300:300-half);
        for(int i=0;i<300;++i) {
            std::memcpy(dst+i*600*4,src+i*width*4,half*4);
        }
    }
};

struct Card;
void advanceDemo(Card& card);
struct Card {
    HWND window=nullptr;
    uint64_t address=0;
    wstring name;
    battery::Levels levels;
    float dpi=1.f;
    int x=0,y=0;
    bool visible=false;
    uint64_t appeared=0, closing=0;
    HDC layer=nullptr;
    HBITMAP image=nullptr;
    HGDIOBJ original=nullptr;
    SIZE size{};
    std::array<std::shared_ptr<Sheet>,4> sheets;
    std::vector<BYTE> product;
    int outside=0,demoStep=0;
    uint64_t demoStart=0;
    motion::Track animation;
    FrameClock clock;
    float lastOpacity=1,lastOffset=0,fromOpacity=0,fromOffset=14;
    motion::Frame frame{motion::frameCount-1};
    BYTE* pixels=nullptr;
    std::vector<BYTE> background;
    INT startX=0,startY=0,box=0,boxWidth=0;
    void saveBackground() {
        startX=INT((pad+20)*dpi); startY=INT((pad+40)*dpi);
        box=INT(std::ceil(150*dpi));
        boxWidth=INT(std::ceil(296*dpi));
        background.resize(boxWidth*box*4);
        for(int i=0;i<box;++i)
            std::memcpy(&background[i*boxWidth*4],pixels+((startY+i)*size.cx+startX)*4,boxWidth*4);
    }
    void drawProduct() {
        if(!pixels) return;
        if(!background.empty()) for(int i=0;i<box;++i)
            std::memcpy(pixels+((startY+i)*size.cx+startX)*4,&background[i*boxWidth*4],boxWidth*4);
        Bitmap scene(size.cx,size.cy,size.cx*4,PixelFormat32bppPARGB,pixels);
        Graphics g(&scene);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
        g.ScaleTransform(dpi,dpi);g.TranslateTransform(float(pad),float(pad));
        const RectF area(95,42,146,146);
        const RectF wide(22,42,292,146);
        if(animation.size) {
            // Assemble at source resolution to avoid a hairline at the centre.
            product.assign(600*300*4,0);
            for(int side=0;side<2;++side) {
                const auto f=frame.source(side!=0);
                sheets[int(f.clip)]->copyHalf(product.data(),f,side);
            }
            Bitmap image(600,300,600*4,PixelFormat32bppPARGB,product.data());
            g.DrawImage(&image,wide);
        } else if(outside && restArt) {
            g.DrawImage(restArt.get(),wide,0.f,float(300*(outside-1)),600.f,300.f,UnitPixel);
        } else if(caseArt) g.DrawImage(caseArt.get(),area);
        else if(pods) g.DrawImage(pods.get(),RectF(86,60,164,109));
    }
    void release() {
        if(layer && original) SelectObject(layer,original);
        if(image) DeleteObject(image);
        if(layer) DeleteDC(layer);
        original=nullptr;image=nullptr;layer=nullptr;pixels=nullptr;
        background.clear();
    }
    void render() {
        release();
        size={LONG(std::ceil((cardWidth+pad*2)*dpi)),LONG(std::ceil((cardHeight+pad*2)*dpi))};
        BITMAPINFO info{};
        info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth=size.cx;
        info.bmiHeader.biHeight=-size.cy;
        info.bmiHeader.biPlanes=1;
        info.bmiHeader.biBitCount=32;
        info.bmiHeader.biCompression=BI_RGB;
        void* data=nullptr;
        layer=CreateCompatibleDC(nullptr);
        image=CreateDIBSection(layer,&info,DIB_RGB_COLORS,&data,nullptr,0);
        if(!image || !layer || !data) {release();return;}
        original=SelectObject(layer,image);
        pixels=static_cast<BYTE*>(data);
        renderBase();
        if(animation.size) saveBackground();
        drawProduct();
    }
    void renderBase() {
        Bitmap scene(size.cx,size.cy,size.cx*4,PixelFormat32bppPARGB,pixels);
        Graphics g(&scene);
        g.Clear(Color(0,0,0,0));
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
        g.ScaleTransform(dpi,dpi);
        g.TranslateTransform(float(pad),float(pad));
        for(int p=13;p>0;--p)
            rounded(g,Color(BYTE(1+(13-p)/2),10,18,40),-p,-p+5,cardWidth+2*p,cardHeight+2*p,27+p);
        const auto face=dark?Color(34,36,43):Color(248,250,255);
        rounded(g,dark?Color(66,69,77):Color(255,255,255),0,0,cardWidth,cardHeight,27);
        rounded(g,face,1,1,cardWidth-2,cardHeight-2,26);
        SolidBrush glow(dark?Color(3,105,161,255):Color(4,108,159,240));
        for(int i=0;i<14;++i) {
            float radius=91.f-5*i;
            g.FillEllipse(&glow,168.f-1.42f*radius,106.f-radius,radius*2.84f,radius*2);
        }
        label(g,name,44,12,248,32,18,textColor,true,StringAlignmentCenter);
        rounded(g,dark?Color(62,64,70):Color(230,233,238),296,16,24,24,12);
        Pen xMark(gray,1.9f);
        xMark.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
        g.DrawLine(&xMark,304,24,312,32);g.DrawLine(&xMark,312,24,304,32);
        const int values[]={levels.left,levels.right,levels.box};
        const int waiting=outside|frame.unseated();
        const bool loading[]={levels.leftCharging && !(waiting&1),
                              levels.rightCharging && !(waiting&2),
                              levels.boxCharging};
        const wchar_t* labels[]={L"Links",L"Rechts",L"Ladecase"};
        for(int k=0;k<3;++k) {
            const int x=70+98*k, y=211, v=values[k];
            Pen rail(track,3.f);
            g.DrawEllipse(&rail,x-16,y-16,32,32);
            if(v>0) {
                Pen ring(v<=10?red:(v<=20?Color(255,149,0):Color(48,196,91)),3.f);
                ring.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
                g.DrawArc(&ring,x-16,y-16,32,32,-90.f,3.6f*v);
            }
            podGlyph(g,k,x,y,v<0?gray:textColor);
            batteryValue(g,x,y+30,v,loading[k],true);
            label(g,labels[k],x-45,249,90,18,11.5f,gray,true,StringAlignmentCenter);
        }
    }
    void draw(float opacity,float offset) {
        if(!layer || !window) return;
        lastOpacity=opacity; lastOffset=offset;
        POINT origin{},position{x,y+LONG(std::lround(offset*dpi))};
        BLENDFUNCTION blend{AC_SRC_OVER,0,BYTE(std::clamp(opacity,0.f,1.f)*255.f),AC_SRC_ALPHA};
        UpdateLayeredWindow(window,nullptr,&position,&size,layer,&origin,0,&blend,ULW_ALPHA);
    }
    static bool motion() {
        BOOL animate=TRUE;
        return !SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animate,0) || animate;
    }
    void endTrack() {
        animation={};
        sheets={};
        std::vector<BYTE>().swap(product);
        std::vector<BYTE>().swap(background);
    }
    bool play(motion::Clip target,motion::Frame start) {
        animation.start(target,start,outside);
        for(size_t i=0;i<sheets.size();++i) {
            if(!animation.needed[i]) {sheets[i].reset();continue;}
            if(!sheets[i]) sheets[i]=Sheet::load(static_cast<motion::Clip>(i));
            if(!sheets[i]) {endTrack();return false;}
        }
        frame=animation.at(0);
        return true;
    }
    void hide() {
        clock.stop();
        if(window) {KillTimer(window,1); KillTimer(window,3); ShowWindow(window,SW_HIDE);}
        visible=false;closing=0;address=0;outside=0;demoStep=0;name.clear();levels={};release();
        endTrack();
    }
    void dismiss(bool fold=true,int finalMask=-1) {
        if(!visible || closing) return;
        clock.stop();
        KillTimer(window,1);
        KillTimer(window,3);
        if(finalMask>=0 && finalMask<=3) outside=finalMask;
        if(!motion()) {hide();return;}
        fromOpacity=lastOpacity; fromOffset=lastOffset;
        // A timeout does not mean the lid closed. Fade the current pixels.
        if(!fold) endTrack();
        else if(play(motion::Clip::closing,frame)) render();
        closing=GetTickCount64();
        if(!clock.begin(window)) hide();
    }
    void step() {
        uint64_t index,elapsed;
        if(!visible || !clock.tick(index,elapsed)) return;
        const auto length=animation.length();
        if(animation.size) {
            const auto next=animation.atFrame(index);
            if(!(frame==next)) {
                const int landed=frame.unseated() & ~next.unseated();
                frame=next;
                if(landed) render();
                else drawProduct();
            }
        }
        const auto entering=closing?std::min(elapsed,length):elapsed;
        const float p=std::min(1.f,entering/320.f);
        const float rest=(1-p)*(1-p)*(1-p)*(1+3*p);
        const float opacity=1-(1-fromOpacity)*rest;
        const float offset=fromOffset*rest;
        if(closing && index>=uint64_t(animation.size)) {
            const auto fading=elapsed>length?elapsed-length:0;
            if(fading>=motion::fadeDuration) {hide();return;}
            const float fade=motion::fadeProgress(fading);
            draw(opacity*(1-fade),offset+8*fade);
        } else {
            draw(opacity,offset);
            if(!closing && p>=1 && index>=uint64_t(animation.size)) {
                clock.stop();
                endTrack();
                frame=motion::Frame::rest(outside);
            }
        }
    }
};
Card cards[2];

LRESULT CALLBACK procedure(HWND hwnd,UINT msg,WPARAM wp,LPARAM lp) {
    auto entry=reinterpret_cast<Card*>(GetWindowLongPtrW(hwnd,GWLP_USERDATA));
    if(msg==WM_NCCREATE) {
        entry=static_cast<Card*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);
        SetWindowLongPtrW(hwnd,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(entry));
    }
    if(entry) switch(msg) {
        case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
        case WM_NCHITTEST: {
            if(entry->closing) return HTTRANSPARENT;
            POINT p={GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
            ScreenToClient(hwnd,&p);
            const float x=p.x/entry->dpi-pad,y=p.y/entry->dpi-pad;
            // Keep the decorative shadow transparent to the mouse.
            return x>=0 && y>=0 && x<cardWidth && y<cardHeight?HTCLIENT:HTTRANSPARENT;
        }
        case WM_LBUTTONUP: case WM_CLOSE: entry->dismiss();return 0;
        case FrameClock::ready: entry->step();return 0;
        case WM_TIMER:
            // A timer already in the queue can belong to a previous gesture.
            if(wp==1 && entry->visible && !entry->closing) {
                const auto age=GetTickCount64()-entry->appeared;
                if(age>=battery::cardDuration || !SetTimer(hwnd,1,UINT(battery::cardDuration-age),nullptr))
                    entry->dismiss(false);
            }
            if(wp==2) entry->step();
            if(wp==3 && entry->address==demoID && !entry->closing) advanceDemo(*entry);
            return 0;
        case WM_ERASEBKGND:return 1;
    }
    return DefWindowProcW(hwnd,msg,wp,lp);
}

void reset() {
    for(auto& c:cards) c.hide();
    history.reset(GetTickCount64());
}
void initialize(HINSTANCE instance) {
    WNDCLASSEXW wc{sizeof(wc)};
    wc.hInstance=instance;
    wc.lpfnWndProc=procedure;
    wc.lpszClassName=className;
    wc.hCursor=LoadCursorW(nullptr,IDC_HAND);
    if(!RegisterClassExW(&wc)) {enabled=false;return;}
    DWORD setting=1,size=sizeof(setting);
    RegGetValueW(HKEY_CURRENT_USER,settingsKey,L"CasePopup",RRF_RT_REG_DWORD,nullptr,&setting,&size);
    enabled=setting!=0;
    history.reset(GetTickCount64());
}
void destroy() {
    reset();
    for(auto& c:cards) if(c.window) {DestroyWindow(c.window);c.window=nullptr;}
}

void layout(Card* adding) {
    POINT pt;GetCursorPos(&pt);
    auto monitor=MonitorFromPoint(pt,MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{sizeof(info)};GetMonitorInfoW(monitor,&info);
    const auto r=info.rcWork;
    const int count=(cards[0].visible?1:0)+(cards[1].visible?1:0);
    const bool sideBySide=(r.right-r.left)>((2*cardWidth+54)*adding->dpi);
    int index=0;
    for(auto& c:cards) if(c.visible) {
        c.dpi=adding->dpi;
        if(!sideBySide && count>1) c.dpi=std::min(c.dpi,(r.bottom-r.top-48.f)/(2*cardHeight));
        const int dx=sideBySide?int((index-(count-1)*.5f)*(cardWidth+14)*c.dpi):0;
        const int dy=sideBySide?0:int(index*(cardHeight+14)*c.dpi);
        c.x=(r.left+r.right)/2+dx-int((cardWidth/2+pad)*c.dpi);
        c.y=r.bottom-dy-int((cardHeight+pad+26)*c.dpi);
        c.render();
        if(&c!=adding) c.draw(c.lastOpacity,c.lastOffset);
        ++index;
    }
}
void present(uint64_t id,const wstring& name,const battery::Levels& levels,int outside=0,int from=-1) {
    if(suspended) return;
    Card* entry=nullptr;
    for(auto& c:cards) if(c.visible && c.address==id) entry=&c;
    // A movement cannot create a card or undo a dismissal.
    if(from>=0 && (!entry || entry->closing)) return;
    const bool resume=entry && (entry->closing || from>=0);
    if(!entry) for(auto& c:cards) if(c.address==demoID && c.visible && cards[0].visible && cards[1].visible) entry=&c;
    if(!entry) for(auto& c:cards) if(!c.visible) {entry=&c;break;}
    if(!entry) for(auto& c:cards) if(c.closing) {entry=&c;break;}
    if(!entry) entry=cards[0].appeared<cards[1].appeared?&cards[0]:&cards[1];
    if(resume) {
        KillTimer(entry->window,1); entry->clock.stop();
        entry->closing=0;
    } else if(entry->visible) entry->hide();
    POINT pt;GetCursorPos(&pt);
    if(!entry->window) {
        entry->window=CreateWindowExW(WS_EX_LAYERED|WS_EX_NOACTIVATE|WS_EX_TOPMOST|WS_EX_TOOLWINDOW,
            className,L"DuoPods",WS_POPUP,pt.x,pt.y,1,1,nullptr,nullptr,GetModuleHandleW(nullptr),entry);
        if(!entry->window) return;
    }
    if(!resume) SetWindowPos(entry->window,HWND_TOPMOST,pt.x,pt.y,1,1,SWP_NOACTIVATE);
    entry->dpi=GetDpiForWindow(entry->window)/96.f;
    entry->address=id; entry->visible=true;entry->name=name;entry->levels=levels;
    SetWindowTextW(entry->window,name.c_str());
    palette();
    const bool animate=Card::motion();
    entry->outside=std::clamp(outside,0,3);
    const auto start=resume?entry->frame:(from>=0?motion::Frame::rest(from):
        (entry->outside?motion::Frame::held(35,motion::Clip::closing,entry->outside):motion::Frame{}));
    if(!animate || !entry->play(from>=0?motion::Clip::lift:motion::Clip::opening,start)) {
        entry->endTrack();
        entry->frame=motion::Frame::rest(entry->outside);
    }
    entry->fromOpacity=!animate?1.f:(resume?entry->lastOpacity:0.f);
    entry->fromOffset=!animate?0.f:(resume?entry->lastOffset:14.f);
    layout(entry);
    entry->appeared=GetTickCount64();
    entry->draw(entry->fromOpacity,entry->fromOffset);
    ShowWindow(entry->window,SW_SHOWNOACTIVATE);
    if(animate && !entry->clock.begin(entry->window)) {
        entry->endTrack(); entry->frame=motion::Frame::rest(entry->outside); entry->render(); entry->draw(1,0);
    }
    if(!SetTimer(entry->window,1,UINT(battery::cardDuration),nullptr)) entry->hide();
}

// Demonstration values are never sent to matching, battery or audio code.
void demonstrate() {
    present(demoID,L"AirPods Pro · Vorschau",{94,88,73,true,true,false});
    for(auto& c:cards) if(c.visible && c.address==demoID) {
        c.demoStart=GetTickCount64();
        c.demoStep=0;
        if(!SetTimer(c.window,3,1800,nullptr)) c.hide();
    }
}
void advanceDemo(Card& c) {
    constexpr uint64_t cue[]={1800,3000,4500,6000};
    constexpr int next[]={1,3,0};
    KillTimer(c.window,3);
    const auto age=GetTickCount64()-c.demoStart;
    if(age>=cue[3]) {c.dismiss();return;}
    if(age>=cue[c.demoStep]) {
        int step=c.demoStep;
        while(step<2 && age>=cue[step+1]) ++step;
        const int prior=c.outside;
        c.demoStep=step+1;
        present(demoID,c.name,c.levels,next[step],prior);
    }
    const auto now=GetTickCount64()-c.demoStart;
    if(c.visible && !SetTimer(c.window,3,UINT(cue[c.demoStep]>now?cue[c.demoStep]-now:1),nullptr)) c.hide();
}

bool compatible(const wstring& name,bool pro) {
    auto contains=[&](const wchar_t* text) {
        return FindStringOrdinal(FIND_FROMSTART,name.c_str(),-1,text,-1,TRUE)>=0;
    };
    return contains(L"AirPods") && !contains(L"Max") && contains(L"Pro")==pro;
}
// Obtain only two family-presence flags from the local list of paired classic
// audio devices. No active inquiry or association of rotating addresses.
bool pairedFamily(bool pro) {
    for(const auto& d:devices) if(d.airpods && compatible(d.name,pro)) return true;
    static uint64_t checked=0;
    static bool regular=false,professional=false;
    const auto now=GetTickCount64();
    if(!checked || now-checked>30000) {
        checked=now;
        regular=professional=false;
        BLUETOOTH_DEVICE_SEARCH_PARAMS query{};
        query.dwSize=sizeof(query);
        query.fReturnAuthenticated=TRUE;
        query.fReturnRemembered=TRUE;
        query.fIssueInquiry=FALSE;
        BLUETOOTH_DEVICE_INFO item{};item.dwSize=sizeof(item);
        if(auto search=BluetoothFindFirstDevice(&query,&item)) {
            do {
                if(item.fAuthenticated || item.fRemembered) {
                    professional|=compatible(item.szName,true);
                    regular|=compatible(item.szName,false);
                }
                item.dwSize=sizeof(item);
            } while(BluetoothFindNextDevice(search,&item));
            BluetoothFindDeviceClose(search);
        }
    }
    return pro?professional:regular;
}
bool equal(const battery::Levels& a,const battery::Levels& b) {
    return a.left==b.left && a.right==b.right && a.box==b.box &&
        a.leftCharging==b.leftCharging && a.rightCharging==b.rightCharging && a.boxCharging==b.boxCharging;
}
void tick() {
    if(!enabled || suspended) return;
    if(!scanner.available()) {
        const auto now=GetTickCount64();
        if(now>=restartAt) {
            scanner.stop();scanner.start(popup);
            restartAt=now+15000;
            history.reset(now);
        }
        return;
    }
    for(const auto& item:scanner.takeLids()) {
        const auto now=GetTickCount64();
        if(links.confirmedName(item).empty()) continue;
        const auto title=battery::openCaseTitle(item,links,now,pairedFamily,true);

        int from=-1;
        const auto action=history.receive(item,now,&from);
        if(item.lid<8 && title.empty()) continue;
        switch(action) {
            case battery::Action::move:
            case battery::Action::show:{
                present(item.address,title,item.charge,item.outside,from);
                break;
            }
            case battery::Action::refresh:
                for(auto& c:cards) if(c.visible && !c.closing && c.address==item.address &&
                    (c.name!=title || !equal(c.levels,item.charge))) {
                    if(c.name!=title) { c.name=title; SetWindowTextW(c.window,title.c_str()); }
                    c.levels=item.charge;c.render();c.draw(c.lastOpacity,c.lastOffset);
                }
                break;
            case battery::Action::close:
                for(auto& c:cards) if(c.visible && c.address==item.address) c.dismiss(true,item.outside);
                break;
            default:break;
        }
    }
}
void manual() {
    for(auto& c:cards) c.hide();
    updateBattery(true);
    int shown=0;
    for(int i=0;i<2;++i) {
        const auto output=batteryOutput(i);
        const auto id=links.address(output);
        if(!id) continue;
        const auto levels=links.read(output,signals);
        if(!levels.any()) continue;
        const auto title=pairAt(i)?pairAt(i)->name:links.label(output);
        int mask=0;
        for(const auto& item:signals) if(item.address==id && item.outside>=0 &&
            GetTickCount64()-item.time<=2500) mask=item.outside;
        present(id,title,levels,mask);++shown;
    }
    // Only the manual preview may include an unassigned nearby case.
    // Do not transfer a rotated address to a row.
    for(const auto& item:signals) {
        if(shown>=2) break;
        if(!links.confirmedName(item).empty()) continue;
        const auto title=battery::openCaseTitle(item,links,GetTickCount64(),pairedFamily);
        if(!title.empty()) {present(item.address,title,item.charge,item.outside);++shown;}
    }
    if(!shown) {
        // With no selection, leave the readings empty. Never invent data.
        present(0,L"AirPods",{});
    }
}
void toggle() {
    enabled=!enabled;
    DWORD setting=enabled?1:0;
    if(RegSetKeyValueW(HKEY_CURRENT_USER,settingsKey,L"CasePopup",REG_DWORD,&setting,sizeof(setting))!=ERROR_SUCCESS)
        error(L"Die Pop-up-Einstellung gilt nur bis zum nächsten Start.");
    reset();
    updateBattery(IsWindowVisible(popup));
}
}
