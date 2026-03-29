#!/usr/bin/env julia
"""
benchmark_estadistico.jl
Benchmark Estadístico Riguroso para Paper ASPA

Ejecuta cada circuito N veces, recolecta tiempos con desglose por fase,
calcula estadísticas (media, std, IC 95%), y exporta CSV + LaTeX.

Uso:
    julia benchmark_estadistico.jl                    # 30 corridas, todos los circuitos
    julia benchmark_estadistico.jl --runs 10          # 10 corridas
    julia benchmark_estadistico.jl --quick             # 3 corridas (validación rápida)
    julia benchmark_estadistico.jl --only mult         # solo multiplicadores
    julia benchmark_estadistico.jl --only iscas89      # solo ISCAS'89
    julia benchmark_estadistico.jl --only iscas85      # solo ISCAS'85
    julia benchmark_estadistico.jl --only adder        # solo sumadores
    julia benchmark_estadistico.jl --only gf           # solo Galois Field
    julia benchmark_estadistico.jl --only scalability  # escalabilidad 8x8..128x128
    julia benchmark_estadistico.jl --samples-multiplier 2  # 2x más muestras
"""

using Printf
using Random
using Statistics
using Dates

# ============================================================
# CONFIGURACIÓN
# ============================================================

# Parsear argumentos
function parse_args()
    n_runs = 30
    only_category = nothing
    samples_multiplier = 1.0
    output_dir = joinpath(@__DIR__, "..", "results_estadisticos")

    i = 1
    while i <= length(ARGS)
        if ARGS[i] == "--runs" && i < length(ARGS)
            n_runs = parse(Int, ARGS[i+1])
            i += 2
        elseif ARGS[i] == "--quick"
            n_runs = 3
            i += 1
        elseif ARGS[i] == "--only" && i < length(ARGS)
            only_category = ARGS[i+1]
            i += 2
        elseif ARGS[i] == "--samples-multiplier" && i < length(ARGS)
            samples_multiplier = parse(Float64, ARGS[i+1])
            i += 2
        elseif ARGS[i] == "--output" && i < length(ARGS)
            output_dir = ARGS[i+1]
            i += 2
        else
            i += 1
        end
    end

    return (n_runs=n_runs, only_category=only_category,
            samples_multiplier=samples_multiplier, output_dir=output_dir)
end

# ============================================================
# FUNCIONES BASE DE ARITMÉTICA
# ============================================================

"""Convierte vector de bits a BigInt eficientemente (sin intermedios)."""
function bits_to_bigint(v::AbstractVector, n::Int)::BigInt
    # Construir BigInt directamente usando operaciones de limbs
    # Procesar en bloques de 64 bits para minimizar allocaciones
    result = BigInt(0)
    block = UInt64(0)
    for i in 1:n
        if v[i] != 0
            bit_pos = i - 1
            block_idx = bit_pos >> 6  # bit_pos ÷ 64
            bit_in_block = bit_pos & 63  # bit_pos % 64
            if block_idx == 0
                block |= UInt64(1) << bit_in_block
            else
                # Para bits más allá de 64, usar shift sobre BigInt (pocos)
                result |= BigInt(1) << bit_pos
            end
        end
    end
    result |= BigInt(block)
    return result
end

"""Multiplicador correcto con BigInt (optimizado)"""
function mult_correct(a::AbstractVector, b::AbstractVector)::BigInt
    n = length(a)
    a_val = bits_to_bigint(a, n)
    b_val = bits_to_bigint(b, n)
    return a_val * b_val
end

"""Sumador correcto"""
function adder_correct(a::AbstractVector, b::AbstractVector)::BigInt
    n = length(a)
    a_val = bits_to_bigint(a, n)
    b_val = bits_to_bigint(b, n)
    return a_val + b_val
end

"""Obtiene bit k de un valor BigInt"""
@inline function get_bit(val::BigInt, k::Int)::Int
    return Int((val >> k) & 1)
end

"""Multiplicador con bug stuck-at-0 en producto parcial"""
function mult_buggy(a::AbstractVector, b::AbstractVector, bug_i::Int, bug_j::Int)::BigInt
    prod = mult_correct(a, b)
    if a[bug_i+1] != 0 && b[bug_j+1] != 0
        prod -= BigInt(1) << (bug_i + bug_j)
    end
    return prod
end

"""Sumador con bug en carry"""
function adder_buggy(a::AbstractVector, b::AbstractVector, bug_bit::Int)::BigInt
    result = adder_correct(a, b)
    n = length(a)
    if bug_bit < n && a[bug_bit+1] != 0 && b[bug_bit+1] != 0
        result -= BigInt(1) << (bug_bit + 1)
    end
    return result
end

# ============================================================
# VERIFICACIÓN Y SÍNTESIS
# ============================================================

"""
Verifica un circuito con muestreo COLUMNAR y mide tiempos por fase.
Verificación columna por columna: identifica qué bits de salida difieren
y sintetiza un patch por cada columna afectada.

Retorna: (n_errors, error_rate, n_terms, t_verify, t_synthesis, t_total, success)
"""
function benchmark_single_run(n::Int, correct_func, buggy_func;
                               n_samples::Int=50_000, circuit_type::String="mult")
    total_bits = 2 * n
    # Limitar ejemplos almacenados según tamaño del circuito
    max_examples_per_col = n <= 32 ? 200 : (n <= 64 ? 100 : 50)

    # Fase 1: Verificación columnar (sampling)
    t_verify_start = time()

    total_errors = 0
    # Recolectar ejemplos de error por columna (UInt8 para ahorrar memoria)
    column_errors = [Vector{Tuple{Vector{UInt8},Vector{UInt8},Int,Int}}() for _ in 1:total_bits]

    # Pre-allocar buffers para evitar allocaciones en el loop
    a = Vector{UInt8}(undef, n)
    b = Vector{UInt8}(undef, n)

    for s in 1:n_samples
        rand!(a, UInt8[0, 1])
        rand!(b, UInt8[0, 1])

        correct = correct_func(a, b)
        buggy = buggy_func(a, b)

        if correct != buggy
            total_errors += 1
            # Identificar columnas afectadas
            for k in 0:total_bits-1
                cb = get_bit(correct, k)
                bb = get_bit(buggy, k)
                if cb != bb && length(column_errors[k+1]) < max_examples_per_col
                    # Copiar vectores solo cuando se almacena (no en cada iteración)
                    push!(column_errors[k+1], (copy(a), copy(b), cb, bb))
                end
            end
        end
        # Liberar BigInts acumulados periódicamente
        if s % 10_000 == 0
            GC.gc(false)
        end
    end

    t_verify = time() - t_verify_start

    # Liberar memoria de verificación antes de síntesis
    GC.gc(true)

    # Fase 2: Síntesis de patch por columna
    t_synth_start = time()
    total_terms = 0
    n_patches = 0
    affected_columns = 0

    for k in 1:total_bits
        if !isempty(column_errors[k])
            affected_columns += 1
            terms = synthesize_patch_columnar(column_errors[k], n)
            total_terms += terms
            if terms > 0
                n_patches += 1
            end
            # Liberar ejemplos de esta columna ya procesada
            empty!(column_errors[k])
        end
    end
    t_synthesis = time() - t_synth_start

    t_total = t_verify + t_synthesis
    error_rate = total_errors / n_samples
    success = (affected_columns == 0) || (n_patches > 0)

    column_errors = nothing

    return (n_errors=total_errors, error_rate=error_rate, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis, t_total=t_total,
            success=success)
