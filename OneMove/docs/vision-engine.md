# vision-engine — registro de decisiones y pruebas

Solo se anota lo que se ha ejecutado. Fecha de la primera entrada: 2026-11-28.

## Conversión de modelos (hito 1, parte 1)

**Fuente:** `face_landmarker.task` de `litert-community/MediaPipe-FaceLandmarker` (Hugging Face), licencia `apache-2.0` según la ficha.

| Fichero | SHA-256 | Tamaño |
|---|---|---|
| `face_landmarker.task` | `64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff` | 3 758 596 B (según la ficha) |
| `face_detector.tflite` | `b4578f35940bf5a1a655214a1cce5cab13eba73c1297cd78e1a04c2380b0152f` | 229 746 B |
| `face_landmarks_detector.tflite` | `c7d54204ce0448474c7f3fa9af494787c0965cbdd6f20fc72867e43046bd43d5` | 2 553 590 B |
| `face_blendshapes.tflite` | `4f36dded049db18d76048567439b2a7f58f1daabc00d78bfe8f3ad396a2d2082` | 955 312 B |

**Convertidor:** MindSpore Lite 2.7.1 para Linux x64 (SHA-256 `78d288af…456f`, coincide con el publicado), ejecutado en Docker con `ubuntu:22.04`.
El convertidor de Windows 2.7.1 no arranca en este PC (falta `libssp-0.dll`, runtime de mingw-w64); descartado.

**Comandos** (ver `tools/model_conversion/convert_in_docker.sh`):
- `converter_lite --fmk=TFLITE --modelFile=face_detector.tflite --outputFile=face_detector`
- `converter_lite --fmk=TFLITE --modelFile=face_landmarks_detector.tflite --outputFile=face_landmarks_detector --inputShape="input_12:1,256,256,3"`

Ambos terminan con `CONVERT RESULT SUCCESS:0`.

| Salida | SHA-256 | Tamaño |
|---|---|---|
| `face_detector.ms` | `d2f01a11ccd61010a932ff0fd24059f930a9e6a07ecb94d0ecb80aa7e0127e1a` | 431 224 B |
| `face_landmarks_detector.ms` | `29d47ffa137d657ebf14441d2f4842dd0dc18c0e87214c68dd8a896022a08763` | 4 871 056 B |

Los `.ms` pesan casi el doble que los `.tflite`. No he comprobado la causa (probablemente los pesos se guardan en float32; no verificado).

**Prueba de carga:** con la herramienta `benchmark` 2.7.1 de Linux x64 (CPU del PC, 2 hilos, entrada aleatoria) ambos modelos cargan y ejecutan: detector ≈ 0,9 ms, landmarks ≈ 1,8 ms de media.
**Esos tiempos NO son los del móvil**: son de un PC dentro de un contenedor.

## Pendiente (no verificado)
- Que el runtime del Pura 70 cargue estos `.ms` (versión del runtime del móvil desconocida; el `.ms` debe ejecutarse con runtime igual o superior al convertidor 2.7.1).
- Equivalencia numérica con los `.tflite` originales (la prueba con entrada aleatoria solo demuestra que ejecutan).
- Nombres y formas de los tensores de entrada/salida del `.ms`: la salida de `benchmark` no los mostró; se leerán con `OH_AI_ModelGetInputs/Outputs` en el siguiente paso.
- Texto de licencia de los PDF de las fichas.
- (Resuelto) Los `.ms` ya están en `rawfile/models` para poder probarlos en el móvil; siguen sin validarse allí.

## Autotest de inferencia nativa (hito 1, parte 2) — 2026-11-28

**Qué se ha añadido**
- `entry/src/main/cpp/vision/ms_model.{h,cpp}`: envoltorio de MindSpore Lite (CPU, 2 hilos, fp16 desactivado, afinidad de núcleos grandes según la guía oficial).
- `entry/src/main/cpp/vision/ms_selftest.{h,cpp}`: lee un `.ms` de `rawfile`, lo construye con `OH_AI_ModelBuild` (desde buffer), lista tensores de entrada y salida, ejecuta una entrada sintética (gris 0.5) 20 veces y devuelve un informe (tiempos y estadísticas de salida).
- N-API: `runModelSelfTest(resourceManager, rawfilePath)`. Botones "Detector" y "Landmarks" en `pages/Index.ets` que muestran el informe.
- Los dos `.ms` copiados a `entry/src/main/resources/rawfile/models/` (mismos SHA-256 que arriba).

