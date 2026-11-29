# PLAN_VISION — Grupo 1: visión, reconocimiento y calibración

Estado: borrador v0.1 (2026-11-28). Documento vivo: cada decisión indica si está **verificada** (comprobada en este equipo o en el SDK instalado), **documentada** (leída en documentación o modelos oficiales, no reproducida aquí) o **pendiente** (sin verificar).

## 1. Entorno comprobado

| Elemento | Resultado | Estado |
|---|---|---|
| Proyecto | `OneMove`, Native C++, módulo `entry`, `compatibleSdkVersion 6.1.0(23)`, `targetSdkVersion 6.1.1(24)`, bundle `com.hackatum.onemove` | verificado |
| SDK instalado | Solo HarmonyOS 6.1.1 (API 24). No hay SDK 23 instalado | verificado |
| Dispositivo | Pura 70 con HarmonyOS 6.1.0 (dato de los organizadores). `hdc list targets` devolvió vacío durante la comprobación: el móvil no estaba conectado | pendiente |
| ABI | `entry/build-profile.json5` compila `arm64-v8a` y `x86_64` | verificado |
| MindSpore Lite NDK | `libmindspore_lite_ndk.so` presente para `aarch64-linux-ohos` y `x86_64-linux-ohos`; cabeceras en `sysroot/usr/include/mindspore/` | verificado |
| Otras libs del SDK | `libohcamera.so`, `libimage_*`, `libpixelmap*`, `librawfile.z.so`, `libneural_network_runtime.so` | verificado |
| Herramientas del PC | `hdc.exe 3.2.0d` y `cmake.exe` dentro del SDK. No hay `g++`/`cmake` en el PATH. Python 3.14 con `numpy` y `onnxruntime`; sin `tensorflow`/`tflite`/`mediapipe`. Docker instalado | verificado |

Consecuencia: compilamos contra la API 24 con mínimo 23. **No usar APIs marcadas como introducidas en 24.** Confirmar la API real del móvil con `hdc shell param get const.ohos.apiversion` cuando esté conectado.

## 2. Decisión de modelos y runtime

### 2.1 Port completo de MediaPipe — descartado
No lo hemos intentado ni medido; el descarte es por razonamiento. Exige Bazel, el grafo de calculadores, TFLite y dependencias Android/Linux, y no hay objetivo `ohos` conocido. Con el tiempo del hackathon no compensa. Se conserva MediaPipe **Python solo como referencia de pruebas** (generar landmarks de referencia), nunca en la app.

### 2.2 Ruta elegida: modelos de MediaPipe + MindSpore Lite (NDK)
Motivo: MindSpore Lite ya viene en el SDK para arm64 y x86_64, con API C (`OH_AI_*`).

**API verificada en las cabeceras locales:** `OH_AI_ModelCreate`, `OH_AI_ModelBuild` (desde buffer), `OH_AI_ModelBuildFromFile`, `OH_AI_ModelPredict`, `OH_AI_ModelGetInputs/Outputs`, `OH_AI_ContextSetThreadNum`, `OH_AI_DeviceInfoCreate`, `OH_AI_DeviceInfoSetEnableFP16`, y descubrimiento/selección de dispositivos NNRT. El único tipo de modelo es `OH_AI_MODELTYPE_MINDIR` (los ficheros `.ms`).

**Modelos (Face Landmarker `.task`, ZIP con varios modelos):**

| Fichero dentro del bundle | Entrada | Salidas | Normalización | Tamaño |
|---|---|---|---|---|
| `face_detector.tflite` (BlazeFace short range) | `[1,128,128,3]` float32 | `regressors [1,896,16]`, `classificators [1,896,1]` (sin decodificar) | mean 127.5, std 127.5 | 229,7 KB |
| `face_landmarks_detector.tflite` | `[-1,256,256,3]` float32 | `Identity [-1,1,1,1434]` (478×3), presencia `[-1,1,1,1]`, `tongue_out` | mean 0, std 255 | 2,55 MB |
| `face_blendshapes.tflite` (opcional, P1) | `[1,146,2]` float32 | 52 coeficientes `[0,1]` | no indicada | 955 KB |
| `geometry_pipeline_metadata_landmarks.binarypb` | — | datos de la matriz de transformación facial | — | 19 KB |

