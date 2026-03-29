#!/bin/bash
# setup_wsl.sh
# Script de configuración inicial para WSL
# Ejecutar UNA VEZ antes de run_all_wsl.sh

set -e

echo "========================================"
echo "  CONFIGURACIÓN WSL - Julia + Oscar.jl"
echo "========================================"
echo ""

# 1. Actualizar sistema
echo "[1/4] Actualizando sistema..."
sudo apt-get update -qq
sudo apt-get upgrade -qq -y

# 2. Instalar dependencias
echo "[2/4] Instalando dependencias..."
sudo apt-get install -qq -y curl wget build-essential

# 3. Instalar Julia
echo "[3/4] Instalando Julia..."
if command -v julia &> /dev/null; then
    echo "Julia ya está instalado: $(julia --version)"
else
    curl -fsSL https://install.julialang.org | sh -s -- -y
    echo 'export PATH="$HOME/.juliaup/bin:$PATH"' >> ~/.bashrc
    export PATH="$HOME/.juliaup/bin:$PATH"
    echo "Julia instalado: $(julia --version)"
fi

# 4. Instalar paquetes Julia
echo "[4/4] Instalando paquetes Julia (esto puede tardar varios minutos)..."
julia -e '
using Pkg

println("Instalando Combinatorics...")
Pkg.add("Combinatorics")

println("Instalando DataStructures...")
Pkg.add("DataStructures")

println("Instalando Oscar.jl (paquete grande, ~5-10 min)...")
Pkg.add("Oscar")

println("Precompilando...")
Pkg.precompile()

println("✓ Instalación completada")
'

echo ""
echo "========================================"
echo "  ✓ CONFIGURACIÓN COMPLETADA"
echo "========================================"
echo ""
echo "Ahora puedes ejecutar:"
echo "  cd /mnt/g/DESARROLLOS2025/invesMat/analisisPDF/realizaranalisis/julia_implementation"
echo "  bash run_all_wsl.sh"
echo ""
