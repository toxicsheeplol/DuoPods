# Building and testing DuoPods 1.7.3

DuoPods has separate native clients for macOS and Windows. Each client handles two audio outputs, independent volume controls and three battery readings per pair. The [English user guide](Guide.html) explains the German interface. All artwork needed to build the apps is checked in.

## Case events

The pop-up has separate inputs for the hinge, each AirPod’s position and its battery. Each pair can have a card on screen at the same time. The cards leave keyboard focus and the selected audio route alone.

| Input | Response |
| --- | --- |
| Closed lid followed by an open lid from the same transmitter and model | Show the pair’s card once. Open the lid over 1.5 seconds when both AirPods are seated. |
| Left or right position changes | Move that AirPod from its current pose. A movement can only update a visible card. It cannot interrupt dismissal or recreate a timed-out card. |
| Both positions change | Move both with a three-frame offset. A returning AirPod can reverse before it lands. |
| Updated levels or charging flags | Update the readouts in place. Keep the current motion and timeout. |
| Confirmed closure or a click on × | Close the lid while preserving any outside positions, then fade the card down by eight points or logical pixels over 260 ms. |
| Eight seconds without a new gesture | Fade the card without assuming the lid closed. |
| Reduced motion | Show the corresponding resting positions immediately. |

The manual command **Case-Pop-up anzeigen** uses available measurements. A dash indicates missing data, and ≈ marks a Bluetooth estimate in ten-point steps. **Animation ausprobieren** runs a separate, labeled demonstration with sample values. The demo leaves battery associations and audio routing untouched. The automatic setting **Pop-up beim Öffnen des Cases** defaults to on. It is stored in `UserDefaults` on macOS and `HKCU\Software\DuoPods` on Windows.

### Bluetooth reports

Both clients read the public fields in Apple proximity messages of type `0x07` and length `0x19`. Offsets below start at the message type, after the two-byte Apple company ID. CoreBluetooth includes that ID in the manufacturer buffer. The Windows watcher provides it separately.

