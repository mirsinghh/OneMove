# Cómo funciona la IA de OneMove (guion para explicarlo en el vídeo)

Escrito el 2026-11-28 a partir del código y de lo medido en el Pura 70. Donde algo no está comprobado, se dice.

## La idea en una frase
Una persona que no puede tocar la pantalla controla el móvil con movimientos de la cara que **ella** puede hacer. La IA no "adivina
intenciones": mide la cara en cada fotograma y un motor de reglas, ajustado a cada persona, decide cuándo un movimiento es una orden.

## Quién hace qué: dos modelos preentrenados y mucha ingeniería propia
| Pieza | Qué es | Origen |
|---|---|---|
| Detector de caras | BlazeFace (corto alcance), entrada 128x128: dice **dónde** hay una cara y da 6 puntos clave (ojos, nariz, boca, orejas) | MediaPipe (Google), Apache-2.0 |
| Malla facial | Face Mesh, entrada 256x256: da **478 puntos 3D** de la cara y un valor de presencia ("¿esto es una cara?") | MediaPipe (Google), Apache-2.0 |
| Runtime | MindSpore Lite, en el CPU del móvil, sin nube | Huawei |
| Todo lo demás | rasgos geométricos, filtros temporales, máquina de estados, calibración, clasificador voluntario/involuntario | **nuestro** |

Importante para ser honestos en el vídeo: **no entrenamos los modelos de visión**. Los convertimos de TFLite a `.ms` (equivalencia
numérica comprobada: error máximo 3,9e-4) y los ejecutamos en el móvil. Nuestra aportación es el pipeline, la geometría de los
gestos, la robustez temporal, la calibración individual y la gestión de falsos positivos.

## El recorrido de un fotograma (≈22 ms, 30 fps)
1. **Cámara frontal** → fotograma YUV 640x360 → se rota/espeja a vertical (la cámara indica 270°).
2. **Detector** (solo cuando hace falta): localiza la cara y calcula un recuadro girado según la línea de los ojos.
3. **Malla facial** sobre ese recuadro: 478 puntos. Con esos puntos se **sigue** la cara en el siguiente fotograma sin volver a
   llamar al detector (ahorra tiempo); si la presencia baja, se vuelve al detector en el mismo fotograma.
4. **Rasgos geométricos** (solo con los puntos, nunca con píxeles):
   - giro lateral = posición de la nariz entre los bordes de la cara;
   - apertura de ojos (EAR) y de boca (MAR) = cocientes de distancias entre puntos;
   - inclinación arriba/abajo = profundidad (z) de frente y barbilla (aproximada: por eso necesita calibración).
5. **Filtro temporal**: media móvil exponencial de 50 ms (independiente del FPS).
6. **Máquina de estados por gesto**: reposo → candidato → confirmado → enfriamiento, con histéresis (umbral de activación distinto del
   de liberación), tiempo mínimo de mantenimiento (`holdMs`) y pausa tras el gesto (`cooldownMs`). Un gesto mantenido da **un** evento.
7. **Clasificador voluntario/involuntario**: puntúa 0–1 cada evento (ver abajo).
8. Solo entonces sale un **evento de gesto**. El motor nunca ejecuta acciones del sistema: la app decide qué hace cada gesto.

## Cómo se evitan los falsos positivos (la parte que más se pregunta)
- **Umbrales con histéresis** y **tiempo mínimo**: un parpadeo natural (100–400 ms) no llega a los 600–800 ms de "ojos cerrados".
- **Armado**: un gesto solo puede empezar si antes se vio su señal en reposo. Si la cara aparece ya girada, no hay evento.
- **Una sola señal a la vez**: mientras un gesto está en curso ningún otro puede empezar; gana el que empieza antes (en un empate, el que
  más supera su umbral). Lo que se mueva a la vez no dispara nada por su cuenta ni resta puntuación al gesto principal.
- **Repetir sin volver al centro**: en los gestos de cabeza, una bajada clara y una nueva subida cuentan como otro gesto (dos giros
  seguidos a la derecha son dos), con un mínimo de 0,4 s entre eventos.
- **Pérdida de rostro**: sin cara (o con calidad baja) se pausan los gestos; tras 2 s sin cara hay que volver a ver el reposo.
- **Voluntario/involuntario**: regresión logística con 4 rasgos del propio gesto: cuánto supera el umbral, cuánto ruido tiene respecto
  a su tendencia, si se repite en los últimos 3 s (hablar, masticar) y cuánto se mueven **otras** señales no acopladas (hablar mueve
  boca y cabeza a la vez). Los pesos son **fijados a mano, no entrenados con personas reales**; la app los hace configurables por perfil
  (apagado / normal / estricto).
- **Lo que no podemos afirmar**: que una cámara distinga con certeza si un movimiento es voluntario. Reducimos falsas activaciones con
  calibración y análisis temporal, no las eliminamos.

## Calibración individual (guiada, en tres niveles)
Como cuando se registra una cara en una app de banco: la persona está sola ante la pantalla y esta le guía.
1. **Reposo**: se queda quieta y la app lo graba tres veces por sí sola (línea base y ruido normal de su cara).
2. **Cada gesto, a tres niveles de SU propio movimiento**: primero el máximo cómodo (100 %), luego unos dos tercios (65 %) y luego un tercio
   (35 %). Un medidor en vivo muestra hasta dónde va y marca la zona objetivo; cuando mantiene el nivel pedido, se graba solo.
3. **Ajuste**: el motor fija el umbral a partir de la repetición más débil que se separe con claridad del reposo, con un margen sobre el
   ruido, de modo que también funcione su movimiento ligero. Si el 35 % es demasiado pequeño se usa el 65 %; si ninguno se separa del
   reposo, el gesto se **desactiva** en vez de inventar un umbral. También se acorta el tiempo de mantenimiento si la persona solo puede
   mantener poco, sin bajar de un suelo que un parpadeo natural no alcance.
No es una evaluación médica.

## Lo medido en el móvil (honesto)
- 29,6–30,5 fps sostenidos; ~22 ms por fotograma con cara. El tope es la cámara (12–30 fps), no el motor.
- Cara detectada en el 100 % de los fotogramas en reposo.
- Aprendizaje de ingeniería que sí cuenta en el vídeo: un modelo "funciona" no es lo mismo que funciona **bien**. La orientación del
  fotograma se fijaba con la cara de lado y el detector perdía la cara al girar; y el filtro descartaba giros deliberados porque la señal de
  ojos se mueve al girar la cabeza (perspectiva). Ambos se encontraron midiendo en el dispositivo y se corrigieron.
- Limitaciones vigentes: al girar mucho la cabeza la malla pierde fiabilidad y la cara se pierde unos instantes; la inclinación
  arriba/abajo es aproximada; las diagonales y la mirada (solo ojos) se han desactivado en la app por ser demasiado ruidosas.

## Privacidad
Todo se procesa en el dispositivo, sin nube. No se guardan imágenes ni landmarks; el estado que sale del motor son números y nombres de
gestos.
