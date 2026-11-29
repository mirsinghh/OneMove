# Contrato de integración Grupo 1 (visión) ↔ Grupo 2 (app)

Estado: v1, propuesta del grupo 2 (2026-11-28). Responde a las preguntas abiertas de
`PLAN_VISION.md` §6. **Verificado** = medido en el teléfono físico (HarmonyOS 6.1.0);
**propuesto** = pendiente de que el grupo 1 lo acepte.

## 1. Frames: origen y formato (verificado)
- **Origen:** cámara frontal (Camera Kit desde ArkTS) con **dos flujos de vista previa**. Uno se
  muestra en pantalla (XComponent); el otro va a un `OH_ImageReceiverNative` creado en C++
  (`cpp/camera/frame_pipeline.cpp`). Los fotogramas **no pasan por ArkTS ni por el hilo de UI**.
- **Formato:** YUV 4:2:0 semiplanar (`CAMERA_FORMAT_YUV_420_SP`, NV21). El plano Y va primero
  (`width × height` bytes con `rowStride`) y después el plano UV entrelazado.
- **Tamaño:** el perfil de análisis más pequeño con la misma relación de aspecto que la vista
  previa y ancho ≥ 640. En el teléfono de pruebas: **640×360, `rowStride` 640**.
- **FPS:** ~30 fps recibidos y procesados con el motor placeholder.

## 2. Stride, rotación y espejo (propuesto)
- `FrameView` incluye `width`, `height`, `rowStride`, `rotationDeg` y `timestampNs`.
  **Indexar siempre las filas con `rowStride`.**
- `rotationDeg` = `CameraDevice.cameraOrientation`. **En el teléfono de pruebas es 270°**: el frame
  llega en horizontal respecto al sensor.
- **El grupo 2 no rota ni aplica espejo** al buffer, para evitar una copia. **El grupo 1 aplica
  la rotación y el espejo** al interpretar los landmarks.
- `HEAD_LEFT/RIGHT` y `WINK_LEFT/RIGHT` se definen **desde el punto de vista del usuario**: la
  izquierda del usuario, no la de la imagen.

## 3. Timestamps (propuesto)
- `FrameView.timestampNs`: el timestamp de la cámara (`OH_ImageNative_GetTimestamp`), en ns.
- `GestureEvent.timestampMs`: **reloj monótono en ms** (`std::chrono::steady_clock`). La app solo
  lo usa para cooldowns y orden, nunca como hora de pared.

## 4. Memoria e hilos (verificado)
- `FrameView.data` apunta **directamente al buffer de la cámara**, sin copia. Solo es válido
  **dentro de la llamada** a `ProcessFrame(const FrameView&)`; si el motor necesita conservar algo,
  lo copia.
- `ProcessFrame` se llama en **un único hilo de trabajo** propio del pipeline, nunca en el hilo de UI
  ni en dos hilos a la vez.
- **Contrapresión:** hay un solo hueco. Si el motor está ocupado, se descarta el frame anterior y se
  conserva el más nuevo. No hay cola.
- **Punto de enganche:** `ProcessFrame()` en `cpp/camera/frame_pipeline.cpp` es hoy un placeholder
  que calcula la luminancia media. Ahí se llama a `Engine::processFrame(view)`.

## 5. Eventos hacia ArkTS (propuesto)
- **Callback con `napi_threadsafe_function`.** El motor emite `GestureEvent` desde el hilo de trabajo
  y el puente lo entrega en el hilo de ArkTS a `GestureBus.publishGesture()`.
- También se emite el **estado de seguimiento** (`tracking: boolean`; `false` = sin cara o baja
  calidad = `SUSPENDED`). La app pausa la selección mientras sea `false`.
- Formato JSON del evento (contrato v1):
  `{"schemaVersion":1,"gesture":"EYES_CLOSED","confidence":0.93,"durationMs":820,"timestampMs":123456}`
