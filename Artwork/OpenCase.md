# Charging case and AirPods

The pop-up uses original 3D geometry from [render.py](../Animation/render.py). Blender renders the case, hinge, earbud housings, stems, contacts, vents and silicone tips with a common camera and studio lighting. Each app draws the device name, levels and charging indicators separately.

| Asset | Frame size | Layout | Contents |
| --- | --- | --- | --- |
| `CaseMotion.png` | 300 × 300 | 10 × 9 | Lid opens and both AirPods turn gently. |
| `CaseClose.png` | 300 × 300 | 6 × 6 | Lid closes with the AirPods inside. |
| `CaseLift.png` | 600 × 300 | 6 × 8 | Each AirPod clears the rim and settles beside the case. Reverse playback returns it. |
| `CaseApart.png` | 600 × 300 | 6 × 6 | Lid closes with the AirPods outside. |
| `OpenCase.png` | 300 × 300 | 1 × 1 | Open case with both AirPods inside. |
| `CaseRest.png` | 600 × 300 | 1 × 3 | Resting positions with the left, right or both AirPods outside, in that order. |

Each half of a wide frame can be read independently. For a closing case with only one AirPod inside, the player combines that side of the seated sequence with the corresponding outside view on the other side. The camera, hinge and center line stay aligned. See [Rendering and playback](../Animation/README.md) to rebuild the assets.
