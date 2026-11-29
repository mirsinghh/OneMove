# OneMove

**Hands-free messaging for people who cannot use a touchscreen.** OneMove is a native HarmonyOS app that turns *one reliable
movement per person* (eyes, head, mouth) into a command, so someone with severe motor disability can send simple messages
("I am thirsty", "I am in pain", "Please come") to a caretaker. Everything the AI does runs **on the phone**: no cloud, no
server, and camera frames are never stored.

Built at **hackaTUM 2026 – Huawei Challenge "Imagine What's NEXT"**.
Lead area: **Intelligence** (on-device AI that understands intent from natural input). It also uses **Unification**
(two phones: the person's and the caretaker's, linked on the local network).
Path: **native app** (ArkTS/ArkUI + C++ NDK). We investigated the *system feature* path and found it is not possible with the
public SDK; see [Platform issues](#platform-issues-we-hit).

> Demo video: <https://youtu.be/AC0nd0LRRgc>
> Not a medical device. It does not replace emergency services. It has not been tested with patients.

---

## What it does

**The person (patient phone, on a stand)**
- 3×3 grid of messages with pictograms. Navigation by **auto-scan** (one gesture) or **direct** (previous / next / select).
- Gestures from the front camera: eyes closed (held), head left / right, mouth open; head up / down, winks and gaze left / right
  are available after calibration (experimental).
- Per-person **profiles** (gesture → action) and a guided **calibration** that fits thresholds to what *that* person can do, and
  switches off a gesture that cannot be told apart from rest.
- Safety rules: a normal blink never selects, gestures pause when the face is lost, normal messages ask for confirmation, urgent
  ones are sent at once, and the person can cancel by repeating *Select* within 5 s.
- Screen stays on, dims at night, vibrates on alerts.

**The caretaker**
- On the patient phone: edit profiles, calibrate, choose the navigation mode (Caretaker button on the home screen).
- On their own phone (*role: caretaker*): live status (*All good / Check on … / Needs attention / Not connected*), alert cards with
  **"I'm on my way"**, battery warnings, notifications. Phones are linked on the local network (**CareLink**), paired either by
  HarmonyOS device discovery + PIN, or by IP + 4-digit code.

## How it works

```
front camera ─► native frame pipeline (C++, own thread, drops frames when busy)
   ─► MindSpore Lite: BlazeFace detector + FaceMesh landmarks (478 points)   ← on-device inference
   ─► features (head yaw/pitch/roll, eye openness, mouth, iris)
   ─► gesture tracker (smoothing, hysteresis, minimum hold, cooldown) + "voluntary vs natural" filter
   ─► gesture event ─► ArkTS: profile → action → patient screen ─► alert ─► CareLink (TCP, local network) ─► caretaker phone
```

Code map (`OneMove/` is the DevEco project):

| Path | What |
|---|---|
| `OneMove/entry/src/main/cpp/vision`, `gestures`, `calibration`, `engine`, `camera` | native engine: models, features, gestures, calibration, N-API bridge |
| `OneMove/entry/src/main/ets` | ArkTS app: `pages/`, `services/` (camera, engine, CareLink, profiles), `engine/`, `models/` |
| `OneMove/entry/src/main/resources/rawfile/models` | the two converted models (`.ms`, 5.3 MB) |
| `OneMove/tools/model_conversion` | reproducible TFLite → `.ms` conversion and equivalence checks (Docker) |
| `OneMove/tools/push-relay`, `tools/carelink` | optional push relay and CareLink simulators |
| `OneMove/tests` | C++ unit tests (Docker) |
| `OneMove/docs` | design notes and the engine log (`vision-engine.md`), in Spanish |

## Requirements

- DevEco Studio 6.1.1 with the HarmonyOS SDK **API 24** (the app declares compatible API 23, `compatibleSdkVersion 6.1.0(23)`).
- A **physical HarmonyOS phone** to see the real thing: the emulator's camera cannot be used for face detection.
  Developed and verified on a Pura 70 (ADY-AL00, HarmonyOS 6.1.0); the app also installs and starts on a PLR-AL00 (HarmonyOS 7.0.0).
- A Huawei developer account for a **debug signature** (unsigned HAPs do not install on a device).
- Docker Desktop only if you want to run the C++ tests or re-convert the models.

## Build, install, launch

1. Open the `OneMove/` folder in DevEco Studio.
2. *File → Project Structure → Signing Configs → Automatically generate signature* (this writes your own certificate paths into
   `OneMove/build-profile.json5`; **do not commit that file**, it contains key passwords).
3. Build and run on the phone, or from a terminal (PowerShell, adjust paths):

```powershell
cd OneMove   # the DevEco project folder inside the repository
# From a fresh clone, install the dependencies first (DevEco Studio does this by itself when it opens the project).
# Without it the ArkTS build fails with "arkts-no-any-unknown" errors where `libentry.so` is imported.
& 'C:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin\ohpm.bat' install --all

$env:JAVA_HOME      = 'C:\Program Files\Huawei\DevEco Studio\jbr'
$env:DEVECO_SDK_HOME = 'C:\Program Files\Huawei\DevEco Studio\sdk'
$env:NODE_HOME      = 'C:\Program Files\Huawei\DevEco Studio\tools\node'
$env:Path = "$env:JAVA_HOME\bin;$env:NODE_HOME;$env:Path"
& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' assembleHap --mode module -p module=entry@default -p product=default --no-daemon

$hdc = 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdc install -r entry\build\default\outputs\default\entry-default-signed.hap
& $hdc shell aa start -a EntryAbility -b com.hackatum.onemove
```

(`JAVA_HOME` is required: without it the packaging step fails with `spawn java ENOENT`.)

Checked on 2026-11-29: a clean clone of the `unified` branch with no signing configuration, after `ohpm install`, builds an
**unsigned** HAP (~9.8 MB). An unsigned HAP does not install on a phone: sign it with your own certificate (step 2). A
debug-signed HAP is attached to the GitHub release `v1.0-hackatum`; it only installs on devices covered by our debug certificate.

4. First launch asks *who this phone is for*: **the person** or **a caretaker**. Grant the camera permission on the person's phone.
5. Try it: on the person's phone choose a profile in *Caretaker → Calibrate* (about 5–7 minutes), then use the patient screen.
   For the caretaker phone choose the caretaker role and tap **Find the person's phone**.

## Run the tests

```powershell
powershell -ExecutionPolicy Bypass -File OneMove\tests\run_tests.ps1
```

Five C++ suites (225 + 13 464 + 128 + 82 + 83 checks, all passing on 2026-11-29, with AddressSanitizer/UBSan). They cover face
features, the detector/landmark geometry, the gesture tracker, the voluntary filter and calibration. They do **not** cover the
camera pipeline, the N-API bridge, or the ArkTS UI/services.

## Verifying that the AI runs locally

- The models ship inside the HAP and are copied to the app sandbox (`…/files/models/*.ms`); inference uses MindSpore Lite on the CPU.
- The native code links only MindSpore Lite, `rawfile`, the image receiver and hilog: no network library, and no network symbol
  appears in `OneMove/entry/src/main/cpp`.
- On a running phone, `hdc shell hilog` shows the engine tag `MotionAccessEngine` every ~2 s (`stats: fps=… avg=…us`).
  The app's own sockets (by UID in `/proc/net/tcp`) are only the CareLink listener, the link to the caretaker phone on the local
  network and a UDP socket.
- The only features that use the network are CareLink (local network) and the optional push relay (off by default).

## What is verified, and what is not

| Verified on a phone | Not verified |
|---|---|
| Face detection + landmarks on device; ~30 fps, ~22 ms/frame with a face (`docs/vision-engine.md`) | Accuracy across people, skin tones, glasses, facial asymmetry; no dataset evaluation |
| Eyes closed, head left/right, mouth open as selection/navigation gestures | The *voluntary vs natural* filter: weights are hand-set, **not trained**; calibration with more people |
| Patient screen, profiles, alert flow, cancel window | Head up/down, winks and gaze with real users |
| CareLink between two real phones | CareLink on a different home network; Push Kit (not operational: placeholder `client_id`) |
| Models converted and checked against the TFLite originals with synthetic inputs | Equivalence on real face images (needs a reference set) |

## Platform issues we hit

- **No system-wide control for third-party apps.** `AccessibilityExtensionContext` / `AccessibilityElement` are `@deprecated since 12`
  with no replacement ("the system no longer opens this capability"), so OneMove cannot drive other apps. It controls its own
  interface; see `OneMove/docs/accessibility-kit-research.md`.
- **ImageReceiver on API 24.** `image.createImageReceiver(size, ImageFormat.YCBCR_422_SP, n)` throws 401; the options overload
  (API 23) works. Preview frames arrive as NV21 and `getComponent(YUV_Y/U/V)` is unsupported; the whole buffer comes through
  `ComponentType.JPEG`. We read frames in C++ with `OH_ImageReceiverNative` instead.
- **Camera frame rate** is limited to a 12–30 fps range on the test phone, so more than 30 fps is not available.
- **MindSpore Lite converter on Windows** does not start (missing `libssp-0.dll`); we convert in Docker (`ubuntu:22.04`).
- **Signing:** unsigned HAPs do not install; reinstalling with a different certificate fails with *install sign info inconsistent*.
- **SDK versions:** the installed SDK is API 24 while the minimum is API 23, so API 24-only calls must be avoided.
- **Emulator:** no usable front camera, and its NAT address is not reachable from a phone (CareLink needs the bridge in `tools/carelink`).
- **Push Kit** needs an AppGallery Connect project (`client_id`) and a relay holding a service-account key; not set up here.

## Privacy and limitations

- Processing is on the device; images are not saved, uploaded or logged. Landmark dumps exist only behind a compile-time flag that is off.
- CareLink sends the alert text, the profile name, battery and status on the local network, **unencrypted** and guarded only by a
  4-digit code (or a trusted HarmonyOS device). It is a prototype, not a secure channel.
- The Caretaker button on the home screen has no lock, and the caretaker console also shows **camera diagnostics (a live camera
  preview) and simulation switches** by default; five taps on the DIAGNOSTICS title hide them. The Huawei Push settings are hidden.
- Third-party models and libraries: see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
- How AI was used to build it: see [AI_WORKFLOW.md](AI_WORKFLOW.md).