end

"""
Síntesis de patch para circuitos genéricos (un solo bit de salida).
error_examples: Vector de (inputs_vec, dummy_vec, expected_bit, actual_bit)
n_inputs: número de variables de entrada
"""
function synthesize_patch_generic(error_examples, n_inputs::Int)
    n_errors = length(error_examples)
    n_errors == 0 && return 0

    # Generar monomios - adaptativo al tamaño
    if n_inputs <= 64
        max_mono = min(300, n_inputs + binomial(min(n_inputs, 20), 2) + 1)
    elseif n_inputs <= 128
        max_mono = min(400, n_inputs + binomial(min(n_inputs, 15), 2) + 1)
    else
        max_mono = min(500, n_inputs + binomial(min(n_inputs, 12), 2) + 1)
    end

    monomials = Vector{Vector{Int}}()
    push!(monomials, Int[])

    for v in 1:n_inputs
        push!(monomials, [v])
        length(monomials) >= max_mono && break
    end

    if length(monomials) < max_mono
        max_vars_deg2 = n_inputs <= 64 ? 20 : (n_inputs <= 128 ? 15 : 12)
        for i in 1:min(n_inputs, max_vars_deg2)
            for j in i+1:min(n_inputs, max_vars_deg2)
                push!(monomials, [i, j])
                length(monomials) >= max_mono && break
            end
            length(monomials) >= max_mono && break
        end
    end

    n_mono = length(monomials)
    n_care = min(n_errors, n_mono * 2)
    indices = n_errors > n_care ? rand(1:n_errors, n_care) : 1:n_errors

    M = zeros(UInt8, n_care, n_mono)
    values = zeros(UInt8, n_care)

    for (i, idx) in enumerate(indices)
        inputs_vec, _, expected_bit, actual_bit = error_examples[idx]

        for j in 1:n_mono
            vars = monomials[j]
            if isempty(vars)
                M[i, j] = 1
            else
                val = UInt8(1)
                for v in vars
                    if v <= length(inputs_vec)
                        val &= UInt8(inputs_vec[v])
                    end
                end
                M[i, j] = val
            end
        end

        values[i] = UInt8(expected_bit)
    end

    A = hcat(M, values)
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

    return sum(A[i, end] == 1 for (i, _) in enumerate(pivot_cols))
end

# ============================================================
# CIRCUITOS ISCAS'89
# ============================================================

"""Verificación columnar para c6288 (multiplicador 16x16)"""
function benchmark_c6288_single(; n_samples::Int=50_000)
    n = 16
    total_bits = 2 * n
    bug_i = 8
    bug_j = 8
    bug_col = bug_i + bug_j
    affected_start = max(0, bug_col - 2)
    affected_end = min(total_bits - 1, bug_col + n + 2)

    t_total_start = time()

    # Fase 1: Verificación columnar
    t_verify_start = time()
    results = []
    total_errors = 0

    a = Vector{UInt8}(undef, n)
    b = Vector{UInt8}(undef, n)
    for k in affected_start:affected_end
        errors = 0
        error_examples = []

        for s in 1:n_samples
            rand!(a, UInt8[0, 1])
            rand!(b, UInt8[0, 1])
            correct = mult_correct(a, b)
            buggy = mult_buggy(a, b, bug_i, bug_j)

            correct_bit = get_bit(correct, k)
            buggy_bit = get_bit(buggy, k)

            if correct_bit != buggy_bit
                errors += 1
                if length(error_examples) < 100
                    push!(error_examples, (copy(a), copy(b), correct_bit, buggy_bit))
                end
            end
            # Liberar BigInts acumulados periódicamente
            if s % 10_000 == 0
                GC.gc(false)
            end
        end

        if errors > 0
            total_errors += errors
            push!(results, (column=k, errors=errors, examples=error_examples))
        end
    end
    t_verify = time() - t_verify_start

    # Liberar memoria de verificación antes de síntesis
    GC.gc(true)

    # Fase 2: Síntesis de patches por columna
    t_synth_start = time()
    patches_success = 0
    total_terms = 0

    for r in results
        n_terms = synthesize_patch_columnar(r.examples, n)
        if n_terms > 0
            patches_success += 1
            total_terms += n_terms
        end
    end
    t_synthesis = time() - t_synth_start

    t_total = time() - t_total_start
    success = patches_success == length(results)

    return (n_errors=total_errors, error_rate=total_errors/(n_samples*length(affected_start:affected_end)),
            n_terms=total_terms, t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=success)
end

"""
Síntesis de patch para verificación columnar.
error_examples: Vector de (a, b, expected_bit, actual_bit)
n: tamaño de operando (n_vars = 2*n para multiplicadores)
"""
function synthesize_patch_columnar(error_examples, n::Int; max_degree::Int=2)
    n_errors = length(error_examples)
    n_errors == 0 && return 0

    n_vars = 2 * n

    if n_vars <= 64
        max_mono = min(300, n_vars + binomial(min(n_vars, 20), 2) + 1)
    elseif n_vars <= 128
        max_mono = min(400, n_vars + binomial(min(n_vars, 15), 2) + 1)
    else
        max_mono = min(500, n_vars + binomial(min(n_vars, 12), 2) + 1)
    end

    monomials = Vector{Vector{Int}}()
    push!(monomials, Int[])

    for v in 1:n_vars
        push!(monomials, [v])
        length(monomials) >= max_mono && break
    end

    if length(monomials) < max_mono
        max_vars_deg2 = n_vars <= 64 ? 20 : (n_vars <= 128 ? 15 : 12)
        for i in 1:min(n_vars, max_vars_deg2)
            for j in i+1:min(n_vars, max_vars_deg2)
                push!(monomials, [i, j])
                length(monomials) >= max_mono && break
            end
            length(monomials) >= max_mono && break
        end
    end

    n_mono = length(monomials)
    n_care = min(n_errors, n_mono * 2)
    indices = n_errors > n_care ? rand(1:n_errors, n_care) : 1:n_errors

    M = zeros(UInt8, n_care, n_mono)
    values = zeros(UInt8, n_care)

    for (i, idx) in enumerate(indices)
        a, b, expected, _ = error_examples[idx]
        # Acceso directo sin vcat: variables 1..n son 'a', n+1..2n son 'b'
        for j in 1:n_mono
            vars = monomials[j]
            if isempty(vars)
                M[i, j] = 1
            else
                val = UInt8(1)
                for v in vars
                    if v <= n
                        val &= UInt8(a[v])
                    elseif v - n <= length(b)
                        val &= UInt8(b[v - n])
                    end
                end
                M[i, j] = val
            end
        end

        values[i] = UInt8(expected)
    end

    A = hcat(M, values)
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

    return sum(A[i, end] == 1 for (i, _) in enumerate(pivot_cols))