- **Byte 5** encodes earbud status. The sender can switch sides. Decode which AirPod is transmitting before mapping the in-case flags to the left and right slots. The players use a two-bit mask with 1 for left outside, 2 for right outside and 3 for both outside. A stopped charge or a full battery alone cannot trigger a movement. See the [PodDeck field notes](https://mrtz.app/work/poddeck/) and the [proximity status examples](https://docs.btframework.com/bluetooth/.net/html/T_wclBluetooth_wclBluetoothLeAppleProximityPairingFrameData.htm).
- **Bytes 6 and 7** carry the three levels and charging flags. Values 0 through 10 represent 0% through 100%. A level of 15 is unknown. A bolt requires a reading and a charging flag for the same part. The pop-up hides a bolt while the AirPod is outside or still returning.
- **Byte 8** carries the closed flag in bit 3 and a three-bit [opening counter](https://github.com/furiousMAC/continuity/blob/master/messages/proximity_pairing.md). Ignore the hinge when the byte is unavailable or the status gives no reliable in-case indication. A report that both AirPods have left the case can still update their positions. The last hinge byte may be stale.

The clients filter malformed, weak and duplicate reports and use the initial samples after launch or resume as a baseline. A first open report, a change in the opening counter, or an interval without signals cannot start a card. A confirmed closure survives long periods of silence in the same session. Each client retains up to 24 closures in memory. An opening consumes its closure even if the opening is too weak to display. Launch, resume and Bluetooth restarts clear this state. Each pair has a short-lived position history. Hardware, firmware, range and OS filtering can hide events. A position change requires identifiable observations of the pair. If both AirPods are outside, a subsequent lid closure may be undetectable. See [Rendering and playback](Animation/README.md) for the frame layout and interruption rules.

## Animation timing

Each player targets 60 frames per second. The opening lasts 90 frames, a single removal or return lasts 54, and a full close lasts 36. Simultaneous movement has a three-frame stagger. If the lid closes during a lift or return, playback keeps the remaining poses at the normal rate and uses the first closing frame as the contact pose. Screen refresh, scheduling and power settings can affect the actual frame rate.

- On macOS, each sheet is decoded into a shared sRGB bitmap before the SwiftUI timeline starts. A final timestamp keeps the last pose on screen for its entire interval. Charging indicators update on the separate contact dates.
- On Windows, [FrameClock.hpp](Windows/FrameClock.hpp) schedules each deadline from a monotonic origin. A [high-resolution waitable timer](https://learn.microsoft.com/en-us/windows/win32/api/synchapi/nf-synchapi-createwaitabletimerexw) wakes the window thread only during playback. A standard timer is available as a fallback. The clock skips missed deadlines after a stall without extending the gesture.
- The [interactive preview](docs/motion.js) prepares the needed WebP bitmaps before starting the clock. It samples them on animation frames and tolerates small timestamp deviations around refresh boundaries. Reduced motion uses only the resting positions.
- The [animated PNG](Animation/Preview.png) uses an explicit delay of 1/60 second for each of its 434 frames. Run `node Tests/Preview.cjs` to check the file and simulate different display refresh rates without installing a browser.

When a listener changes the volume using a device or keyboard, the slider eases to the reported level over 180 ms. Pointer drags and audio updates remain immediate. The waveform changes height when sharing starts or stops. It represents the sharing state and does not sample the audio. Both menus respect reduced motion.

## macOS 13 and later

Install Apple Command Line Tools with Swift 5.9 or later and the macOS SDK. From the project root, run the build script.

```sh
./build-mac.sh
```

The script compiles for Apple silicon and Intel, creates `build/DuoPods.app` and applies an ad hoc signature. It uses [Icons.swift](Icons.swift) and [the source illustration](Artwork/README.md) to generate icons and the mixer artwork. To refresh the Windows graphics after a change, copy `build/DuoPods.ico` and `build/Earbuds.png` into `Windows/`. Public distribution with Developer ID requires separate signing and notarization.

- [App.swift](macOS/App.swift) and [Panel.swift](macOS/Panel.swift) manage the menu bar item and the SwiftUI mixer. [Mixer.swift](macOS/Mixer.swift) reads and writes device levels. IOBluetooth can attempt to reconnect paired headphones. A Bluetooth link alone does not guarantee an active audio profile.
- [Audio.swift](macOS/Audio.swift) creates a Core Audio multi-output device with drift compensation on the second output. It remembers the previous default output and respects a later manual selection. It leaves the microphone and the separate system alert output alone.
- [Battery.swift](macOS/Battery.swift) reads the Bluetooth system report on a background queue with a timeout. It matches by address or unique name and rejects ambiguous or conflicting matches. The full report runs only with the menu open and connected outputs, roughly every twelve seconds.
- [AccessoryPower.swift](macOS/AccessoryPower.swift) reads [charging state](https://developer.apple.com/documentation/iokit/kiopsischargingkey) per component, including [Combined Parts](https://github.com/apple-oss-distributions/IOKitUser/blob/main/ps.subproj/IOPSKeysPrivate.h). The [IOKit accessory query](https://github.com/apple-oss-distributions/IOKitUser/blob/main/ps.subproj/IOPowerSourcesPrivate.h) uses a private interface resolved at runtime. If it is unavailable, system report levels can still appear without charging flags. Replace this dependency before targeting the Mac App Store. The menu refreshes power data about every two seconds.
- [CaseMonitor.swift](macOS/CaseMonitor.swift) runs a [CoreBluetooth scan](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals(withservices:options:)) while automatic pop-ups are enabled. The OS may ask for Bluetooth permission. The monitor subscribes to accessory power changes and checks the small IOKit records about every three seconds. It pauses on sleep and stops when disabled.
- [CaseDetection.swift](macOS/CaseDetection.swift) matches a local identifier or a unique name. Both lid reports must use the same CoreBluetooth identifier and product. Power snapshots only refresh visible cards, even when individual readings or an entire pair disappear and return. System readings take priority over Bluetooth estimates.
- [CaseMotion.swift](macOS/CaseMotion.swift), [CaseCard.swift](macOS/CaseCard.swift) and [CaseWindows.swift](macOS/CaseWindows.swift) display up to two nonactivating panels. VoiceOver can read the component, level, charging status and missing values. The view respects reduced motion and reduced transparency.

### Run the Mac tests

Use zsh or bash. The UI, accessibility and hardware checks require a signed-in graphical session.

```sh
mkdir -p build
cp Windows/Earbuds.png Artwork/{OpenCase,CaseMotion,CaseClose,CaseLift,CaseApart,CaseRest}.png build/
swiftc macOS/{Audio,Battery,AccessoryPower,Mixer,Panel,CaseMotion,CaseCard,CaseDetection,CaseWindows,CaseMonitor}.swift Tests/MacTests.swift -o build/tests
swiftc macOS/{Audio,Battery,AccessoryPower,Mixer,Panel,CaseMotion,CaseCard,CaseDetection,CaseWindows,CaseMonitor}.swift Tests/Accessibility.swift -o build/ax-test
swiftc macOS/{Audio,Battery,AccessoryPower,CaseMotion,CaseCard,CaseDetection,CaseWindows,CaseMonitor}.swift Tests/CaseTests.swift -o build/case-test
cd build
./case-test
./case-test --ui
./case-test --live
./ax-test
./tests
./tests --preview
./tests --hardware
```

The case tests cover the opening and closing endpoints, wide frame crops, shared sheets, all 54 × 54 combinations of left and right lift frames and all four destinations. They also cover alternating incomplete power snapshots, first observations, long silence, counter changes, transmitter changes, stale lid bytes, reinsertion, duplicate reports and two pairs. The UI check feeds simulated data through real panels and checks focus, timing, interruption and audio routing. The live check reads available system data and waits for the timeout. Neither check pairs a new device.

The remaining tests exercise accessible labels, all 64 combinations of charging flags for two pairs, unplugging, missing readings, ambiguous identities and late callbacks. The hardware check creates and removes a private multi-output device with one real output. It leaves the default route in place and plays no audio. Compile with `-D SMOKETEST` for a short launch check that quits automatically.

## Windows x64

The portable app uses C++17 and system libraries. With Zig 0.14.1 on PATH, run `Windows\build.cmd` from the project root in Command Prompt. The output is `Windows\DuoPods.exe`. The same commands can be adapted for cross-compilation to `x86_64-windows-gnu`. [DuoPods.rc](Windows/DuoPods.rc) embeds the icon, earbud art, four motion sheets and two resting images.

- [DuoPods.cpp](Windows/DuoPods.cpp) manages the notification area icon, device list and mixer. The first pair must be the Windows default output.
- [Audio.hpp](Windows/Audio.hpp) forwards other processes’ audio to the second device with WASAPI. It excludes the app’s own process and falls back to loopback capture on the first endpoint when process capture is unavailable. Each slider uses IAudioEndpointVolume. [FrameQueue.hpp](Windows/FrameQueue.hpp) bounds the second output buffer and drops the oldest data on overflow. Windows handles format conversion.
- [Watcher.hpp](Windows/Watcher.hpp) receives [passive Bluetooth LE advertisements](https://learn.microsoft.com/en-us/windows/apps/develop/devices-sensors/ble-beacon) via WinRT. With automatic pop-ups disabled, scans are limited to the visible menu with selected outputs or manual battery selection. The x64 interfaces cover only the methods the app calls.
- [Battery.hpp](Windows/Battery.hpp) decodes readings. Click the rings to assign a signal to an output. The link lives in memory and never silently switches to another device of the same model. A battery-only row can occupy an unused slot. Restarting, changing outputs or rotating the Bluetooth identifier can require reassignment. Readings expire after 30 seconds.
- [CaseDetection.hpp](Windows/CaseDetection.hpp) queues up to 48 distinct recent events, preserves their order, and wakes the window thread when the first event arrives. Each card uses the [motion player](Windows/CaseMotion.hpp) and [GDI+ pop-up](Windows/CasePopup.hpp). The windows respect the system animation preference and leave focus with the current app.
- Automatic cards require an address and model linked through the battery rings. The manual preview can also display an unassigned case. A strong unconfirmed signal of at least −58 dBm must match a known model or the family of an active or [paired device](https://learn.microsoft.com/en-us/windows/win32/api/bluetoothapis/nf-bluetoothapis-bluetoothfindfirstdevice). The card then says **In der Nähe** (nearby). It could be someone else’s case. That card leaves existing associations unchanged.

### Run the portable C++ tests

These tests run on either platform with a C++17 compiler. The battery suite covers 131,072 combinations of charging flags, transmitter sides and component levels. The position and frame tests exercise interrupted gestures, stale values, ordered reports and buffering.

```sh
clang++ -std=c++17 -O2 Tests/Frames.cpp -o frames
./frames
clang++ -std=c++17 -O2 Tests/Battery.cpp -o battery-test
./battery-test
clang++ -std=c++17 -O2 Tests/CaseTests.cpp -o case-test-windows
./case-test-windows
```

## Manual checks with two physical pairs

1. Test each pair at a low volume, then connect both over Bluetooth. On Windows, set the first pair as the default output. Use the system default in the playback app.
2. Select both outputs and choose **Gemeinsam hören**. Play a local audio file. Test each slider, mute button and supported on-ear volume gesture. Check for delay and drift over time.
3. On Windows, use the battery rings to assign each signal first. Close and reopen one case at a time with an AirPod inside. Compare left, right and case levels against the device. Check that unknown values stay blank or use a dash and that estimates are marked.
4. Take out the left AirPod, then the right. Return them in either order. Repeat with both at once, reverse during a lift and close with one AirPod outside. Verify that only the moving side changes and that an outside AirPod never shows a charging bolt. Check the case bolt separately while connecting and disconnecting power.
5. Repeat with two cases, keeping another window focused. Dismiss one card with × and check that removing or returning an AirPod, reconnecting and receiving duplicate reports all leave it dismissed. Reopen during a close and during a fade. Battery-only updates should preserve the animation and timer. Confirm that reduced motion shows the correct stills. Disable automatic cards, test the manual commands and re-enable detection.
6. Disconnect one pair, reconnect and restart sharing. Stop sharing and quit. On macOS, check that the previous output is restored if it is still available and the user has not selected a different one.

Automated tests simulate Bluetooth gestures. The Mac panels have also been run on Apple silicon with system data. Hardware verification still requires physical lid and earbud gestures, a listening test with two real pairs, and a Windows runtime test. Running x86_64 tests through Rosetta does not cover an Intel Mac with its own Bluetooth hardware.
