# Comprueba que los .ms que van en la app (rawfile/models) dan las mismas salidas que los .tflite originales.
#  - .tflite: LiteRT (ai-edge-litert) en un venv de Windows (work\venv)
#  - .ms: MindSpore Lite 2.7.1 x86_64 dentro de Docker (misma version que el convertidor)
# Entradas sinteticas deterministas (make_inputs.py): sin datos biometricos.
#
# Requisitos: Docker Desktop en marcha; haber ejecutado fetch_models.ps1 (o equivalente) y extract_task.py;
#             work\ms_rt con el runtime Linux extraido (este script lo extrae si falta).
# Uso: powershell -ExecutionPolicy Bypass -File tools\model_conversion\compare_equivalence.ps1

$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
$root = Split-Path (Split-Path $here -Parent) -Parent
$work = Join-Path $here "work"
$eq = Join-Path $work "equiv"
$models = Join-Path $root "entry\src\main\resources\rawfile\models"
$tar = Join-Path $work "mindspore-lite-2.7.1-linux-x64.tar.gz"

if (-not (Test-Path (Join-Path $work "tflite\face_detector.tflite"))) { throw "Faltan work\tflite\*.tflite (extract_task.py)" }
docker info --format '{{.ServerVersion}}' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Docker no responde: arranca Docker Desktop" }

# 1) Runtime Linux (solo lo necesario)
if (-not (Test-Path (Join-Path $work "ms_rt"))) {
    New-Item -ItemType Directory -Force (Join-Path $work "ms_rt") | Out-Null
    tar -xzf $tar -C (Join-Path $work "ms_rt") --wildcards "*/runtime/include/c_api/*" "*/runtime/lib/libmindspore-lite.so" "*/runtime/third_party/glog/*"
}

# 2) venv con LiteRT
$venv = Join-Path $work "venv"
if (-not (Test-Path (Join-Path $venv "Scripts\python.exe"))) {
    python -m venv $venv
    & (Join-Path $venv "Scripts\python.exe") -m pip install --quiet --disable-pip-version-check ai-edge-litert numpy
}
$py = Join-Path $venv "Scripts\python.exe"

# 3) Entradas y referencia .tflite
Remove-Item -Recurse -Force $eq -ErrorAction SilentlyContinue
python -I (Join-Path $here "make_inputs.py")
New-Item -ItemType Directory -Force (Join-Path $eq "tflite") | Out-Null
foreach ($m in "face_detector", "face_landmarks_detector") {
    foreach ($c in "noise", "blob") {
        & $py -I (Join-Path $here "tflite_ref.py") (Join-Path $work "tflite\$m.tflite") (Join-Path $eq "${m}_$c.bin") (Join-Path $eq "tflite\${m}_$c")
        if ($LASTEXITCODE -ne 0) { throw "tflite_ref fallo para $m $c" }
    }
}

# 4) .ms en Docker
docker run --rm -v "${work}:/work" -v "${here}:/tools:ro" -v "${models}:/models:ro" ubuntu:22.04 bash /tools/equiv_in_docker.sh
if ($LASTEXITCODE -ne 0) { throw "Fallo la ejecucion de los .ms en Docker" }

# 5) Comparacion
python -I (Join-Path $here "compare_in_docker.py")
exit $LASTEXITCODE