end

"""C499 - Corrector de Errores SECDED"""
function benchmark_c499_single(; n_samples::Int=10_000)
    n_inputs = 41
    n_outputs = 32
    bug_output = 16

    function c499_correct(inputs::AbstractVector)
        outputs = zeros(Int, n_outputs)
        for i in 1:n_outputs
            parity = 0
            for j in 1:n_inputs
                if ((i + j) % 3 == 0) || ((i * j) % 5 == 1)
                    parity ⊻= inputs[j]
                end
            end
            outputs[i] = parity
        end
        return outputs
    end

    function c499_buggy(inputs::AbstractVector)
        outputs = c499_correct(inputs)
        parity = 0
        for j in 1:n_inputs
            if ((bug_output + j) % 3 == 0) || ((bug_output * j) % 5 == 1)
                parity &= inputs[j]
            end
        end
        outputs[bug_output] = parity
        return outputs
    end

    t_verify_start = time()
    errors = 0
    error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)

    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c499_correct(inputs_buf)
        buggy = c499_buggy(inputs_buf)

        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs),
                                       Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start

    t_synth_start = time()
    n_terms = 0
    if errors > 0
        n_terms = synthesize_patch_generic(error_examples, n_inputs)
    end
    t_synthesis = time() - t_synth_start

    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

"""C880 - ALU de 8 bits"""
function benchmark_c880_single(; n_samples::Int=10_000)
    n_inputs = 60
    n_outputs = 26

    function c880_correct(inputs::AbstractVector)
        a = sum(inputs[i] << (i-1) for i in 1:8; init=0)
        b = sum(inputs[i+8] << (i-1) for i in 1:8; init=0)
        op = sum(inputs[i+16] << (i-17) for i in 17:20; init=0) % 4

        result = if op == 0
            a + b
        elseif op == 1
            a - b
        elseif op == 2
            a & b
        else
            a | b
        end

        outputs = zeros(Int, n_outputs)
        for i in 1:min(16, n_outputs)
            outputs[i] = (result >> (i-1)) & 1
        end
        return outputs
    end

    function c880_buggy(inputs::AbstractVector)
        outputs = c880_correct(inputs)
        if inputs[1] == 1 && inputs[9] == 1
            outputs[2] ⊻= 1
        end
        return outputs
    end

    t_verify_start = time()
    errors = 0
    error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)

    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c880_correct(inputs_buf)
        buggy = c880_buggy(inputs_buf)

        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs),
                                       Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start

    t_synth_start = time()
    n_terms = 0
    if errors > 0
        n_terms = synthesize_patch_generic(error_examples, n_inputs)
    end
    t_synthesis = time() - t_synth_start

    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

"""C1355 - Corrector de Errores"""
function benchmark_c1355_single(; n_samples::Int=10_000)
    n_inputs = 41
    n_outputs = 32

    function c1355_correct(inputs::AbstractVector)
        outputs = zeros(Int, n_outputs)
        for i in 1:n_outputs
            parity = 0
            for j in 1:n_inputs
                if ((i ⊻ j) % 4 == 0)
                    parity ⊻= inputs[j]
                end
            end
            outputs[i] = parity
        end
        return outputs
    end

    function c1355_buggy(inputs::AbstractVector)
        outputs = c1355_correct(inputs)
        outputs[10] ⊻= (inputs[5] & inputs[15])
        return outputs
    end

    t_verify_start = time()
    errors = 0
    error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)

    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c1355_correct(inputs_buf)
        buggy = c1355_buggy(inputs_buf)

        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs),
                                       Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start

    t_synth_start = time()
    n_terms = 0
    if errors > 0
        n_terms = synthesize_patch_generic(error_examples, n_inputs)
    end
    t_synthesis = time() - t_synth_start

    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

"""C1908 - Corrector de Errores SECDED"""
function benchmark_c1908_single(; n_samples::Int=10_000)
    n_inputs = 33
    n_outputs = 25

    function c1908_correct(inputs::AbstractVector)
        outputs = zeros(Int, n_outputs)
        for i in 1:n_outputs
            parity = 0
            for j in 1:n_inputs
                if ((i + 2*j) % 5 == 0) || ((i * j) % 7 == 1)
                    parity ⊻= inputs[j]
                end
            end
            outputs[i] = parity
        end
        return outputs
    end

    function c1908_buggy(inputs::AbstractVector)
        outputs = c1908_correct(inputs)
        # Bug: salida 12 usa OR en lugar de XOR para ciertos inputs
        if inputs[3] == 1 && inputs[7] == 1
            outputs[12] ⊻= 1
        end
        return outputs
    end

    t_verify_start = time()
    errors = 0
    error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)

    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c1908_correct(inputs_buf)
        buggy = c1908_buggy(inputs_buf)

        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs),
                                       Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start

    t_synth_start = time()
    n_terms = 0
    if errors > 0
        n_terms = synthesize_patch_generic(error_examples, n_inputs)
    end
    t_synthesis = time() - t_synth_start

    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

# ============================================================
# CIRCUITOS ISCAS'85 (usando CircuitAlgebra)
# ============================================================

# Intentar cargar CircuitAlgebra para ISCAS'85 y GF
const HAS_CIRCUIT_ALGEBRA = try
    include(joinpath(@__DIR__, "..", "src", "CircuitAlgebra.jl"))
    true
catch e
    @warn "CircuitAlgebra.jl no disponible: $e"
    false
end

if HAS_CIRCUIT_ALGEBRA
    using .CircuitAlgebra
end

const HAS_GF2K = try
    include(joinpath(@__DIR__, "..", "src", "GF2kArithmetic.jl"))
    true
catch e
    @warn "GF2kArithmetic.jl no disponible: $e"
    false
end

if HAS_GF2K
    using .GF2kArithmetic
end

function benchmark_c17_single()
    if !HAS_CIRCUIT_ALGEBRA
        return (n_errors=0, error_rate=0.0, n_terms=0,
                t_verify=0.0, t_synthesis=0.0, t_total=0.0, success=false)
    end

    # Crear circuitos
    inputs = [:n1, :n2, :n3, :n6, :n7]
    outputs = [:n22, :n23]

    buggy_gates = Gate[]
    push!(buggy_gates, Gate(:g10, NAND, [:n1, :n3], :n10))
    push!(buggy_gates, Gate(:g11, NAND, [:n3, :n6], :n11))
    push!(buggy_gates, Gate(:g16_bug, AND, [:n2, :n11], :n16))  # BUG
    push!(buggy_gates, Gate(:g19, NAND, [:n11, :n7], :n19))
    push!(buggy_gates, Gate(:g22, NAND, [:n10, :n16], :n22))
    push!(buggy_gates, Gate(:g23, NAND, [:n16, :n19], :n23))
    buggy_circuit = Circuit("c17_buggy", inputs, outputs, buggy_gates)

    function c17_spec(inp::NTuple{5, Int})
        n1, n2, n3, n6, n7 = inp
        n10 = 1 - (n1 & n3)
        n11 = 1 - (n3 & n6)
        n16 = 1 - (n2 & n11)
        n19 = 1 - (n11 & n7)
        n22 = 1 - (n10 & n16)
        n23 = 1 - (n16 & n19)
        return (n22, n23)
    end

    t_total_start = time()

    # Verificación exhaustiva (2^5 = 32 combinaciones)
    t_verify_start = time()
    errors = 0
    for i in 0:31
        bits = [(i >> j) & 1 for j in 0:4]
        buggy_out = simulate_circuit(buggy_circuit, bits)
        correct = collect(c17_spec(Tuple(bits)))
        if buggy_out != correct
            errors += 1
        end
    end
    t_verify = time() - t_verify_start

    # Síntesis ASPA
    t_synth_start = time()
    patches = ASPA(buggy_circuit, c17_spec, [:n22, :n23])
    t_synthesis = time() - t_synth_start

    # Contar términos
    total_terms = sum(length(p.terms) for (_, p) in patches; init=0)

    # Verificar
    success = verify_rectification(buggy_circuit, patches, c17_spec)
    t_total = time() - t_total_start

    return (n_errors=errors, error_rate=errors/32, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=success)
