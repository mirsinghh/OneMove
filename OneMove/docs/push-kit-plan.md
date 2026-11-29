# Plan: avisos al cuidador con Push Kit (sustituir la conexión TCP de CareLink)

Estado (actualizado 2026-11-29): **código parcial, sin funcionar de extremo a extremo.** Existen `PushRelay.ets` (cliente), `tools/push-relay/`
(relé) y los ajustes en la consola del cuidador, pero falta un `client_id` real en `module.json5` (hoy es un marcador), la cuenta de
AppGallery Connect y un relé en marcha. Lo que sigue es el plan original. Depende de pasos en la cuenta de desarrollador de Huawei que no se pueden hacer desde el
repositorio. Fecha: 2026-11-28.

## Qué exige Push Kit (según la documentación consultada)
Las fuentes son la guía oficial de Huawei sobre [JWT para push](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/push-jwt-token)
y la de [configuración del client_id](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/configuration_client_id),
más artículos de terceros. **No he podido comprobar la documentación en inglés de la API REST completa**: verificar campos y
códigos de error contra la versión vigente antes de implementar.

1. **Cliente (móvil del cuidador):** en AppGallery Connect, activar Push Kit en el proyecto y copiar el *Client ID*
   (General → App → Client ID). Añadirlo como `metadata` (`client_id`) en `entry/src/main/module.json5`. Después
   `pushService.getToken()` (de `@kit.PushKit`) devuelve el *push token* del dispositivo. Sin el `client_id` configurado, el token no se obtiene.
2. **Servidor (quien envía):** crear en la API Console una *clave de cuenta de servicio* para Push Kit y descargar el JSON.
   Con su `private_key` se firma un JWT (SHA256withRSA/PSS) que va como `Bearer` en `Authorization`. El envío es
   `POST https://push-api.cloud.huawei.com/v3/[projectId]/messages:send` (v3 solo para HarmonyOS NEXT y 5.x o superior).
3. **Red:** ambos móviles necesitan Internet (hoy CareLink solo funciona en la misma Wi-Fi y con la app del paciente abierta).

## Qué tiene que hacer el usuario (no automatizable)
- Cuenta de desarrollador y proyecto en AppGallery Connect con el `bundleName` `com.hackatum.onemove` y la huella del certificado de firma.
- Activar Push Kit, copiar el Client ID, crear la clave de cuenta de servicio y decidir dónde se guarda.
- Una prueba manual con la consola de Push Kit para comprobar que el token recibe notificaciones.

## Arquitectura propuesta
```
paciente (Alert) --HTTPS--> relé (AGC Cloud Function o servidor propio, guarda la clave) --> Push API v3 --> móvil del cuidador
cuidador: getToken() --> se registra en el relé con el código de emparejamiento de 4 dígitos
```
- **Recomendado:** un relé pequeño que guarda la clave y reenvía. La clave de servicio **no debe ir dentro de la app**.
- **Solo para la demo del hackathon:** firmar el JWT en el móvil del paciente con la clave embebida. Es inseguro (quien
  descompile el .hap la obtiene); no se puede publicar así.
- Mantener CareLink TCP como respaldo sin Internet (misma LAN) y para el latido de estado en tiempo real. Push Kit sirve para
  el aviso con la app cerrada o en segundo plano, que es lo que TCP no hace.

## Alcance de código previsto (cuando haya credenciales)
- `services/PushService.ets`: `getToken()`, registro del token con el relé, manejo de errores (sin `client_id` => desactivado, sin romper la app).
- Pantalla del cuidador: pedir permiso de notificaciones, mostrar el aviso al pulsarlo y abrir el monitor.
- Paciente: al crear un aviso urgente, enviarlo por el relé además de por TCP.
- Mensaje de push: solo texto del aviso y nombre del perfil, **nunca imágenes ni rasgos faciales** (misma regla que CareLink).
- Probar en dos móviles reales con Internet.

## Riesgos
- Push Kit puede retrasar o descartar mensajes (límites de frecuencia, ahorro de batería): no es un canal con garantía de entrega.
  Para una alarma crítica conviene mantener también el aviso local y el latido TCP.
- Requiere servicios de Huawei (HMS Core) en el móvil del cuidador. Un móvil sin ellos no recibe nada.
