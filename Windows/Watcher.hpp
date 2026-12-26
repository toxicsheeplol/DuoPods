#pragma once
#include <windows.h>
#include <roapi.h>
#include <winstring.h>
#include <inspectable.h>
#include <wrl/client.h>
#include <mutex>
#include "CaseDetection.hpp"

// Minimal WinRT ABI used by the x64 Zig/MinGW build, which lacks the generated
// Windows.Devices.Bluetooth.Advertisement headers. Preserve SDK method order.
namespace battery {
using Microsoft::WRL::ComPtr;
namespace abi {
struct ByteAccess:IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Buffer(BYTE**)=0;
};
struct Buffer:IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Capacity(UINT32*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_Length(UINT32*)=0;
};
struct Manufacturer:IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_CompanyId(UINT16*)=0;
    virtual HRESULT STDMETHODCALLTYPE put_CompanyId(UINT16)=0;
    virtual HRESULT STDMETHODCALLTYPE get_Data(Buffer**)=0;
};
struct View:IInspectable {
    virtual HRESULT STDMETHODCALLTYPE GetAt(UINT32,Manufacturer**)=0;
    virtual HRESULT STDMETHODCALLTYPE get_Size(UINT32*)=0;
};
struct Advert:IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Flags(IInspectable**)=0;
    virtual HRESULT STDMETHODCALLTYPE put_Flags(IInspectable*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_LocalName(HSTRING*)=0;
    virtual HRESULT STDMETHODCALLTYPE put_LocalName(HSTRING)=0;
    virtual HRESULT STDMETHODCALLTYPE get_ServiceUuids(IInspectable**)=0;
    virtual HRESULT STDMETHODCALLTYPE get_ManufacturerData(IInspectable**)=0;
    virtual HRESULT STDMETHODCALLTYPE get_DataSections(IInspectable**)=0;
    virtual HRESULT STDMETHODCALLTYPE GetManufacturerDataByCompanyId(UINT16,View**)=0;
};
struct Args:IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_RawSignalStrengthInDBm(INT16*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_BluetoothAddress(UINT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_AdvertisementType(INT32*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_Timestamp(INT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_Advertisement(Advert**)=0;
};
struct Watch;
struct Received:IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Invoke(Watch*,Args*)=0;
};
struct Watch:IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_MinSamplingInterval(INT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_MaxSamplingInterval(INT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_MinOutOfRangeTimeout(INT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_MaxOutOfRangeTimeout(INT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_Status(INT32*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_ScanningMode(INT32*)=0;
    virtual HRESULT STDMETHODCALLTYPE put_ScanningMode(INT32)=0;
    virtual HRESULT STDMETHODCALLTYPE get_SignalStrengthFilter(IInspectable**)=0;
    virtual HRESULT STDMETHODCALLTYPE put_SignalStrengthFilter(IInspectable*)=0;
    virtual HRESULT STDMETHODCALLTYPE get_AdvertisementFilter(IInspectable**)=0;
    virtual HRESULT STDMETHODCALLTYPE put_AdvertisementFilter(IInspectable*)=0;
    virtual HRESULT STDMETHODCALLTYPE Start()=0;
    virtual HRESULT STDMETHODCALLTYPE Stop()=0;
    virtual HRESULT STDMETHODCALLTYPE add_Received(Received*,INT64*)=0;
    virtual HRESULT STDMETHODCALLTYPE remove_Received(INT64)=0;
};
constexpr GUID byteIID={0x905a0fef,0xbc53,0x11df,{0x8c,0x49,0x00,0x1e,0x4f,0xc6,0x86,0xda}};
constexpr GUID receivedIID={0x90eb4eca,0xd465,0x5ea0,{0xa6,0x1c,0x03,0x3c,0x8c,0x5e,0xce,0xf2}};
constexpr GUID watcherIID={0xa6ac336f,0xf3d3,0x4297,{0x8d,0x6c,0xc8,0x1e,0xa6,0x62,0x3f,0x40}};
constexpr GUID agileIID={0x94ea2b94,0xe9cc,0x49e0,{0xc0,0xff,0xee,0x64,0xca,0x8f,0x5b,0x90}};
}

// Callbacks may be delivered concurrently and in flight when the UI closes.
// The handler owns its data. It posts an empty notification to the UI
// thread, never a data pointer. Detach the handle before stopping WinRT.
constexpr UINT lidReady=WM_APP+5;
class Listener final:public abi::Received {
    volatile LONG refs=1;
    std::mutex guard;
    Nearby nearby;
    LidInbox lids;
    HWND notify;
public:
    explicit Listener(HWND target):notify(target) {}
    void detach() {
        std::lock_guard<std::mutex> lock(guard);
        notify=nullptr;
    }
    Signals takeLids() {
        std::lock_guard<std::mutex> lock(guard);
        return lids.take();
    }
    ULONG STDMETHODCALLTYPE AddRef() override {return InterlockedIncrement(&refs);}
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG left=InterlockedDecrement(&refs);
        if(!left) delete this;
        return left;
    }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** out) override {
        if(!out) return E_POINTER;
        *out=nullptr;
        if(id!=__uuidof(IUnknown) && id!=abi::agileIID && id!=abi::receivedIID) return E_NOINTERFACE;
        *out=static_cast<abi::Received*>(this);
        AddRef();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Invoke(abi::Watch*,abi::Args* args) override {
        INT16 strength=0;
        ComPtr<abi::Advert> ad;
        ComPtr<abi::View> data;
        UINT32 count=0;
        if(!args || FAILED(args->get_RawSignalStrengthInDBm(&strength)) || strength< -83 ||
            FAILED(args->get_Advertisement(&ad)) || !ad ||
            FAILED(ad->GetManufacturerDataByCompanyId(0x004C,&data)) || !data ||
            FAILED(data->get_Size(&count))) return S_OK;
        for(UINT32 i=0;i<count;++i) {
            ComPtr<abi::Manufacturer> item;
            ComPtr<abi::Buffer> buf;
            ComPtr<abi::ByteAccess> access;
            UINT32 size=0;
            BYTE* b=nullptr;
            if(FAILED(data->GetAt(i,&item)) || !item || FAILED(item->get_Data(&buf)) || !buf ||
                FAILED(buf->get_Length(&size)) || size<27 ||
                FAILED(buf->QueryInterface(abi::byteIID,reinterpret_cast<void**>(access.GetAddressOf()))) ||
                !access || FAILED(access->Buffer(&b)) || !b ||
                b[0]!=7 || b[1]!=25 || b[4]!=0x20 || !model(b[3])) continue;
            UINT64 addr=0;
            if(FAILED(args->get_BluetoothAddress(&addr))) continue;
            Signal value{addr,b[3],strength,decode(b,size),GetTickCount64(),lidMessage(b,size),budsOut(b,size)};
            std::lock_guard<std::mutex> lock(guard);
            nearby.put(value);
            if(notify && lids.put(value)) PostMessageW(notify,lidReady,0,0);
        }
        return S_OK;
    }
    Signals snapshot(bool withLid=false) {
        std::lock_guard<std::mutex> lock(guard);
        return nearby.snapshot(GetTickCount64(),withLid);
    }
};
class Scanner {
    ComPtr<abi::Watch> watcher;
    ComPtr<Listener> handler;
    INT64 token=0;
    bool attempted=false;
public:
    bool available() {
        INT32 status=0;
        return watcher && SUCCEEDED(watcher->get_Status(&status)) && status==1;
    }
    void start(HWND target) {
        if(attempted) return;
        attempted=true;
        const wchar_t name[]=L"Windows.Devices.Bluetooth.Advertisement.BluetoothLEAdvertisementWatcher";
        HSTRING key=nullptr;
        if(FAILED(WindowsCreateString(name,ARRAYSIZE(name)-1,&key))) return;
        ComPtr<IInspectable> obj;
        auto hr=RoActivateInstance(key,&obj);
        WindowsDeleteString(key);
        if(FAILED(hr) || !obj || FAILED(obj->QueryInterface(abi::watcherIID,
            reinterpret_cast<void**>(watcher.GetAddressOf()))) || !watcher) return;
        handler.Attach(new Listener(target));
        if(FAILED(watcher->add_Received(handler.Get(),&token))) {
            handler.Reset(); watcher.Reset();return;
        }
        // Default mode is passive. Never initiate pairing or send data to a device.
        if(FAILED(watcher->Start())) {
            handler->detach();
            watcher->remove_Received(token);handler.Reset();watcher.Reset();
        }
    }
    Signals snapshot(bool withLid=false) {return handler && available()?handler->snapshot(withLid):Signals{};}
    Signals takeLids() {return handler?handler->takeLids():Signals{};}
    void stop() {
        if(watcher) {
            handler->detach();
            watcher->remove_Received(token);watcher->Stop();
            watcher.Reset();handler.Reset();
        }
        attempted=false;
    }
};
}
