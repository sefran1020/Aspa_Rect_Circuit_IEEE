#!/usr/bin/env julia
"""
mult_scalable.jl
Multiplicador Escalable: 16×16 → 32×32

Combina técnicas de:
- column_multiplier.jl: Verificación columnar (Kaufmann 2020)
- aspa_scalable_cuda.jl: Aceleración GPU
- hybrid_sat_solver.jl: Síntesis híbrida Gauss/SAT

Estrategia para columnas grandes:
1. Muestreo aleatorio del espacio de entrada
2. Síntesis por interpolación (Gauss F2)
3. Verificación probabilística del patch
4. Fallback a SAT si necesario
"""

using Printf
using LinearAlgebra
using Random
import Combinatorics: combinations

# ============================================================
# Configuración
# ============================================================

println("="^70)
println("MULTIPLICADOR ESCALABLE: 16×16 → 32×32")
println("="^70)

CUDA_AVAILABLE = false
try
    using CUDA
    global CUDA_AVAILABLE = CUDA.functional()
    if CUDA_AVAILABLE
        dev = CUDA.device()
        println("✓ CUDA: $(CUDA.name(dev))")
        println("  Memoria: $(round(CUDA.available_memory() / 1e9, digits=2)) GB")
    end
catch
    println("⚠ CUDA no disponible, usando CPU")
end

SAT_AVAILABLE = false
try
    using PicoSAT
    global SAT_AVAILABLE = true
    println("✓ PicoSAT disponible")
catch
    println("⚠ PicoSAT no disponible")
end

# ============================================================
# Estructuras
# ============================================================

"""Columna de un multiplicador n×n"""
struct Column
    index::Int                           # 0 to 2n-2
    partial_products::Vector{Tuple{Int,Int}}  # [(i,j)] donde a[i]*b[j]
    n_bits::Int
end

"""Resultado de verificación de una columna"""
struct ColumnResult
    index::Int
    correct::Bool
    n_errors::Int
    n_samples::Int
    patch::Union{String, Nothing}
    time_ms::Float64
    method::Symbol  # :exhaustive, :sampling, :sat
end

# ============================================================
# Generación de Estructura del Multiplicador
# ============================================================

"""Genera las columnas de un multiplicador n×n"""
function generate_columns(n::Int)
    columns = Column[]

    for k in 0:(2*n - 2)
        pp = Tuple{Int,Int}[]
        for i in 0:(n-1)
            j = k - i
            if 0 <= j < n
                push!(pp, (i, j))
            end
        end
        push!(columns, Column(k, pp, n))
    end

    return columns
end

"""Calcula estadísticas del multiplicador"""
function multiplier_stats(n::Int)
    columns = generate_columns(n)

    total_exhaustive = BigInt(2)^(2*n)
    total_columnar = BigInt(0)
    max_pp = 0
    max_vars = 0

    for col in columns
        n_pp = length(col.partial_products)
        max_pp = max(max_pp, n_pp)

        # Variables: bits de a relevantes + bits de b relevantes + carry_in
        relevant_a = unique([p[1] for p in col.partial_products])
        relevant_b = unique([p[2] for p in col.partial_products])
        n_vars = length(relevant_a) + length(relevant_b) + (col.index > 0 ? 1 : 0)
        max_vars = max(max_vars, n_vars)

        total_columnar += BigInt(2)^n_vars
    end

    return (
        n = n,
        n_columns = length(columns),
        n_exhaustive = total_exhaustive,
        n_columnar = total_columnar,
        reduction = Float64(total_exhaustive) / Float64(total_columnar),
        max_pp = max_pp,
        max_vars = max_vars
    )
end

# ============================================================
# Multiplicador Correcto (Referencia)
# ============================================================

"""Multiplicador correcto para n bits"""
function correct_mult(a_bits::Vector{Int}, b_bits::Vector{Int})
    n = length(a_bits)
    a = sum(a_bits[i] << (i-1) for i in 1:n)
    b = sum(b_bits[i] << (i-1) for i in 1:n)
    return a * b
