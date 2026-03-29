#!/usr/bin/env julia
"""
benchmark_fault_models.jl — Benchmark: Extended Fault Models for Multipliers

Fault types supported:
  1. stuck-at-0 (SA0): partial product a_i·b_j forced to 0 (existing baseline)
  2. stuck-at-1 (SA1): partial product a_i·b_j forced to 1
  3. gate_sub_OR:  AND gate replaced by OR  (a_i | b_j)
  4. gate_sub_XOR: AND gate replaced by XOR (a_i ⊻ b_j)
  5. gate_sub_NAND: AND gate replaced by NAND (¬(a_i & b_j))

Usage:
  julia benchmark_fault_models.jl [--runs N] [--quick] [--samples-multiplier X]
  julia benchmark_fault_models.jl --size 32              # single size
  julia benchmark_fault_models.jl --fault SA1            # single fault type
  julia benchmark_fault_models.jl --fault gate_sub_OR    # single fault type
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

# ============================================================
# FAULT MODELS
# ============================================================

"""
Stuck-at-0: partial product a_i·b_j forced to 0.
When a_i=1 and b_j=1, the correct value is 1 but we get 0.
Effect: subtract 2^(i+j) from the product when both bits are 1.
"""
function mult_buggy_sa0(a::AbstractVector, b::AbstractVector, bug_i::Int, bug_j::Int)::BigInt
    prod = mult_correct(a, b)
    if a[bug_i+1] != 0 && b[bug_j+1] != 0
        prod -= BigInt(1) << (bug_i + bug_j)
    end
    return prod
end

"""
Stuck-at-1: partial product a_i·b_j forced to 1.
When a_i=0 or b_j=0, the correct value is 0 but we get 1.
Effect: add 2^(i+j) to the product when the partial product should be 0.
"""
function mult_buggy_sa1(a::AbstractVector, b::AbstractVector, bug_i::Int, bug_j::Int)::BigInt
    prod = mult_correct(a, b)
    ai = Int(a[bug_i+1])
    bj = Int(b[bug_j+1])
    correct_pp = ai & bj
    if correct_pp == 0
        prod += BigInt(1) << (bug_i + bug_j)
    end
    return prod
end

"""
Gate substitution: AND gate computing a_i·b_j replaced by another gate.
sub_type ∈ {:OR, :XOR, :NAND}

  AND(a,b) = a·b        (correct)
  OR(a,b)  = a+b-a·b    → diff = a+b-2a·b
  XOR(a,b) = a⊻b        → diff = a+b-2a·b  (same as OR on {0,1} minus a·b cases)
  NAND(a,b) = 1-a·b     → diff = 1-2a·b
