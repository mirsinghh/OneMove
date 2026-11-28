#pragma once

#include "napi/native_api.h"

// Registers initEngine / releaseEngine (real gesture engine, contract v1) in `exports`.
void RegisterEngineNapi(napi_env env, napi_value exports);
