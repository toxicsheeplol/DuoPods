<p align="center">
  <img src="docs/assets/icon.png" width="104" height="104" alt="DuoPods">
</p>
<h1 align="center">DuoPods</h1>
<p align="center">Share audio from one Mac or Windows PC with two pairs of AirPods. Each listener gets a separate volume control.</p>
<p align="center">
  <a href="https://toxicsheeplol.github.io/DuoPods/"><strong>Try the interactive preview</strong></a> ·
  <a href="https://github.com/toxicsheeplol/DuoPods/releases/download/v1.7.3/DuoPods-Mac.zip">Download for Mac</a> ·
  <a href="https://github.com/toxicsheeplol/DuoPods/releases/download/v1.7.3/DuoPods.exe">Download for Windows</a>
</p>

<p align="center">
  <img src="Animation/Preview.png" width="430" alt="The lid opens. Each AirPod lifts out independently. Both slide back into the case, the charging bolts return and the lid closes.">
  <br>
  <sub>Version 1.7.3 · <a href="https://github.com/toxicsheeplol/DuoPods/releases/download/v1.7.3/DuoPods-Animation.mp4">60 fps video</a> with sample readings and English captions. The desktop app uses German menus.</sub>
</p>

## Try the case animation at 60 fps

DuoPods shows the battery card automatically only when the same case reports a closed lid followed by an open lid over Bluetooth. Keep at least one AirPod inside. If either report is missing, the card stays hidden. This can happen on the first opening after launch or wake. Choose **… → Case-Pop-up anzeigen** to check the batteries at any time.

While the card is visible, take out an AirPod. When DuoPods detects the change, the AirPod lifts straight up until its stem clears the rim. It then turns gently and settles beside the case. Each lift or return takes 0.9 seconds. If you close the case mid-gesture, the AirPod finishes its movement before the lid shuts. You can move both at once or change direction halfway through. Each pair gets its own pop-up.

- **In the browser**, select either battery ring in the [interactive preview](https://toxicsheeplol.github.io/DuoPods/). Choose **Take out both** or **Put both back** to move the pair together.
- **In the app**, open **… → Animation ausprobieren** for a demo with sample values.
- **With real AirPods**, automatic movement requires a compatible Bluetooth signal. DuoPods never infers removal from a battery percentage or a pause in charging. You can switch automatic pop-ups off under **… → Pop-up beim Öffnen des Cases**.

Each card shows the left AirPod, the right AirPod and the case. A green lightning bolt means that component is charging. A dash means the reading is unavailable, and ≈ marks an estimate. A detected lid closure or a click on **×** closes the case and fades the card. If the lid signal disappears, the card fades after eight seconds without a new gesture. Battery updates, reconnects and earbud movements cannot bring a dismissed card back. Reduced motion uses still images.

## Start listening together

1. Download [DuoPods 1.7.3](https://github.com/toxicsheeplol/DuoPods/releases/tag/v1.7.3). Unzip the Mac app or run the portable Windows executable.
2. Connect both pairs in Bluetooth settings. On Windows, set the first pair as the default output.
3. Open DuoPods in the Mac menu bar or Windows notification area. Check the two output names and start at a comfortable volume.
4. Choose **Gemeinsam hören** (listen together). Adjust or mute each pair separately. Choose **Teilen beenden** (stop sharing) when you are done.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/menu-dark.png">
    <img src="docs/assets/menu-light.png" width="325" alt="DuoPods on macOS with two independent volume sliders and six battery rings.">
  </picture>
</p>

| Platform | Requirements | Distribution |
| --- | --- | --- |
| Mac | macOS 13 or later, Apple silicon or Intel | Ad hoc signed, without Apple notarization |
| Windows | Windows 10 version 1809 or later, or Windows 11, x64 | Unsigned executable, runtime testing pending |

Your operating system may warn you or block the first launch. The [English guide](https://github.com/toxicsheeplol/DuoPods/releases/download/v1.7.3/Guide.html) explains the German controls. The [release](https://github.com/toxicsheeplol/DuoPods/releases/tag/v1.7.3) includes a video, source archive and SHA-256 checksums.

## Compatibility and privacy

Both pairs need to be available as audio outputs at the same time. Bluetooth latency, on-ear volume gestures and independent device levels depend on your hardware and drivers. The two outputs may drift apart. Protected audio can be silent on Windows.

Allow Bluetooth access on macOS for case detection. On Windows, select the battery rings in the menu to link each signal to its pair before using automatic pop-ups. Repeat this after restarting DuoPods or if the Bluetooth address changes. An unconfirmed signal labeled **In der Nähe** (nearby) could belong to someone else. The lid and earbud positions can be unavailable, especially when both AirPods are out of the case.

DuoPods processes audio and Bluetooth data locally. It requires no account and saves no recordings. The Mac menu, pop-ups, two simultaneous cards and accessibility labels have been exercised on Apple silicon. The event tests use simulated Bluetooth reports. Physical case gestures, simultaneous listening with two real pairs and runtime behavior on Windows still need hardware testing.

## Development

- [Build the apps, run tests and check real devices](DEVELOPMENT.md)
- [Render the 3D model and motion sequences](Animation/README.md)
- [Inspect the website source](docs/) or [open the German website](https://toxicsheeplol.github.io/DuoPods/de.html)

DuoPods is an independent project with no affiliation with Apple.
