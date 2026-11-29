# OneMove: qué hace hoy cada perfil y cómo explicarlo

Estado de la rama `unified` (2026-11-28; actualizado 2026-11-29). Dice qué está **verificado en el teléfono**, qué solo está **probado con
tests o en el emulador** y qué **falta**. No cuenta nada como hecho si no lo está.

## Cambios de 2026-11-29 (lo que ya no coincide con el resto del documento)
- **La sección Activity (panel de actividad e historial) está oculta**: ya no se llega desde la consola del cuidador. El
  código y el registro de avisos se conservan; se recupera restaurando la tarjeta y la ruta.
- **Emparejamiento del cuidador por HarmonyOS** (`NearbyLink`, `NearbyPair`): el móvil del cuidador encuentra el del
  paciente y se confirma un PIN; la IP + código de 4 dígitos queda como alternativa (ver `carelink.md`).
- **Herramientas de desarrollo**: «Camera diagnostics» y los interruptores de simulación son **visibles por defecto** en
  la consola del cuidador (un commit posterior del equipo lo restauró); cinco toques en el título DIAGNOSTICS los ocultan o
  los muestran. Las páginas de prueba `VideoTest` y `VisionSelfTest` se eliminaron.
- **Los ajustes de Push están ocultos** en la consola (`SHOW_PUSH_SETTINGS = false` en `Caregiver.ets`); el código del
  cliente y del relé sigue en el repositorio.
- **Push al cuidador**: los avisos normales se envían tras la ventana de cancelación de 5 s; los urgentes salen al
  instante y, si la persona cancela, se manda un aviso de «falsa alarma». Push Kit **no está operativo** con la
  configuración actual (`client_id` es un marcador, falta cuenta de AppGallery Connect y un relé en marcha).
- **Verificado en el móvil del paciente (2026-11-29)**: el motor corre en el dispositivo (detector a ~30 fotogramas/s,
  9-18 ms por fotograma sin cara) y los sockets de la app (por UID, en /proc/net) son el servidor de CareLink (puerto 47800), la conexión con el
  móvil del cuidador en la red local (IP privada) y un socket UDP; ninguno hacia IPs públicas.

## En una frase
OneMove es una app nativa de HarmonyOS para personas con discapacidad motora grave que no pueden usar la pantalla
táctil: **controlan la app con movimientos de la cara** (ojos, cabeza, boca) y envían **mensajes predefinidos** a su
cuidador («Tengo sed», «Me duele», «Ven, por favor»…). Todo ocurre en el dispositivo: sin nube y sin guardar imágenes.

## Los dos perfiles

### 1. Paciente (la persona que usa la app sin tocar la pantalla)
Pantalla principal (`Index`): cuadrícula de 9 mensajes con pictograma, texto y color (urgente en rojo, necesidad en
azul, comodidad en amarillo, «estoy bien» en verde).

| Función | Qué hace | Estado |
|---|---|---|
| Control por gestos | La cámara frontal detecta la cara y los gestos en el propio teléfono (modelos MindSpore Lite). Gestos: **ojos cerrados (cierre largo), cabeza izquierda/derecha, cabeza arriba/abajo, boca abierta** | Ojos, cabeza izq./der. y boca: **verificado en el móvil**. Arriba/abajo: señal verificada, falta probarlo en la app |
| Dos modos de navegación | **Escaneo automático** (la app resalta opciones una a una y la persona elige con un solo gesto) o **navegación directa** (anterior / siguiente / seleccionar con 2-3 gestos) | Verificado |
| Perfiles por defecto | Los cuatro del equipo — **Mir Singh**, **Jasmine Singh**, **Carla Lujan** y **Marco Amado** (cabeza izq./der. = anterior/siguiente, cabeza arriba/abajo = subir/bajar fila, cierre largo de ojos = seleccionar; cada uno calibra el suyo) — y **Leo** (ejemplo con rejilla desplazada a la derecha por heminegligencia izquierda). **Anna** (solo ojos, escaneo) es el perfil de **simulación**: deshabilitado por defecto, se habilita en Ajustes → "Simulation profile" | Verificado en el móvil (lista, perfil activo e interruptor) |
| Confirmar antes de enviar | Los mensajes normales piden confirmar («¿Enviar este aviso?»). Los **urgentes** se envían directamente | Implementado |
| Estado a la vista | Vista previa pequeña de la cámara y chip «Face detected / Face lost · paused». Si se pierde la cara, **se pausan los gestos** | Verificado |
| Pantalla de alerta | Pantalla completa, mensaje grande, hora, **vibración** repetida. La persona puede **cancelar con su gesto de seleccionar durante 5 s** (falsa alarma) | Implementado |
| Respuesta del cuidador | Muestra «Your caregiver is on the way» cuando el cuidador pulsa que va | Probado en emulador |
| Rendimiento | ~22 ms por fotograma (≈45 fps de capacidad; la cámara da 30) | **Medido en el móvil** |
| Filtro «gesto voluntario vs. natural» | Cada gesto recibe una puntuación 0-1 y se descartan los que parecen hablar, masticar o bostezar (ver §«Voluntario vs. involuntario») | Probado con tests; **sin verificar aún en el móvil** |