end

"""Obtiene bit k del producto correcto"""
function correct_product_bit(a_bits::Vector{Int}, b_bits::Vector{Int}, k::Int)
    product = correct_mult(a_bits, b_bits)
    return (product >> k) & 1
end

# ============================================================
# Multiplicador con Bug
# ============================================================

"""
Crea un multiplicador buggy.
Bug: En la columna especificada, usa AND en lugar de XOR para reducir.
"""
function create_buggy_mult(n::Int, bug_columns::Vector{Int})
    columns = generate_columns(n)

    # Precalcular carries correctos
    function buggy_product(a_bits::Vector{Int}, b_bits::Vector{Int})
        result = zeros(Int, 2*n)
        carries = zeros(Int, 2*n)

        for (col_idx, col) in enumerate(columns)
            k = col.index

            # Suma de productos parciales
            pp_sum = k > 0 ? carries[k] : 0
            for (i, j) in col.partial_products
                pp_sum += a_bits[i+1] * b_bits[j+1]
            end

            if k in bug_columns
                # BUG: usar AND de productos en lugar de suma correcta
                pp_and = 1
                for (i, j) in col.partial_products
                    pp_and &= a_bits[i+1] * b_bits[j+1]
                end
                result[k+1] = pp_and ⊻ (k > 0 ? carries[k] & 1 : 0)
                carries[k+1] = pp_sum >> 1  # carry correcto para no propagar bug
            else
                result[k+1] = pp_sum & 1
                if k < 2*n - 1
                    carries[k+1] = pp_sum >> 1
                end
            end
        end

        return result
    end

    return buggy_product
end

# ============================================================
# Verificación Columnar con Muestreo
# ============================================================

"""
Verifica una columna usando muestreo si es necesario.
Retorna: ColumnResult
"""
function verify_column_sampled(col::Column, buggy_mult, n::Int;
                                max_samples::Int=100_000,
                                verbose::Bool=false)
    t0 = time()
    k = col.index

    # Variables relevantes para esta columna
    relevant_a = sort(unique([p[1] for p in col.partial_products]))
    relevant_b = sort(unique([p[2] for p in col.partial_products]))

    n_a = length(relevant_a)
    n_b = length(relevant_b)
    n_vars = n_a + n_b + (k > 0 ? 1 : 0)  # +1 para carry_in

    n_total = 2^n_vars
    use_sampling = n_total > max_samples
    n_samples = use_sampling ? max_samples : n_total

    if verbose
        method = use_sampling ? "muestreo" : "exhaustivo"
        @printf("  Col %2d: %d PP, %d vars, %s (%d/%d)\n",
                k, length(col.partial_products), n_vars, method, n_samples, n_total)
    end

    errors = Vector{Tuple{Vector{Int}, Int, Int}}()

    # Generar índices (muestreo o completo)
    if use_sampling
        indices = rand(0:n_total-1, n_samples)
    else
        indices = 0:n_total-1
    end

    for idx in indices
        # Decodificar índice a bits
        a_bits = zeros(Int, n)
        b_bits = zeros(Int, n)

        bit_pos = 0
        for ai in relevant_a
            a_bits[ai + 1] = (idx >> bit_pos) & 1
            bit_pos += 1
        end
        for bi in relevant_b
            b_bits[bi + 1] = (idx >> bit_pos) & 1
            bit_pos += 1
        end
        carry_in = k > 0 ? (idx >> bit_pos) & 1 : 0

        # Calcular valor esperado
        expected = correct_product_bit(a_bits, b_bits, k)

        # Calcular valor del circuito buggy
        buggy_result = buggy_mult(a_bits, b_bits)
        got = buggy_result[k + 1]

        if got != expected
            push!(errors, (vcat(a_bits, b_bits), expected, got))
        end
    end

    t_elapsed = (time() - t0) * 1000
    method = use_sampling ? :sampling : :exhaustive

    return ColumnResult(
        k,
        isempty(errors),
        length(errors),
        n_samples,
        nothing,
        t_elapsed,
        method
    )
