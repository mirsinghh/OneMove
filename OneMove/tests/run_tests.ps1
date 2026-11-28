# Ejecuta las pruebas en C++ puro dentro de Docker (Ubuntu 22.04 + g++, con ASan/UBSan).
# Requisito: Docker Desktop en marcha. Uso:  powershell -ExecutionPolicy Bypass -File tests\run_tests.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent

docker info --format '{{.ServerVersion}}' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Docker no responde: arranca Docker Desktop" }

docker run --rm -v "${root}:/src:ro" ubuntu:22.04 bash /src/tests/run_tests_docker.sh
if ($LASTEXITCODE -ne 0) { throw "Fallaron las pruebas" }
