#include "Audio.hpp"
#include "Watcher.hpp"
#include "FrameClock.hpp"
#include "ControlMotion.hpp"
#include <windowsx.h>
#include <shellapi.h>
#include <gdiplus.h>
#include <cmath>

using namespace Gdiplus;
constexpr UINT WM_TRAY = WM_APP+1, WM_REOPEN = WM_APP+2;
constexpr int Width=382, Height=552;
const wchar_t* windowClass=L"DuoPods.Popup.v1";
HWND popup;
NOTIFYICONDATAW tray{};
UINT taskbar;
float scale = 1;
bool inMenu = false, running = false, stopping = false, globalMix = false;
int drag = -1, focus = -1, hover = -1;
ComPtr<IMMDeviceEnumerator> enumerator;
std::vector<Endpoint> devices;
wstring selected[2], preferred[2], primary, warning;
std::unique_ptr<AudioJob> job;
void redraw() { InvalidateRect(popup,nullptr,FALSE); }
void error(const wstring &msg) { warning=msg; redraw(); }
Endpoint* lookup(const wstring& id) {
    for(auto& d: devices) if(d.id==id) return &d;
    return nullptr;
}
Endpoint* pairAt(int i) { return lookup(selected[i]); }
bool dark = false;
Color ink, card, textColor, gray, blue, rule, track, red;
std::unique_ptr<Image> pods,caseArt,restArt;
ComPtr<IStream> iconStream,caseStream,restStream;
void loadArt(HINSTANCE app,int resource,ComPtr<IStream>& stream,std::unique_ptr<Image>& picture) {
    auto res=FindResourceW(app,MAKEINTRESOURCEW(resource),RT_RCDATA);
    if (!res) return;
    auto size=SizeofResource(app,res);
    auto bytes=LockResource(LoadResource(app,res));
    if (!bytes || !size || FAILED(CreateStreamOnHGlobal(nullptr,TRUE,&stream))) return;
    ULONG written=0;
    if (FAILED(stream->Write(bytes,size,&written)) || written!=size) return;
    LARGE_INTEGER zero{};
    if (FAILED(stream->Seek(zero,STREAM_SEEK_SET,nullptr))) return;
    picture.reset(Image::FromStream(stream.Get()));
    if(picture && picture->GetLastStatus()!=Ok) picture.reset();
}
void palette() {
    DWORD light=1, size=sizeof(light);
    RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
        L"AppsUseLightTheme", RRF_RT_REG_DWORD,nullptr,&light,&size);
    dark=light==0;
    ink=dark?Color(28,30,36):Color(243,245,249);
    card=dark?Color(53,57,65):Color(252,253,255);
    textColor=dark?Color(246,247,251):Color(29,29,31);
    gray=dark?Color(197,201,211):Color(94,99,110);
    blue=dark?Color(78,180,255):Color(0,93,207);
    rule=dark?Color(81,85,92):Color(225,227,233);
    track=dark?Color(86,91,99):Color(218,222,228);
    red=dark?Color(255,123,123):Color(201,29,35);
}
constexpr int rowEnd=446;
int rowHeight(int i) {return pairAt(i)?132:108;}
int rowStart(int i) {return rowEnd-rowHeight(1)-(i==0?rowHeight(0):0);}
namespace cases {extern bool enabled, suspended;}
battery::Links links;
battery::Scanner scanner;
battery::Signals signals;
bool batteryRequested=false;
wstring batteryOutput(int i) {return pairAt(i)?selected[i]:links.standby(i);}
void updateBattery(bool visible) {
    if(!visible) batteryRequested=false;
    if(!cases::suspended && (cases::enabled || (visible && (batteryRequested || !batteryOutput(0).empty() || !batteryOutput(1).empty())))) {
        scanner.start(popup);
        if(visible) signals=scanner.snapshot(); else signals.clear();
    } else {
        scanner.stop();
        signals.clear();
    }
}
wstring percent(int n) {return n<0?L"–":std::to_wstring(n)+L" %";}
wstring menuReading(int n,bool charging) {return percent(n)+(charging?L" ⚡︎":L"");}
void batteryMenu(int i) {
    const auto output=batteryOutput(i);
    batteryRequested=true;
    const auto name=pairAt(i)?pairAt(i)->name:links.label(output);
    updateBattery(true);
    const auto assigned=links.address(output), other=links.address(batteryOutput(1-i));
    const auto nearby=signals;
    HMENU m=CreatePopupMenu();
    AppendMenuW(m,MF_GRAYED,0,i?L"Akkus für Paar 2 zuordnen":L"Akkus für Paar 1 zuordnen");
    AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    if(!scanner.available())
        AppendMenuW(m,MF_GRAYED,0,L"Bluetooth LE ist nicht verfügbar.");
    else if(nearby.empty())
        AppendMenuW(m,MF_GRAYED,0,L"Case nah am PC öffnen und erneut klicken.");
    else {
        AppendMenuW(m,MF_GRAYED,0,L"Nur das passende Case öffnen · ungefähre Werte");
        for(size_t k=0;k<nearby.size();++k) {
            const auto& s=nearby[k];
            const auto& c=s.charge;
            wstring line=battery::model(s.kind);
            line+=L"   ·   L "+menuReading(c.left,c.leftCharging)+L"   R "+menuReading(c.right,c.rightCharging);
            line+=L"   Case "+menuReading(c.box,c.boxCharging);
            line+=L"   ·   "+std::to_wstring(s.strength)+L" dBm";
            UINT flags=MF_STRING;
            if(assigned==s.address) flags|=MF_CHECKED;
            if(other==s.address) {flags|=MF_GRAYED;line+=L"   ✓";}
            AppendMenuW(m,flags,100+k,line.c_str());
        }
    }
    AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    AppendMenuW(m,MF_STRING,1,L"Erneut suchen");
    if(assigned) AppendMenuW(m,MF_STRING,2,L"Zuordnung lösen");
    POINT at={LONG(36*scale),LONG((rowStart(i)+83)*scale)};
    ClientToScreen(popup,&at);
    inMenu=true;
    int id=TrackPopupMenu(m,TPM_RETURNCMD|TPM_NONOTIFY,at.x,at.y,0,popup,nullptr);
    DestroyMenu(m); inMenu=false;
    if(id==1) scanner.stop();
    if(id==2) links.forget(output);
    if(id>=100 && size_t(id-100)<nearby.size()) {
        auto current=scanner.snapshot();
        const auto& requested=nearby[id-100];
        for(auto& s:current) if(s.address==requested.address && s.kind==requested.kind) {
            if(output.empty() || links.temporary(output)) {
                links.assign(L"battery-row-"+std::to_wstring(i),s,battery::model(s.kind),i,true);
            } else links.assign(output,s,name,i);
        }
    }
    updateBattery(IsWindowVisible(popup));
    redraw();
}
bool distinct() { return pairAt(0) && pairAt(1) && !pairAt(0)->same(*pairAt(1)); }
bool correctOutput() { return !primary.empty() && selected[0]==primary; }
void updateTray() {
    wcscpy_s(tray.szTip,running ? L"DuoPods · Teilen aktiv" : L"DuoPods");
    Shell_NotifyIconW(NIM_MODIFY,&tray);
}
void stopJob() {
    if (job) { stopping=true; SetEvent(job->stop); redraw(); }
}
void refresh() {
    if (drag>=0 || inMenu) return;
    auto last = selected[0], lastSecond = selected[1];
    primary = defaultOutput(enumerator.Get());
    devices = outputs(enumerator.Get());
    if(job) {
        if(!stopping && (!correctOutput() || !distinct())) {
            error(L"Ausgabe gewechselt oder Verbindung verloren. Prüfe beide Paare.");
            stopJob();
        }
    } else {
        Endpoint* first = lookup(primary);
        if (!first || (!first->airpods && first->id!=preferred[0] && first->id!=preferred[1]))
            first=lookup(preferred[0]);
        if (!first) for(auto& d:devices) if(d.airpods) {first=&d;break;}
        selected[0]=first?first->id:L"";
        Endpoint* second=lookup(preferred[1]);
        if (first && second && first->same(*second)) second=lookup(preferred[0]);
        if (!second || (first && first->same(*second))) {
            second=nullptr;
            for(auto& d:devices) if(d.airpods && first && !first->same(d)) {second=&d;break;}
        }
        selected[1]=second?second->id:L"";
        if((last!=selected[0] || lastSecond!=selected[1]) && distinct()) warning.clear();
    }
    for(auto& old:{last,lastSecond})
        if(old!=selected[0] && old!=selected[1] && lookup(old)) links.forget(old);
    links.arrange(selected);
    updateBattery(IsWindowVisible(popup));
    redraw();
}
void settings(bool sound) {
    const auto url = sound ? L"ms-settings:sound" : L"ms-settings:bluetooth";
    if((INT_PTR)ShellExecuteW(popup,L"open",url,nullptr,nullptr,SW_SHOW)<=32)
        error(L"Öffne die Windows-Einstellungen für Bluetooth und Sound.");
}
void action() {
    if(job) { stopJob(); return; }
    refresh();
    if(!distinct()) { settings(false); return; }
    if(!correctOutput()) { settings(true); return; }
    warning.clear();
    preferred[0]=selected[0]; preferred[1]=selected[1];
    job=std::make_unique<AudioJob>(popup,selected[0],selected[1]);
    if(!job->start()) { job.reset(); error(L"Der Audiodienst konnte nicht starten."); }
    redraw();
}
void menu(int i) {
    if(job) return;
    HMENU m=CreatePopupMenu();
    for(size_t k=0;k<devices.size();k++) {
        auto& d=devices[k];
        UINT flags=MF_STRING;
        if(selected[i]==d.id) flags|=MF_CHECKED;
        if(pairAt(1-i) && d.same(*pairAt(1-i))) flags|=MF_GRAYED;
        wstring display = d.name;
        if(std::count_if(devices.begin(),devices.end(),[&](const auto& a){return d.name==a.name;})>1)
            display+=L" · "+std::to_wstring(k+1);
        if(primary==d.id) display+=L"  (Standard)";
        for(size_t p=0;(p=display.find('&',p))!=wstring::npos;p+=2) display.insert(p,L"&");
        AppendMenuW(m,flags,100+k,display.c_str());
    }
    if(!devices.empty()) AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    AppendMenuW(m,MF_STRING,1,L"Bluetooth öffnen …");
    AppendMenuW(m,MF_STRING,2,L"Soundeinstellungen …");
    POINT at={LONG(40*scale),LONG((rowStart(i)+40)*scale)};
    ClientToScreen(popup,&at);
    inMenu=true;
    int id=TrackPopupMenu(m,TPM_RETURNCMD|TPM_NONOTIFY,at.x,at.y,0,popup,nullptr);
    DestroyMenu(m); inMenu=false;
    if(id==1 || id==2) settings(id==2);
    if(id>=100 && size_t(id-100)<devices.size()) {
        preferred[0]=selected[0]; preferred[1]=selected[1];
        preferred[i]=devices[id-100].id;
        if(i==0 && preferred[0]!=primary) {
            // Remember the choice until Windows switches, including renamed headphones.
            selected[0]=preferred[0];
            settings(true);
        } else refresh();
    }
}
wstring hint() {
    if(!warning.empty()) return warning;
    if(hover==10 || hover==11) return L"Klicke auf die Ringe, um die Akkus zuzuordnen.";
    if(stopping) return L"Teilen wird beendet …";
    if(running) return globalMix ? L"Audio aller Apps wird geteilt" :
        L"Gerätemodus aktiv. Je nach Treiber ändert Paar 1 auch die Lautstärke von Paar 2.";
    if(job) return L"Audioausgabe wird eingerichtet …";
    if(!distinct()) return pairAt(0)||pairAt(1) ? L"Verbinde noch ein Paar über Bluetooth." :
        L"Verbinde zwei AirPods-Paare über Bluetooth.";
    if(!correctOutput()) return L"Lege Paar 1 in den Soundeinstellungen als Standardausgabe fest.";
    return L"Bereit, den Ton aller Apps zu teilen.";
}
wstring caption() {
    if(stopping) return L"Teilen wird beendet …";
    if(running) return L"Teilen beenden";
    if(job) return L"Abbrechen";
    if(!distinct()) return L"Bluetooth öffnen";
    return correctOutput() ? L"Gemeinsam hören" : L"Soundeinstellungen öffnen";
}
void rounded(Graphics& g, Color c, float x,float y,float w,float h,float r) {
    float d=std::min({w,h,r*2});
    if(d<=0) return;
    GraphicsPath path;
    path.AddArc(x,y,d,d,180.f,90.f);path.AddArc(x+w-d,y,d,d,270.f,90.f);
    path.AddArc(x+w-d,y+h-d,d,d,0.f,90.f);path.AddArc(x,y+h-d,d,d,90.f,90.f);
    path.CloseFigure();SolidBrush brush(c);g.FillPath(&brush,&path);
}
void label(Graphics& g,const wstring& s,float x,float y,float w,float h,float size,Color c,
           bool bold=false,StringAlignment align=StringAlignmentNear,bool wrap=false) {
    Font font(bold ? L"Segoe UI Semibold" : L"Segoe UI",size,FontStyleRegular,UnitPixel);
    SolidBrush fill(c);
    StringFormat fmt;
    fmt.SetAlignment(align);fmt.SetLineAlignment(StringAlignmentCenter);
    if(!wrap) fmt.SetFormatFlags(StringFormatFlagsNoWrap);
    fmt.SetTrimming(StringTrimmingEllipsisCharacter);
    g.DrawString(s.c_str(),-1,&font,RectF(x,y,w,h),&fmt,&fill);
}
void headphones(Graphics& g, float x,float y,float s, Color c) {
    auto saved=g.Save();
    g.TranslateTransform(x,y);g.ScaleTransform(s,s);
    Pen band(c,2.f);
    g.DrawArc(&band,-10,-10,20,20,180,180);
    rounded(g,c,-11,-1,6,10,2.5);
    rounded(g,c,5,-1,6,10,2.5);
    g.Restore(saved);
}
void arrows(Graphics& g, int x,int y,Color color) {
    Pen p(color,1.55f);
    p.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
    for(int dir:{-1,1}) {
        g.DrawLine(&p,x-3,y+dir*2,x,y+dir*5);
        g.DrawLine(&p,x+3,y+dir*2,x,y+dir*5);
    }
}
void podGlyph(Graphics& g,int part,float x,float y,Color tint) {
    auto state=g.Save();
    g.TranslateTransform(x,y);
    SolidBrush fill(tint), cut(card);
    if(part==2) {
        rounded(g,tint,-7.5f,-5.7f,15,11.4f,3.8f);
        g.FillRectangle(&cut,-7.5f,-2.f,15.f,1.f);
        g.FillEllipse(&cut,-.9f,.1f,1.8f,1.8f);
    } else {
        if(part==1) g.ScaleTransform(-1.f,1.f);
        g.RotateTransform(-12.f);
        rounded(g,tint,-4.6f,-4.f,3.3f,11.5f,1.55f);
        g.FillEllipse(&fill,-5.5f,-7.f,9.f,8.2f);
        rounded(g,tint,3.2f,-4.4f,3.7f,5.6f,1.8f);
        rounded(g,card,-4.3f,-5.5f,1.25f,3.7f,.6f);
    }
    g.Restore(state);
}
// Draw a small filled bolt next to the percentage, independent of emoji
// fonts. Measure the actual text so 0 and 100 percent align equally well.
void batteryValue(Graphics& g, int x, int y, int value, bool charging,bool centered=false) {
    const wstring text=value<0?percent(value):L"≈ "+percent(value);
    const auto tint=value==0?red:(value<0?gray:textColor);
    SolidBrush fill(tint);
    Font font(L"Segoe UI Semibold",centered?14.f:13.f,FontStyleRegular,UnitPixel);
    StringFormat fmt(StringFormat::GenericTypographic());
    fmt.SetFormatFlags(fmt.GetFormatFlags() | StringFormatFlagsNoWrap);
    fmt.SetLineAlignment(StringAlignmentCenter);
    RectF box(float(x),float(y)-10.f,65.f,20.f);
    auto state=g.Save();
    g.TranslateTransform(box.X,float(y));
    box.X=0;
    box.Y=-10.f;
    RectF bounds;
    g.MeasureString(text.c_str(),-1,&font,box,&fmt,&bounds);
    float right=bounds.GetRight();
    // Allow room for the disclosure chevron at narrow font scales.
    if(centered) g.TranslateTransform(-.5f*(right+(charging?10.f:0.f)),0.f);
    if(!centered && right>48.f) {
        g.ScaleTransform(48.f/right,1.f);
        g.DrawString(text.c_str(),-1,&font,box,&fmt,&fill);
        g.ScaleTransform(right/48.f,1.f);
        right=48.f;
    } else g.DrawString(text.c_str(),-1,&font,box,&fmt,&fill);
    if(charging && value>=0) {
        g.TranslateTransform(right+6.5f,-.5f);
        const auto green=dark?Color(59,224,102):Color(13,138,54);
        SolidBrush flash(green);
        Pen edge(green,.75f);
        edge.SetLineJoin(LineJoinRound);
        PointF shape[]={{2.1f,-5.5f},{-3.5f,.5f},{-.35f,.5f},{-2.1f,5.5f},{3.5f,-.7f},{.4f,-.7f}};
        g.FillPolygon(&flash,shape,6);
        g.DrawPolygon(&edge,shape,6);
    }
    g.Restore(state);
}
void drawBatteries(Graphics& g,int i,int y) {
    const auto output=batteryOutput(i);
    const auto charge=links.read(output,signals);
    const bool charging[]={charge.leftCharging,charge.rightCharging,charge.boxCharging};
    const wchar_t* names[]={L"Links",L"Rechts",L"Ladecase"};
    const int values[]={charge.left,charge.right,charge.box};
    if(hover==10+i) rounded(g,dark?Color(43,125,170,215):Color(21,0,122,255),23,y-21,336,42,14);
    for(int k=0;k<3;++k) {
        const int x=50+108*k, value=values[k];
        Pen rail(track,2.5f);
        g.DrawEllipse(&rail,x-14,y-14,28,28);
        if(value>0) {
            Color level=value<=10?red:(value<=20?Color(255,149,0):Color(48,196,91));
            Pen ring(level,2.6f);
            ring.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
            g.DrawArc(&ring,x-14,y-14,28,28,-90.f,3.6f*value);
        }
        podGlyph(g,k,x,y,value<0?gray:textColor);
        label(g,names[k],x+20,y-16,62,15,11,gray,true);
        batteryValue(g,x+21,y+7,value,charging[k]);
    }
    Pen chevron(blue,1.6f);
    chevron.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
    g.DrawLine(&chevron,348,y-4,352,y);
    g.DrawLine(&chevron,352,y,348,y+4);
}
// Use a single 60 Hz clock for the tray while its controls are changing.
cases::FrameClock mixerClock;
bool ticking=false, animateControls=true;
motion::ControlMotion wave, thumbs[2];
wstring thumbDevice[2];
void stopControls() {
    mixerClock.stop();
    ticking=false;
    wave={};
    for(auto& t:thumbs) t={};
}
void controlTick() {
    uint64_t frame,ms;
    if(mixerClock.tick(frame,ms)) redraw();
}
uint64_t clockMs() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}
void drawPair(Graphics& g,int i) {
    if(thumbDevice[i]!=selected[i]) {
        thumbDevice[i]=selected[i];
        thumbs[i]={};
    }
    const int y=rowStart(i);
    auto d=pairAt(i);
    if(hover==i*3 && !job) rounded(g,dark?Color(46,125,170,215):Color(20,0,122,255),23,y+5,336,d?36:50,15);
    if(!d) {
        thumbs[i]={};
        SolidBrush face(dark?Color(75,79,88):Color(234,237,241));
        g.FillEllipse(&face,32,y+14,32,32);
        headphones(g,48,y+30,0.84f,gray);
        const auto old=links.label(batteryOutput(i));
        label(g,old.empty()?(i?L"Zweites Paar":L"Erstes Paar"):old,74,y,156,60,15,textColor,true);
        label(g,L"Auswählen",236,y,93,60,14,blue,true,StringAlignmentFar);
        arrows(g,341,y+30,blue);
        drawBatteries(g,i,y+76);
        return;
    }
    drawBatteries(g,i,y+62);
    if(d->airpods) {
        podGlyph(g,1,39,y+24,blue);
        podGlyph(g,0,51,y+24,blue);
    } else headphones(g,45,y+25,.82f,blue);
    label(g,d->name,66,y+9,job?218:198,30,15,textColor,true);
    if(!job) arrows(g,275,y+24,gray);
    float level=0;BOOL muted=FALSE;
    if(!d->read(level,muted)) {
        thumbs[i]={};
        label(g,L"Lautstärke am Gerät ändern",66,y+87,282,29,13,gray);
        return;
    }
    auto amount=muted?L"Stumm":std::to_wstring(int(level*100+.5))+L" %";
    label(g,amount,285,y+9,65,30,13.5,gray,true,StringAlignmentFar);
    const int cy=y+105;
    const auto glyph=muted || hover==i*3+1?blue:gray;
    SolidBrush speaker(glyph);
    Point icon[]={{35,cy-3},{39,cy-3},{44,cy-7},{44,cy+7},{39,cy+3},{35,cy+3}};
    g.FillPolygon(&speaker,icon,6);
    Pen p(glyph,1.7f);
    if(muted || level<=0) {
        g.DrawLine(&p,47,cy-3,53,cy+3);g.DrawLine(&p,47,cy+3,53,cy-3);
    } else {
        g.DrawArc(&p,41,cy-5,9,10,-55,110);
        if(level>0.32f) g.DrawArc(&p,38,cy-8,16,16,-55,110);
        if(level>0.72f) g.DrawArc(&p,35,cy-11,23,22,-55,110);
    }
    const float thumb=77+262*thumbs[i].sample(level,clockMs(),180,animateControls && drag!=i);
    rounded(g,track,66,cy-3.5f,284,7,3.5);
    rounded(g,muted?gray:Color(0,130,255),66,cy-3.5f,thumb-66,7,3.5);
    const float r=drag==i?10.3f:9.f;
    for(int n=3;n>0;n--) rounded(g,Color(15,0,0,0),thumb-r-2-n,cy-r+1-n,2*r+4+2*n,2*r+2*n,r+n);
    rounded(g,Color(255,255,255),thumb-r-2,cy-r,2*r+4,2*r,r);
}
void draw(Graphics& g) {
    g.SetSmoothingMode(SmoothingModeAntiAlias);
    g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
    g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
    g.ScaleTransform(scale,scale);
    g.Clear(ink);
    LinearGradientBrush sky(Rect(0,0,Width,320),dark?Color(34,50,73):Color(222,235,255),ink,LinearGradientModeVertical);
    g.FillRectangle(&sky,0,0,Width,320);
    label(g,L"DuoPods",20,10,225,38,23,textColor,true);
    SolidBrush menuFace(hover==9?track:card), dot(textColor);
    g.FillEllipse(&menuFace,331,14,32,32);
    for(int j=0;j<3;j++) g.FillEllipse(&dot,339+6*j,28,4,4);
    int top=rowStart(0);
    float cy=(top-2)*0.5f;
    const float side=distinct()?106:115;
    for(int i=0;i<2;++i) {
        const float cx=i?292:90;
        if(pods && (!pairAt(i)||pairAt(i)->airpods))
            g.DrawImage(pods.get(),RectF(cx-side/2,cy-side/3.f,side,side*2.f/3.f));
        else headphones(g,cx,cy,2.5f,gray);
    }
    const float amplitude=wave.sample(running?1.f:0.76f,clockMs(),320,animateControls);
    int bars[]={3,5,11,7,18,31,16,43,24,13,26,12,8,5,3};
    for(int i=0;i<15;i++) {
        float h=bars[i]*amplitude;
        Color tint(BYTE(59+std::min(i,14-i)*28),blue.GetR(),blue.GetG(),blue.GetB());
        rounded(g,tint,189.5f+(i-7)*6,cy-h/2,3,h,1.5);
    }
    label(g,hint(),18,top-49,346,45,13.5f,warning.empty()?gray:red,running,StringAlignmentCenter,true);
    for(int n=7;n>0;n--) rounded(g,Color(2,0,0,0),16-n,top-n+3,350+2*n,rowEnd-top+2*n,21+n);
    rounded(g,card,16,top,350,rowEnd-top,21);
    Pen divider(rule,1);
    g.DrawLine(&divider,32,rowStart(1),366,rowStart(1));
    drawPair(g,0);drawPair(g,1);
    const bool moving=wave.moving() || thumbs[0].moving() || thumbs[1].moving();
    if(moving && !ticking) {
        ticking=mixerClock.begin(popup);
        if(!ticking) {animateControls=false;redraw();}
    } else if(!moving && ticking) {mixerClock.stop();ticking=false;}
    rounded(g,job?(hover==6?rule:card):(hover==6?Color(0,105,227):Color(0,119,244)),16,rowEnd+16,350,44,22);
    label(g,caption(),16,rowEnd+16,350,44,15.5f,job?red:Color(255,255,255),true,StringAlignmentCenter);
    label(g,L"Bluetooth",74,rowEnd+65,112,34,13.5f,hover==7?textColor:blue,true,StringAlignmentCenter);
    label(g,L"Sound",200,rowEnd+65,90,34,13.5f,hover==8?textColor:blue,true,StringAlignmentCenter);
    g.DrawLine(&divider,191,rowEnd+76,191,rowEnd+89);
    if(focus>=0) {
        Pen outline(blue,1.6f);
        if(focus<6) {
            int y=rowStart(focus/3);
            if(focus%3==0) g.DrawRectangle(&outline,26,y+6,330,pairAt(focus/3)?35:48);
            if(focus%3==1) g.DrawRectangle(&outline,30,y+90,30,30);
            if(focus%3==2) g.DrawRectangle(&outline,62,y+90,292,30);
        } else if(focus==6) g.DrawRectangle(&outline,13,rowEnd+13,356,50);
        else if(focus==10 || focus==11) g.DrawRectangle(&outline,26,rowStart(focus-10)+(pairAt(focus-10)?42:56),330,40);
        else if(focus==9) g.DrawEllipse(&outline,328,11,38,38);
        else g.DrawRectangle(&outline,focus==7?75:203,rowEnd+68,focus==7?110:88,28);
    }
}
void paint() {
    PAINTSTRUCT ps;
    HDC dc=BeginPaint(popup,&ps);
    RECT r;GetClientRect(popup,&r);
    HDC mem=CreateCompatibleDC(dc);
    HBITMAP image=CreateCompatibleBitmap(dc,r.right,r.bottom);
    auto old=SelectObject(mem,image);
    {Graphics g(mem); draw(g);}
    BitBlt(dc,0,0,r.right,r.bottom,mem,0,0,SRCCOPY);
    SelectObject(mem,old);DeleteObject(image);DeleteDC(mem);
    EndPaint(popup,&ps);
}
int target(float x,float y) {
    if(x>=325 && x<=370 && y>=9 && y<53) return 9;
    if(x<16 || x>366) return -1;
    for(int i=0;i<2;++i) {
        float dy=y-rowStart(i);
        if(dy<0 || dy>=rowHeight(i)) continue;
        if(!pairAt(i) && dy>=55) return 10+i;
        if(!pairAt(i) || dy<40) return job?-1:i*3;
        if(dy<85) return 10+i;
        return i*3+(x<62?1:2);
    }
    if(y>=rowEnd+16 && y<rowEnd+60) return 6;
    if(y>=rowEnd+65 && y<rowEnd+101 && x>=72 && x<295) return x<191?7:8;
    return -1;
}
void volume(int i,float v) {
    auto d=pairAt(i);
    if(!d) return;
    if (!d->set(v)) error(L"Die Lautstärke konnte nicht geändert werden.");
    redraw();
}
void adjust(int i,int delta) {
    float v; BOOL muted;
    if(auto d=pairAt(i);d && d->read(v,muted)) volume(i,v+.02f*delta);
}
#include "CasePopup.hpp"