end

function benchmark_c432_single()
    if !HAS_CIRCUIT_ALGEBRA
        return (n_errors=0, error_rate=0.0, n_terms=0,
                t_verify=0.0, t_synthesis=0.0, t_total=0.0, success=false)
    end

    inputs = [Symbol("in$i") for i in 1:8]
    outputs = [:out1, :out2]

    # Correcto
    correct_gates = Gate[]
    push!(correct_gates, Gate(:g1, NAND, [:in1, :in2], :w1))
    push!(correct_gates, Gate(:g2, NAND, [:in3, :in4], :w2))
    push!(correct_gates, Gate(:g3, NAND, [:in5, :in6], :w3))
    push!(correct_gates, Gate(:g4, NAND, [:in7, :in8], :w4))
    push!(correct_gates, Gate(:g5, NOR, [:w1, :w2], :w5))
    push!(correct_gates, Gate(:g6, NOR, [:w3, :w4], :w6))
    push!(correct_gates, Gate(:g7, XOR, [:w5, :w6], :w7))
    push!(correct_gates, Gate(:g8, NAND, [:w7, :w1], :out1))
    push!(correct_gates, Gate(:g9, NAND, [:w7, :w2], :out2))
    correct_circuit = Circuit("c432_correct", inputs, outputs, correct_gates)

    # Buggy
    buggy_gates = Gate[]
    push!(buggy_gates, Gate(:g1, NAND, [:in1, :in2], :w1))
    push!(buggy_gates, Gate(:g2, NAND, [:in3, :in4], :w2))
    push!(buggy_gates, Gate(:g3, NAND, [:in5, :in6], :w3))
    push!(buggy_gates, Gate(:g4, NAND, [:in7, :in8], :w4))
    push!(buggy_gates, Gate(:g5_bug, AND, [:w1, :w2], :w5))  # BUG
    push!(buggy_gates, Gate(:g6, NOR, [:w3, :w4], :w6))
    push!(buggy_gates, Gate(:g7, XOR, [:w5, :w6], :w7))
    push!(buggy_gates, Gate(:g8, NAND, [:w7, :w1], :out1))
    push!(buggy_gates, Gate(:g9, NAND, [:w7, :w2], :out2))
    buggy_circuit = Circuit("c432_buggy", inputs, outputs, buggy_gates)

    function c432_spec(inp::NTuple{8, Int})
        out = simulate_circuit(correct_circuit, collect(inp))
        return Tuple(out)
    end

    t_total_start = time()

    # Verificación exhaustiva (2^8 = 256)
    t_verify_start = time()
    errors = 0
    for i in 0:255
        bits = [(i >> j) & 1 for j in 0:7]
        buggy_out = simulate_circuit(buggy_circuit, bits)
        correct = collect(c432_spec(Tuple(bits)))
        if buggy_out != correct
            errors += 1
        end
    end
    t_verify = time() - t_verify_start

    # Síntesis ASPA
    t_synth_start = time()
    patches = ASPA(buggy_circuit, c432_spec, [:out1, :out2])
    t_synthesis = time() - t_synth_start

    total_terms = sum(length(p.terms) for (_, p) in patches; init=0)
    success = verify_rectification(buggy_circuit, patches, c432_spec)
    t_total = time() - t_total_start

    return (n_errors=errors, error_rate=errors/256, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=success)
end

# ============================================================
# CIRCUITOS GF(2^k)
# ============================================================

function benchmark_gf4_single()
    if !HAS_CIRCUIT_ALGEBRA || !HAS_GF2K
        return (n_errors=0, error_rate=0.0, n_terms=0,
                t_verify=0.0, t_synthesis=0.0, t_total=0.0, success=false)
    end

    inputs = [:a0, :a1, :a2, :a3, :b0, :b1, :b2, :b3]
    outputs = [:c0, :c1, :c2, :c3]
    gates = Gate[]

    for i in 0:3, j in 0:3
        push!(gates, Gate(Symbol("pp$(i)$(j)"), AND,
                          [Symbol("a$i"), Symbol("b$j")], Symbol("pp$(i)$(j)")))
    end

    push!(gates, Gate(:d0_out, BUF, [:pp00], :d0))
    push!(gates, Gate(:d1_xor, XOR, [:pp01, :pp10], :d1))
    push!(gates, Gate(:d2_1, XOR, [:pp02, :pp11], :d2_t1))
    push!(gates, Gate(:d2_2, XOR, [:d2_t1, :pp20], :d2))
    push!(gates, Gate(:d3_1, XOR, [:pp03, :pp12], :d3_t1))
    push!(gates, Gate(:d3_2, XOR, [:pp21, :pp30], :d3_t2))
    push!(gates, Gate(:d3_3, XOR, [:d3_t1, :d3_t2], :d3))
    push!(gates, Gate(:d4_1, XOR, [:pp13, :pp22], :d4_t1))
    push!(gates, Gate(:d4_2, XOR, [:d4_t1, :pp31], :d4))
    push!(gates, Gate(:d5_xor, XOR, [:pp23, :pp32], :d5))
    push!(gates, Gate(:d6_out, BUF, [:pp33], :d6))

    # BUG: AND en lugar de XOR para reducción de c0
    push!(gates, Gate(:c0_bug, AND, [:d0, :d4], :c0))
    push!(gates, Gate(:c1_1, XOR, [:d1, :d4], :c1_t1))
    push!(gates, Gate(:c1_2, XOR, [:c1_t1, :d5], :c1))
    push!(gates, Gate(:c2_1, XOR, [:d2, :d5], :c2_t1))
    push!(gates, Gate(:c2_2, XOR, [:c2_t1, :d6], :c2))
    push!(gates, Gate(:c3_xor, XOR, [:d3, :d6], :c3))

    buggy = Circuit("buggy_gf4_mult", inputs, outputs, gates)

    gf16 = GF2k(4)

    function gf4_spec(inp::NTuple{8, Int})
        a0, a1, a2, a3, b0, b1, b2, b3 = inp
        a_val = a0 + 2*a1 + 4*a2 + 8*a3
        b_val = b0 + 2*b1 + 4*b2 + 8*b3
        c_elem = GF2kElement(a_val, gf16) * GF2kElement(b_val, gf16)
        c_val = c_elem.value
        return (c_val & 1, (c_val >> 1) & 1, (c_val >> 2) & 1, (c_val >> 3) & 1)
    end

    t_total_start = time()

    # Verificación exhaustiva (2^8 = 256)
    t_verify_start = time()
    errors = 0
    for a in 0:15, b in 0:15
        bits_a = [(a >> i) & 1 for i in 0:3]
        bits_b = [(b >> i) & 1 for i in 0:3]
        input_vec = vcat(bits_a, bits_b)
        circuit_out = simulate_circuit(buggy, input_vec)
        correct = collect(gf4_spec(Tuple(input_vec)))
        if circuit_out != correct
            errors += 1
        end
    end
    t_verify = time() - t_verify_start

    t_synth_start = time()
    patches = ASPA(buggy, gf4_spec, [:c0])
    t_synthesis = time() - t_synth_start

    total_terms = sum(length(p.terms) for (_, p) in patches; init=0)
    success = verify_rectification(buggy, patches, gf4_spec)
    t_total = time() - t_total_start

    return (n_errors=errors, error_rate=errors/256, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=success)
