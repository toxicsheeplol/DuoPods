#pragma once
#include <windows.h>
#include <wrl/client.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <audioclient.h>
#include <propsys.h>
#include <process.h>
#include <string>
#include <memory>
#include <utility>
#include "FrameQueue.hpp"

using Microsoft::WRL::ComPtr;
using std::wstring;
constexpr UINT WM_ENGINE = WM_APP + 3;
constexpr UINT WM_FINISHED = WM_APP + 4;
constexpr PROPERTYKEY friendlyName = {{0xa45c254e,0xdf1c,0x4efd,{0x80,0x20,0x67,0xd1,0x46,0xa8,0x50,0xe0}},14};
constexpr PROPERTYKEY containerID = {{0x8c7ed206,0x3f8a,0x4827,{0xb3,0xab,0xae,0x9e,0x1f,0xae,0xfc,0x6c}},2};

inline wstring endpointID(IMMDevice *d) {
    LPWSTR ptr = nullptr;
    if (!d || FAILED(d->GetId(&ptr)) || !ptr) return {};
    wstring id(ptr);
    CoTaskMemFree(ptr);
    return id;
}
inline wstring defaultOutput(IMMDeviceEnumerator *list) {
    ComPtr<IMMDevice> device;
    if (list) list->GetDefaultAudioEndpoint(eRender, eConsole, &device);
    return endpointID(device.Get());
}
struct Endpoint {
    wstring id, name;
    GUID group{};
    bool airpods = false;
    ComPtr<IAudioEndpointVolume> volume;
    bool same(const Endpoint& other) const {
        return id == other.id || (group != GUID_NULL && group == other.group);
    }
    bool read(float& level, BOOL& muted) const {
        return volume && SUCCEEDED(volume->GetMasterVolumeLevelScalar(&level)) && SUCCEEDED(volume->GetMute(&muted));
    }
    bool set(float level) {
        if (!volume || FAILED(volume->SetMasterVolumeLevelScalar(std::clamp(level,0.f,1.f),nullptr))) return false;
        BOOL muted = FALSE;
        return level <= 0 || FAILED(volume->GetMute(&muted)) || !muted || SUCCEEDED(volume->SetMute(FALSE,nullptr));
    }
    bool toggle() {
        BOOL muted = FALSE;
        return volume && SUCCEEDED(volume->GetMute(&muted)) && SUCCEEDED(volume->SetMute(!muted,nullptr));
    }
};
inline std::vector<Endpoint> outputs(IMMDeviceEnumerator *list) {
    ComPtr<IMMDeviceCollection> collection;
    if (!list || FAILED(list->EnumAudioEndpoints(eRender,DEVICE_STATE_ACTIVE,&collection))) return {};
    UINT count = 0;
    collection->GetCount(&count);
    std::vector<Endpoint> result;
    for (UINT i = 0; i<count; ++i) {
        ComPtr<IMMDevice> d;
        ComPtr<IPropertyStore> props;
        if (FAILED(collection->Item(i,&d)) || FAILED(d->OpenPropertyStore(STGM_READ,&props))) continue;
        Endpoint item;
        item.id = endpointID(d.Get());
        PROPVARIANT value{};
        if (SUCCEEDED(props->GetValue(friendlyName,&value)) && value.vt == VT_LPWSTR && value.pwszVal)
            item.name = value.pwszVal;
        PropVariantClear(&value);
        if (SUCCEEDED(props->GetValue(containerID,&value)) && value.vt == VT_CLSID && value.puuid)
            item.group = *value.puuid;
        PropVariantClear(&value);
        if (item.id.empty() || item.name.empty()) continue;
        item.airpods = FindStringOrdinal(FIND_FROMSTART,item.name.c_str(),-1,L"AirPods",-1,TRUE) >= 0;
        d->Activate(__uuidof(IAudioEndpointVolume),CLSCTX_ALL,nullptr,(void**)item.volume.GetAddressOf());
        result.push_back(std::move(item));
    }
    return result;
}

class Signal {
    HANDLE value;
public:
    explicit Signal(bool manual=false) : value(CreateEventW(nullptr,manual,FALSE,nullptr)) {}
    ~Signal() { if (value) CloseHandle(value); }
    Signal(const Signal&) = delete;
    operator HANDLE() const { return value; }
};

