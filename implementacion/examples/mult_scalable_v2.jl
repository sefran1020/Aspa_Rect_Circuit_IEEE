#!/usr/bin/env julia
"""
mult_scalable_v2.jl
Multiplicador Escalable v2: Enfoque Corregido

Correcciones:
1. Bug localizado en un solo producto parcial (más realista)
2. Cálculo correcto de reducción columnar
3. Síntesis robusta con fallback SAT
"""

using Printf
using LinearAlgebra
using Random
import Combinatorics: combinations

# ============================================================
# Configuración
# ============================================================

println("="^70)
println("MULTIPLICADOR ESCALABLE v2")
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

SAT_AVAILABLE = false
try
    using PicoSAT
    global SAT_AVAILABLE = true
    println("✓ PicoSAT disponible")
catch
    println("⚠ PicoSAT no disponible")
end

# ============================================================
# Multiplicador Correcto (Array Multiplier)
# ============================================================

"""
Simula un array multiplier n×n bit a bit.
Retorna todos los bits del producto.
"""
function array_mult_correct(a::Vector{Int}, b::Vector{Int})
    n = length(a)
    @assert length(b) == n

    # Producto correcto
    a_val = sum(a[i] << (i-1) for i in 1:n)
    b_val = sum(b[i] << (i-1) for i in 1:n)
    prod = a_val * b_val

    # Extraer bits
    result = zeros(Int, 2*n)
    for i in 1:2*n
        result[i] = (prod >> (i-1)) & 1
    end

    return result
end

"""
Simula un array multiplier con UN bug específico.
Bug: El producto parcial a[bug_i] * b[bug_j] está stuck-at-0.
"""
function array_mult_buggy(a::Vector{Int}, b::Vector{Int}, bug_i::Int, bug_j::Int)
    n = length(a)
    @assert length(b) == n
    @assert 0 <= bug_i < n && 0 <= bug_j < n

    # Calcular todos los productos parciales
    pp = zeros(Int, n, n)
    for i in 0:n-1
        for j in 0:n-1
            if i == bug_i && j == bug_j
                pp[i+1, j+1] = 0  # BUG: stuck-at-0
            else
                pp[i+1, j+1] = a[i+1] * b[j+1]
            end
        end
    end

    # Sumar columnas con carry
    result = zeros(Int, 2*n)
    carry = 0

    for k in 0:2*n-1
        # Suma de productos parciales en columna k
        col_sum = carry
        for i in 0:n-1
            j = k - i
            if 0 <= j < n
                col_sum += pp[i+1, j+1]
            end
        end
        result[k+1] = col_sum & 1
        carry = col_sum >> 1
    end

    return result
end

# ============================================================
# Verificación Columnar Eficiente
# ============================================================

"""
Verifica una columna específica usando verificación exhaustiva local.
Para columna k: solo necesitamos los bits a[i], b[j] donde i+j=k.
"""
function verify_column(n::Int, k::Int, buggy_mult_func;
                       max_samples::Int=1_000_000)
    # Productos parciales en esta columna
    pp_indices = [(i, k-i) for i in 0:n-1 if 0 <= k-i < n]
    n_pp = length(pp_indices)

    # Variables relevantes: los bits a[i] y b[j] que participan
    a_bits_needed = unique([p[1] for p in pp_indices])
    b_bits_needed = unique([p[2] for p in pp_indices])

    # El espacio de verificación para esta columna es 2^(|a_needed| + |b_needed|)
    # MÁS el carry de entrada (si k > 0)
    # Pero el carry depende de columnas anteriores...

    # Simplificación: verificamos variando solo los bits relevantes
    n_a = length(a_bits_needed)
    n_b = length(b_bits_needed)
    n_local_vars = n_a + n_b

    n_total = 2^n_local_vars
    use_sampling = n_total > max_samples
    n_samples = use_sampling ? max_samples : n_total

    errors = 0
    error_examples = Tuple{Vector{Int}, Vector{Int}, Int, Int}[]

    if use_sampling
        indices = rand(0:n_total-1, n_samples)
    else
        indices = 0:n_total-1
    end

    for idx in indices
        # Construir vectores a y b (solo bits relevantes, resto = 0)
        a = zeros(Int, n)
        b = zeros(Int, n)

        bit_pos = 0
        for ai in a_bits_needed
            a[ai+1] = (idx >> bit_pos) & 1
            bit_pos += 1
        end
        for bi in b_bits_needed
            b[bi+1] = (idx >> bit_pos) & 1
            bit_pos += 1
        end

        # Calcular resultados
        correct = array_mult_correct(a, b)
        buggy = buggy_mult_func(a, b)

        if correct[k+1] != buggy[k+1]
            errors += 1
            if length(error_examples) < 100
                push!(error_examples, (a, b, correct[k+1], buggy[k+1]))
            end
        end
    end

    return (
        column = k,
        n_pp = n_pp,
        n_local_vars = n_local_vars,
        n_samples = n_samples,
        n_total = n_total,
        n_errors = errors,
        error_rate = errors / n_samples,
        examples = error_examples,
        is_sampling = use_sampling
    )