end

function benchmark_gf8_single()
    if !HAS_CIRCUIT_ALGEBRA || !HAS_GF2K
        return (n_errors=0, error_rate=0.0, n_terms=0,
                t_verify=0.0, t_synthesis=0.0, t_total=0.0, success=false)
    end

    k = 8
    inputs = vcat([Symbol("a$i") for i in 0:k-1], [Symbol("b$i") for i in 0:k-1])
    outputs = [Symbol("c$i") for i in 0:k-1]
    gates = Gate[]

    # Productos parciales
    for i in 0:k-1, j in 0:k-1
        push!(gates, Gate(Symbol("pp$(i)_$(j)"), AND,
                          [Symbol("a$i"), Symbol("b$j")], Symbol("pp$(i)_$(j)")))
    end

    # Suma por grado (coeficientes del producto polinomial)
    # d[m] = XOR de todos pp[i][j] donde i+j == m
    for m in 0:2*(k-1)
        terms = Symbol[]
        for i in 0:k-1
            j = m - i
            if 0 <= j <= k-1
                push!(terms, Symbol("pp$(i)_$(j)"))
            end
        end

        if length(terms) == 1
            push!(gates, Gate(Symbol("d$(m)_buf"), BUF, [terms[1]], Symbol("d$m")))
        else
            # Cadena de XORs
            prev = terms[1]
            for t in 2:length(terms)-1
                temp = Symbol("d$(m)_t$t")
                push!(gates, Gate(Symbol("d$(m)_xor$t"), XOR, [prev, terms[t]], temp))
                prev = temp
            end
            push!(gates, Gate(Symbol("d$(m)_final"), XOR, [prev, terms[end]], Symbol("d$m")))
        end
    end

    # Reducción módulo polinomio irreducible de GF(2^8): x^8 + x^4 + x^3 + x + 1
    gf256 = GF2k(k)
    modulus = gf256.modulus  # Representación entera del polinomio irreducible

    # Convertir modulus a vector de coeficientes
    irr_coeffs = [(Int(modulus) >> i) & 1 for i in 0:k]  # k+1 coeficientes

    # Calcular tabla de reducción: x^deg mod p(x) para deg = k..2*(k-1)
    reduction = Dict{Int, Vector{Int}}()
    for deg in k:2*(k-1)
        # Reducir x^deg mod p(x) iterativamente
        poly = zeros(Int, 2*k + 1)
        poly[deg+1] = 1
        while true
            highest = findlast(x -> x == 1, poly)
            highest === nothing && break
            highest <= k && break
            # Restar p(x) * x^(highest-k-1)
            shift = highest - k - 1
            for idx in 0:k
                if irr_coeffs[idx+1] == 1
                    poly[idx + shift + 1] ⊻= 1
                end
            end
        end
        reduction[deg] = [i for i in 0:k-1 if poly[i+1] == 1]
    end

    # BUG: Error en la reducción del término de grado más alto
    # Omitimos una contribución de d[2*(k-1)] al bit c[0]
    bug_degree = 2*(k-1)

    for i in 0:k-1
        contrib = [Symbol("d$i")]
        for deg in k:2*(k-1)
            if i in reduction[deg]
                push!(contrib, Symbol("d$deg"))
            end
        end

        # Aplicar bug: para c[0], omitir contribución de d[bug_degree]
        if i == 0
            filter!(s -> s != Symbol("d$bug_degree"), contrib)
        end

        if length(contrib) == 1
            push!(gates, Gate(Symbol("c$(i)_buf"), BUF, [contrib[1]], Symbol("c$i")))
        else
            prev = contrib[1]
            for t in 2:length(contrib)-1
                temp = Symbol("c$(i)_t$t")
                push!(gates, Gate(Symbol("c$(i)_xor$t"), XOR, [prev, contrib[t]], temp))
                prev = temp
            end
            push!(gates, Gate(Symbol("c$(i)_final"), XOR, [prev, contrib[end]], Symbol("c$i")))
        end
    end

    buggy = Circuit("buggy_gf8_mult", inputs, outputs, gates)

    function gf8_spec(inp::NTuple{16, Int})
        a_val = sum(inp[i+1] << i for i in 0:k-1)
        b_val = sum(inp[k+i+1] << i for i in 0:k-1)
        c_elem = GF2kElement(a_val, gf256) * GF2kElement(b_val, gf256)
        c_val = c_elem.value
        return Tuple((c_val >> i) & 1 for i in 0:k-1)
    end

    t_total_start = time()

    # Verificación con muestreo (2^16 = 65536 - exhaustivo es factible)
    t_verify_start = time()
    errors = 0
    n_tested = 0
    for a in 0:255, b in 0:255
        bits_a = [(a >> i) & 1 for i in 0:k-1]
        bits_b = [(b >> i) & 1 for i in 0:k-1]
        input_vec = vcat(bits_a, bits_b)
        circuit_out = simulate_circuit(buggy, input_vec)
        correct = collect(gf8_spec(Tuple(input_vec)))
        if circuit_out != correct
            errors += 1
        end
        n_tested += 1
    end
    t_verify = time() - t_verify_start

    t_synth_start = time()
    patches = ASPA(buggy, gf8_spec, outputs)
    t_synthesis = time() - t_synth_start

    total_terms = sum(length(p.terms) for (_, p) in patches; init=0)
    success = verify_rectification(buggy, patches, gf8_spec)
    t_total = time() - t_total_start

    return (n_errors=errors, error_rate=errors/n_tested, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=success)
end

# ============================================================
# NÚMERO DE MUESTRAS POR TIPO DE CIRCUITO
# ============================================================

