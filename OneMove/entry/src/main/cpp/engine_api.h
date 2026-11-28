// MotionAccess — contrato C++ entre el puente N-API (grupo 2) y el motor de visión (grupo 1).
// Versión de contrato: 1. Ver docs/integration-contract.md antes de cambiar nada aquí.
#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace motionaccess {

constexpr int32_t kSchemaVersion = 1;

// Códigos de retorno comunes (0 = OK, negativos = error).
enum ResultCode : int32_t {
    kOk = 0,
    kErrNotInitialized = -1,
    kErrInvalidArgument = -2,
    kErrModelLoad = -3,
    kErrUnknownGesture = -4,
    kErrBusy = -5,
    kErrInternal = -100,
};

// Formato de píxel del frame entregado al motor.
// La vista previa de cámara en HarmonyOS llega como YUV_420_SP (NV21) por defecto.
enum class PixelFormat : int32_t { NV21 = 0, NV12 = 1, RGBA8888 = 2 };

// Vista NO propietaria de un frame. El puntero solo es válido durante la llamada a processFrame:
// el pipeline reutiliza el buffer en el siguiente frame. Si el motor necesita conservar datos, debe copiarlos.
struct FrameView {
    const uint8_t* data = nullptr;  // Plano Y seguido del plano UV intercalado (NV21/NV12).
    size_t size = 0;                // Bytes totales válidos en data.
    int32_t width = 0;              // Píxeles.
    int32_t height = 0;             // Píxeles.
    int32_t rowStride = 0;          // Bytes por fila del plano Y (>= width). ¡No asumir stride == width!
    PixelFormat format = PixelFormat::NV21;
    int32_t rotationDeg = 0;        // Rotación (0/90/180/270) para poner la imagen derecha.
    bool mirrored = false;          // true en cámara frontal: la imagen NO está espejada; el motor decide.
    int64_t timestampMs = 0;        // Reloj monotónico del productor (cámara), en ms.
};

struct GestureEventNative {
    std::string gesture;   // HEAD_LEFT, HEAD_RIGHT, MOUTH_OPEN, EYES_CLOSED…
    float confidence = 0;  // Puntuación 0..1 (no necesariamente probabilidad calibrada).
    int32_t durationMs = 0;
    int64_t timestampMs = 0;  // Mismo reloj que FrameView::timestampMs del frame que lo disparó.
    float voluntary = 1.0f;   // 0..1: probabilidad estimada de que sea deliberado (ver gestures/voluntary_model.h).
};

enum class EngineState : int32_t { Idle = 0, Running = 1, TrackingLost = 2, Calibrating = 3, Error = 4 };

struct StatusEventNative {
    EngineState state = EngineState::Idle;
    std::string message;
    int64_t timestampMs = 0;
};

struct EngineOptions {
    std::vector<std::string> modelPaths;  // Rutas absolutas en el sandbox (filesDir) ya copiadas desde rawfile.
    std::string resourceDir;
    int32_t numThreads = 2;
};

struct CalibrationSampleResult {
    std::string gesture;
    int32_t samplesCollected = 0;
    float quality = 0;  // 0..1, heurística del motor.
    bool trackingOk = false;
};

using EventSink = std::function<void(const GestureEventNative&)>;
using StatusSink = std::function<void(const StatusEventNative&)>;

// Reglas de concurrencia (garantizadas por FramePipeline):
//  - processFrame se llama SIEMPRE desde el mismo hilo de trabajo, nunca desde el hilo UI.
//  - Ningún método del motor se llama en paralelo con otro (hay un mutex alrededor de todas las llamadas).
//  - Las sinks se pueden invocar desde cualquier hilo; el puente las reenvía al hilo de ArkTS.
//  - Los perfiles se intercambian como JSON (CalibrationProfile v1) para no acoplar tipos C++ ↔ ArkTS.
class IGestureEngine {
public:
    virtual ~IGestureEngine() = default;
    virtual const char* name() const = 0;
    virtual bool isReal() const = 0;  // false en stubs/simulaciones: la UI lo muestra.
    virtual int32_t initialize(const EngineOptions& options, EventSink onGesture, StatusSink onStatus) = 0;
    virtual void processFrame(const FrameView& frame) = 0;
    virtual int32_t startCalibration(const std::string& gesture) = 0;  // "REST" para reposo.
    // `windowMs` > 0: solo los ultimos windowMs ms de fotogramas (calibracion graduada); 0 = ventana completa (~1,5 s).
    virtual CalibrationSampleResult captureCalibrationSample(int32_t windowMs = 0) = 0;
    virtual std::string finishCalibration() = 0;      // Devuelve CalibrationProfile JSON (o "" si error).
    virtual std::string getCalibrationProfile() = 0;  // CalibrationProfile JSON.
    virtual int32_t setCalibrationProfile(const std::string& profileJson) = 0;
    virtual int32_t setGestureEnabled(const std::string& gesture, bool enabled) = 0;
    // Descarta los eventos con voluntary < minScore (0 = no filtrar). El motor SIEMPRE calcula la puntuacion.
    virtual int32_t setVoluntaryFilter(float minScore) = 0;
    // Sustituye los pesos del clasificador voluntario/involuntario (JSON; ver voluntary_model.h).
    virtual int32_t setVoluntaryModel(const std::string& modelJson) = 0;
    // Instantanea de depuracion en JSON (estado, FPS, medidas de la cara, senal/umbrales/estado de cada gesto y los
    // ultimos eventos, tambien los filtrados). Opcional y solo para la pantalla de diagnostico: un motor que no la
    // implemente devuelve "{}". No contiene imagenes.
    virtual std::string diagnosticsJson() { return "{}"; }
    virtual void reset() = 0;
    virtual void release() = 0;
};

// Lo implementa el motor elegido en CMake (stub_engine.cpp hasta que el grupo 1 entregue el real).
std::unique_ptr<IGestureEngine> CreateGestureEngine();

}  // namespace motionaccess