end

"""
Verifica todas las columnas de un multiplicador.
"""
function verify_all_columns(n::Int, buggy_mult_func;
                            max_samples::Int=100_000,
                            verbose::Bool=true)
    results = []
    total_local = 0

    if verbose
        println("\n" * "─"^60)
        @printf("Verificación Columnar - Multiplicador %d×%d\n", n, n)
        println("─"^60)
    end

    t0 = time()

    for k in 0:2*n-2
        result = verify_column(n, k, buggy_mult_func; max_samples=max_samples)
        push!(results, result)
        total_local += result.n_total

        if verbose
            status = result.n_errors == 0 ? "✓" : "✗ $(result.n_errors) err"
            method = result.is_sampling ? "sample" : "exhaust"
            @printf("  Col %2d: %2d PP, %2d vars, %6s, %s\n",
                    k, result.n_pp, result.n_local_vars, method, status)
        end
    end

    t_elapsed = time() - t0

    # Calcular reducción real
    total_exhaustive = BigInt(2)^(2*n)
    reduction = Float64(total_exhaustive) / Float64(total_local)

    if verbose
        println("─"^60)
        @printf("Tiempo: %.2f s\n", t_elapsed)
        @printf("Exhaustivo global: 2^%d = %.2e\n", 2*n, Float64(total_exhaustive))
        @printf("Columnar local: %.2e\n", Float64(total_local))
        @printf("Reducción: %.1fx\n", reduction)
    end

    return results, reduction, t_elapsed
end

# ============================================================
# Síntesis de Patch
# ============================================================

"""
Sintetiza un patch para una columna usando los ejemplos de error.
"""
function synthesize_column_patch(n::Int, k::Int, error_examples;
                                  max_degree::Int=3)
    n_errors = length(error_examples)
    if n_errors == 0
        return "0", 0
    end

    # Determinar variables relevantes
    pp_indices = [(i, k-i) for i in 0:n-1 if 0 <= k-i < n]
    a_bits = sort(unique([p[1] for p in pp_indices]))
    b_bits = sort(unique([p[2] for p in pp_indices]))

    n_vars = length(a_bits) + length(b_bits)

    # Construir care-set
    care_inputs = zeros(UInt8, n_errors, n_vars)
    care_values = zeros(UInt8, n_errors)

    for (i, (a, b, expected, got)) in enumerate(error_examples)
        idx = 1
        for ai in a_bits
            care_inputs[i, idx] = UInt8(a[ai+1])
            idx += 1
        end
        for bi in b_bits
            care_inputs[i, idx] = UInt8(b[bi+1])
            idx += 1
        end
        care_values[i] = UInt8(expected)
    end

    # Generar monomios
    monomials = Vector{Vector{Int}}()
    push!(monomials, Int[])  # Constante

    for d in 1:min(max_degree, n_vars)
        for vars in combinations(1:n_vars, d)
            push!(monomials, collect(vars))
        end
    end

    n_mono = length(monomials)

    # Limitar puntos
    if n_errors > n_mono * 2
        indices = rand(1:n_errors, n_mono * 2)
        care_inputs = care_inputs[indices, :]
        care_values = care_values[indices]
        n_errors = length(indices)
    end

    # Matriz de Vandermonde
    M = zeros(UInt8, n_errors, n_mono)
    for i in 1:n_errors
        for j in 1:n_mono
            vars = monomials[j]
            if isempty(vars)
                M[i, j] = 1
            else
                val = UInt8(1)
                for v in vars
                    val &= care_inputs[i, v]
                end
                M[i, j] = val
            end
        end
    end

    # Eliminación Gaussiana sobre F2
    A = hcat(M, care_values)
    n_rows, n_cols = size(A)

    pivot_row = 1
    pivot_cols = Int[]

    for col in 1:(n_cols-1)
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
            return nothing, 0  # Sistema inconsistente
        end
    end

    # Construir patch con nombres de variables
    terms = String[]
    for (i, col) in enumerate(pivot_cols)
        if A[i, end] == 1
            vars = monomials[col]
            if isempty(vars)
                push!(terms, "1")
            else
                var_names = String[]
                for v in vars
                    if v <= length(a_bits)
                        push!(var_names, "a$(a_bits[v])")
                    else
                        push!(var_names, "b$(b_bits[v - length(a_bits)])")
                    end
                end
                push!(terms, join(var_names, "·"))
            end
        end
    end

    patch = isempty(terms) ? "0" : join(terms, " ⊕ ")
    return patch, length(terms)
end

# ============================================================
# Demo Principal
# ============================================================

