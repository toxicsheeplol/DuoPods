#pragma once
#include <bluetoothapis.h>
#include "CaseDetection.hpp"
#include "CaseMotion.hpp"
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

// Keep decoded sheets only while a card is playing. Concurrent cards
// share the same pixels, including during a reversal.
struct Sheet {
    std::vector<BYTE> pixels;
    int width=0;
    static std::shared_ptr<Sheet> load(motion::Clip clip) {
        static std::weak_ptr<Sheet> opening,closing;
        const bool open=clip==motion::Clip::opening;
        auto& cache=open?opening:closing;
        if(auto held=cache.lock()) return held;
        ComPtr<IStream> stream;
        std::unique_ptr<Image> png;
        loadArt(GetModuleHandleW(nullptr),open?103:104,stream,png);
        const int w=open?motion::width:motion::closeWidth;
        const int h=open?motion::height:motion::closeHeight;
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
    void paint(Graphics& g,motion::Frame f,const RectF& bounds) {
        auto first=pixels.data()+4*(f.y()*width+f.x());
        Bitmap cell(motion::tile,motion::tile,width*4,PixelFormat32bppPARGB,first);
        g.DrawImage(&cell,bounds);
    }
};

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
    std::shared_ptr<Sheet> opening,closingSheet;
    motion::Track animation;
    float lastOpacity=1,lastOffset=0,fromOpacity=0,fromOffset=14;
    motion::Frame frame{motion::frameCount-1};
    BYTE* pixels=nullptr;
    std::vector<BYTE> background;
    INT startX=0,startY=0,box=0;
    void saveBackground() {
        startX=INT((pad+93)*dpi); startY=INT((pad+40)*dpi);
        box=INT(std::ceil(150*dpi));
        background.resize(box*box*4);
        for(int i=0;i<box;++i)
            std::memcpy(&background[i*box*4],pixels+((startY+i)*size.cx+startX)*4,box*4);
    }
    void drawProduct() {
        if(!pixels) return;
        if(!background.empty()) for(int i=0;i<box;++i)
            std::memcpy(pixels+((startY+i)*size.cx+startX)*4,&background[i*box*4],box*4);
        Bitmap scene(size.cx,size.cy,size.cx*4,PixelFormat32bppPARGB,pixels);
        Graphics g(&scene);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
        g.ScaleTransform(dpi,dpi);g.TranslateTransform(float(pad),float(pad));
        const RectF area(95,42,146,146);
        auto& sheet=frame.clip==motion::Clip::opening?opening:closingSheet;
        if(sheet) sheet->paint(g,frame,area);
        else if(caseArt) g.DrawImage(caseArt.get(),area);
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
        const bool loading[]={levels.leftCharging,levels.rightCharging,levels.boxCharging};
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
        opening.reset();
        closingSheet.reset();
        std::vector<BYTE>().swap(background);
    }
    bool play(motion::Clip target,motion::Frame start) {
        animation.start(target,start);
        opening=animation.opening?Sheet::load(motion::Clip::opening):nullptr;
        closingSheet=animation.closing?Sheet::load(motion::Clip::closing):nullptr;
        if((animation.opening && !opening) || (animation.closing && !closingSheet)) {
            endTrack();
            return false;
        }
        frame=animation.at(0);
        return true;
    }
    void hide() {
        if(window) {KillTimer(window,1); KillTimer(window,2); ShowWindow(window,SW_HIDE);}
        visible=false;closing=0;address=0;name.clear();levels={};release();
        endTrack();
    }
    void dismiss(bool fold=true) {
        if(!visible || closing) return;
        KillTimer(window,1);
        if(!motion()) {hide();return;}
        fromOpacity=lastOpacity; fromOffset=lastOffset;
        // A timeout does not mean the lid closed. Fade the current pixels.
        if(!fold) endTrack();
        else if(play(motion::Clip::closing,frame)) render();
        closing=GetTickCount64();
        if(!SetTimer(window,2,16,nullptr)) hide();
    }
    void step() {
        if(!visible) return;
        const auto now=GetTickCount64();
        const uint64_t elapsed=now-(closing?closing:appeared);
        const auto length=animation.length();
        if(animation.size) {
            const auto next=animation.at(elapsed);
            if(!(frame==next)) {frame=next; drawProduct();}
        }
        const auto entering=closing?std::min(elapsed,length):elapsed;
        const float p=std::min(1.f,entering/230.f);
        const float rest=(1-p)*(1-p)*(1-p);
        const float opacity=1-(1-fromOpacity)*rest;
        const float offset=fromOffset*rest;
        if(closing && elapsed>=length) {
            if(elapsed-length>=motion::fadeDuration) {hide();return;}
            const float fade=motion::fadeProgress(elapsed-length);
            draw(opacity*(1-fade),offset+8*fade);
        } else {
            draw(opacity,offset);
            if(!closing && p>=1 && elapsed>=length) {
                KillTimer(window,2);
                endTrack();
                frame={motion::frameCount-1};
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
        case WM_TIMER:
            // A timer already in the queue can belong to a previous gesture.
            if(wp==1 && entry->visible && !entry->closing) {
                const auto age=GetTickCount64()-entry->appeared;
                if(age>=battery::cardDuration || !SetTimer(hwnd,1,UINT(battery::cardDuration-age),nullptr))
                    entry->dismiss(false);
            }
            if(wp==2) entry->step();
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
void present(uint64_t id,const wstring& name,const battery::Levels& levels) {
    if(suspended) return;
    Card* entry=nullptr;
    for(auto& c:cards) if(c.visible && c.address==id) entry=&c;
    const bool resume=entry && entry->closing;
    if(!entry) for(auto& c:cards) if(!c.visible) {entry=&c;break;}
    if(!entry) for(auto& c:cards) if(c.closing) {entry=&c;break;}
    if(!entry) entry=cards[0].appeared<cards[1].appeared?&cards[0]:&cards[1];
    if(resume) {
        KillTimer(entry->window,2);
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
    const auto start=resume && entry->animation.size?entry->frame:motion::Frame{};
    if(!animate || !entry->play(motion::Clip::opening,start)) {
        entry->endTrack();
        entry->frame={motion::frameCount-1};
    }
    entry->fromOpacity=!animate?1.f:(resume?entry->lastOpacity:0.f);
    entry->fromOffset=!animate?0.f:(resume?entry->lastOffset:14.f);
    layout(entry);
    entry->appeared=GetTickCount64();
    entry->draw(entry->fromOpacity,entry->fromOffset);
    ShowWindow(entry->window,SW_SHOWNOACTIVATE);
    if(animate && !SetTimer(entry->window,2,16,nullptr)) {
        entry->endTrack(); entry->frame={motion::frameCount-1}; entry->render(); entry->draw(1,0);
    }
    if(!SetTimer(entry->window,1,UINT(battery::cardDuration),nullptr)) entry->hide();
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
        if(item.lid<0) continue;
        const auto title=battery::openCaseTitle(item,links,now,pairedFamily);
        if(item.lid<8 && title.empty()) continue;
        switch(history.receive(item,now)) {
            case battery::Action::show:{
                present(item.address,title,item.charge);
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
                for(auto& c:cards) if(c.visible && c.address==item.address) c.dismiss();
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
        present(id,title,levels);++shown;
    }
    // Keep an eligible, unassigned open case visible if the menu action
    // follows the automatic card. Do not transfer a rotated address to a row.
    for(const auto& item:signals) {
        if(shown>=2) break;
        if(!links.confirmedName(item).empty()) continue;
        const auto title=battery::openCaseTitle(item,links,GetTickCount64(),pairedFamily);
        if(!title.empty()) {present(item.address,title,item.charge);++shown;}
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