void dismiss() { stopControls(); ShowWindow(popup,SW_HIDE); updateBattery(false); focus=hover=-1; }
void activate(int part) {
    if(part<0) return;
    if(part==10 || part==11) { batteryMenu(part-10);return; }
    if(part<6) {
        int i=part/3;
        if(part%3==0) menu(i);
        else if(auto d=pairAt(i); d && !d->toggle()) error(L"Stummschalten ist nicht verfügbar.");
        redraw();
    }
    if(part==6) action();
    if(part==7 || part==8) settings(part==8);
    if(part==9) {
        HMENU options=CreatePopupMenu();
        AppendMenuW(options,MF_STRING,5,L"Case-Pop-up anzeigen");
        AppendMenuW(options,MF_STRING,7,L"Animation ausprobieren");
        AppendMenuW(options,MF_STRING | (cases::enabled?MF_CHECKED:0),6,L"Pop-up beim Öffnen des Cases");
        AppendMenuW(options,MF_SEPARATOR,0,nullptr);
        AppendMenuW(options,MF_STRING,1,L"Bluetooth-Einstellungen …");
        AppendMenuW(options,MF_STRING,2,L"Soundeinstellungen …");
        AppendMenuW(options,MF_STRING,3,L"Hilfe");
        AppendMenuW(options,MF_SEPARATOR,0,nullptr);
        AppendMenuW(options,MF_STRING,4,L"DuoPods beenden");
        POINT pt={LONG(360*scale),LONG(49*scale)};
        ClientToScreen(popup,&pt);
        inMenu=true;
        int choice=TrackPopupMenu(options,TPM_RETURNCMD|TPM_RIGHTALIGN|TPM_NONOTIFY,pt.x,pt.y,0,popup,nullptr);
        DestroyMenu(options);inMenu=false;
        if(choice==1 || choice==2) settings(choice==2);
        if(choice==4) DestroyWindow(popup);
        if(choice==5) cases::manual();
        if(choice==6) cases::toggle();
        if(choice==7) cases::demonstrate();
        if(choice!=3) return;
        inMenu=true;
        MessageBoxW(popup,
            L"1. Verbinde beide Paare in den Bluetooth-Einstellungen.\n\n"
            L"2. Lege das erste Paar unter Sound als Standardausgabe fest. Stelle auch deine Apps auf die Standardausgabe.\n\n"
            L"3. Wähle das zweite Paar in DuoPods und klicke auf „Gemeinsam hören“. Der Ton aller Apps kann übertragen werden.\n\n"
            L"Die Lautsprecher schalten die Paare einzeln stumm. Die Regler reagieren auch auf das Mausrad. Gesten am Kopfhörer hängen vom Modell und Treiber ab.\n\n"
            L"Öffne jeweils nur ein Case in PC-Nähe. Klicke auf die Akkuringe des Paars und wähle das passende Signal. Die Werte sind Näherungen in 10er-Schritten. Ein grüner Blitz zeigt, welcher Akku lädt. Ein Strich bedeutet, dass ein Wert fehlt. Bei einem Signalwechsel bitte neu zuordnen.\n\n"
            L"Das Pop-up erscheint, wenn das zugeordnete Case zuerst „geschlossen“ und dann „offen“ meldet. Fehlt ein Signal, wähle „…“ → „Case-Pop-up anzeigen“. „In der Nähe“ kennzeichnet ein Signal ohne eindeutige Zuordnung.\n\n"
            L"Falls ein Paar fehlt, prüfe die Bluetooth-Verbindung. Nutze bei schlechter Qualität das PC-Mikrofon.",
            L"DuoPods · Hilfe",MB_OK|MB_ICONINFORMATION);
        inMenu=false;
    }
}
void showPanel() {
    animateControls=cases::Card::motion();
    POINT pt;GetCursorPos(&pt);
    auto monitor=MonitorFromPoint(pt,MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{sizeof(info)};GetMonitorInfoW(monitor,&info);
    auto r=info.rcWork;
    SetWindowPos(popup,HWND_TOPMOST,r.left,r.top,0,0,SWP_NOSIZE|SWP_NOACTIVATE);
    scale=GetDpiForWindow(popup)/96.f;
    scale=std::min({scale,(r.bottom-r.top-16)/float(Height),(r.right-r.left-16)/float(Width)});
    int w=int(std::ceil(scale*Width)),h=int(std::ceil(scale*Height));
    int x=std::clamp<int>(pt.x-w/2,r.left+7,r.right-w-7);
    int y=pt.y<r.top+60?r.top+8:r.bottom-h-8;
    palette();refresh();
    SetWindowPos(popup,HWND_TOPMOST,x,y,w,h,SWP_SHOWWINDOW);
    updateBattery(true);
    SetWindowRgn(popup,CreateRoundRectRgn(0,0,w+1,h+1,int(48*scale),int(48*scale)),TRUE);
    SetForegroundWindow(popup);
    SetFocus(popup);
}
LRESULT CALLBACK WindowProcedure(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (taskbar && msg==taskbar) { Shell_NotifyIconW(NIM_ADD,&tray); return 0; }
    float x=GET_X_LPARAM(lp)/scale,y=GET_Y_LPARAM(lp)/scale;
    switch(msg) {
        case WM_REOPEN: showPanel(); return 0;
        case WM_TRAY:
            if(lp==WM_LBUTTONUP || lp==WM_RBUTTONUP || lp==NIN_KEYSELECT) {
                if(IsWindowVisible(hwnd)) dismiss(); else showPanel();
            }
            return 0;
        case WM_ACTIVATE:
            if(LOWORD(wp)==WA_INACTIVE && !inMenu && popup) dismiss();
            return 0;
        case WM_SETTINGCHANGE: case WM_THEMECHANGED: animateControls=cases::Card::motion();palette();if(popup) redraw();return 0;
        case WM_POWERBROADCAST:
            if(wp==PBT_APMSUSPEND) {
                cases::suspended=true;cases::reset();scanner.stop();
            } else if(wp==PBT_APMRESUMEAUTOMATIC || wp==PBT_APMRESUMESUSPEND) {
                cases::suspended=false;cases::reset();updateBattery(IsWindowVisible(hwnd));
            }
            return TRUE;
        case battery::lidReady:
            if(cases::enabled) cases::tick();
            else scanner.takeLids();
            return 0;
        case cases::FrameClock::ready: controlTick();return 0;
        case WM_TIMER:
            if(wp==2) {controlTick();return 0;}
            if(job || IsWindowVisible(hwnd)) refresh();
            cases::tick();
            return 0;
        case WM_ENGINE:
            if(job && !stopping) {
                running=true;globalMix=wp!=0; updateTray();redraw();
            }
            return 0;
        case WM_FINISHED: {
            bool failed=FAILED(HRESULT(lp)) && !stopping;
            job.reset();stopping=running=false;
            refresh();updateTray();
            if(failed) {
                wchar_t why[132];
                swprintf_s(why,L"Audiofehler 0x%08lX. Verbinde beide Paare neu und prüfe die Standardausgabe.",(unsigned long)lp);
                error(why);
            }
            return 0;
        }
        case WM_ERASEBKGND: return 1;
        case WM_PAINT: if (popup) {paint();return 0;} break;
        case WM_MOUSEMOVE: {
            TRACKMOUSEEVENT tracking{sizeof(tracking),TME_LEAVE,hwnd,0};TrackMouseEvent(&tracking);
            int next=target(x,y);
            if(hover!=next){hover=next;redraw();}
            if(drag>=0) volume(drag,(x-77)/262.f);
            if(hover>=0 || drag>=0) SetCursor(LoadCursorW(nullptr,IDC_HAND));
            return 0;
        }
        case WM_MOUSELEAVE: hover=-1;redraw();return 0;
        case WM_LBUTTONDOWN: {
            int part=target(x,y);
            focus=-1;
            if(part==2 || part==5) {
                SetCapture(hwnd);drag=part/3;volume(drag,(x-77)/262.f);
            } else activate(part);
            return 0;
        }
        case WM_LBUTTONUP: if(drag>=0) {drag=-1;ReleaseCapture();} return 0;
        case WM_CAPTURECHANGED: drag=-1;return 0;
        case WM_MOUSEWHEEL:{
            POINT pos={GET_X_LPARAM(lp),GET_Y_LPARAM(lp)};
            ScreenToClient(hwnd,&pos);
            int part=target(pos.x/scale,pos.y/scale);
            if(part==2 || part==5) adjust(part/3,GET_WHEEL_DELTA_WPARAM(wp)>0?1:-1);
            return 0;
        }
        case WM_KEYDOWN:
            if(wp==VK_ESCAPE) dismiss();
            if(wp==VK_TAB) {
                do {
                    constexpr int order[]={0,10,1,2,3,11,4,5,6,7,8,9};
                    int n=0;
                    while(n<12 && order[n]!=focus) ++n;
                    focus=order[n==12?0:(n+((GetKeyState(VK_SHIFT)&0x8000)?11:1))%12];
                } while(focus<6 && (focus%3==0?job!=nullptr:pairAt(focus/3)==nullptr));
                redraw();
            } else if(wp==VK_RETURN || wp==VK_SPACE) activate(focus);
            else if(focus==2 || focus==5) {
                if(wp==VK_LEFT || wp==VK_DOWN) adjust(focus/3,-1);
                if(wp==VK_RIGHT || wp==VK_UP) adjust(focus/3,1);
            }
            return 0;
        case WM_CLOSE: dismiss();return 0;
        case WM_DESTROY:
            stopControls();KillTimer(hwnd,1); cases::suspended=true;cases::destroy();scanner.stop();job.reset(); Shell_NotifyIconW(NIM_DELETE,&tray);PostQuitMessage(0);return 0;
    }
    return DefWindowProcW(hwnd,msg,wp,lp);
}

int WINAPI WinMain(HINSTANCE instance,HINSTANCE,LPSTR,int) {
    HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\DuoPods.SingleInstance.1");
    if(mutex && GetLastError()==ERROR_ALREADY_EXISTS) {
        HWND other=FindWindowW(windowClass,nullptr);
        if(other) PostMessageW(other,WM_REOPEN,0,0);
        CloseHandle(mutex);return 0;
    }
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    GdiplusStartupInput input;
    ULONG_PTR token=0;
    if(GdiplusStartup(&token,&input,nullptr)!=Ok) return 1;
    if(FAILED(RoInitialize(RO_INIT_SINGLETHREADED)) ||
       FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&enumerator)))) {
        MessageBoxW(nullptr,L"Der Windows-Audiodienst ist nicht verfügbar.",L"DuoPods",MB_ICONERROR);
        return 2;
    }
    loadArt(instance,101,iconStream,pods);loadArt(instance,102,caseStream,caseArt);
    loadArt(instance,107,restStream,restArt);palette();
    WNDCLASSEXW wc{sizeof(wc)};
    wc.hInstance=instance;wc.lpfnWndProc=WindowProcedure;wc.lpszClassName=windowClass;
    wc.style=CS_DROPSHADOW;
    wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);
    wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(1));
    if(!wc.hIcon) wc.hIcon=LoadIconW(nullptr,IDI_APPLICATION);
    if(!RegisterClassExW(&wc)) return 3;
    popup=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_TOPMOST,windowClass,L"DuoPods",WS_POPUP,
        0,0,Width,Height,nullptr,nullptr,instance,nullptr);
    if(!popup) return 4;
    taskbar=RegisterWindowMessageW(L"TaskbarCreated");
    tray.cbSize=sizeof(tray);tray.hWnd=popup;tray.uID=1;
    tray.uFlags=NIF_MESSAGE|NIF_TIP|NIF_ICON;tray.uCallbackMessage=WM_TRAY;
    tray.hIcon=wc.hIcon;wcscpy_s(tray.szTip,L"DuoPods");
    if(!Shell_NotifyIconW(NIM_ADD,&tray)) {
        MessageBoxW(popup,L"Das Symbol konnte nicht im Infobereich angelegt werden.",L"DuoPods",MB_ICONERROR);
        return 5;
    }
    cases::initialize(instance);
    SetTimer(popup,1,650,nullptr);
    showPanel();
    MSG msg{};
    while(GetMessageW(&msg,nullptr,0,0)>0) { TranslateMessage(&msg);DispatchMessageW(&msg); }
    pods.reset();iconStream.Reset();caseArt.reset();caseStream.Reset();restArt.reset();restStream.Reset();
    devices.clear();enumerator.Reset();RoUninitialize();GdiplusShutdown(token);
    if(mutex) CloseHandle(mutex);
    return 0;
}
