#ifndef MOTIONACCESS_VISION_LIVE_NAPI_H
#define MOTIONACCESS_VISION_LIVE_NAPI_H

#include "napi/native_api.h"

// Registra liveInit / liveProcessFrame / liveRelease (prueba de video del grupo 1) en `exports`.
void RegisterLiveNapi(napi_env env, napi_value exports);

#endif  // MOTIONACCESS_VISION_LIVE_NAPI_H
