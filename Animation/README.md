# Rendering the DuoPods case

The [Blender script](render.py) creates the entire scene and animates the hinge and each AirPod in 3D. The rendered [sheets and stills](../Artwork/OpenCase.md) are included in the repository. You only need Blender and Python when changing the model or the motion.

## Build the frame sheets

These commands run from the project root on macOS with Python 3.13, the Blender 5.2.6 Python module, Swift and Core Graphics. Render each sequence into its own folder. Pack them in the order shown so that the endpoints match across sequences.

```sh
mkdir -p build/frames build/closing build/lift build/apart
python3.13 -m venv build/renderer
build/renderer/bin/python -m pip install bpy==5.2.6
build/renderer/bin/python Animation/render.py --out build/frames
build/renderer/bin/python Animation/render.py --closing --out build/closing
build/renderer/bin/python Animation/render.py --lift --out build/lift
build/renderer/bin/python Animation/render.py --apart --out build/apart
swiftc -O Animation/pack.swift -o build/pack
build/pack build/frames Artwork
build/pack build/closing Artwork --closing
build/pack build/lift Artwork --lift
build/pack build/apart Artwork --apart
```

By default Cycles uses 48 samples per frame. Use `--metal` on a compatible Mac, `--skip` to resume a render and `--scene` to save an editable Blender scene. For a quick review of the lift, add `--frames 0 14 24 39 53` to the third render command. Complete all frames before packing.

[pack.swift](pack.swift) downsamples the frames, checks their aspect ratio, rejects blank or clipped renders and writes transparent PNG sheets in row-major order. It copies the open and closed endpoints into the hinge sequences. The first lift frame uses the open still, and the wide closing sequence starts from the final lift pose.

## Playback at 60 frames per second

- **Opening** takes 90 frames. The lid pivots about the rear hinge. Both AirPods rise slightly, turn in opposite directions and settle into their slots.
- **Removal and return** each take 54 frames per AirPod (0.9 seconds). A cubic B-spline controls position and rotation together. Repeated end controls ease the stem out of its socket and bring it to rest beside the case. The stem clears the rim before the AirPod moves sideways. The return uses the same frames in reverse. When both move together, one trails the other by three frames. A new gesture starts at the current position of each AirPod.
- **Closing** takes 36 frames from a fully open case. If the user closes it partway through another gesture, the player first completes the relevant movement or reverses the partial opening. It keeps consecutive poses through the transition. Both sides follow the same hinge angle. The card then fades for 260 ms.
- **Reduced motion** uses the four resting views, including the open case with both AirPods seated. Battery updates keep the existing pose and timer.

The [Mac](../macOS/CaseMotion.swift), [Windows](../Windows/CaseMotion.hpp) and [browser](../docs/motion.js) players use elapsed time to select a frame. A wide shot consists of a 300-pixel square on each side of the center line. Independent frame indices let a single AirPod move without shifting the case or the other AirPod.

![Opening, removing and returning each AirPod and closing the case, with sample battery readings](Preview.png)

The README uses an animated PNG with a [frame delay](https://www.w3.org/TR/png-3/#11fcTL) of 1/60 second. It loops from an open pose so the case and battery readings are visible in static viewers. The [60 fps MP4](https://github.com/toxicsheeplol/DuoPods/releases/download/v1.7.3/DuoPods-Animation.mp4) starts with the opening gesture. The two exports use the same 434 frames in a different starting order.

## Refresh the website assets

The interactive preview uses smaller WebP versions of the same sequences. Run these commands with an FFmpeg build that includes libwebp.

```sh
ffmpeg -y -i Artwork/CaseMotion.png -frames:v 1 -c:v libwebp -compression_level 6 -quality 91 docs/assets/case-sequence.webp
ffmpeg -y -i Artwork/CaseClose.png -frames:v 1 -c:v libwebp -compression_level 6 -quality 91 docs/assets/case-close.webp
ffmpeg -y -i Artwork/CaseClose.png -vf crop=300:300:1500:1500 -frames:v 1 -c:v libwebp -compression_level 6 -quality 94 docs/assets/case-closed.webp
ffmpeg -y -i Artwork/CaseLift.png -frames:v 1 -c:v libwebp -compression_level 6 -quality 92 docs/assets/case-lift.webp
ffmpeg -y -i Artwork/CaseRest.png -frames:v 1 -c:v libwebp -compression_level 6 -quality 94 docs/assets/case-rest.webp
ffmpeg -y -i Artwork/CaseApart.png -frames:v 1 -c:v libwebp -compression_level 6 -quality 92 docs/assets/case-apart.webp
cp Artwork/OpenCase.png docs/assets/case.png
```