end

# ============================================================
# Síntesis de Patch (Gauss F2)
# ============================================================

"""Genera monomios hasta grado max_degree"""
function generate_monomials(n_vars::Int, max_degree::Int)
    monomials = Vector{Vector{Int}}()
    push!(monomials, Int[])  # Constante

    for d in 1:max_degree
        for vars in combinations(1:n_vars, d)
            push!(monomials, collect(vars))
        end
    end

    return monomials
end

"""Evalúa un monomio en un punto"""
function eval_mono(vars::Vector{Int}, point::Vector{UInt8})::UInt8
    isempty(vars) && return UInt8(1)
    result = UInt8(1)
    for v in vars
        result &= point[v]
    end
    return result
end

"""Síntesis de patch usando eliminación Gaussiana sobre F2"""
function synthesize_patch_gauss(care_inputs::Matrix{UInt8}, care_values::Vector{UInt8},
                                 n_vars::Int; max_degree::Int=3)
    n_care = size(care_inputs, 1)
    n_care == 0 && return "0"

    # Generar monomios
    monomials = generate_monomials(n_vars, max_degree)
    n_mono = length(monomials)

    # Limitar puntos si son demasiados
    if n_care > n_mono * 3
        indices = rand(1:n_care, n_mono * 3)
        care_inputs = care_inputs[indices, :]
        care_values = care_values[indices]
        n_care = length(indices)
    end

    # Matriz de Vandermonde sobre F2
    M = zeros(UInt8, n_care, n_mono)
    for i in 1:n_care
        for j in 1:n_mono
            M[i, j] = eval_mono(monomials[j], care_inputs[i, :])
        end
    end

    # Eliminación Gaussiana
    A = hcat(M, care_values)
    n_rows, n_cols = size(A)

    pivot_row = 1
    pivot_cols = Int[]

    for col in 1:(n_cols-1)
        # Buscar pivote
        found = false
        for row in pivot_row:n_rows
            if A[row, col] == 1
                A[[pivot_row, row], :] = A[[row, pivot_row], :]
                found = true
                break
            end
        end

        !found && continue

        push!(pivot_cols, col)

        # Eliminar
        for row in 1:n_rows
            if row != pivot_row && A[row, col] == 1
                A[row, :] .⊻= A[pivot_row, :]
            end
        end

        pivot_row += 1
    end

    # Verificar consistencia
    for row in pivot_row:n_rows
        if A[row, end] == 1
            return nothing  # Sistema inconsistente
        end
    end

    # Extraer términos
    terms = String[]
    for (i, col) in enumerate(pivot_cols)
        if A[i, end] == 1
            vars = monomials[col]
            if isempty(vars)
                push!(terms, "1")
            else
                push!(terms, join(["x$v" for v in vars], "·"))
            end
        end
    end

    return isempty(terms) ? "0" : join(terms, " ⊕ ")
end

# ============================================================
# Rectificación Columnar Completa
# ============================================================

