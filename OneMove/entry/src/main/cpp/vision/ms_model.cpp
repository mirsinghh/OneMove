#include "vision/ms_model.h"

namespace motionaccess {

MsModel::~MsModel()
{
    // Orden indicado por la guia oficial: primero el modelo, despues el contexto.
    if (model_ != nullptr) {
        OH_AI_ModelDestroy(&model_);
    }
    if (context_ != nullptr) {
        OH_AI_ContextDestroy(&context_);
    }
}

bool MsModel::LoadFromBuffer(const void *data, size_t size, int threadNum, std::string *error, bool fp16)
{
    if (data == nullptr || size == 0) {
        if (error) *error = "buffer de modelo vacio";
        return false;
    }
    if (model_ != nullptr) {
        if (error) *error = "modelo ya cargado";
        return false;
    }

    context_ = OH_AI_ContextCreate();
    if (context_ == nullptr) {
        if (error) *error = "OH_AI_ContextCreate devolvio null";
        return false;
    }
    OH_AI_ContextSetThreadNum(context_, threadNum);
    OH_AI_ContextSetThreadAffinityMode(context_, 1);  // 1 = nucleos grandes primero (segun la guia oficial)

    OH_AI_DeviceInfoHandle cpu = OH_AI_DeviceInfoCreate(OH_AI_DEVICETYPE_CPU);
    if (cpu == nullptr) {
        if (error) *error = "OH_AI_DeviceInfoCreate(CPU) devolvio null";
        return false;
    }
    OH_AI_DeviceInfoSetEnableFP16(cpu, fp16);
    OH_AI_ContextAddDeviceInfo(context_, cpu);  // el contexto pasa a ser propietario del device info

    model_ = OH_AI_ModelCreate();
    if (model_ == nullptr) {
        if (error) *error = "OH_AI_ModelCreate devolvio null";
        return false;
    }
    OH_AI_Status st = OH_AI_ModelBuild(model_, data, size, OH_AI_MODELTYPE_MINDIR, context_);
    if (st != OH_AI_STATUS_SUCCESS) {
        if (error) *error = "OH_AI_ModelBuild fallo, codigo " + std::to_string(static_cast<int>(st));
        OH_AI_ModelDestroy(&model_);
        return false;
    }
    return true;
}

TensorInfo MsModel::Describe(OH_AI_TensorHandle t)
{
    TensorInfo info;
    const char *name = OH_AI_TensorGetName(t);
    info.name = name != nullptr ? name : "";
    info.dataType = static_cast<int>(OH_AI_TensorGetDataType(t));
    size_t n = 0;
    const int64_t *shape = OH_AI_TensorGetShape(t, &n);
    for (size_t i = 0; shape != nullptr && i < n; ++i) {
        info.shape.push_back(shape[i]);
    }
    info.dataSize = OH_AI_TensorGetDataSize(t);
    info.elementNum = OH_AI_TensorGetElementNum(t);
    return info;
}

std::vector<TensorInfo> MsModel::InputInfos() const
{
    std::vector<TensorInfo> out;
    if (model_ == nullptr) return out;
    OH_AI_TensorHandleArray in = OH_AI_ModelGetInputs(model_);
    for (size_t i = 0; i < in.handle_num; ++i) out.push_back(Describe(in.handle_list[i]));
    return out;
}

std::vector<TensorInfo> MsModel::OutputInfos() const
{
    std::vector<TensorInfo> out;
    if (model_ == nullptr) return out;
    OH_AI_TensorHandleArray o = OH_AI_ModelGetOutputs(model_);
    for (size_t i = 0; i < o.handle_num; ++i) out.push_back(Describe(o.handle_list[i]));
    return out;
}

void *MsModel::MutableInput(size_t index) const
{
    if (model_ == nullptr) return nullptr;
    OH_AI_TensorHandleArray in = OH_AI_ModelGetInputs(model_);
    if (index >= in.handle_num) return nullptr;
    return OH_AI_TensorGetMutableData(in.handle_list[index]);
}

const void *MsModel::Output(size_t index) const
{
    if (model_ == nullptr) return nullptr;
    OH_AI_TensorHandleArray o = OH_AI_ModelGetOutputs(model_);
    if (index >= o.handle_num) return nullptr;
    return OH_AI_TensorGetData(o.handle_list[index]);
}

bool MsModel::Run(std::string *error)
{
    if (model_ == nullptr) {
        if (error) *error = "modelo no cargado";
        return false;
    }
    OH_AI_TensorHandleArray in = OH_AI_ModelGetInputs(model_);
    OH_AI_Status st = OH_AI_ModelPredict(model_, in, &outputs_, nullptr, nullptr);
    if (st != OH_AI_STATUS_SUCCESS) {
        if (error) *error = "OH_AI_ModelPredict fallo, codigo " + std::to_string(static_cast<int>(st));
        return false;
    }
    return true;
}

}  // namespace motionaccess