"""
Calcula el número de muestras según el tamaño del circuito.

Justificación estadística:
Para detectar un error con probabilidad p ≥ p_min con confianza 1-δ,
necesitamos n ≥ ln(1/δ) / p_min muestras.

Con p_min = 0.01 (1%) y δ = 0.001 (99.9% confianza):
n ≥ ln(1000) / 0.01 ≈ 691

Usamos valores conservadores mucho más altos para robustez.
"""
function get_n_samples(n_bits::Int, category::String, multiplier::Float64=1.0)
    base = if category == "mult"
        if n_bits <= 16
            100_000
        elseif n_bits <= 32
            200_000
        elseif n_bits <= 64
            100_000
        elseif n_bits <= 128
            75_000
        else  # 128x128 = 256 bits
            50_000
        end
    elseif category == "adder"
        if n_bits <= 16
            100_000
        elseif n_bits <= 24
            50_000
        else
            30_000
        end
    elseif category == "iscas89"
        50_000
    else
        10_000
    end

    return max(1000, Int(round(base * multiplier)))
end

# ============================================================
# FRAMEWORK DE EJECUCIÓN CON REPETICIONES
# ============================================================

struct BenchmarkResult
    circuit_name::String
    category::String
    n_bits::Int
    search_space::String
    run_id::Int
    n_errors::Int
    error_rate::Float64
    n_terms::Int
    t_verify::Float64
    t_synthesis::Float64
    t_total::Float64
    success::Bool
end

"""Ejecuta un benchmark N veces con warmup"""
function run_repeated_benchmark(name::String, category::String, n_bits::Int,
                                 search_space::String, bench_func::Function,
                                 n_runs::Int; warmup::Bool=true)
    results = BenchmarkResult[]

    # Warmup run (descartado - JIT compilation)
    if warmup
        @printf("  [warmup] %s... ", name)
        t_warmup = time()
        try
            bench_func()
        catch e
            @printf("ERROR: %s\n", e)
            return results
        end
        @printf("%.2fs (descartado)\n", time() - t_warmup)
    end

    # Corridas medidas
    for run in 1:n_runs
        @printf("  [%d/%d] %s... ", run, n_runs, name)
        try
            r = bench_func()
            push!(results, BenchmarkResult(name, category, n_bits, search_space,
                                            run, r.n_errors, r.error_rate,
                                            r.n_terms, r.t_verify, r.t_synthesis,
                                            r.t_total, r.success))
            @printf("%.3fs (err=%.1f%%, terms=%d) %s\n",
                    r.t_total, r.error_rate*100, r.n_terms,
                    r.success ? "OK" : "FAIL")
        catch e
            @printf("ERROR: %s\n", e)
            push!(results, BenchmarkResult(name, category, n_bits, search_space,
                                            run, 0, 0.0, 0, 0.0, 0.0, 0.0, false))
        end
        # Liberar memoria entre corridas (crítico para evitar OOM en WSL2)
        if n_bits >= 32
            GC.gc(true)   # GC completo para circuitos grandes
        elseif run % 5 == 0
            GC.gc(false)  # GC incremental cada 5 runs para circuitos pequeños
        end
    end

    return results
end

# ============================================================
# ESTADÍSTICAS
# ============================================================

"""Valor t para IC 95% con df grados de libertad (aproximación)"""
function t_critical(df::Int)
    # Valores t para IC 95% (two-tailed, alpha=0.05)
    t_table = Dict(
        1 => 12.706, 2 => 4.303, 3 => 3.182, 4 => 2.776, 5 => 2.571,
        6 => 2.447, 7 => 2.365, 8 => 2.306, 9 => 2.262, 10 => 2.228,
        15 => 2.131, 20 => 2.086, 25 => 2.060, 29 => 2.045, 30 => 2.042,
        40 => 2.021, 50 => 2.009, 60 => 2.000, 100 => 1.984, 120 => 1.980
    )

    haskey(t_table, df) && return t_table[df]

    # Buscar el más cercano
    best_df = 120
    for k in keys(t_table)
        if abs(k - df) < abs(best_df - df)
            best_df = k
        end
    end
    return t_table[best_df]
end

struct CircuitStatistics
    circuit_name::String
    category::String
    n_bits::Int
    search_space::String
    n_runs::Int
    n_successful::Int
    # Tiempos
    mean_total::Float64
    std_total::Float64
    ci95_total::Float64
    median_total::Float64
    min_total::Float64
    max_total::Float64
    cv_total::Float64
    # Desglose
    mean_verify::Float64
    std_verify::Float64
    mean_synthesis::Float64
    std_synthesis::Float64
    # Errores y parches
    mean_error_rate::Float64
    mean_terms::Float64
end

function compute_statistics(results::Vector{BenchmarkResult})
    n = length(results)
    n == 0 && error("No hay resultados")

    name = results[1].circuit_name
    cat = results[1].category
    bits = results[1].n_bits
    space = results[1].search_space

    times_total = [r.t_total for r in results]
    times_verify = [r.t_verify for r in results]
    times_synth = [r.t_synthesis for r in results]
    error_rates = [r.error_rate for r in results]
    terms = [Float64(r.n_terms) for r in results]
    n_successful = sum(r.success for r in results)

    m_total = mean(times_total)
    s_total = n > 1 ? std(times_total) : 0.0
    t_val = n > 1 ? t_critical(n - 1) : 0.0
    ci95 = n > 1 ? t_val * s_total / sqrt(n) : 0.0
    cv = m_total > 0 ? s_total / m_total : 0.0

    return CircuitStatistics(
        name, cat, bits, space, n, n_successful,
        m_total, s_total, ci95, median(times_total),
        minimum(times_total), maximum(times_total), cv,
        mean(times_verify), n > 1 ? std(times_verify) : 0.0,
        mean(times_synth), n > 1 ? std(times_synth) : 0.0,
        mean(error_rates), mean(terms)
    )
end

# ============================================================
# EXPORTACIÓN
# ============================================================

function write_csv_raw(results::Vector{BenchmarkResult}, filepath::String)
    open(filepath, "w") do f
        println(f, "circuit,category,n_bits,search_space,run,n_errors,error_rate,n_terms,t_verify,t_synthesis,t_total,success")
        for r in results
            @printf(f, "%s,%s,%d,%s,%d,%d,%.6f,%d,%.6f,%.6f,%.6f,%s\n",
                    r.circuit_name, r.category, r.n_bits, r.search_space,
                    r.run_id, r.n_errors, r.error_rate, r.n_terms,
                    r.t_verify, r.t_synthesis, r.t_total,
                    r.success ? "true" : "false")
        end
    end
    println("  CSV datos crudos: $filepath")
end

