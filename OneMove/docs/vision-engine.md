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

## Verificaciones en PC (2026-11-28, sin movil)

**Equivalencia `.ms` vs `.tflite`** (`tools/model_conversion/compare_equivalence.ps1`): los `.ms` que van en la app
(`rawfile/models`) se ejecutan con MindSpore Lite 2.7.1 x86_64 en Docker y los `.tflite` originales con LiteRT
(`ai-edge-litert` 2.4.1) en Windows, con los mismos bytes de entrada (ruido determinista y una "cara" sintetica
suave, sin datos biometricos). Resultado en las 10 salidas: error maximo absoluto <= 3.9e-4 sobre valores de hasta
217 (error relativo al rango <= 2.6e-5, coseno >= 0.99999). La conversion es numericamente equivalente en CPU fp32.
Limites: solo 2 entradas por modelo, sin fotos reales; no valida el pipeline completo ni el movil (fp32 en CPU,
2 hilos). Los nombres de salida coinciden entre ambos runtimes (`Identity`, `Identity_1`, `Identity_2`).

**Pruebas unitarias** (`tests/run_tests.ps1`, g++ 11 con ASan/UBSan en Docker, 13.650 comprobaciones, 0 fallos):
geometria del hito 2 (896 anclajes, decodificacion, umbral y recorte de logits, NMS ponderado, signo de la rotacion
del ROI, mapeo del rectangulo rotado, muestreo con rotacion y stride, proyeccion) y rasgos del hito 3 (ver abajo).
Comprobacion de que las pruebas detectan fallos: tres mutaciones del codigo (signo del giro, espejo ignorado,
signo de la rotacion del ROI) hacen fallar 53, 2 y 3 comprobaciones.

## Hito 3: gestos desde landmarks (en curso)

`gestures/` (C++ puro): `face_features` calcula, sobre los 478 puntos en pixeles de la imagen, el giro lateral
(posicion de la nariz entre los bordes 234/454 sobre el eje de los ojos 33->263, `asin`; estimacion APROXIMADA, fiable
<~30 grados con el modelo sintetico), la inclinacion, el EAR de cada ojo (6 puntos) y el MAR (labios internos 13-14
sobre ancho 78-308). `ClassifyInstant` aplica umbrales por fotograma: `HEAD_LEFT/RIGHT`, `MOUTH_OPEN`,
`EYES_CLOSED`. Opcion `imageMirrored` (sin espejo: nariz a la derecha de la imagen = el usuario gira a SU izquierda).

- Indices: pertenencia a su region comprobada contra `face_mesh_connections.py` oficial. Que par es superior e
  inferior NO lo da ese fichero; el boton "Imagen" lo comprueba con datos reales (informe "orden arriba/abajo") y dibuja
  en cian los puntos usados sobre el recorte alineado. NO ejecutado todavia (el movil lo usa el grupo 2).
- Umbrales por defecto PROVISIONALES: giro 15 grados, MAR 0.30, EAR 0.18. Ninguno se ha medido con caras reales.
  Los rasgos solo se han probado con una cara sintetica, no con fotos.
- Sin filtros temporales ni calibracion (hito 4): `EYES_CLOSED` instantaneo no distingue un parpadeo.
- Pendiente: probar en el movil con fotos (neutra, giro a cada lado, boca abierta, ojos cerrados), decidir con el
  grupo 2 si el fotograma llega en espejo, y la comparacion numerica del pipeline completo con MediaPipe.

## Prueba de video en vivo en el Pura 70 (2026-11-28)

Pagina `VideoTest.ets` (boton "Video" en `Index.ets`) + `vision/live_engine.*` + `vision/live_napi.*`. Camara frontal ->
`ImageReceiver` -> codigo nativo (conversion NV21->RGBA con rotacion/espejo, detector, ROI alineado, landmarks, rasgos).

Hallazgos de API verificados en el dispositivo (API 24):
- `image.createImageReceiver(size, ImageFormat.YCBCR_422_SP, 4)` lanza 401 "Invalid type". Funciona la sobrecarga con
  opciones (API 23): `createImageReceiver({ size, capacity })`.
- Los fotogramas de preview llegan con `image.format = 25` (NV21). `getComponent(YUV_Y/U/V)` lanza "Unsupport arg type";
  `getComponent(ComponentType.JPEG)` devuelve TODO el buffer crudo (640x640: 618 496 B = Y + VU entrelazado con relleno;
  rowStride 640, pixelStride 1).
- `CameraDevice` NO tiene `cameraOrientation` en los .d.ts de la API 24: la orientacion se busca probando rotaciones.
- La camara arranca con el permiso `ohos.permission.CAMERA` (user_grant) y diálogo del sistema.

Medido (ventanas de 1 s, 640x480 de trabajo, rostro presente, CPU 2 hilos, fp16 off, SIN filtros): rostro detectado en
el 100 % de los fotogramas; 8,3-10,1 FPS; nativo 62-73 ms (conversion ~20, detector 7-8, landmarks 26-32 y resto en
rasgos/superposicion). Mucho mas lento que la prueba estatica (2 y 8 ms): causa SIN diagnosticar (sospecha: contencion de
CPU con camara/UI). NO verificado: gestos en vivo, orientacion final, malla alineada.

## Motor de gestos con filtros temporales y calibracion (2026-11-28)

C++ puro, probado en el PC (Docker, g++ 11, ASan/UBSan, `tests/run_tests.ps1`): 186 + 13 464 + 30 + 57 comprobaciones, 0 fallos.
- `gestures/gesture_tracker.*`: senal por gesto -> EMA (tau 50 ms, independiente del FPS) -> IDLE/CANDIDATE/CONFIRMED/COOLDOWN con
  histeresis, `holdMs`, `cooldownMs`, gracia de 400 ms antes de declarar rostro perdido. Un gesto mantenido = un evento.
  Umbrales por defecto PROVISIONALES (sin datos de una poblacion).
- `calibration/calibrator.*` + `profile_json.*` + `common/mini_json.*`: reposo + repeticiones -> baseline/umbrales por gesto;
  un gesto que no se separa del reposo se desactiva. Perfil JSON v1 del contrato. Unidades documentadas en `gesture_tracker.h`.
- `engine/gesture_engine.cpp` implementa `IGestureEngine` (`engine_api.h`, copiado del contrato del grupo 2). Compila con el clang
  del SDK; NO probado aun en el dispositivo ni integrado con el puente N-API del grupo 2.