Documentado en las fichas de Hugging Face de `litert-community` y en la guía de MediaPipe (no reproducido localmente). Licencia: `apache-2.0` según los metadatos de las fichas, que remiten a las fichas PDF de Google; el repositorio MediaPipe es Apache 2.0. **Pendiente:** abrir los PDF de las fichas y copiar el texto de licencia a `THIRD_PARTY_LICENSES`. Usos fuera de alcance según las fichas: vigilancia, identificación, decisiones críticas; operación fiable con roll/pitch ±45° y yaw ±90° del detector.

**Conversión:** `converter_lite --fmk=TFLITE --modelFile=<m>.tflite --outputFile=<m>`; produce `<m>.ms`. Hay paquete para Windows x64 y Linux x64 (versiones 2.7.1 y 2.11.0 documentadas). El modelo de landmarks tiene batch dinámico (`-1`): fijarlo con `--inputShape`.

### 2.3 Fallback
Si MindSpore Lite no ejecuta algún modelo (operador no soportado, versión incompatible): (1) ONNX Runtime o TFLite compilados para `ohos` arm64 (hay `onnxruntime` solo en el PC; no se ha comprobado un build para OpenHarmony), (2) modelos ligeros equivalentes (por ejemplo detector + landmarks de otra familia) con runtime verificado. Se decide solo tras un fallo registrado en `docs/vision-engine.md`.

## 3. Arquitectura del motor

```
Frame (G2) → ImageProcessor → FaceDetector → ROI/alineación → FaceLandmarker
  → FeatureExtractor (EAR, MAR, pose cabeza) → TemporalFilters (EMA/mediana)
  → Calibration (perfil) → GestureStateMachine → GestureEvent
```

Principios:
- `gestures/` y `calibration/` en **C++ puro**, sin dependencias de OpenHarmony, para compilarlos y probarlos en el PC (Docker/Linux o toolchain de Windows).
- `vision/` aísla el runtime tras una interfaz (`InferenceEngine`), de modo que cambiar de runtime no toca el resto.
- El motor **emite gestos, nunca acciones**. Sin almacenamiento de imágenes por defecto.
- Un solo rostro en el MVP; pérdida de rostro o baja calidad ⇒ estado `SUSPENDED`, sin eventos.

### Puntos técnicos a resolver (verificar antes de dar por buenos)
- **Detector:** generar los 896 anclajes y decodificar `regressors`/`classificators` (16 valores: caja + 6 puntos clave). Los parámetros del generador de anclajes (strides, escalas) deben copiarse del grafo de MediaPipe del modelo short range; **no los doy por conocidos de memoria, se verifican contra el repositorio**.
- **Recorte alineado:** rotar el recorte según la línea de los ojos y escalar la caja antes de pasar a 256×256 (warp afín bilineal propio, sin OpenCV). Transformar los landmarks al espacio del frame original.
- **Seguimiento:** reutilizar la caja de landmarks del frame anterior y volver a detectar solo si la presencia baja del umbral (evita inferencias innecesarias).
- **Pose de cabeza:** los landmarks traen z relativa. Estimar yaw/pitch/roll ajustando una transformación rígida (Kabsch/Procrustes) a una cara canónica, o con ratios geométricos de respaldo. La matriz de transformación de MediaPipe no está en el modelo `.tflite`; no la replicamos. Diferenciar **rotación** de **desplazamiento** normalizando por el tamaño de la cara.
- **Ojos y boca:** EAR y MAR sobre índices de la malla de 478 puntos (a confirmar con el mapa oficial de la malla).
- **Espejo:** la cámara frontal suele dar imagen en espejo. `HEAD_LEFT/RIGHT` se define desde el punto de vista del usuario; acordar con G2 quién aplica el espejo (ver §6).

## 4. Gestos y orden de trabajo

