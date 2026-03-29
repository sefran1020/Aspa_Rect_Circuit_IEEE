#!/usr/bin/env julia
"""
benchmark_mult.jl — Benchmark individual: Multiplicadores
Uso: julia benchmark_mult.jl [--runs N] [--quick] [--samples-multiplier X]
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# ============================================================
# ARITMÉTICA DE MULTIPLICADORES
# ============================================================

function bits_to_bigint(v::AbstractVector, n::Int)::BigInt
    result = BigInt(0)
    block = UInt64(0)
    for i in 1:n
        if v[i] != 0
            bit_pos = i - 1
            block_idx = bit_pos >> 6
            bit_in_block = bit_pos & 63
            if block_idx == 0
                block |= UInt64(1) << bit_in_block
            else
                result |= BigInt(1) << bit_pos
            end
        end
    end
    result |= BigInt(block)
    return result
end

function mult_correct(a::AbstractVector, b::AbstractVector)::BigInt
    n = length(a)
    a_val = bits_to_bigint(a, n)
    b_val = bits_to_bigint(b, n)
    return a_val * b_val
end

@inline function get_bit(val::BigInt, k::Int)::Int
    return Int((val >> k) & 1)
end

function mult_buggy(a::AbstractVector, b::AbstractVector, bug_i::Int, bug_j::Int)::BigInt
    prod = mult_correct(a, b)
    if a[bug_i+1] != 0 && b[bug_j+1] != 0
        prod -= BigInt(1) << (bug_i + bug_j)
    end
    return prod
end

# ============================================================
# VERIFICACIÓN Y SÍNTESIS COLUMNAR
# ============================================================

function benchmark_single_run(n::Int, correct_func, buggy_func;
                               n_samples::Int=50_000, circuit_type::String="mult")
    total_bits = 2 * n
    max_examples_per_col = n <= 32 ? 200 : (n <= 64 ? 100 : 50)

    t_verify_start = time()
    total_errors = 0
    column_errors = [Vector{Tuple{Vector{UInt8},Vector{UInt8},Int,Int}}() for _ in 1:total_bits]

    a = Vector{UInt8}(undef, n)
    b = Vector{UInt8}(undef, n)

    for s in 1:n_samples
        rand!(a, UInt8[0, 1])
        rand!(b, UInt8[0, 1])

        correct = correct_func(a, b)
        buggy = buggy_func(a, b)

        if correct != buggy
            total_errors += 1
            for k in 0:total_bits-1
                cb = get_bit(correct, k)
                bb = get_bit(buggy, k)
                if cb != bb && length(column_errors[k+1]) < max_examples_per_col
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

# ============================================================
# MUESTRAS
# ============================================================

function get_n_samples_mult(n_bits::Int, multiplier::Float64=1.0)
    base = if n_bits <= 16
        100_000
    elseif n_bits <= 32
        200_000
    elseif n_bits <= 64
        100_000
    elseif n_bits <= 128
        75_000
    else
        50_000
    end
    return max(1000, Int(round(base * multiplier)))
end

# ============================================================
# MAIN
# ============================================================

"""Parsea --size N de ARGS. Retorna lista de tamaños a ejecutar."""
function parse_mult_sizes()
    i = 1
    while i <= length(ARGS)
        if ARGS[i] == "--size" && i < length(ARGS)
            return [parse(Int, ARGS[i+1])]
        end
        i += 1
    end
    return [8, 16, 32, 40, 48, 56, 64, 80, 96, 112, 128]
end

function main()
    config = parse_bench_args()
    n_runs = config.n_runs
    sm = config.samples_multiplier
    mult_sizes = parse_mult_sizes()

    println("="^70)
    println("BENCHMARK: MULTIPLICADORES - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^70)
    @printf("Configuración: %d corridas, samples_multiplier=%.1f, sizes=%s\n",
            n_runs, sm, string(mult_sizes))

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

    for n in mult_sizes
        bug_i = n ÷ 2
        bug_j = n ÷ 2
        n_samples = get_n_samples_mult(2*n, sm)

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

        GC.gc(true)
    end

    export_results(all_results, all_stats, config.output_dir, "mult")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