// Same ABI as AUDIOCLIENT_ACTIVATION_PARAMS (not included in all MinGW SDKs).
struct LoopbackParams {
    DWORD type = 1; // AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK
    DWORD pid = GetCurrentProcessId();
    DWORD mode = 1; // PROCESS_LOOPBACK_MODE_EXCLUDE_TARGET_PROCESS_TREE
};
class Activation final : public IActivateAudioInterfaceCompletionHandler {
    LONG refs = 1;
    HRESULT status = E_PENDING;
    ComPtr<IAudioClient> client;
    Signal ready;
    LoopbackParams params;
    PROPVARIANT request{};
public:
    ULONG STDMETHODCALLTYPE AddRef() override { return InterlockedIncrement(&refs); }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG left = InterlockedDecrement(&refs);
        if (!left) delete this;
        return left;
    }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** ptr) override {
        if (!ptr) return E_POINTER;
        *ptr = nullptr;
        if (id != __uuidof(IUnknown) && id != __uuidof(IActivateAudioInterfaceCompletionHandler)
            && id != __uuidof(IAgileObject)) return E_NOINTERFACE;
        *ptr = static_cast<IActivateAudioInterfaceCompletionHandler*>(this);
        AddRef();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE ActivateCompleted(IActivateAudioInterfaceAsyncOperation *op) override {
        ComPtr<IUnknown> obj;
        HRESULT result = E_FAIL;
        status = op->GetActivateResult(&result,&obj);
        if (SUCCEEDED(status)) status = result;
        if (SUCCEEDED(status)) status = obj ? obj.As(&client) : E_FAIL;
        SetEvent(ready);
        return S_OK;
    }
    HRESULT open(HANDLE stop, ComPtr<IAudioClient>& out) {
        request.vt = VT_BLOB;
        request.blob.cbSize = sizeof(params);
        request.blob.pBlobData = reinterpret_cast<BYTE*>(&params);
        ComPtr<IActivateAudioInterfaceAsyncOperation> op;
        HRESULT result = ActivateAudioInterfaceAsync(L"VAD\\Process_Loopback",__uuidof(IAudioClient),&request,this,&op);
        if (FAILED(result)) return result;
        HANDLE events[] = {stop,ready};
        if (WaitForMultipleObjects(2,events,FALSE,4000) != WAIT_OBJECT_0+1) return E_ABORT;
        if (SUCCEEDED(status)) out = client;
        return status;
    }
};

