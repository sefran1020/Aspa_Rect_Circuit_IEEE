#!/bin/bash
# run_all_benchmarks.sh — Ejecuta cada experimento en un proceso Julia separado.
# Al terminar cada proceso, el OS libera TODA la RAM automaticamente.
#
# Uso:
#   bash run_all_benchmarks.sh              # 30 corridas, todas las categorias
#   bash run_all_benchmarks.sh --runs 10    # 10 corridas
#   bash run_all_benchmarks.sh --quick      # 3 corridas
#   bash run_all_benchmarks.sh --only mult  # solo multiplicadores
#   bash run_all_benchmarks.sh --only gf    # solo una categoria

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUTPUT_DIR="$SCRIPT_DIR/../results_estadisticos"
mkdir -p "$OUTPUT_DIR"

# ============================================================
# PARSEO DE ARGUMENTOS
# ============================================================

ONLY=""
JULIA_ARGS=""
for ((i=1; i<=$#; i++)); do
    arg="${!i}"
    if [[ "$arg" == "--only" ]]; then
        j=$((i+1))
        ONLY="${!j}"
    fi
done

# Pasar todos los args excepto --only a Julia
JULIA_ARGS=$(echo "$@" | sed -E "s/--only [^ ]+//")

# ============================================================
# DEFINICION DE EXPERIMENTOS
# ============================================================

# Tamaños de multiplicadores (cada uno sera un proceso Julia separado)
MULT_SIZES=(8 16 32 40 48 56 64 80 96 112 128)

# Categorias simples (un solo proceso Julia cada una)
SIMPLE_CATEGORIES=(adder iscas89 iscas85 gf)

# Extended fault models (fault_models category)
FAULT_TYPES=(SA0 SA1 gate_sub_OR gate_sub_XOR gate_sub_NAND)
FAULT_SIZES=(8 16 32 64 128)

# ============================================================
# FUNCIONES
# ============================================================

print_memory() {
    local free_mb=$(free -m | awk '/Mem:/ {print $7}')
    echo "  Memoria disponible: ${free_mb} MB"
}

run_experiment() {
    local label="$1"
    shift
    local cmd="$@"

    echo ""
    echo "================================================================"
    echo "  EXPERIMENTO: $label ($(date '+%H:%M:%S'))"
    print_memory
    echo "================================================================"

    if eval "$cmd"; then
        echo "  OK: $label completado ($(date '+%H:%M:%S'))"
        print_memory
        PASSED+=("$label")
    else
        echo "  FALLO: $label ($(date '+%H:%M:%S'))"
        print_memory
        FAILED+=("$label")
    fi
}

# ============================================================
# EJECUCION
# ============================================================

FAILED=()
PASSED=()

echo "========================================================================"
echo "BENCHMARK SUITE ASPA - $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================================================"
echo "Args Julia: $JULIA_ARGS"
echo "Filtro:     ${ONLY:-todas las categorias}"
print_memory
echo ""

# --- Multiplicadores: un proceso Julia por tamaño ---
if [[ -z "$ONLY" || "$ONLY" == "mult" ]]; then
    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║  MULTIPLICADORES (${#MULT_SIZES[@]} tamaños, procesos individuales)    ║"
    echo "╚══════════════════════════════════════════════════════════════╝"

    for sz in "${MULT_SIZES[@]}"; do
        run_experiment "Mult_${sz}x${sz}" \
            "julia '$SCRIPT_DIR/benchmark_mult.jl' --size $sz $JULIA_ARGS"
    done
fi

# --- Categorias simples: un proceso Julia por categoria ---
for cat in "${SIMPLE_CATEGORIES[@]}"; do
    if [[ -n "$ONLY" && "$ONLY" != "$cat" ]]; then
        continue
    fi

    SCRIPT="$SCRIPT_DIR/benchmark_${cat}.jl"
    if [[ ! -f "$SCRIPT" ]]; then
        echo "WARN: $SCRIPT no existe, saltando $cat"
        FAILED+=("$cat")
        continue
    fi

    run_experiment "$cat" "julia '$SCRIPT' $JULIA_ARGS"
done

# --- Extended fault models ---
if [[ -z "$ONLY" || "$ONLY" == "fault_models" ]]; then
    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║  FAULT MODELS (${#FAULT_TYPES[@]} types × ${#FAULT_SIZES[@]} sizes)                      ║"
    echo "╚══════════════════════════════════════════════════════════════╝"

    for sz in "${FAULT_SIZES[@]}"; do
        for ft in "${FAULT_TYPES[@]}"; do
            run_experiment "Mult_${sz}x${sz}_${ft}" \
                "julia '$SCRIPT_DIR/benchmark_fault_models.jl' --size $sz --fault $ft $JULIA_ARGS"
        done
    done
fi

# --- Experiment: fault type comparison ---
if [[ -z "$ONLY" || "$ONLY" == "experiment_fault" ]]; then
    SCRIPT="$SCRIPT_DIR/experiment_fault_types.jl"
    if [[ -f "$SCRIPT" ]]; then
        run_experiment "experiment_fault_types" "julia '$SCRIPT' $JULIA_ARGS"
    fi
fi

# ============================================================
# RESUMEN
# ============================================================

echo ""
echo "========================================================================"
echo "RESUMEN FINAL - $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================================================"
echo "Completados (${#PASSED[@]}): ${PASSED[*]:-ninguno}"
echo "Fallidos    (${#FAILED[@]}): ${FAILED[*]:-ninguno}"
print_memory
echo ""

if [[ ${#FAILED[@]} -gt 0 ]]; then
    exit 1
fi