- **P0:** `HEAD_LEFT`, `HEAD_RIGHT`, `MOUTH_OPEN`, `EYES_CLOSED` (cierre sostenido).
- **P1** (solo tras validar P0): `HEAD_UP/DOWN`, guiños, cejas, ojos. **P2:** mano, dedos, hombros — fuera del MVP.
- Máquina de estados por gesto: `IDLE → CANDIDATE → CONFIRMED → COOLDOWN → IDLE`, con EMA, mediana cuando proceda, histéresis (umbral de activación > liberación), duración mínima, cooldown y *gating* por calidad. Un gesto mantenido genera **un** evento, y el parpadeo natural no debe activar `EYES_CLOSED` (duración mínima superior a un parpadeo típico, valor concreto a fijar con medidas).

## 5. Calibración

1. Reposo (varios segundos): línea base de orientación, apertura de ojos/boca, variabilidad y calidad.
2. Repeticiones de cada gesto disponible: amplitud, duración, velocidad, repetibilidad.
3. Salida por gesto: `baseline`, `activationThreshold`, `releaseThreshold`, `holdMs`, `cooldownMs`, sensibilidad y calidad mínima; editable después.
4. Validaciones: repetibilidad, falsas activaciones en reposo, aviso si dos gestos se confunden, opción de desactivar uno. No es diagnóstico médico.

## 6. Contrato con el grupo 2 (borrador, a cerrar en `docs/integration-contract.md`)

Tipos de la versión 1 (`GestureEvent`, `GestureConfig`, `CalibrationProfile`) según el enunciado del grupo. API propuesta: `initialize`, `processFrame`, `startCalibration`, `captureCalibrationSample`, `finishCalibration`, `getCalibrationProfile`, `setCalibrationProfile`, `setGestureEnabled`, `reset`, `release`. Son contratos nuestros, no APIs de HarmonyOS.

**Preguntas abiertas para el grupo 2 (bloquean el puente N-API):**
1. Origen y formato del frame: ¿`ohcamera` directo o `ImageReceiver`? ¿RGBA, YUV (NV21/NV12) o JPEG? Dimensiones y FPS.
2. Stride, rotación y espejo: ¿quién los corrige?
3. Timestamps: unidad (ms monótonos) y origen.
4. Propiedad de memoria del buffer y hilo en el que se llama a `processFrame`.
5. Cómo entregan los eventos a ArkTS: callback o cola consultable.
6. Ruta de los modelos: `rawfile` con `OH_ResourceManager` o ruta del sistema de ficheros (la guía oficial consultada usa rutas de ficheros; **la carga desde `rawfile` no está documentada en lo leído**, hay que probarla).

## 7. Estructura de carpetas (adaptada al repositorio real)

```
OneMove/
├── docs/                         PLAN_VISION.md, vision-engine.md, integration-contract.md
├── tools/model_conversion/       scripts de extracción de .task y conversión a .ms
├── tests/{vision,gestures,calibration}/
└── entry/src/main/
    ├── cpp/{vision,gestures,calibration,common}/   + CMakeLists.txt existente
    └── resources/rawfile/models/                   .ms y licencias
```
No tocar ArkUI ni el puente N-API del grupo 2 sin coordinar. Ramas `feature/vision-engine` y `feature/gesture-engine` hacia `develop`. (Nota 2026-11-29: ya es un repositorio git y el trabajo se integra en la rama `unified`.)

## 8. Reparto

| Persona 1 (modelos y landmarks) | Persona 2 (gestos y calibración) |
|---|---|
| Extraer modelos del `.task`, convertir a `.ms`, comprobar equivalencia con TFLite | Características (EAR/MAR/pose) sobre landmarks sintéticos |
| Inferencia nativa con MindSpore Lite, preprocesado, anclajes, recorte | Filtros, máquina de estados, calibración |
| Landmarks reales en el móvil | Pruebas de secuencias temporales en el PC |

La persona 2 no espera a la 1: trabaja con landmarks sintéticos o capturados con MediaPipe Python.

## 9. Hitos (orden de ejecución)