### 2. Cuidador
Hay **dos formas** de ser cuidador, con la misma app:

**A) Modo cuidador en el teléfono del paciente (pantalla táctil, botón «Caregiver»)**: configura a la persona.

| Función | Qué hace | Estado |
|---|---|---|
| Perfiles | Elegir el perfil activo. **Crear, copiar, editar y borrar** perfiles por persona (nombre, modo de navegación, segundos por opción, posición de la rejilla) | Verificado en el móvil (copiar, guardar, borrar) |
| Acciones personalizables | Para cada gesto, elegir la acción: Seleccionar, Siguiente, Anterior, Atrás, Pausar, Reanudar. Se activan/desactivan gestos por persona | Verificado |
| Validación | No deja guardar un perfil que dejaría a la persona sin poder seleccionar; avisa si se usa para seleccionar un gesto fácil de activar sin querer | Tests + UI |
| Calibración | Asistida: reposo + 3 niveles por gesto (100/65/35 % de su amplitud). El motor ajusta umbrales a lo que la persona *puede* hacer y **desactiva** el gesto que no se separa del reposo. Cabeza arriba/abajo **solo funcionan tras calibrar** | Implementada y compilada; **falta probarla en el móvil** |
| Ignorar movimientos naturales | Apagado / Normal / Estricto por persona (apagado para temblor o movimientos muy débiles) | Implementado; **sin verificar en el móvil** |
| Enlace con el cuidador remoto | Muestra IP:puerto y un código de 4 dígitos | Probado en emulador |
| Diagnóstico | Cámara, autotest de visión y prueba de cara en vivo (herramientas del equipo) | Verificado |

**B) Dispositivo cuidador remoto (otro teléfono, rol «caregiver»)**: monitoriza sin estar al lado.

| Función | Qué hace | Estado |
|---|---|---|
| Emparejamiento | IP y código de 4 dígitos, misma red Wi-Fi (CareLink, sin nube) | Probado en emulador |
| Estado en un vistazo | **All good** (verde), **Check on {nombre}** (amarillo: no se ve su cara), **Needs attention** (rojo: aviso activo), **Not connected** (gris) | Probado en emulador |
| Avisos | Tarjeta con el mensaje y la hora, botón **«I'm on my way»** (la persona lo ve) e historial con estado (en camino, cancelado, atendido) | Probado en emulador |

## Cómo funciona por dentro (para dibujarlo en una pizarra)
```
Cámara frontal ─► frame_pipeline (C++, hilo propio) ─► motor de visión (detector + 478 puntos de la cara)
                                                          │  rasgos: giro, inclinación, ojos, boca
                                                          ▼
                              tracker de gestos (histéresis, tiempo mínimo, cooldown) + clasificador voluntario
                                                          │  evento de gesto (JSON)
                                                          ▼
                    GestureBus (ArkTS) ─► ActionMapper (perfil: gesto→acción) ─► pantalla del paciente
                                                          │
                                                          └─► Alert ─► CareLink (TCP en la red local) ─► monitor del cuidador
```
- **Grupo 1** (visión) = C++ en `entry/src/main/cpp/{vision,gestures,calibration,engine}`.
- **Grupo 2** (app) = ArkTS en `entry/src/main/ets` + CareLink + el pipeline de cámara.
- **Contrato** entre ambos: `docs/integration-contract.md`. **Gestos definidos** en un solo sitio:
  `models/GestureLibrary.ets` (`docs/gesture-library.md`).

## Voluntario vs. involuntario (qué es y qué no es)
- Es un **modelo de regresión logística pequeño** sobre 4 rasgos de la ventana del gesto: cuánto supera el umbral,
  si se mantiene estable, cuántas veces se repitió en los 3 s previos y si se movió el resto de la cara.
  Hablar o masticar puntúan bajo; una orden clara y aislada puntúa alto.
