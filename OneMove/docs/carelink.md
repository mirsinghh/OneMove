# CareLink: vista del cuidador en tiempo real (sin nube)

El dispositivo de la persona (**patient**) abre un servidor TCP en la red local. El dispositivo del
cuidador (**caregiver**, la misma app con otro rol) se conecta a él y recibe los avisos al instante,
junto con un latido de estado.

```
patient device                         caregiver device
CareLinkServer :47800  <-- TCP/LAN -->  CareLinkClient
  Alert page  -> alert / alert_update      CaregiverMonitor page
  heartbeat 5 s -> status                  "All good" / "Needs attention" / "Check on …" / "Not connected"
  <- ack (coming)  "Your caregiver is on the way"
```

## Emparejamiento
- **Paciente:** Caregiver → *Caregiver link* muestra `IP:47800` y un **código de 4 dígitos**, generado una vez
  y guardado en el dispositivo.
- **Cuidador:** Caregiver → *Use this device as a caregiver monitor* → introduce la IP y el código.
  El rol y el destino se guardan; al volver a abrir la app, arranca directamente en el monitor.
- Si el código es incorrecto, el paciente responde `reject` y cierra la conexión. Una conexión sin
  `hello` se cierra a los 5 s.

## Protocolo v1: JSON delimitado por saltos de línea
| type | dirección | campos |
|---|---|---|
| `hello` | ambos | `role`, `code` (cuidador → paciente), `profile` (paciente → cuidador) |
| `reject` | P → C | código incorrecto |
| `status` | P → C, cada 5 s y al cambiar | `profile`, `tracking`, `simulated`, `lastActivityTs`, `activeAlertId` |
| `alert` | P → C | `alertId`, `messageId`, `text`, `icon`, `tone`, `urgent`, `profile` |
| `alert_update` | P → C | `alertId`, `status`: `coming` \| `cancelled` \| `attended` |
| `ack` | C → P | `alertId`, `status: coming` |

El cuidador considera el enlace caído si pasan más de 15 s sin mensajes, y reintenta cada 3 s.

## Estado del monitor
1. Sin conexión o enlace caído → **Not connected** (gris).
2. Aviso activo → **Needs attention** (rojo) + tarjeta del aviso con **I'm on my way**.
3. Cámara sin cara → **Check on {name}** (amarillo).
4. Si no → **All good** (verde), con "Last activity …".

## Privacidad y límites
- Solo red local; no hay nube ni servidor. Se envían únicamente el texto del aviso y el estado. **Nunca imágenes.**
- El tráfico **no está cifrado** (TCP en claro) y el código de 4 dígitos solo evita conexiones accidentales.
  Para un producto real habría que usar TLS o el emparejamiento seguro de HarmonyOS.
- La app del paciente debe estar abierta. En segundo plano el sistema puede suspender la red.

## Cómo probarlo con un solo emulador
Los scripts de `tools/carelink/` hacen de "otro dispositivo" desde el PC. Usan `hdc` para conectar
con el emulador.

**Probar el monitor del cuidador** (el emulador es el cuidador y el PC simula al paciente):
```powershell
powershell -ExecutionPolicy Bypass -File tools\carelink\simulate_patient.ps1
```
En el emulador: Caregiver → *Use this device as a caregiver monitor* → IP `127.0.0.1:47801`, código `1234`.
En el PC: `1`–`9` envía un aviso, `f` simula que se pierde o recupera la cara, `a` lo marca como atendido,
`c` lo cancela y `q` sale. Pulsa *I'm on my way* en el emulador y el PC lo mostrará.

**Probar el lado del paciente** (el emulador es el paciente y el PC simula al cuidador):
```powershell
powershell -ExecutionPolicy Bypass -File tools\carelink\simulate_caregiver.ps1 -Code <código>
```
El código se lee en el emulador: Caregiver → *Caregiver link*. Envía un aviso en el emulador; el PC
lo mostrará. Pulsa `w` y en el emulador aparecerá "Your caregiver is on the way".

## Probado en el emulador (2026-11-28)
- **A. Emulador = paciente, PC = cuidador** (`hdc fport tcp:47800 tcp:47800`): emparejamiento,
  latido cada 5 s, aviso, `ack` que muestra "Your caregiver is on the way", "Attended" que envía
  `attended`, y rechazo de un código incorrecto.
- **B. Emulador = monitor, PC = paciente** (`hdc rport tcp:47801 tcp:47801`, destino `127.0.0.1:47801`):
  All good → Needs attention → I'm on my way → Check on Leo → Not connected.
- **Pendiente:** teléfono + emulador en la misma red. La IP del emulador (`10.0.2.15`) es interna, así que
  el teléfono no puede conectarse a él directamente. El teléfono debe ser el paciente (servidor) y el
  emulador el cuidador, conectado a la IP Wi-Fi del teléfono.


## Emparejamiento sin dirección ni código (2026-11-29)
Además de IP + código, el cuidador puede **encontrar el móvil del paciente con HarmonyOS** (`NearbyLink.ets`, pantalla `NearbyPair`):
1. Se pide el permiso `ohos.permission.DISTRIBUTED_DATASYNC` y se busca con `distributedDeviceManager` (`startDiscovering`).
2. `bindTarget` con PIN: el sistema muestra el mismo PIN en los dos móviles y se confirma.
3. El móvil del paciente emite cada 2 s un aviso UDP (puerto 47801, difusión) con `{app, networkId, puerto}`; el del cuidador lo
   escucha, reconoce el `networkId` del dispositivo emparejado y abre la conexión TCP (puerto 47800) con el emisor.
4. En el `hello` el cuidador envía su `networkId` en lugar del código y el paciente acepta cualquier `networkId` de un dispositivo
   de confianza.

Limitaciones conocidas: el aviso UDP necesita una red sin aislamiento de clientes; el `networkId` no se autentica criptográficamente;
el tráfico sigue sin cifrar (TCP en claro). El 2026-11-29 se observó una conexión TCP establecida entre dos móviles reales en la misma red (172.20.10.x); no se
comprobó cuál de los dos métodos de emparejamiento se usó ni se ha probado en una red doméstica distinta.