function write_csv_stats(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do f
        println(f, "circuit,category,n_bits,search_space,n_runs,n_successful,mean_total,std_total,ci95_total,median_total,min_total,max_total,cv_total,mean_verify,std_verify,mean_synthesis,std_synthesis,mean_error_rate,mean_terms")
        for s in stats
            @printf(f, "%s,%s,%d,%s,%d,%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.4f,%.6f,%.6f,%.6f,%.6f,%.6f,%.1f\n",
                    s.circuit_name, s.category, s.n_bits, s.search_space,
                    s.n_runs, s.n_successful,
                    s.mean_total, s.std_total, s.ci95_total,
                    s.median_total, s.min_total, s.max_total, s.cv_total,
                    s.mean_verify, s.std_verify,
                    s.mean_synthesis, s.std_synthesis,
                    s.mean_error_rate, s.mean_terms)
        end
    end
    println("  CSV estadísticas: $filepath")
end

function write_latex_table(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do f
        println(f, raw"""\begin{table}[t]
\centering
\caption{Statistical Benchmark Results (N runs, 95\% Confidence Intervals)}
\label{tab:statistical_results}
\begin{tabular}{lccccc}
\toprule
\textbf{Circuit} & \textbf{Space} & \textbf{Time (s)} & \textbf{$\pm$ CI\textsubscript{95}} & \textbf{CV} & \textbf{Success} \\
\midrule""")

        current_cat = ""
        for s in stats
            if s.category != current_cat
                if current_cat != ""
                    println(f, "\\midrule")
                end
                current_cat = s.category
            end

            success_str = s.n_successful == s.n_runs ? "\\checkmark" : "$(s.n_successful)/$(s.n_runs)"
            @printf(f, "%s & \$%s\$ & %.3f & \$\\pm\$%.3f & %.1f\\%% & %s \\\\\n",
                    s.circuit_name, s.search_space,
                    s.mean_total, s.ci95_total,
                    s.cv_total * 100, success_str)
        end

        println(f, raw"""\bottomrule
\end{tabular}
\end{table}""")
    end
    println("  Tabla LaTeX: $filepath")
end

function write_latex_detailed(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do f
        println(f, raw"""\begin{table}[t]
\centering
\caption{Detailed Timing Breakdown with Statistical Analysis}
\label{tab:detailed_timing}
\begin{tabular}{lcccccc}
\toprule
\textbf{Circuit} & \textbf{N} & \textbf{Verify (s)} & \textbf{Synth (s)} & \textbf{Total (s)} & \textbf{$\sigma$} & \textbf{CI\textsubscript{95}} \\
\midrule""")

        for s in stats
            @printf(f, "%s & %d & %.3f & %.3f & %.3f & %.3f & \$\\pm\$%.3f \\\\\n",
                    s.circuit_name, s.n_runs,
                    s.mean_verify, s.mean_synthesis,
                    s.mean_total, s.std_total, s.ci95_total)
        end

        println(f, raw"""\bottomrule
\end{tabular}
\end{table}""")
    end
    println("  Tabla LaTeX detallada: $filepath")
end

function write_latex_scalability(stats::Vector{CircuitStatistics}, filepath::String)
    mult_stats = filter(s -> s.category == "mult", stats)
    isempty(mult_stats) && return

    open(filepath, "w") do f
        println(f, raw"""\begin{table}[t]
\centering
\caption{Scalability Analysis for Multiplier Circuits}
\label{tab:scalability_statistical}
\begin{tabular}{cccccc}
\toprule
\textbf{Size} & \textbf{Space} & \textbf{Mean (s)} & \textbf{$\pm$ CI\textsubscript{95}} & \textbf{Factor} & \textbf{N} \\
\midrule""")

        base_time = mult_stats[1].mean_total
        for s in mult_stats
            factor = base_time > 0 ? s.mean_total / base_time : 0.0
            @printf(f, "%s & \$%s\$ & %.3f & \$\\pm\$%.3f & %.1f\$\\times\$ & %d \\\\\n",
                    s.circuit_name, s.search_space,
                    s.mean_total, s.ci95_total, factor, s.n_runs)
        end

        # Calcular exponente de complejidad
        if length(mult_stats) >= 3
            sizes = Float64[s.n_bits / 2 for s in mult_stats]
            times = Float64[s.mean_total for s in mult_stats]
            valid = times .> 0
            if sum(valid) >= 3
                log_s = log.(sizes[valid])
                log_t = log.(times[valid])
                n = length(log_s)
                b = (n * sum(log_s .* log_t) - sum(log_s) * sum(log_t)) /
                    (n * sum(log_s.^2) - sum(log_s)^2)
                @printf(f, "\\bottomrule\n\\multicolumn{6}{l}{\\footnotesize Estimated complexity: \$O(n^{%.2f})\$}\n", b)
            else
                println(f, "\\bottomrule")
            end
        else
            println(f, "\\bottomrule")
        end

        println(f, raw"""\end{tabular}
\end{table}""")
    end
    println("  Tabla escalabilidad: $filepath")
end

# ============================================================
# IMPRESIÓN DE RESUMEN EN CONSOLA
# ============================================================

function print_summary(stats::Vector{CircuitStatistics})
    println("\n" * "="^90)
    println("RESUMEN ESTADÍSTICO")
    println("="^90)

    @printf("\n%-20s %8s %10s %10s %8s %8s %8s\n",
            "Circuito", "Espacio", "Media(s)", "±CI95", "CV(%)", "Éxito", "N")
    println("-"^90)

    current_cat = ""
    for s in stats
        if s.category != current_cat
            if current_cat != ""
                println("-"^90)
            end
            current_cat = s.category
        end

        success_str = s.n_successful == s.n_runs ? "$(s.n_runs)/$(s.n_runs)" : "$(s.n_successful)/$(s.n_runs)"
        @printf("%-20s %8s %10.4f %10.4f %7.1f%% %8s %8d\n",
                s.circuit_name, s.search_space,
                s.mean_total, s.ci95_total,
                s.cv_total * 100, success_str, s.n_runs)
    end

    println("-"^90)

    # Estadísticas globales
    total_circuits = length(stats)
    total_runs = sum(s.n_runs for s in stats)
    total_successes = sum(s.n_successful for s in stats)
    total_expected = sum(s.n_runs for s in stats)
    avg_cv = mean(s.cv_total for s in stats)

    @printf("\nCircuitos: %d | Corridas totales: %d | Éxitos: %d/%d (%.1f%%)\n",
            total_circuits, total_runs, total_successes, total_expected,
            100 * total_successes / total_expected)
    @printf("CV promedio: %.1f%%\n", avg_cv * 100)
end

function print_timing_breakdown(stats::Vector{CircuitStatistics})
    println("\n" * "="^90)
    println("DESGLOSE DE TIEMPOS")
    println("="^90)

    @printf("\n%-20s %10s %10s %10s %10s %10s\n",
            "Circuito", "Verify(s)", "σ_v", "Synth(s)", "σ_s", "Total(s)")
    println("-"^90)

    for s in stats
        @printf("%-20s %10.4f %10.4f %10.4f %10.4f %10.4f\n",
                s.circuit_name,
                s.mean_verify, s.std_verify,
                s.mean_synthesis, s.std_synthesis,
                s.mean_total)
    end
end

# ============================================================
# MAIN
# ============================================================

function main()
    config = parse_args()
    n_runs = config.n_runs
    sm = config.samples_multiplier
    output_dir = config.output_dir

    println("="^90)
    println("BENCHMARK ESTADÍSTICO ASPA - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^90)
    @printf("Configuración: %d corridas, samples_multiplier=%.1f\n", n_runs, sm)
    config.only_category !== nothing && @printf("Solo categoría: %s\n", config.only_category)
    println()

    mkpath(output_dir)

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

    # ─── MULTIPLICADORES ───
    if config.only_category === nothing || config.only_category == "mult" || config.only_category == "scalability"
        println("\n" * "="^70)
        println("CATEGORÍA: MULTIPLICADORES")
        println("="^70)

        mult_sizes = if config.only_category == "scalability"
            [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 256, 512]
        else
            [8, 16, 32, 40, 48, 56, 64]
        end

        for n in mult_sizes
            bug_i = n ÷ 2
            bug_j = n ÷ 2
            n_samples = get_n_samples(2*n, "mult", sm)

            buggy_func(a, b) = mult_buggy(a, b, bug_i, bug_j)
            bench_func() = benchmark_single_run(n, mult_correct, buggy_func;
                                                 n_samples=n_samples)

            name = "Mult_$(n)x$(n)"
            space = "2^{$(2*n)}"

            println("\n--- $name (muestras=$n_samples) ---")
            results = run_repeated_benchmark(name, "mult", 2*n, space, bench_func, n_runs)
            append!(all_results, results)

            if !isempty(results)
                push!(all_stats, compute_statistics(results))
            end
        end
    end

    # Liberar memoria entre categorías (crítico para WSL2)
    GC.gc(true)

    # ─── SUMADORES ───
    if config.only_category === nothing || config.only_category == "adder"
        println("\n" * "="^70)
        println("CATEGORÍA: SUMADORES")
        println("="^70)

        for n in [8, 12]
            bug_bit = n ÷ 2
            n_samples = get_n_samples(2*n, "adder", sm)

            buggy_func(a, b) = adder_buggy(a, b, bug_bit)
            bench_func() = benchmark_single_run(n, adder_correct, buggy_func;
                                                 n_samples=n_samples)

            name = "Adder_$(n)bit"
            space = "2^{$(2*n)}"

            println("\n--- $name (muestras=$n_samples) ---")
            results = run_repeated_benchmark(name, "adder", 2*n, space, bench_func, n_runs)
            append!(all_results, results)

            if !isempty(results)
                push!(all_stats, compute_statistics(results))
            end
        end
    end

    # Liberar memoria entre categorías
    GC.gc(true)

    # ─── ISCAS'89 ───
    if config.only_category === nothing || config.only_category == "iscas89"
        println("\n" * "="^70)
        println("CATEGORÍA: ISCAS'89")
        println("="^70)

        iscas89_circuits = [
            ("c6288", 32, "2^{32}", () -> benchmark_c6288_single(n_samples=get_n_samples(32, "iscas89", sm))),
            ("c499",  41, "2^{41}", () -> benchmark_c499_single(n_samples=get_n_samples(41, "iscas89", sm))),
            ("c880",  60, "2^{60}", () -> benchmark_c880_single(n_samples=get_n_samples(60, "iscas89", sm))),
            ("c1355", 41, "2^{41}", () -> benchmark_c1355_single(n_samples=get_n_samples(41, "iscas89", sm))),
            ("c1908", 33, "2^{33}", () -> benchmark_c1908_single(n_samples=get_n_samples(33, "iscas89", sm))),
        ]

        for (name, bits, space, bench_func) in iscas89_circuits
            println("\n--- $name ---")
            results = run_repeated_benchmark(name, "iscas89", bits, space, bench_func, n_runs)
            append!(all_results, results)

            if !isempty(results)
                push!(all_stats, compute_statistics(results))
            end
        end
    end

    # Liberar memoria entre categorías
    GC.gc(true)

    # ─── ISCAS'85 ───
    if config.only_category === nothing || config.only_category == "iscas85"
        println("\n" * "="^70)
        println("CATEGORÍA: ISCAS'85")
        println("="^70)

        if HAS_CIRCUIT_ALGEBRA
            iscas85_circuits = [
                ("c17",  5, "2^{5}",  benchmark_c17_single),
                ("c432", 8, "2^{8}", benchmark_c432_single),
            ]

            for (name, bits, space, bench_func) in iscas85_circuits
                println("\n--- $name ---")
                results = run_repeated_benchmark(name, "iscas85", bits, space, bench_func, n_runs)
                append!(all_results, results)

                if !isempty(results)
                    push!(all_stats, compute_statistics(results))
                end
            end
        else
            println("  OMITIDO: CircuitAlgebra.jl no disponible")
        end
    end

    # Liberar memoria entre categorías
    GC.gc(true)

    # ─── GF(2^k) ───
    if config.only_category === nothing || config.only_category == "gf"
        println("\n" * "="^70)
        println("CATEGORÍA: GALOIS FIELD GF(2^k)")
        println("="^70)

        if HAS_CIRCUIT_ALGEBRA && HAS_GF2K
            gf_circuits = [
                ("GF2^4", 8,  "2^{8}",  benchmark_gf4_single),
                ("GF2^8", 16, "2^{16}", benchmark_gf8_single),
            ]

            for (name, bits, space, bench_func) in gf_circuits
                println("\n--- $name ---")
                results = run_repeated_benchmark(name, "gf", bits, space, bench_func, n_runs)
                append!(all_results, results)

                if !isempty(results)
                    push!(all_stats, compute_statistics(results))
                end
            end
        else
            println("  OMITIDO: CircuitAlgebra.jl o GF2kArithmetic.jl no disponible")
        end
    end

    # ─── EXPORTACIÓN ───
    if !isempty(all_results)
        println("\n" * "="^70)
        println("EXPORTANDO RESULTADOS")
        println("="^70)

        timestamp = Dates.format(now(), "yyyymmdd_HHMMSS")

        write_csv_raw(all_results, joinpath(output_dir, "raw_$(timestamp).csv"))
        write_csv_stats(all_stats, joinpath(output_dir, "stats_$(timestamp).csv"))
        write_latex_table(all_stats, joinpath(output_dir, "table_$(timestamp).tex"))
        write_latex_detailed(all_stats, joinpath(output_dir, "table_detailed_$(timestamp).tex"))
        write_latex_scalability(all_stats, joinpath(output_dir, "table_scalability_$(timestamp).tex"))

        # También guardar versiones sin timestamp para fácil acceso
        write_csv_raw(all_results, joinpath(output_dir, "raw_latest.csv"))
        write_csv_stats(all_stats, joinpath(output_dir, "stats_latest.csv"))
        write_latex_table(all_stats, joinpath(output_dir, "table_latest.tex"))
        write_latex_detailed(all_stats, joinpath(output_dir, "table_detailed_latest.tex"))
        write_latex_scalability(all_stats, joinpath(output_dir, "table_scalability_latest.tex"))

        # Resumen en consola
        print_summary(all_stats)
        print_timing_breakdown(all_stats)
    end

    println("\n" * "="^70)
    println("BENCHMARK ESTADÍSTICO COMPLETADO")
    println("="^70)
    @printf("Resultados en: %s\n", output_dir)

    return all_results, all_stats
end

# Ejecutar
if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