- **Los pesos son provisionales, puestos a mano. No están entrenados con datos reales.** El modelo ya admite cargar
  pesos entrenados (JSON) y el motor registra los rasgos de cada evento para poder entrenarlo con grabaciones
  etiquetadas. Esa recogida de datos **no está hecha**.
- Por eso es **configurable por persona** y conservador por defecto: un temblor o un gesto débil pero voluntario no
  debe perderse nunca.

## Qué NO hace todavía (decirlo claro)
- **Guiños y mirada izquierda/derecha** (`WINK_*`, `GAZE_LEFT/RIGHT`) los calcula el motor y la app los ofrece como
  **experimentales** (requieren calibrar). `GAZE_UP` y las diagonales de la cabeza siguen ocultos. El guiño derecho se
  probó para seleccionar y se descartó (poco fiable).
- **No hay voz (TTS)** ni sonido de alarma propio: hoy es pantalla + vibración.
- **El enlace del cuidador no está cifrado** (TCP en claro, código de 4 dígitos) y la app del paciente debe estar
  abierta. Probado con emulador; **falta probar paciente (móvil) + cuidador (otro dispositivo) en la misma red**.
- **Calibración, cabeza arriba/abajo y filtro voluntario** no se han probado todavía con una persona delante del móvil.
- No es un producto sanitario ni sustituye a los servicios de emergencia. No se probó con pacientes reales.

## Cómo explicárselo al equipo
**Guion de 2 minutos**
1. *Problema:* hay personas que no pueden tocar una pantalla (ELA, ictus, lesión medular) y necesitan avisar de lo básico.
2. *Idea:* la cámara frontal convierte **un movimiento fiable de cada persona** en una orden. No hay gesto universal:
   por eso cada persona tiene su perfil.
3. *Dos roles:* **la persona** navega y envía avisos con la cara; **el cuidador** configura (perfiles, calibración) y
   recibe los avisos en su móvil con CareLink.
4. *Garantías de seguridad:* un parpadeo normal nunca selecciona; si se pierde la cara se pausa; hay ventana de 5 s
   para cancelar; los avisos urgentes no piden confirmación; no se guardan imágenes ni hay nube.
5. *Qué es nuevo en `unified`:* las dos apps ahora son una (cámara → motor → gestos → app), es ~2,2× más rápida,
   hay biblioteca de gestos, perfiles editables por persona, calibración y filtro de movimientos naturales.

**Demo de 5 minutos**
1. Abrir con el perfil **Leo**: girar la cabeza a izquierda/derecha mueve el foco; **cerrar los ojos ~1 s** selecciona.
   Enseñar el chip «Face detected» y cómo se pausa al taparse la cámara.
2. Enviar un aviso normal (pide confirmar) y uno urgente (directo) → pantalla de alerta con vibración → cancelar
   con el gesto de seleccionar.
3. **Caregiver → «Customize a copy»**: cambiar una acción, guardar y volver; mostrar que no deja guardar un perfil sin «Select».
4. (Si hay segundo dispositivo) **CareLink**: emparejar con IP + código, ver «All good» → «Needs attention» → «I'm on my way».

**Preguntas que van a hacer**
- *¿Y si la persona parpadea o habla?* Parpadeo: se exige mantener el gesto (≈0,8 s en ojos). Hablar: el filtro
  voluntario lo penaliza, pero **no está entrenado con datos reales**; por eso se puede apagar por persona.
- *¿Funciona con cualquier persona?* No hay gesto universal: se elige y calibra por persona. Lo que no se separa del reposo se desactiva.
- *¿Es privado?* Procesado en el dispositivo; no se guardan imágenes; CareLink solo envía texto y estado por la red local.
- *¿Está validado clínicamente?* No. Es un prototipo de hackathon; falta probarlo con pacientes y terapeutas.

## Cómo compilar, probar y ejecutar
- **Abrir** `OneMove/` en DevEco Studio y compilar `entry` (rama `unified`). Necesitas tu **firma local**
  (`build-profile.json5` → `signingConfigs`); **no la subas al repo**: lleva contraseñas.
- **Tests C++** (Docker): `powershell -ExecutionPolicy Bypass -File tests\run_tests.ps1` → 5 suites, 0 fallos.
- **Móvil físico** (no el emulador): la cámara del emulador no sirve para detectar caras.