#define CHECK_HR(expr) do { HRESULT _result=(expr); if(FAILED(_result)) return _result; } while(0)
struct AudioJob {
    HWND window;
    wstring first, second;
    Signal stop{true};
    HANDLE thread = nullptr;
    AudioJob(HWND w,wstring a,wstring b) : window(w),first(std::move(a)),second(std::move(b)) {}
    ~AudioJob() {
        if (thread) {
            SetEvent(stop);
            WaitForSingleObject(thread,INFINITE);
            CloseHandle(thread);
        }
    }
    bool start() {
        if (first.empty() || second.empty() || first == second || !stop) return false;
        thread = (HANDLE)_beginthreadex(nullptr,0,execute,this,0,nullptr);
        return thread != nullptr;
    }
    static unsigned __stdcall execute(void* arg) {
        auto self = static_cast<AudioJob*>(arg);
        HRESULT result = CoInitializeEx(nullptr,COINIT_MULTITHREADED);
        if (SUCCEEDED(result)) {
            result = self->pump();
            CoUninitialize();
        }
        PostMessageW(self->window,WM_FINISHED,0,LPARAM(result));
        return 0;
    }
    HRESULT pump() {
        ComPtr<IMMDeviceEnumerator> list;
        CHECK_HR(CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&list)));
        if (defaultOutput(list.Get()) != first) return AUDCLNT_E_DEVICE_INVALIDATED;
        ComPtr<IMMDevice> source, sink;
        CHECK_HR(list->GetDevice(first.c_str(),&source));
        CHECK_HR(list->GetDevice(second.c_str(),&sink));
        Signal captured, rendered;
        ComPtr<IAudioClient> in, out;
        if (!captured || !rendered) return E_FAIL;
        // The global process mix is independent of endpoint 1's level. Never include our own render stream.
        ComPtr<Activation> activation;
        activation.Attach(new Activation());
        WAVEFORMATEX pcm = { WAVE_FORMAT_PCM,2,48000,192000,4,16,0 };
        const DWORD captureFlags = AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK;
        HRESULT process = activation->open(stop,in);
        if (WaitForSingleObject(stop,0) == WAIT_OBJECT_0) return S_OK;
        if (SUCCEEDED(process)) process = in->Initialize(AUDCLNT_SHAREMODE_SHARED,captureFlags,0,0,&pcm,nullptr);
        WAVEFORMATEX* format = &pcm;
        std::unique_ptr<WAVEFORMATEX,decltype(&CoTaskMemFree)> mix(nullptr,&CoTaskMemFree);
        if (FAILED(process)) {
            // Windows 10 and drivers without process loopback: copy the first device's mix.
            in.Reset();
            CHECK_HR(source->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,(void**)in.GetAddressOf()));
            CHECK_HR(in->GetMixFormat(&format));
            mix.reset(format);
            CHECK_HR(in->Initialize(AUDCLNT_SHAREMODE_SHARED,captureFlags,0,0,format,nullptr));
        }
        CHECK_HR(in->SetEventHandle(captured));
        CHECK_HR(sink->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,(void**)out.GetAddressOf()));
        const DWORD outputFlags = AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY |
                                  AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_NOPERSIST;
        CHECK_HR(out->Initialize(AUDCLNT_SHAREMODE_SHARED,outputFlags,600000,0,format,nullptr));
        CHECK_HR(out->SetEventHandle(rendered));
        UINT32 capacity = 0;
        CHECK_HR(out->GetBufferSize(&capacity));
        ComPtr<IAudioCaptureClient> input;
        ComPtr<IAudioRenderClient> output;
        CHECK_HR(in->GetService(IID_PPV_ARGS(&input)));
        CHECK_HR(out->GetService(IID_PPV_ARGS(&output)));
        FrameQueue fifo(format->nSamplesPerSec/12,format->nBlockAlign);
        const UINT32 lead = std::min<UINT32>(capacity, format->nSamplesPerSec*30u/1000u);
        // Start with a short silent cushion. The devices can have different periods and clocks.
        const auto prime = std::min<UINT32>(lead,format->nSamplesPerSec/50);
        if (prime) {
            BYTE* dst = nullptr;
            CHECK_HR(output->GetBuffer(prime,&dst));
            CHECK_HR(output->ReleaseBuffer(prime,AUDCLNT_BUFFERFLAGS_SILENT));
        }
        CHECK_HR(in->Start());
        CHECK_HR(out->Start());
        PostMessageW(window,WM_ENGINE,SUCCEEDED(process),0);
        HANDLE events[] = {stop,captured,rendered};
        while (true) {
            DWORD event = WaitForMultipleObjects(3,events,FALSE,250);
            if (event == WAIT_OBJECT_0) break;
            if (event == WAIT_FAILED) return E_FAIL;
            UINT32 packet = 0;
            for (int i=0; i<32; ++i) {
                CHECK_HR(input->GetNextPacketSize(&packet));
                if (!packet) break;
                UINT32 n = 0;
                DWORD flags = 0;
                BYTE* data = nullptr;
                HRESULT result = input->GetBuffer(&data,&n,&flags,nullptr,nullptr);
                if (result == AUDCLNT_S_BUFFER_EMPTY) break;
                CHECK_HR(result);
                fifo.push((flags & AUDCLNT_BUFFERFLAGS_SILENT) ? nullptr : data,n);
                CHECK_HR(input->ReleaseBuffer(n));
            }
            UINT32 padding = 0;
            CHECK_HR(out->GetCurrentPadding(&padding));
            if (padding >= lead || !fifo.size()) continue;
            // Restore a small margin after a pause instead of immediately underrunning again.
            if (padding == 0 && fifo.size() < lead && fifo.size() <= format->nSamplesPerSec/100) {
                BYTE* gap = nullptr;
                const auto pad = std::min<UINT32>(lead-fifo.size(),format->nSamplesPerSec/100);
                if (pad) {
                    CHECK_HR(output->GetBuffer(pad,&gap));
                    CHECK_HR(output->ReleaseBuffer(pad,AUDCLNT_BUFFERFLAGS_SILENT));
                    padding += pad;
                }
            }
            const auto frames = std::min(lead-padding,fifo.size());
            BYTE* ptr = nullptr;
            CHECK_HR(output->GetBuffer(frames,&ptr));
            fifo.pop(ptr,frames);
            CHECK_HR(output->ReleaseBuffer(frames,0));
        }
        in->Stop();
        out->Stop();
        return S_OK;
    }
};
#undef CHECK_HR