"""
function mult_buggy_gate_sub(a::AbstractVector, b::AbstractVector,
                              bug_i::Int, bug_j::Int, sub_type::Symbol)::BigInt
    prod = mult_correct(a, b)
    ai = Int(a[bug_i+1])
    bj = Int(b[bug_j+1])
    correct_pp = ai & bj

    if sub_type == :OR
        buggy_pp = ai | bj
    elseif sub_type == :XOR
        buggy_pp = ai ⊻ bj
    elseif sub_type == :NAND
        buggy_pp = 1 - (ai & bj)
    else
        error("Unknown gate substitution type: $sub_type")
    end

    diff = buggy_pp - correct_pp
    if diff != 0
        prod += BigInt(diff) << (bug_i + bug_j)
    end
    return prod
end

# ============================================================
# FAULT TYPE REGISTRY
# ============================================================

const FAULT_TYPES = [
    (id="SA0",          label="Stuck-at-0",   desc="a_i·b_j → 0"),
    (id="SA1",          label="Stuck-at-1",   desc="a_i·b_j → 1"),
    (id="gate_sub_OR",  label="AND→OR",       desc="a_i·b_j → a_i|b_j"),
    (id="gate_sub_XOR", label="AND→XOR",      desc="a_i·b_j → a_i⊻b_j"),
    (id="gate_sub_NAND",label="AND→NAND",     desc="a_i·b_j → ¬(a_i·b_j)"),
]

"""Create a buggy function for the given fault type."""
function make_buggy_func(fault_id::String, bug_i::Int, bug_j::Int)
    if fault_id == "SA0"
        return (a, b) -> mult_buggy_sa0(a, b, bug_i, bug_j)
    elseif fault_id == "SA1"
        return (a, b) -> mult_buggy_sa1(a, b, bug_i, bug_j)
    elseif fault_id == "gate_sub_OR"
        return (a, b) -> mult_buggy_gate_sub(a, b, bug_i, bug_j, :OR)
    elseif fault_id == "gate_sub_XOR"
        return (a, b) -> mult_buggy_gate_sub(a, b, bug_i, bug_j, :XOR)
    elseif fault_id == "gate_sub_NAND"
        return (a, b) -> mult_buggy_gate_sub(a, b, bug_i, bug_j, :NAND)
    else
        error("Unknown fault type: $fault_id")
    end
end

# ============================================================
# VERIFICACIÓN Y SÍNTESIS COLUMNAR (shared with benchmark_mult.jl)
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
        if s % 10_000 == 0
            GC.gc(false)
        end
    end
    t_verify = time() - t_verify_start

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
            success=success, affected_columns=affected_columns)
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

function get_n_samples(n_bits::Int, multiplier::Float64=1.0)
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
# ARGUMENT PARSING
# ============================================================

function parse_fault_filter()
    i = 1
    while i <= length(ARGS)
        if ARGS[i] == "--fault" && i < length(ARGS)
            return ARGS[i+1]
        end
        i += 1
    end
    return nothing  # all fault types
end

function parse_mult_sizes()
    i = 1
    while i <= length(ARGS)
        if ARGS[i] == "--size" && i < length(ARGS)
            return [parse(Int, ARGS[i+1])]
        end
        i += 1
    end
    return [8, 16, 32, 64, 128]
end

# ============================================================
# MAIN
# ============================================================

function main()
    config = parse_bench_args()
    n_runs = config.n_runs
    sm = config.samples_multiplier
    mult_sizes = parse_mult_sizes()
    fault_filter = parse_fault_filter()

    faults = if fault_filter !== nothing
        filter(f -> f.id == fault_filter, FAULT_TYPES)
    else
        FAULT_TYPES
    end

    if isempty(faults)
        println("ERROR: Unknown fault type '$fault_filter'")
        println("Available: $(join([f.id for f in FAULT_TYPES], ", "))")
        return
    end

    println("="^70)
    println("BENCHMARK: EXTENDED FAULT MODELS - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^70)
    @printf("Config: %d runs, samples_multiplier=%.1f\n", n_runs, sm)
    println("Sizes: $mult_sizes")
    println("Fault types:")
    for f in faults
        println("  $(f.id): $(f.label) ($(f.desc))")
    end
    println()

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

    for n in mult_sizes
        bug_i = n ÷ 2
        bug_j = n ÷ 2
        n_samples = get_n_samples(2*n, sm)

        for fault in faults
            buggy_func = make_buggy_func(fault.id, bug_i, bug_j)
            bench_func() = benchmark_single_run(n, mult_correct, buggy_func;
                                                 n_samples=n_samples)

            name = "Mult_$(n)x$(n)_$(fault.id)"
            space = "2^{$(2*n)}"

            println("\n--- $name ($(fault.label), samples=$n_samples) ---")
            results = run_repeated_benchmark(name, "fault_models", 2*n, space, bench_func, n_runs)
            append!(all_results, results)

            if !isempty(results)
                push!(all_stats, compute_statistics(results))
            end

            GC.gc(true)
        end
    end

    export_results(all_results, all_stats, config.output_dir, "fault_models")

    # Print comparative summary
    print_fault_comparison(all_stats)
end

function print_fault_comparison(stats::Vector{CircuitStatistics})
    println("\n" * "="^70)
    println("FAULT MODEL COMPARISON")
    println("="^70)
    @printf("%-28s %10s %10s %8s %8s %6s\n",
            "Circuit_Fault", "Mean(s)", "CI95", "Err%", "Terms", "OK")
    println("-"^78)
    for s in stats
        @printf("%-28s %10.4f %10.4f %7.2f%% %8.0f %3d/%d\n",
                s.circuit_name, s.mean_total, s.ci95_total,
                s.mean_error_rate*100, s.mean_terms,
                s.n_successful, s.n_runs)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