- El grupo 2 implementa el puente N-API; el grupo 1 expone una interfaz C++, por ejemplo:
  ```cpp
  struct GestureEventC { const char *gesture; float confidence; int32_t durationMs; int64_t timestampMs; };
  using GestureCallback = void (*)(const GestureEventC &, void *user);
  using TrackingCallback = void (*)(bool tracking, void *user);
  bool Initialize(NativeResourceManager *mgr, const char *modelDir, std::string &error);
  void SetCallbacks(GestureCallback, TrackingCallback, void *user);
  void ProcessFrame(const FrameView &frame);   // llamado desde el hilo de trabajo
  void SetCalibrationProfile(const std::string &json);
  void SetGestureEnabled(const char *gesture, bool enabled);
  void Reset();
  void Release();
  ```

## 6. Modelos (lado del grupo 1)
Los carga el grupo 1 desde `rawfile` con `NativeResourceManager` (ya lo hace `runModelSelfTest`).
La app pasa `context.resourceManager` en `initialize`.

## 7. Nombres de gestos (v1)
| Gesto | P | Comentario |
|---|---|---|
| `EYES_CLOSED` | P0 | Cierre sostenido ≥ `holdMs`. **Nunca** un parpadeo natural. Es la selección por defecto (ELA) |
| `HEAD_LEFT` / `HEAD_RIGHT` | P0 | Desde el punto de vista del usuario |
| `HEAD_UP` / `HEAD_DOWN` | P1 | Inclinación vertical (pitch, estimada con z). **Requieren calibración**: arrancan desactivados |
| `MOUTH_OPEN` | P0 | |
| `WINK_LEFT` / `WINK_RIGHT` | P1 | Un solo ojo; importante para usuarios tras un ictus (un lado más débil) |
| `GAZE_LEFT` / `GAZE_RIGHT` / `GAZE_UP` | P1 | Solo si es fiable |

El grupo 1 emite gestos y el grupo 2 decide las acciones (`engine/ActionMapper.ets`), con cooldown
por gesto también en la app.

## 8. Mientras tanto
La app funciona con el **Mock Engine** (`services/MockEngineService.ets`), que emite el mismo
`GestureEvent` y se marca en pantalla como **SIMULADO**. Para integrar el motor real basta con que
el puente publique en `GestureBus`.

## 9. Estado de la integración (rama `unified`)
El motor real del grupo 1 ya está conectado:
`CameraService` (ArkTS) → `frame_pipeline.cpp` (hilo de trabajo) → `engine_host` → `IGestureEngine`
(`engine/gesture_engine.cpp`) → `napi_threadsafe_function` → `NativeEngineService.ets` → `GestureBus`.
- `FrameView` es único (`engine_api.h`); el pipeline rellena `format = NV21`, `mirrored = true` y
  `timestampMs` (de `timestampNs`).
- API N-API nueva: `initEngine(modelPaths, onEvent)` / `releaseEngine()` (ver `Index.d.ts`).
- `Index` arranca cámara + motor al entrar, con vista previa pequeña. Si no hay cámara o el motor falla
  (emulador), queda el Mock Engine marcado SIMULATED. Con el motor real, el panel simulado se oculta salvo
  que el cuidador lo active.
- Calibración: pantalla `pages/Calibration` (Caregiver > Calibrate active profile). Reposo + 3 niveles (100 %, 65 % y 35 %
  de la amplitud de la persona) por gesto del perfil que el motor soporte. El perfil resultante
  (CalibrationProfile v1) se guarda por perfil en Preferences y se aplica al arrancar el motor.
- Los umbrales de las plantillas de perfil (`Defaults.ets`) son marcadores: sus unidades no son las del motor,
  así que NO se envían. De la plantilla solo se toman los gestos activos y `holdMs`/`cooldownMs` (hasta calibrar).
- Actualizado 2026-11-29: el motor ya calcula `WINK_LEFT/RIGHT` y `GAZE_LEFT/RIGHT` (experimentales, requieren calibrar) y
  están como disponibles en `GestureLibrary.ets`; las cuatro diagonales y `GAZE_UP` siguen ocultas en la app. Pendiente:
  validar todo con más personas en el teléfono físico.
