# Third-party components and licenses

This file lists what OneMove ships or depends on and the license evidence we actually have. Where we have not verified a
license text, it says so. OneMove's own license is decided by the authors and is **not set yet** (see README).

| Component | Used for | License | Evidence / status |
|---|---|---|---|
| **MediaPipe Face Landmarker** models (`face_detector` = BlazeFace short range, `face_landmarks_detector` = FaceMesh 478 points), converted from TFLite to MindSpore Lite `.ms` | Face detection and landmarks (`entry/src/main/resources/rawfile/models/*.ms`) | Apache License 2.0 | Declared as `apache-2.0` in the Hugging Face model card metadata (`litert-community/MediaPipe-FaceLandmarker`, source `.task` SHA-256 in `OneMove/docs/vision-engine.md`). The linked model-card PDFs were **not** read. The MediaPipe repository is Apache-2.0. The converted `.ms` files are derivative works of those models. |
| **MediaPipe source** (anchor generation, NMS, ROI and projection parameters) | Re-implemented in C++ in `vision/face_pipeline.cpp`; parameters copied from the official graphs | Apache License 2.0 | Source files are cited in `OneMove/docs/vision-engine.md`. No MediaPipe source code is vendored. |
| **MindSpore Lite** (NDK runtime shipped in the HarmonyOS SDK, `libmindspore_lite_ndk.so`; converter 2.7.1 used offline) | Model conversion and on-device inference | Apache License 2.0 (upstream MindSpore) | Not included in this repository; the runtime comes from the SDK and the converter is downloaded by `tools/model_conversion/fetch_models.ps1` with a SHA-256 check. License text not verified by us. |
| **HarmonyOS / OpenHarmony SDK** (ArkTS, ArkUI, Camera Kit, Image Kit, NDK) | Platform | Per the SDK terms (Huawei) and OpenHarmony licenses | Not redistributed here. |
| `@ohos/hypium`, `@ohos/hamock` | ArkTS unit tests (dev only) | Not verified | Fetched by ohpm; not bundled in the app. |
| App icons (`entry/src/main/resources/base/media/ic_*.svg`) | UI icons | **Origin not documented** | Hand-written SVGs; if any are derived from an icon set, the attribution is still to be confirmed by the authors. |
| OneMove logo and launcher icon (`docs/brand`, `AppScope`, `entry` media) | Branding | Authors' own work (to be confirmed) | |

## Apache License 2.0

The Apache-2.0 components above are used under the terms of the license at <https://www.apache.org/licenses/LICENSE-2.0>.
When redistributing the `.ms` models, keep this notice and the pointer to the upstream project.

## What is not used

No fonts are bundled (system fonts only), no pictogram set (ARASAAC or similar), no analytics or advertising SDKs, and no
cloud AI service.