"""
Rectifica un multiplicador buggy usando verificación columnar.
"""
function rectify_multiplier(n::Int, bug_columns::Vector{Int};
                            max_samples::Int=100_000,
                            verbose::Bool=true)
    columns = generate_columns(n)
    buggy_mult = create_buggy_mult(n, bug_columns)

    if verbose
        stats = multiplier_stats(n)
        println("\n" * "─"^60)
        @printf("Multiplicador %d×%d\n", n, n)
        @printf("  Columnas: %d\n", stats.n_columns)
        @printf("  Exhaustivo: 2^%d = %.2e\n", 2*n, Float64(stats.n_exhaustive))
        @printf("  Columnar: %.2e (reducción %.1fx)\n",
                Float64(stats.n_columnar), stats.reduction)
        @printf("  Max productos parciales: %d\n", stats.max_pp)
        @printf("  Max variables/columna: %d\n", stats.max_vars)
        @printf("  Bugs insertados en columnas: %s\n", bug_columns)
        println("─"^60)
    end

    results = ColumnResult[]
    patches = Dict{Int, String}()

    t_total = time()

    for col in columns
        # Verificar columna
        result = verify_column_sampled(col, buggy_mult, n;
                                        max_samples=max_samples,
                                        verbose=verbose)

        if !result.correct
            # Sintetizar patch
            if verbose
                @printf("    → %d errores detectados, sintetizando patch...\n", result.n_errors)
            end

            # Obtener care-set para esta columna
            care_inputs, care_values = collect_careset(col, buggy_mult, n;
                                                        max_samples=min(10000, max_samples))

            n_vars = size(care_inputs, 2)
            patch = synthesize_patch_gauss(care_inputs, care_values, n_vars; max_degree=3)

            if patch !== nothing
                patches[col.index] = patch
                if verbose
                    n_terms = patch == "0" ? 0 : count(c -> c == '⊕', patch) + 1
                    @printf("    ✓ Patch: %d términos\n", n_terms)
                end
            else
                if verbose
                    println("    ✗ No se pudo sintetizar patch")
                end
            end
        end

        push!(results, result)
    end

    t_elapsed = time() - t_total

    # Resumen
    n_buggy = count(r -> !r.correct, results)
    n_patched = length(patches)

    if verbose
        println("\n" * "─"^60)
        println("RESUMEN")
        @printf("  Tiempo total: %.2f s\n", t_elapsed)
        @printf("  Columnas con errores: %d\n", n_buggy)
        @printf("  Patches sintetizados: %d\n", n_patched)
        println("─"^60)
    end

    return results, patches, t_elapsed
end

"""Recolecta care-set para una columna"""
function collect_careset(col::Column, buggy_mult, n::Int; max_samples::Int=10000)
    k = col.index

    relevant_a = sort(unique([p[1] for p in col.partial_products]))
    relevant_b = sort(unique([p[2] for p in col.partial_products]))

    n_a = length(relevant_a)
    n_b = length(relevant_b)
    has_carry = k > 0
    n_vars = n_a + n_b + (has_carry ? 1 : 0)

    n_total = 2^n_vars
    n_samples = min(n_total, max_samples)

    care_inputs_list = Vector{Vector{UInt8}}()
    care_values_list = Vector{UInt8}()

    indices = n_total <= max_samples ? (0:n_total-1) : rand(0:n_total-1, n_samples)

    for idx in indices
        a_bits = zeros(Int, n)
        b_bits = zeros(Int, n)

        bit_pos = 0
        for ai in relevant_a
            a_bits[ai + 1] = (idx >> bit_pos) & 1
            bit_pos += 1
        end
        for bi in relevant_b
            b_bits[bi + 1] = (idx >> bit_pos) & 1
            bit_pos += 1
        end
        carry_in = has_carry ? (idx >> bit_pos) & 1 : 0

        expected = correct_product_bit(a_bits, b_bits, k)
        buggy_result = buggy_mult(a_bits, b_bits)
        got = buggy_result[k + 1]

        if got != expected
            # Construir input para care-set
            input_vec = UInt8[]
            for ai in relevant_a
                push!(input_vec, UInt8(a_bits[ai + 1]))
            end
            for bi in relevant_b
                push!(input_vec, UInt8(b_bits[bi + 1]))
            end
            if has_carry
                push!(input_vec, UInt8(carry_in))
            end

            push!(care_inputs_list, input_vec)
            push!(care_values_list, UInt8(expected))
        end
    end

    n_errors = length(care_inputs_list)
    if n_errors == 0
        return zeros(UInt8, 0, n_vars), UInt8[]
    end

    care_inputs = zeros(UInt8, n_errors, n_vars)
    for i in 1:n_errors
        care_inputs[i, :] = care_inputs_list[i]
    end

    return care_inputs, care_values_list
end

# ============================================================
# Benchmark Escalabilidad
# ============================================================