| # | Hito | Criterio de salida |
|---|---|---|
| 0 | Compilación nativa en el Pura 70 | La función `add` del Hello World responde desde ArkTS en el móvil |
| 1 | Modelo y runtime | Un modelo convertido a `.ms` ejecuta con una imagen estática en el móvil |
| 2 | Landmarks reales | Landmarks de una imagen autorizada coinciden con los de referencia (tolerancia a fijar) |
| 3 | Tres gestos | `HEAD_LEFT/RIGHT`, `MOUTH_OPEN` desde landmarks, con pruebas |
| 4 | Filtros y calibración | Dos sensibilidades; sin repeticiones al mantener el gesto |
| 5 | API C++ e integración con G2 | Eventos consumibles por N-API |
| 6 | Tiempo real y documentación | Medidas de latencia/FPS en el móvil; README y AI_WORKFLOW |

Hitos 3–4 se desarrollan **en paralelo** al hito 1–2.

## 10. Riesgos

| Riesgo | Impacto | Mitigación |
|---|---|---|
| Versión del convertidor mayor que el runtime del móvil. La documentación indica que un `.ms` se ejecuta con el runtime de la misma versión que el convertidor o superior; no conocemos la versión del runtime del Pura 70 | El modelo no carga | Probar con un modelo mínimo en el hito 0–1; guardar varias versiones del convertidor (2.7.1 y 2.11.0 con enlaces documentados; probar versiones más antiguas si falla) |
| Operador no soportado en TFLite→`.ms` (lista de operadores no leída) | No se puede convertir el modelo de landmarks | Consultar la lista de operadores; fallback de §2.3 |
| Equivalencia numérica del modelo convertido | Landmarks erróneos | Comparar salidas contra TFLite con una misma entrada. En el PC no hay TFLite en Python 3.14: usar un venv/Docker con una versión de Python compatible (a comprobar) |
| El móvil no se conecta o no se puede firmar | Sin pruebas reales | Probar hito 0 ya; avanzar en el PC con tests |
| Falta SDK 23 y el runtime del móvil es 6.1.0 | Uso accidental de API 24 | Revisión de APIs; confirmar `apiversion` del móvil |
| Sin compilador de host (`g++`/`cmake` ausentes del PATH) | Tests nativos en PC complicados | Usar Docker (Linux) o el `cmake.exe` del SDK con un compilador de Windows (por comprobar) |
| Rendimiento en tiempo real | Latencia alta | CPU con hilos y fp16 desactivado de inicio; evaluar NNRT solo con medidas |
| Voluntariedad del gesto | Falsas activaciones | Calibración, duración mínima y análisis temporal. **No se afirma certeza** |
| Privacidad | Datos faciales | No guardar imágenes por defecto; procesado 100 % local |

## 11. Lo que NO está verificado
(Histórico, 2026-11-28: casi todo esto ya se verificó; ver `vision-engine.md` y `FUNCIONALIDADES.md`. Los modelos están convertidos y se ejecutan en el móvil.)
- Que el móvil ejecute los modelos convertidos (ningún modelo se ha convertido ni ejecutado todavía).
- La lista de operadores soportados y la versión de MindSpore Lite del dispositivo.
- La carga de modelos desde `rawfile`.
- Los parámetros exactos de anclajes y los índices de la malla (a copiar de fuentes oficiales).
- El texto de licencia de los PDF de las fichas.

## 12. Fuentes
- MediaPipe Face Landmarker: <https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker>
- Ficha del bundle: <https://huggingface.co/litert-community/MediaPipe-FaceLandmarker>
- Ficha BlazeFace short range: <https://huggingface.co/litert-community/MediaPipe-FaceDetector-BlazeFace-Short-Range>
- Convertidor MindSpore Lite: <https://mindspore.cn/lite/docs/en/master/converter/converter_tool.html>
- Descargas MindSpore Lite: <https://www.mindspore.cn/lite/docs/en/master/use/downloads.html>
- Guía MindSpore Lite (C/C++) de OpenHarmony: <https://gitcode.com/openharmony/docs/blob/master/en/application-dev/ai/mindspore/mindspore-lite-guidelines.md>