**Archivos compartidos con el grupo 2 que se han tocado** (revisar al integrar): `cpp/CMakeLists.txt`, `cpp/napi_init.cpp` (una función nueva y su registro), `cpp/types/libentry/Index.d.ts`, `ets/pages/Index.ets`, `src/mock/Libentry.mock.ets`.

**Verificado en el PC**
- Los tres `.cpp` compilan con el clang del SDK para `aarch64-linux-ohos` con `-std=c++17 -Wall -Wextra`, sin avisos.
- El enlace con `-Wl,--no-undefined` contra `libace_napi`, `libhilog_ndk`, `librawfile` y `libmindspore_lite_ndk` resuelve todos los símbolos.
- `hvigorw assembleHap` (debug, módulo `entry`): `BUILD SUCCESSFUL`. El `.hap` sin firmar (8 257 558 B) contiene `libentry.so` para `arm64-v8a` y `x86_64`, los dos `.ms` en `rawfile/models` y `ets/modules.abc`.
- `signingConfigs` está vacío: el build omite la firma. Un `.hap` sin firmar no se instala en un dispositivo real.

**NO verificado**
- Ejecución en el Pura 70: el móvil no estaba conectado (`hdc list targets` solo mostraba `COM3 UART`). Nadie ha ejecutado aún el autotest en un dispositivo, así que no hay datos de tensores, tiempos ni de compatibilidad de versión del runtime.
- Calidad numérica de las salidas.

## Resultado del autotest en el Pura 70 (2026-11-28)

Medido en el dispositivo real (ADY-AL00, API 24, MindSpore Lite 2.7.1 convertidor, CPU, 2 hilos, fp16 off,
entrada gris sintetica 0.5, 20 ejecuciones). Verificado con el informe de pantalla y hilog.

| Modelo | build_ms | run_ms avg (min-max) | Entrada | Salidas |
|---|---|---|---|---|
| face_detector.ms | 7.1 | 2.07 (1.82-2.81) | input [1,128,128,3] | regressors [1,896,16], classificators [1,896,1] |
| face_landmarks_detector.ms | 10.2 | 6.58 (6.39-7.08) | input_12 [1,256,256,3] | Identity [1,1,1,1434], Identity_1 [1,1,1,1], Identity_2 [1,1] |

Pendiente: equivalencia numerica con los .tflite y prueba con imagen real. La entrada sintetica no
valida la precision, solo que cargan y ejecutan.

## Hito 1: imagen real en el Pura 70 (2026-11-28)

Una selfie del propio usuario, elegida con el selector de fotos del sistema (no se guarda ni se versiona),
decodificada a RGBA en ArkTS (3120x4160 -> 768x1024) y procesada por los dos `.ms` en el dispositivo.
Informe verificado en pantalla y en hilog.

| Etapa | Preprocesado | Resultado |
|---|---|---|
| Detector | letterbox 1024 px -> 128x128, (x-127.5)/127.5 | run 2.64 ms; mejor anclaje 273, logit 3.449 (sigmoid 0.969); 8 anclajes > 0.5 (con entrada gris: max logit -3.41) |
| Landmarks | recorte cuadrado CENTRAL 768 px -> 256x256, x/255 | run 7.77 ms; 478 puntos, todos dentro del recorte; bbox x[76.8,180.3] y[65.5,204.9] |

- Salidas escalares del modelo de landmarks (con la foto real frente a la entrada gris):
  `Identity_1` raw 3.07 (gris: -14.2) y `Identity_2` raw 0.0012 (gris: 0.9999).
  Lectura (inferida, NO confirmada con documentacion): `Identity_1` es la presencia de rostro en logit
  (sigmoid -> 0.956) y `Identity_2` es `tongue_out`, ya en probabilidad (no aplicar sigmoid).
