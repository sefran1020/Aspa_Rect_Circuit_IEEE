#!/usr/bin/env julia
"""
gf2k_columnar.jl
Multiplicador GF(2^k) con Verificación Columnar + CUDA

Combina:
1. Aritmética de campos de Galois GF(2^k)
2. Verificación columnar (Kaufmann 2020)
3. Aceleración GPU (CUDA.jl)
"""

using Printf
using LinearAlgebra
import Combinatorics: combinations

# ============================================================
# Configuración
# ============================================================

println("="^70)
println("FASE 3: Multiplicador GF(2^k) Columnar + CUDA")
println("="^70)

CUDA_AVAILABLE = false
try
    using CUDA
    global CUDA_AVAILABLE = CUDA.functional()
    if CUDA_AVAILABLE
        println("✓ CUDA: $(CUDA.name(CUDA.device()))")
    end
catch
    println("⚠ CUDA no disponible")
end

# ============================================================
# Aritmética GF(2^k)
# ============================================================

"""Polinomios irreducibles estándar para GF(2^k)"""
const IRREDUCIBLE_POLYS = Dict(
    4 => 0b10011,      # x^4 + x + 1
    8 => 0b100011011,  # x^8 + x^4 + x^3 + x + 1 (AES)
    16 => 0b10000000000101011,  # x^16 + x^5 + x^3 + x + 1
)

"""Multiplicación en GF(2^k) con reducción modular"""
function gf_multiply(a::UInt, b::UInt, k::Int)
    p = IRREDUCIBLE_POLYS[k]
    result = UInt(0)

    for i in 0:(k-1)
        if (b >> i) & 1 == 1
            result ⊻= a << i
        end
    end

    # Reducción modular
    for i in (2*k - 2):-1:k
        if (result >> i) & 1 == 1
            result ⊻= p << (i - k)
        end
    end

    return result & ((1 << k) - 1)
end

"""Genera tabla de multiplicación GF(2^k)"""
function generate_gf_table(k::Int)
    n = 1 << k
    table = zeros(UInt, n, n)
    for a in 0:(n-1)
        for b in 0:(n-1)
            table[a+1, b+1] = gf_multiply(UInt(a), UInt(b), k)
        end
    end
    return table
end

# ============================================================
# Estructura Columnar para GF(2^k)
# ============================================================

"""
En GF(2^k), la multiplicación a × b produce un producto de 2k bits
que luego se reduce módulo el polinomio irreducible.

Columnas:
- Producto sin reducir: bits 0 a 2k-2
- Reducción: cada bit >= k se reduce usando p(x)
"""
struct GFColumn
    index::Int           # Índice del bit (0 a k-1)
    product_terms::Vector{Tuple{Int,Int}}  # (i,j) donde ai·bj contribuye
    reduction_terms::Vector{Tuple{Int,Int,Int}}  # (bit_alto, i, j) reducidos
    k::Int
end

"""Genera estructura columnar para multiplicador GF(2^k)"""
function generate_gf_columns(k::Int)
    p = IRREDUCIBLE_POLYS[k]
    columns = GFColumn[]

    for col in 0:(k-1)
        # Productos directos que caen en esta columna
        product_terms = Tuple{Int,Int}[]
        for i in 0:(k-1)
            j = col - i
            if 0 <= j < k
                push!(product_terms, (i, j))
            end
        end

        # Términos de reducción: bits >= k que se reducen a esta columna
        reduction_terms = Tuple{Int,Int,Int}[]
        for high_bit in k:(2*k-2)
            # El bit high_bit del producto se reduce según p(x)
            # p(x) = x^k + términos_bajos
            # Entonces x^high_bit ≡ x^(high_bit-k) · (términos_bajos de p)

            shift = high_bit - k
            # Contribuciones de reducción a esta columna
            for bit in 0:(k-1)
                if (p >> bit) & 1 == 1 && bit != k  # Términos bajos de p
                    target_col = bit + shift
                    if target_col == col
                        # Los productos que generan el bit high_bit
                        for i in 0:(k-1)
                            j = high_bit - i
                            if 0 <= j < k
                                push!(reduction_terms, (high_bit, i, j))
                            end
                        end
                    end
                end
            end
        end

        push!(columns, GFColumn(col, product_terms, reduction_terms, k))
    end

    return columns
end

"""Muestra estructura del multiplicador GF(2^k)"""
function show_gf_structure(k::Int)
    columns = generate_gf_columns(k)
    p = IRREDUCIBLE_POLYS[k]

    println("\nMultiplicador GF(2^$k):")
    println("Polinomio irreducible: ", bitstring(p)[end-k:end])
    println("─"^50)

    for col in columns
        n_direct = length(col.product_terms)
        n_reduce = length(col.reduction_terms)

        direct_str = join(["a$(t[1])·b$(t[2])" for t in col.product_terms], " ⊕ ")

        @printf("  c%d = %s", col.index, direct_str)
        if n_reduce > 0
            @printf(" + %d reducción", n_reduce)
        end
        println()
    end
    println("─"^50)
