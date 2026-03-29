#!/bin/bash
# run_all_wsl.sh
# Script maestro para ejecutar todo el framework en WSL
# Uso: bash run_all_wsl.sh

set -e  # Salir si hay error

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}======================================================================${NC}"
echo -e "${BLUE}  FRAMEWORK DE SÍNTESIS PARCIAL ALGEBRAICA - WSL${NC}"
echo -e "${BLUE}======================================================================${NC}"
echo ""

# Directorio base (ajustar según tu instalación)
BASE_DIR="/mnt/g/DESARROLLOS2025/invesMat/analisisPDF/realizaranalisis/julia_implementation"
EXAMPLES_DIR="$BASE_DIR/examples"
RESULTS_DIR="$BASE_DIR/results_wsl"

# Crear directorio de resultados
mkdir -p "$RESULTS_DIR"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
REPORT_FILE="$RESULTS_DIR/report_$TIMESTAMP.txt"

echo "Directorio base: $BASE_DIR"
echo "Resultados en: $RESULTS_DIR"
echo "Reporte: $REPORT_FILE"
echo ""

# Función para logging
log() {
    echo -e "$1" | tee -a "$REPORT_FILE"
}

# ============================================================
# PASO 1: Verificar Julia
# ============================================================
log "${YELLOW}[1/6] Verificando Julia...${NC}"

if command -v julia &> /dev/null; then
    JULIA_VERSION=$(julia --version)
    log "${GREEN}✓ Julia instalado: $JULIA_VERSION${NC}"
else
    log "${RED}✗ Julia no encontrado. Instalando...${NC}"
    curl -fsSL https://install.julialang.org | sh -s -- -y
    export PATH="$HOME/.juliaup/bin:$PATH"
    log "${GREEN}✓ Julia instalado${NC}"
fi
echo ""

# ============================================================
# PASO 2: Instalar paquetes
# ============================================================
log "${YELLOW}[2/6] Instalando paquetes Julia...${NC}"

julia -e '
using Pkg

packages = ["Combinatorics", "DataStructures", "Oscar"]

for pkg in packages
    if !haskey(Pkg.project().dependencies, pkg)
        println("Instalando $pkg...")
        Pkg.add(pkg)
    else
        println("$pkg ya instalado")
    end
end

println("Precompilando...")
Pkg.precompile()
println("✓ Paquetes listos")
' 2>&1 | tee -a "$REPORT_FILE"

echo ""

# ============================================================
# PASO 3: Ejecutar demos básicos
# ============================================================
log "${YELLOW}[3/6] Ejecutando demos básicos...${NC}"

cd "$EXAMPLES_DIR"

BASIC_DEMOS=(
    "demo_rectification.jl"
    "demo_multiplier.jl"
    "demo_multi_independent.jl"
    "demo_mult_4x4_v2.jl"
)

for demo in "${BASIC_DEMOS[@]}"; do
    log "${BLUE}--- $demo ---${NC}"
    if julia "$demo" >> "$REPORT_FILE" 2>&1; then
        log "${GREEN}✓ $demo completado${NC}"
    else
        log "${RED}✗ $demo falló${NC}"
    fi
done

echo ""

# ============================================================
# PASO 4: Ejecutar demos GF(2^k)
# ============================================================
log "${YELLOW}[4/6] Ejecutando demos GF(2^k)...${NC}"

GF_DEMOS=(
    "demo_gf2k.jl"
    "demo_gf_multiplier.jl"
)

for demo in "${GF_DEMOS[@]}"; do
    log "${BLUE}--- $demo ---${NC}"
    if julia "$demo" >> "$REPORT_FILE" 2>&1; then
        log "${GREEN}✓ $demo completado${NC}"
    else
        log "${RED}✗ $demo falló${NC}"
    fi
done

echo ""

# ============================================================
# PASO 5: Ejecutar benchmarks ISCAS'85
# ============================================================
log "${YELLOW}[5/6] Ejecutando benchmarks ISCAS'85...${NC}"

log "${BLUE}--- benchmark_iscas85.jl ---${NC}"
if julia "benchmark_iscas85.jl" 2>&1 | tee -a "$REPORT_FILE"; then
    log "${GREEN}✓ Benchmarks ISCAS'85 completados${NC}"
else
    log "${RED}✗ Benchmarks fallaron${NC}"
fi

echo ""

# ============================================================
# PASO 6: Ejecutar Oscar.jl (Bases de Gröbner)
# ============================================================
log "${YELLOW}[6/6] Ejecutando Oscar.jl (Bases de Gröbner)...${NC}"

log "${BLUE}--- demo_oscar_groebner.jl ---${NC}"
if julia "demo_oscar_groebner.jl" 2>&1 | tee -a "$REPORT_FILE"; then
    log "${GREEN}✓ Oscar.jl / Gröbner completado${NC}"
else
    log "${RED}✗ Oscar.jl falló${NC}"
fi

echo ""

# ============================================================
# RESUMEN FINAL
# ============================================================
log "${BLUE}======================================================================${NC}"
log "${BLUE}  RESUMEN DE EJECUCIÓN${NC}"
log "${BLUE}======================================================================${NC}"
log ""
log "Fecha: $(date)"
log "Reporte completo: $REPORT_FILE"
log ""

# Contar éxitos/fallos en el reporte
SUCCESS_COUNT=$(grep -c "✓.*completado" "$REPORT_FILE" 2>/dev/null || echo 0)
FAIL_COUNT=$(grep -c "✗.*falló" "$REPORT_FILE" 2>/dev/null || echo 0)

# Limpiar valores (remover espacios y newlines)
SUCCESS_COUNT=$((SUCCESS_COUNT + 0))
FAIL_COUNT=$((FAIL_COUNT + 0))

log "Demos exitosos: $SUCCESS_COUNT"
log "Demos fallidos: $FAIL_COUNT"
log ""

if [ $FAIL_COUNT -eq 0 ]; then
    log "${GREEN}======================================================================${NC}"
    log "${GREEN}  ✓ TODOS LOS DEMOS COMPLETADOS EXITOSAMENTE${NC}"
    log "${GREEN}======================================================================${NC}"
else
    log "${YELLOW}======================================================================${NC}"
    log "${YELLOW}  ⚠ Algunos demos fallaron. Revisar $REPORT_FILE${NC}"
    log "${YELLOW}======================================================================${NC}"
fi

echo ""
echo "Para ver el reporte completo:"
echo "  cat $REPORT_FILE"
echo ""