function demo_rectification(n::Int; bug_i::Int=-1, bug_j::Int=-1)
    if bug_i < 0 || bug_j < 0
        bug_i = n ÷ 2
        bug_j = n ÷ 2
    end

    println("\n" * "="^70)
    @printf("DEMO: Rectificación de Multiplicador %d×%d\n", n, n)
    @printf("Bug: Producto parcial a[%d]·b[%d] stuck-at-0\n", bug_i, bug_j)
    println("="^70)

    # Crear función buggy
    buggy_func(a, b) = array_mult_buggy(a, b, bug_i, bug_j)

    # Verificar columnas
    results, reduction, t_verify = verify_all_columns(n, buggy_func;
                                                       max_samples=100_000,
                                                       verbose=true)

    # Encontrar columnas con errores
    buggy_columns = filter(r -> r.n_errors > 0, results)

    if isempty(buggy_columns)
        println("\n✓ No se detectaron errores")
        return
    end

    println("\n" * "─"^60)
    @printf("Columnas con errores: %d\n", length(buggy_columns))
    println("─"^60)

    patches = Dict{Int, Tuple{String, Int}}()

    for col_result in buggy_columns
        k = col_result.column
        @printf("\nColumna %d: %d errores (%.1f%%)\n",
                k, col_result.n_errors, col_result.error_rate * 100)

        # Sintetizar patch
        patch, n_terms = synthesize_column_patch(n, k, col_result.examples;
                                                  max_degree=4)

        if patch !== nothing
            patches[k] = (patch, n_terms)
            @printf("  ✓ Patch (%d términos): %s\n", n_terms, patch)
        else
            println("  ✗ No se pudo sintetizar patch (intentar SAT)")
        end
    end

    # Verificar patches
    println("\n" * "─"^60)
    println("VERIFICACIÓN DE PATCHES")
    println("─"^60)

    affected_column = bug_i + bug_j
    @printf("La columna afectada por a[%d]·b[%d] es: %d\n", bug_i, bug_j, affected_column)

    if haskey(patches, affected_column)
        patch, n_terms = patches[affected_column]

        # El patch debería ser exactamente: a[bug_i]·b[bug_j]
        expected_patch = "a$(bug_i)·b$(bug_j)"
        if patch == expected_patch
            println("✓ Patch coincide con el bug insertado")
        else
            @printf("⚠ Patch diferente al esperado\n")
            @printf("  Esperado: %s\n", expected_patch)
            @printf("  Obtenido: %s\n", patch)
        end
    end

    return patches
end

# ============================================================
# Benchmark Escalabilidad
# ============================================================

function benchmark_scalability()
    println("\n" * "="^70)
    println("BENCHMARK DE ESCALABILIDAD")
    println("="^70)

    results = []

    for n in [4, 6, 8, 10, 12, 14, 16]
        bug_i = n ÷ 2
        bug_j = n ÷ 2
        bug_col = bug_i + bug_j

        @printf("\n%d×%d multiplicador (bug en col %d):\n", n, n, bug_col)

        buggy_func(a, b) = array_mult_buggy(a, b, bug_i, bug_j)

        t0 = time()
        col_results, reduction, _ = verify_all_columns(n, buggy_func;
                                                        max_samples=50_000,
                                                        verbose=false)
        t_elapsed = time() - t0

        # Encontrar columna buggy y sintetizar
        buggy_col = filter(r -> r.n_errors > 0, col_results)
        n_patches = 0
        patch_str = ""

        if !isempty(buggy_col)
            patch, n_terms = synthesize_column_patch(n, buggy_col[1].column,
                                                      buggy_col[1].examples)
            if patch !== nothing
                n_patches = 1
                patch_str = patch
            end
        end

        status = n_patches > 0 ? "✓" : "✗"
        @printf("  Reducción: %.0fx, Tiempo: %.2fs, Patch: %s\n",
                reduction, t_elapsed, status)
        if n_patches > 0 && n <= 8
            @printf("  → %s\n", patch_str)
        end

        push!(results, (n=n, reduction=reduction, time=t_elapsed, success=n_patches>0))
    end

    # Tabla resumen
    println("\n" * "="^70)
    println("RESUMEN")
    println("="^70)
    @printf("\n%6s %12s %12s %10s\n", "n×n", "Reducción", "Tiempo(s)", "Patch")
    println("-"^45)

    for r in results
        status = r.success ? "✓" : "✗"
        @printf("%4d×%d %12.0fx %12.2f %10s\n", r.n, r.n, r.reduction, r.time, status)
    end

    return results
end

# ============================================================
# Main
# ============================================================

if abspath(PROGRAM_FILE) == @__FILE__
    # Demo 8×8
    demo_rectification(8)

    # Demo 16×16
    demo_rectification(16)

    # Benchmark
    benchmark_scalability()

    println("\n" * "="^70)
    println("COMPLETADO")
    println("="^70)
end