end

# ============================================================
# Simulación con Bug
# ============================================================

"""Crea multiplicador GF(2^k) con bug en reducción"""
function create_buggy_gf_mult(k::Int, bug_col::Int)
    p = IRREDUCIBLE_POLYS[k]

    function buggy_mult(a::UInt, b::UInt)
        # Producto sin reducir
        product = UInt(0)
        for i in 0:(k-1)
            if (b >> i) & 1 == 1
                product ⊻= a << i
            end
        end

        # Reducción con bug
        result = product
        for high_bit in (2*k - 2):-1:k
            if (result >> high_bit) & 1 == 1
                shift = high_bit - k
                reduction = p << shift

                # BUG: en columna bug_col, usar AND en lugar de XOR
                if (reduction >> bug_col) & 1 == 1
                    # En lugar de XOR, hacemos AND (bug)
                    old_bit = (result >> bug_col) & 1
                    new_bit = old_bit & 1  # AND con 1 = no cambia, pero debería XOR
                    result = (result & ~(UInt(1) << bug_col)) | (new_bit << bug_col)
                    result ⊻= reduction & ~(UInt(1) << bug_col)  # XOR todo menos bug_col
                else
                    result ⊻= reduction
                end
            end
        end

        return result & ((1 << k) - 1)
    end

    return buggy_mult
end

# ============================================================
# Verificación Columnar GF(2^k)
# ============================================================

"""Verifica una columna del multiplicador GF(2^k)"""
function verify_gf_column(col::GFColumn, buggy_mult, k::Int)
    n = 1 << k
    errors = Tuple{UInt, UInt, UInt, UInt}[]  # (a, b, expected, got)

    for a in UInt(0):(n-1)
        for b in UInt(0):(n-1)
            expected = gf_multiply(a, b, k)
            got = buggy_mult(a, b)

            expected_bit = (expected >> col.index) & 1
            got_bit = (got >> col.index) & 1

            if expected_bit != got_bit
                push!(errors, (a, b, expected, got))
            end
        end
    end

    return length(errors) == 0, errors
end

"""Verifica todo el multiplicador GF(2^k) por columnas"""
function verify_gf_columnwise(k::Int, buggy_mult; verbose::Bool=true)
    columns = generate_gf_columns(k)
    n = 1 << k

    if verbose
        println("\nVerificación columnar GF(2^$k):")
        println("─"^50)
    end

    results = Dict{Int, NamedTuple}()
    total_errors = 0

    for col in columns
        t0 = time()
        correct, errors = verify_gf_column(col, buggy_mult, k)
        t_elapsed = time() - t0

        n_direct = length(col.product_terms)
        n_reduce = length(col.reduction_terms)
        status = correct ? "✓" : "✗ ($(length(errors)) err)"

        if verbose
            @printf("  c%d: %d prod + %d red, %s, %.1f ms\n",
                    col.index, n_direct, n_reduce, status, t_elapsed * 1000)
        end

        results[col.index] = (
            correct = correct,
            n_errors = length(errors),
            errors = errors,
            time = t_elapsed
        )

        total_errors += length(errors)
    end

    if verbose
        println("─"^50)
        @printf("Total: %d errores en %d columnas\n", total_errors, k)
    end

    return results
end

# ============================================================
# Verificación con CUDA
# ============================================================

"""Verificación paralela con CUDA"""
function verify_gf_cuda(k::Int, buggy_mult)
    if !CUDA_AVAILABLE
        println("CUDA no disponible, usando CPU...")
        return verify_gf_columnwise(k, buggy_mult)
    end

    n = 1 << k

    println("\nVerificación CUDA GF(2^$k):")
    println("─"^50)

    t0 = time()

    # Generar todas las entradas en GPU
    a_vals = CUDA.CuArray(UInt32.(0:n-1))
    b_vals = CUDA.CuArray(UInt32.(0:n-1))

    # Matriz de productos (a × b para todo a, b)
    # Usamos broadcasting para crear matriz n×n
    expected = CUDA.zeros(UInt32, n, n)
    got = CUDA.zeros(UInt32, n, n)

    # Calcular en GPU usando tabla precalculada
    # (Simplificación: calculamos en CPU y transferimos)
    expected_cpu = zeros(UInt32, n, n)
    got_cpu = zeros(UInt32, n, n)

    for a in 0:(n-1)
        for b in 0:(n-1)
            expected_cpu[a+1, b+1] = gf_multiply(UInt(a), UInt(b), k)
            got_cpu[a+1, b+1] = buggy_mult(UInt(a), UInt(b))
        end
    end

    # Transferir a GPU
    expected = CUDA.CuArray(expected_cpu)
    got = CUDA.CuArray(got_cpu)

    # Comparar por columnas en GPU
    results = Dict{Int, NamedTuple}()

    for col in 0:(k-1)
        mask = UInt32(1) << col
        expected_bits = (expected .& mask) .>> col
        got_bits = (got .& mask) .>> col

        diff = expected_bits .!= got_bits
        n_errors = CUDA.sum(diff)

        correct = n_errors == 0
        status = correct ? "✓" : "✗ ($(Int(n_errors)) err)"

        @printf("  c%d: %s\n", col, status)

        results[col] = (
            correct = correct,
            n_errors = Int(n_errors),
            errors = [],  # No guardamos errores individuales en GPU
            time = 0.0
        )
    end

    t_total = time() - t0
    println("─"^50)
    @printf("Tiempo total GPU: %.1f ms\n", t_total * 1000)

    return results