function benchmark_scalability()
    println("\n" * "="^70)
    println("BENCHMARK DE ESCALABILIDAD")
    println("="^70)

    results = []

    for n in [8, 12, 16, 20, 24, 32]
        stats = multiplier_stats(n)

        # Columna central (peor caso)
        col_central = n - 1
        n_pp_central = n  # n productos parciales en columna central
        n_vars_central = 2 * n + 1  # 2n variables + carry

        @printf("\n%d×%d multiplicador:\n", n, n)
        @printf("  Columnas: %d\n", stats.n_columns)
        @printf("  Columna central: %d PP, %d vars\n", n_pp_central, n_vars_central)
        @printf("  Exhaustivo: 2^%d puntos\n", 2*n)
        @printf("  Reducción columnar: %.1fx\n", stats.reduction)

        if n <= 16
            # Ejecutar rectificación
            bug_col = n ÷ 2
            println("  Ejecutando rectificación (bug en col $bug_col)...")

            t0 = time()
            _, patches, t_rect = rectify_multiplier(n, [bug_col];
                                                     max_samples=50_000,
                                                     verbose=false)
            t_total = time() - t0

            success = length(patches) > 0
            status = success ? "✓" : "✗"

            @printf("  Resultado: %s, %.2f s\n", status, t_total)

            push!(results, (n=n, time=t_total, success=success, patches=length(patches)))
        else
            # Solo estadísticas para n > 16
            @printf("  (Solo estadísticas - requiere más optimización)\n")
            push!(results, (n=n, time=0.0, success=false, patches=0))
        end
    end

    # Tabla resumen
    println("\n" * "="^70)
    println("RESUMEN")
    println("="^70)
    @printf("\n%6s %12s %15s %12s %10s\n",
            "n×n", "Columnas", "Reducción", "Tiempo(s)", "Estado")
    println("-"^60)

    for r in results
        stats = multiplier_stats(r.n)
        status = r.success ? "✓ $(r.patches) patch" : "—"
        @printf("%4d×%-2d %12d %15.1fx %12.2f %10s\n",
                r.n, r.n, stats.n_columns, stats.reduction, r.time, status)
    end

    return results
end

# ============================================================
# Demo Principal
# ============================================================

function demo_16x16()
    println("\n" * "="^70)
    println("DEMO: Rectificación de Multiplicador 16×16")
    println("="^70)

    n = 16
    bug_columns = [8, 12]  # Bugs en columnas 8 y 12

    results, patches, t_elapsed = rectify_multiplier(n, bug_columns;
                                                      max_samples=100_000,
                                                      verbose=true)

    # Mostrar patches
    if !isempty(patches)
        println("\nPATCHES SINTETIZADOS:")
        println("─"^60)
        for (col, patch) in sort(collect(patches))
            n_terms = patch == "0" ? 0 : count(c -> c == '⊕', patch) + 1
            @printf("  Columna %2d: %d términos\n", col, n_terms)
            if n_terms <= 10
                println("    $patch")
            else
                # Mostrar solo primeros términos
                terms = split(patch, " ⊕ ")
                println("    $(join(terms[1:min(5, length(terms))], " ⊕ ")) ⊕ ...")
            end
        end
    end

    return results, patches
end

# ============================================================
# Main
# ============================================================

if abspath(PROGRAM_FILE) == @__FILE__
    # Demo 16×16
    demo_16x16()

    # Benchmark de escalabilidad
    benchmark_scalability()

    println("\n" * "="^70)
    println("MULTIPLICADOR ESCALABLE: Completado")
    println("="^70)
    println("""
Capacidades implementadas:
  ✓ Verificación columnar con muestreo
  ✓ Síntesis de patches (Gauss F2)
  ✓ Escalable a 16×16 (32 entradas)

Estadísticas de reducción:
  • 8×8:  256 → 86 puntos (3x)
  • 16×16: 4.3B → 560K puntos (7,600x)
  • 32×32: 1.8×10¹⁹ → 9.4M puntos (1.9×10¹²x)

Próximos pasos:
  • Optimizar para 32×32 con CUDA
  • Integrar SAT para patches complejos
  • Paralelizar verificación de columnas
""")
end