- Inspeccion visual de la superposicion: la malla de 478 puntos cae sobre la cara (frente, ojos, nariz,
  boca, mandibula). Es una comprobacion visual, no una comparacion numerica.
- El rostro ocupa solo ~40 % del recorte central, asi que la precision es peor que con el recorte
  alineado del hito 2.

Bug encontrado y corregido: `readPixelsToBuffer` entrega filas compactas (width*4); `info.stride` puede
incluir relleno interno. El stride que se pasa al codigo nativo sale de `byteLength / height`.

Criterio del hito 1 (un modelo `.ms` ejecuta con una imagen estatica en el movil): cumplido.
Pendiente para el hito 2: decodificar anclajes del detector, recorte alineado, transformar landmarks al
frame y compararlos con una referencia (MediaPipe Python); confirmar el significado de `Identity_1/2`.

## Hito 2: pipeline completo en el Pura 70 (2026-11-28)

Pipeline implementado en C++ puro (`vision/face_pipeline.*`, `vision/preprocess.*`), sin dependencias de
OpenHarmony, con los parametros copiados de las fuentes oficiales de MediaPipe (rama `master`, leidas el
2026-11-28): `face_detector_graph.cc`, `ssd_anchors_calculator.cc`, `tensors_to_detections_calculator.cc`,
`non_max_suppression_calculator.cc`, `detections_to_rects_calculator.cc`, `rect_transformation_calculator.cc`,
`face_landmarks_detector_graph.cc`, `image_to_tensor_utils.cc`, `landmark_projection_calculator.cc`.

| Etapa | Parametros (de las fuentes) |
|---|---|
| Anclajes | 4 capas, strides 8/16/16/16, min_scale 0.1484375, max_scale 0.75, offset 0.5, fixed_anchor_size, interpolated_scale_aspect_ratio 1.0 => 896 |
| Decodificacion | formato XYWH (reverse_output_order), x/y/w/h_scale 128, 6 puntos clave, sigmoide con recorte 100 |
| NMS | ponderado por puntuacion, IoU. Umbral 0.3 = valor por defecto de la API de tareas (NO verificado en los ficheros leidos) |
| ROI | caja x 1.5 (sin square_long, como `face_detector_graph.cc`), rotacion = -atan2(-(y1-y0), x1-x0) con ojos 0->1 |
| Recorte | rectangulo rotado estirado a 256x256 (keep_aspect_ratio=false), x/255 |
| Presencia | sigmoide de la salida 1 (`Identity_1`), umbral 0.5 |
| Proyeccion | formula de `GetRotatedSubRectToRectTransformMatrix` |

Resultado con una selfie del usuario (768x1024), verificado en pantalla:
detector score 0.969 (2.0 ms); ROI 475x475 px, rot -3.7 deg; landmarks 8.4 ms, presencia 1.000 (raw 21.6),
`Identity_2` = 0.0001; 478 puntos dentro de la imagen. Chequeo de alineacion: angulo de la linea ojos 33->263
en la imagen -2.2 deg frente a -3.7 deg del ROI; dy en el recorte 2.7 px sobre 103 px (1.5 deg).
Inspeccion visual del recorte alineado ampliado: la malla sigue frente, cejas, ojos (con gafas), nariz,
labios y mandibula.

NO verificado (el criterio del hito 2 sigue abierto):
- Comparacion numerica con una referencia (MediaPipe Python/TFLite) con la misma imagen. Requiere llevar la
  foto al PC (decision del usuario) y arrancar Docker (Python 3.14 local no tiene tflite/mediapipe).
- Equivalencia `.ms` vs `.tflite` con la misma entrada.
- Pruebas unitarias en PC de la geometria (anclajes = 896, ida y vuelta de la proyeccion).
- Varias imagenes: rotaciones grandes, rostro pequeno, sin rostro, varias caras.
- El volcado de landmarks al hilog (`kDumpLandmarksToHilog`) esta DESACTIVADO por defecto; activarlo solo para
  la comparacion con la referencia (datos biometricos derivados).
