// Herramienta de PC (Linux, dentro de Docker): ejecuta un .ms con MindSpore Lite x86_64 y vuelca las salidas.
// Sirve para comparar la salida del .ms con la del .tflite original (compare_equivalence.ps1).
// No forma parte de la app.
//
// Uso: ms_run <modelo.ms> <entrada.bin float32> <prefijo_salida>
//   escribe <prefijo>.<nombre_tensor>.bin (float32) por cada salida e imprime nombre y forma.

#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "include/c_api/context_c.h"
#include "include/c_api/model_c.h"
#include "include/c_api/tensor_c.h"

static std::vector<char> ReadAll(const char *path)
{
    std::ifstream f(path, std::ios::binary);
    return std::vector<char>((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
}

int main(int argc, char **argv)
{
    if (argc != 4) {
        std::fprintf(stderr, "uso: %s modelo.ms entrada.bin prefijo_salida\n", argv[0]);
        return 2;
    }
    const std::vector<char> model = ReadAll(argv[1]);
    const std::vector<char> input = ReadAll(argv[2]);
    if (model.empty() || input.empty()) {
        std::fprintf(stderr, "no se pudo leer el modelo o la entrada\n");
        return 2;
    }

    MSContextHandle ctx = MSContextCreate();
    MSContextSetThreadNum(ctx, 2);
    MSDeviceInfoHandle cpu = MSDeviceInfoCreate(kMSDeviceTypeCPU);
    MSDeviceInfoSetEnableFP16(cpu, false);
    MSContextAddDeviceInfo(ctx, cpu);

    MSModelHandle m = MSModelCreate();
    if (MSModelBuild(m, model.data(), model.size(), kMSModelTypeMindIR, ctx) != kMSStatusSuccess) {
        std::fprintf(stderr, "MSModelBuild fallo\n");
        return 1;
    }
    MSTensorHandleArray in = MSModelGetInputs(m);
    if (in.handle_num != 1) {
        std::fprintf(stderr, "se esperaba 1 entrada, hay %zu\n", in.handle_num);
        return 1;
    }
    const size_t want = MSTensorGetDataSize(in.handle_list[0]);
    if (want != input.size()) {
        std::fprintf(stderr, "tamano de entrada %zu B, el modelo espera %zu B\n", input.size(), want);
        return 1;
    }
    std::memcpy(MSTensorGetMutableData(in.handle_list[0]), input.data(), want);

    MSTensorHandleArray out = {0, nullptr};
    if (MSModelPredict(m, in, &out, nullptr, nullptr) != kMSStatusSuccess) {
        std::fprintf(stderr, "MSModelPredict fallo\n");
        return 1;
    }
    for (size_t i = 0; i < out.handle_num; ++i) {
        const char *name = MSTensorGetName(out.handle_list[i]);
        size_t n = 0;
        const int64_t *shape = MSTensorGetShape(out.handle_list[i], &n);
        std::string dims;
        for (size_t k = 0; k < n; ++k) dims += (k ? "," : "") + std::to_string(static_cast<long long>(shape[k]));
        const size_t bytes = MSTensorGetDataSize(out.handle_list[i]);
        std::printf("OUT %zu %s [%s] %zu\n", i, name, dims.c_str(), bytes);
        const std::string path = std::string(argv[3]) + "." + name + ".bin";
        std::ofstream f(path, std::ios::binary);
        f.write(static_cast<const char *>(MSTensorGetData(out.handle_list[i])), static_cast<std::streamsize>(bytes));
    }
    MSModelDestroy(&m);
    return 0;
}
