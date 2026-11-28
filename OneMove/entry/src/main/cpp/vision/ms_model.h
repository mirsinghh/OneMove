#ifndef MOTIONACCESS_VISION_MS_MODEL_H
#define MOTIONACCESS_VISION_MS_MODEL_H

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

#include "mindspore/context.h"
#include "mindspore/model.h"
#include "mindspore/tensor.h"

namespace motionaccess {

struct TensorInfo {
    std::string name;
    int dataType = 0;            // valor de OH_AI_DataType (43 = float32)
    std::vector<int64_t> shape;
    size_t dataSize = 0;         // bytes
    int64_t elementNum = 0;
};

constexpr int kDataTypeFloat32 = 43;  // OH_AI_DATATYPE_NUMBERTYPE_FLOAT32

// Envoltorio fino sobre la API C de MindSpore Lite (OH_AI_*). Solo CPU, fp16 desactivado.
// No es seguro entre hilos: un MsModel por hilo, o sincronizacion externa.
class MsModel {
public:
    MsModel() = default;
    ~MsModel();
    MsModel(const MsModel &) = delete;
    MsModel &operator=(const MsModel &) = delete;

    // Construye el modelo desde un buffer .ms. El buffer puede liberarse al volver.
    bool LoadFromBuffer(const void *data, size_t size, int threadNum, std::string *error, bool fp16 = false);

    std::vector<TensorInfo> InputInfos() const;
    // Salidas: validas tras Run() (o tras la carga, segun el modelo).
    std::vector<TensorInfo> OutputInfos() const;

    // Puntero modificable al tensor de entrada `index`, o nullptr.
    void *MutableInput(size_t index) const;
    const void *Output(size_t index) const;

    bool Run(std::string *error);
    bool IsLoaded() const { return model_ != nullptr; }

private:
    static TensorInfo Describe(OH_AI_TensorHandle t);

    OH_AI_ModelHandle model_ = nullptr;
    OH_AI_ContextHandle context_ = nullptr;
    OH_AI_TensorHandleArray outputs_ = {0, nullptr};
};

}  // namespace motionaccess

#endif  // MOTIONACCESS_VISION_MS_MODEL_H
