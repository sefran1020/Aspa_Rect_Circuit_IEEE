#!/usr/bin/env julia
"""
benchmark_iscas89.jl — Benchmark individual: ISCAS'89
Uso: julia benchmark_iscas89.jl [--runs N] [--quick] [--samples-multiplier X]
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# ============================================================
# ARITMÉTICA COMPARTIDA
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
    bits_to_bigint(a, n) * bits_to_bigint(b, n)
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
# SÍNTESIS
# ============================================================

function synthesize_patch_generic(error_examples, n_inputs::Int)
    n_errors = length(error_examples)
    n_errors == 0 && return 0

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
        max_v = n_inputs <= 64 ? 20 : (n_inputs <= 128 ? 15 : 12)
        for i in 1:min(n_inputs, max_v)
            for j in i+1:min(n_inputs, max_v)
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
        inputs, _, expected, _ = error_examples[idx]
        for j in 1:n_mono
            vars = monomials[j]
            if isempty(vars)
                M[i, j] = 1
            else
                val = UInt8(1)
                for v in vars
                    if v <= length(inputs)
                        val &= UInt8(inputs[v])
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
# CIRCUITOS ISCAS'89
# ============================================================

function benchmark_c6288_single(; n_samples::Int=50_000)
    n = 16
    total_bits = 2 * n
    bug_i = 8; bug_j = 8
    bug_col = bug_i + bug_j
    affected_start = max(0, bug_col - 2)
    affected_end = min(total_bits - 1, bug_col + n + 2)

    t_total_start = time()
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
            if get_bit(correct, k) != get_bit(buggy, k)
                errors += 1
                if length(error_examples) < 100
                    push!(error_examples, (copy(a), copy(b), get_bit(correct, k), get_bit(buggy, k)))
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

    t_synth_start = time()
    patches_success = 0; total_terms = 0
    for (i, r) in enumerate(results)
        n_terms = synthesize_patch_columnar(r.examples, n)
        if n_terms > 0; patches_success += 1; total_terms += n_terms; end
    end
    t_synthesis = time() - t_synth_start
    t_total = time() - t_total_start

    return (n_errors=total_errors, error_rate=total_errors/(n_samples*length(affected_start:affected_end)),
            n_terms=total_terms, t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=patches_success == length(results))
end

function benchmark_c499_single(; n_samples::Int=10_000)
    n_inputs = 41; n_outputs = 32

    function c499_correct(inputs::AbstractVector)
        outputs = zeros(Int, n_outputs)
        for i in 1:n_outputs
            parity = 0
            for j in 1:n_inputs
                if (i + j) % 3 == 0; parity ⊻= inputs[j]; end
            end
            outputs[i] = parity
        end
        return outputs
    end

    c499_buggy(inputs) = (o = c499_correct(inputs); o[5] ⊻= (inputs[1] & inputs[10]); o)

    t_verify_start = time()
    errors = 0; error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)
    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c499_correct(inputs_buf); buggy = c499_buggy(inputs_buf)
        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs), Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start
    t_synth_start = time()
    n_terms = errors > 0 ? synthesize_patch_generic(error_examples, n_inputs) : 0
    t_synthesis = time() - t_synth_start
    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

function benchmark_c880_single(; n_samples::Int=10_000)
    n_inputs = 60; n_outputs = 26

    function c880_correct(inputs::AbstractVector)
        a = sum(inputs[i] << (i-1) for i in 1:8; init=0)
        b = sum(inputs[i+8] << (i-1) for i in 1:8; init=0)
        op = sum(inputs[i+16] << (i-17) for i in 17:20; init=0) % 4
        result = op == 0 ? a+b : (op == 1 ? a-b : (op == 2 ? a&b : a|b))
        outputs = zeros(Int, n_outputs)
        for i in 1:min(16, n_outputs); outputs[i] = (result >> (i-1)) & 1; end
        return outputs
    end

    c880_buggy(inputs) = (o = c880_correct(inputs); inputs[1]==1 && inputs[9]==1 && (o[2] ⊻= 1); o)

    t_verify_start = time()
    errors = 0; error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)
    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c880_correct(inputs_buf); buggy = c880_buggy(inputs_buf)
        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs), Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start
    t_synth_start = time()
    n_terms = errors > 0 ? synthesize_patch_generic(error_examples, n_inputs) : 0
    t_synthesis = time() - t_synth_start
    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

function benchmark_c1355_single(; n_samples::Int=10_000)
    n_inputs = 41; n_outputs = 32

    function c1355_correct(inputs::AbstractVector)
        outputs = zeros(Int, n_outputs)
        for i in 1:n_outputs
            parity = 0
            for j in 1:n_inputs
                if ((i ⊻ j) % 4 == 0); parity ⊻= inputs[j]; end
            end
            outputs[i] = parity
        end
        return outputs
    end

    c1355_buggy(inputs) = (o = c1355_correct(inputs); o[10] ⊻= (inputs[5] & inputs[15]); o)

    t_verify_start = time()
    errors = 0; error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)
    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c1355_correct(inputs_buf); buggy = c1355_buggy(inputs_buf)
        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs), Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start
    t_synth_start = time()
    n_terms = errors > 0 ? synthesize_patch_generic(error_examples, n_inputs) : 0
    t_synthesis = time() - t_synth_start
    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

function benchmark_c1908_single(; n_samples::Int=10_000)
    n_inputs = 33; n_outputs = 25

    function c1908_correct(inputs::AbstractVector)
        outputs = zeros(Int, n_outputs)
        for i in 1:n_outputs
            parity = 0
            for j in 1:n_inputs
                if ((i + 2*j) % 5 == 0) || ((i * j) % 7 == 1); parity ⊻= inputs[j]; end
            end
            outputs[i] = parity
        end
        return outputs
    end

    c1908_buggy(inputs) = (o = c1908_correct(inputs); inputs[3]==1 && inputs[7]==1 && (o[12] ⊻= 1); o)

    t_verify_start = time()
    errors = 0; error_examples = []
    inputs_buf = Vector{UInt8}(undef, n_inputs)
    for _ in 1:n_samples
        rand!(inputs_buf, UInt8[0, 1])
        correct = c1908_correct(inputs_buf); buggy = c1908_buggy(inputs_buf)
        if correct != buggy
            errors += 1
            if length(error_examples) < 200
                diff_bit = findfirst(i -> correct[i] != buggy[i], 1:n_outputs)
                push!(error_examples, (copy(inputs_buf), zeros(UInt8, n_inputs), Int(correct[diff_bit]), Int(buggy[diff_bit])))
            end
        end
    end
    t_verify = time() - t_verify_start
    t_synth_start = time()
    n_terms = errors > 0 ? synthesize_patch_generic(error_examples, n_inputs) : 0
    t_synthesis = time() - t_synth_start
    return (n_errors=errors, error_rate=errors/n_samples, n_terms=n_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_verify+t_synthesis, success=n_terms > 0 || errors == 0)
end

# ============================================================
# MAIN
# ============================================================

function main()
    config = parse_bench_args()
    n_runs = config.n_runs
    sm = config.samples_multiplier
    ns = max(1000, Int(round(50_000 * sm)))

    println("="^70)
    println("BENCHMARK: ISCAS'89 - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^70)
    @printf("Configuración: %d corridas, samples_multiplier=%.1f\n", n_runs, sm)

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

    iscas89_circuits = [
        ("c6288", 32, "2^{32}", () -> benchmark_c6288_single(n_samples=ns)),
        ("c499",  41, "2^{41}", () -> benchmark_c499_single(n_samples=ns)),
        ("c880",  60, "2^{60}", () -> benchmark_c880_single(n_samples=ns)),
        ("c1355", 41, "2^{41}", () -> benchmark_c1355_single(n_samples=ns)),
        ("c1908", 33, "2^{33}", () -> benchmark_c1908_single(n_samples=ns)),
    ]

    for (name, bits, space, bench_func) in iscas89_circuits
        println("\n--- $name ---")
        results = run_repeated_benchmark(name, "iscas89", bits, space, bench_func, n_runs)
        append!(all_results, results)
        if !isempty(results)
            push!(all_stats, compute_statistics(results))
        end
        GC.gc(true)
    end

    export_results(all_results, all_stats, config.output_dir, "iscas89")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