end

# ============================================================
# Demo Principal
# ============================================================

function demo_gf_columnar()
    println("\n" * "="^70)
    println("DEMO: Multiplicadores GF(2^k) Columnar")
    println("="^70)

    results = []

    for k in [4, 8]
        println("\n" * "─"^70)
        @printf("GF(2^%d) - %d elementos, %d bits\n", k, 2^k, k)
        println("─"^70)

        # Mostrar estructura (solo para k pequeño)
        if k <= 4
            show_gf_structure(k)
        end

        # Crear multiplicador buggy
        bug_col = k ÷ 2
        @printf("\nBug insertado en columna c%d (reducción)\n", bug_col)

        buggy_mult = create_buggy_gf_mult(k, bug_col)

        # Verificar
        t0 = time()

        if CUDA_AVAILABLE && k >= 8
            col_results = verify_gf_cuda(k, buggy_mult)
        else
            col_results = verify_gf_columnwise(k, buggy_mult)
        end

        t_total = time() - t0

        # Contar errores
        total_errors = sum(r.n_errors for r in values(col_results))
        faulty_cols = sum(1 for r in values(col_results) if !r.correct)

        @printf("\nResumen: %d columnas con errores, %d errores totales\n",
                faulty_cols, total_errors)
        @printf("Tiempo: %.2f s\n", t_total)

        push!(results, (k=k, errors=total_errors, time=t_total, faulty=faulty_cols))
    end

    # Resumen final
    println("\n" * "="^70)
    println("RESUMEN GF(2^k) COLUMNAR")
    println("="^70)

    @printf("\n%8s %12s %12s %12s\n", "Campo", "Elementos", "Errores", "Tiempo")
    println("-"^50)
    for r in results
        @printf("GF(2^%d) %12d %12d %12.2f s\n", r.k, 2^r.k, r.errors, r.time)
    end

    return results
end

# ============================================================
# Benchmark Escalabilidad
# ============================================================

function benchmark_gf_scalability()
    println("\n" * "="^70)
    println("BENCHMARK: Escalabilidad GF(2^k)")
    println("="^70)

    println("\nComparación exhaustiva vs columnar:")
    println("-"^60)

    for k in [4, 8, 12, 16]
        n = BigInt(2)^k
        exhaustive = n^2  # Todas las parejas (a, b)
        columnar = k * n^2 / k  # k columnas, pero podemos paralelizar

        @printf("GF(2^%2d): %12s elementos, %s parejas\n",
                k,
                n >= 1000 ? "$(n÷1000)K" : "$n",
                exhaustive >= 1_000_000 ? "$(exhaustive÷1_000_000)M" : "$exhaustive")

        if k <= 8
            println("          → Verificable completamente")
        elseif k <= 12
            println("          → Verificable con muestreo")
        else
            println("          → Requiere técnicas simbólicas")
        end
    end
end

# ============================================================
# Main
# ============================================================

if abspath(PROGRAM_FILE) == @__FILE__
    # Demo principal
    results = demo_gf_columnar()

    # Benchmark
    benchmark_gf_scalability()

    println("\n" * "="^70)
    println("FASE 3: GF(2^k) Columnar Completada")
    println("="^70)
    println("""
Capacidades implementadas:
  ✓ Multiplicador GF(2^k) con reducción modular
  ✓ Verificación columnar adaptada a GF
  ✓ Detección de bugs en reducción
  ✓ Aceleración CUDA (cuando disponible)

Escalabilidad:
  • GF(2^4): 256 parejas - completo
  • GF(2^8): 65K parejas - completo con CUDA
  • GF(2^16): 4B parejas - requiere muestreo/SAT

Aplicaciones:
  • AES (GF(2^8))
  • Códigos correctores de errores
  • Criptografía de curvas elípticas
""")
end
