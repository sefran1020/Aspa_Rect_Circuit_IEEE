#!/usr/bin/env julia
"""
experiment_fault_types.jl — Systematic comparison of fault models on multipliers.

For each fault type × multiplier size:
  - Measures error rate, patch complexity (ANF terms), synthesis time
  - Reports per-column error propagation patterns
  - Exports CSV and LaTeX tables for publication

Fault types:
  SA0       — stuck-at-0 (baseline)
  SA1       — stuck-at-1
  AND→OR    — gate substitution: OR
  AND→XOR   — gate substitution: XOR
  AND→NAND  — gate substitution: NAND

Usage:
  julia experiment_fault_types.jl                    # full experiment
  julia experiment_fault_types.jl --quick            # 3 runs, small sizes
  julia experiment_fault_types.jl --runs 10          # 10 runs
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# ============================================================
# ARITMÉTICA (shared)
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
    bits_to_bigint(a, length(a)) * bits_to_bigint(b, length(b))
end

@inline function get_bit(val::BigInt, k::Int)::Int
    Int((val >> k) & 1)
end

# ============================================================
# FAULT MODELS
# ============================================================

function mult_buggy_sa0(a, b, bug_i, bug_j)
    prod = mult_correct(a, b)
    if a[bug_i+1] != 0 && b[bug_j+1] != 0
        prod -= BigInt(1) << (bug_i + bug_j)
    end
    return prod
end

function mult_buggy_sa1(a, b, bug_i, bug_j)
    prod = mult_correct(a, b)
    if (a[bug_i+1] & b[bug_j+1]) == 0
        prod += BigInt(1) << (bug_i + bug_j)
    end
    return prod
end

function mult_buggy_gate_sub(a, b, bug_i, bug_j, sub_type::Symbol)
    prod = mult_correct(a, b)
    ai = Int(a[bug_i+1])
    bj = Int(b[bug_j+1])
    correct_pp = ai & bj
    buggy_pp = if sub_type == :OR
        ai | bj
    elseif sub_type == :XOR
        ai ⊻ bj
    elseif sub_type == :NAND
        1 - (ai & bj)
    else
        error("Unknown: $sub_type")
    end
    diff = buggy_pp - correct_pp
    if diff != 0
        prod += BigInt(diff) << (bug_i + bug_j)
    end
    return prod
end

# ============================================================
# PER-COLUMN ERROR ANALYSIS (detailed for the experiment)
# ============================================================

struct ColumnErrorProfile
    column::Int
    n_errors::Int
    error_rate::Float64
    n_terms::Int
end

"""
Detailed single run that tracks per-column error rates and patch terms.
Returns both the overall result and per-column breakdown.
"""
function experiment_single_run(n::Int, buggy_func;
                                n_samples::Int=50_000)
    total_bits = 2 * n
    max_examples_per_col = n <= 32 ? 200 : (n <= 64 ? 100 : 50)

    t_verify_start = time()
    total_errors = 0
    column_error_counts = zeros(Int, total_bits)
    column_errors = [Vector{Tuple{Vector{UInt8},Vector{UInt8},Int,Int}}() for _ in 1:total_bits]

    a = Vector{UInt8}(undef, n)
    b = Vector{UInt8}(undef, n)

    for s in 1:n_samples
        rand!(a, UInt8[0, 1])
        rand!(b, UInt8[0, 1])

        correct = mult_correct(a, b)
        buggy = buggy_func(a, b)

        if correct != buggy
            total_errors += 1
            for k in 0:total_bits-1
                cb = get_bit(correct, k)
                bb = get_bit(buggy, k)
                if cb != bb
                    column_error_counts[k+1] += 1
                    if length(column_errors[k+1]) < max_examples_per_col
                        push!(column_errors[k+1], (copy(a), copy(b), cb, bb))
                    end
                end
            end
        end
        if s % 10_000 == 0
            GC.gc(false)
        end
    end
    t_verify = time() - t_verify_start
    GC.gc(true)

    # Synthesis phase with per-column detail
    t_synth_start = time()
    col_profiles = ColumnErrorProfile[]
    total_terms = 0
    n_patches = 0

    for k in 1:total_bits
        if !isempty(column_errors[k])
            terms = synthesize_patch_columnar(column_errors[k], n)
            push!(col_profiles, ColumnErrorProfile(k-1, column_error_counts[k],
                                                    column_error_counts[k] / n_samples, terms))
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
    success = (isempty(col_profiles)) || (n_patches > 0)
    n_affected = length(col_profiles)

    return (n_errors=total_errors, error_rate=error_rate, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis, t_total=t_total,
            success=success, n_affected_columns=n_affected,
            column_profiles=col_profiles)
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
# EXPERIMENT CONFIGURATION
# ============================================================

const FAULT_CONFIGS = [
    (id="SA0",           label="Stuck-at-0",  make_func=(i,j) -> ((a,b) -> mult_buggy_sa0(a,b,i,j))),
    (id="SA1",           label="Stuck-at-1",  make_func=(i,j) -> ((a,b) -> mult_buggy_sa1(a,b,i,j))),
    (id="gate_sub_OR",   label="AND->OR",     make_func=(i,j) -> ((a,b) -> mult_buggy_gate_sub(a,b,i,j,:OR))),
    (id="gate_sub_XOR",  label="AND->XOR",    make_func=(i,j) -> ((a,b) -> mult_buggy_gate_sub(a,b,i,j,:XOR))),
    (id="gate_sub_NAND", label="AND->NAND",   make_func=(i,j) -> ((a,b) -> mult_buggy_gate_sub(a,b,i,j,:NAND))),
]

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
# MAIN EXPERIMENT
# ============================================================

function main()
    config = parse_bench_args()
    n_runs = config.n_runs
    sm = config.samples_multiplier

    # Determine sizes based on mode
    mult_sizes = if any(a -> a == "--quick", ARGS)
        [8, 16, 32]
    else
        [8, 16, 32, 64, 128]
    end

    output_dir = config.output_dir
    mkpath(output_dir)
    timestamp = Dates.format(now(), "yyyymmdd_HHMMSS")

    println("="^70)
    println("EXPERIMENT: FAULT TYPE COMPARISON - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^70)
    @printf("Config: %d runs per (size, fault), samples_multiplier=%.1f\n", n_runs, sm)
    println("Sizes: $mult_sizes")
    println("Fault types: $(length(FAULT_CONFIGS))")
    println()

    # CSV output: raw data
    csv_raw = joinpath(output_dir, "experiment_fault_types_raw_$timestamp.csv")
    # CSV output: per-column profiles
    csv_cols = joinpath(output_dir, "experiment_fault_types_columns_$timestamp.csv")

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

    open(csv_raw, "w") do io_raw
        println(io_raw, "fault_type,fault_label,n_bits,run,success,n_errors,error_rate,n_terms,n_affected_cols,t_verify,t_synthesis,t_total")

        open(csv_cols, "w") do io_cols
            println(io_cols, "fault_type,n_bits,run,column,col_errors,col_error_rate,col_terms")

            for n in mult_sizes
                bug_i = n ÷ 2
                bug_j = n ÷ 2
                n_samples = get_n_samples(2*n, sm)

                println("\n" * "="^70)
                @printf("MULTIPLIER %dx%d (bug at (%d,%d), column %d, %d samples)\n",
                        n, n, bug_i, bug_j, bug_i+bug_j, n_samples)
                println("="^70)

                for fault in FAULT_CONFIGS
                    buggy_func = fault.make_func(bug_i, bug_j)
                    name = "Mult_$(n)x$(n)_$(fault.id)"
                    space = "2^{$(2*n)}"

                    println("\n--- $(fault.label) ($(fault.id)) ---")

                    # Warmup
                    if n_runs > 1
                        print("  Warmup... ")
                        experiment_single_run(n, buggy_func; n_samples=n_samples)
                        println("done (discarded)")
                        GC.gc(true)
                        @static if Sys.islinux()
                            ccall(:malloc_trim, Cint, (Cint,), 0)
                        end
                    end

                    run_results = BenchmarkResult[]

                    for run in 1:n_runs
                        @printf("  [%d/%d] %s... ", run, n_runs, fault.id)
                        GC.gc(true)

                        r = experiment_single_run(n, buggy_func; n_samples=n_samples)

                        @static if Sys.islinux()
                            ccall(:malloc_trim, Cint, (Cint,), 0)
                        end
                        mem = get_rss_mb()

                        @printf("%.3fs err=%.1f%% cols=%d terms=%d %s\n",
                                r.t_total, r.error_rate*100, r.n_affected_columns,
                                r.n_terms, r.success ? "OK" : "FAIL")

                        # Write raw CSV
                        @printf(io_raw, "%s,%s,%d,%d,%s,%d,%.6f,%d,%d,%.6f,%.6f,%.6f\n",
                                fault.id, fault.label, n, run,
                                r.success, r.n_errors, r.error_rate, r.n_terms,
                                r.n_affected_columns, r.t_verify, r.t_synthesis, r.t_total)
                        flush(io_raw)

                        # Write column profiles
                        for cp in r.column_profiles
                            @printf(io_cols, "%s,%d,%d,%d,%d,%.6f,%d\n",
                                    fault.id, n, run, cp.column, cp.n_errors,
                                    cp.error_rate, cp.n_terms)
                        end
                        flush(io_cols)

                        push!(run_results, BenchmarkResult(name, "fault_models", 2*n, space,
                                run, r.n_errors, r.error_rate, r.n_terms,
                                r.t_verify, r.t_synthesis, r.t_total, r.success, mem))
                    end

                    append!(all_results, run_results)
                    if !isempty(run_results)
                        push!(all_stats, compute_statistics(run_results))
                    end

                    GC.gc(true)
                end
            end
        end
    end

    println("\n\nCSV raw: $csv_raw")
    println("CSV columns: $csv_cols")

    # Export standard results
    export_results(all_results, all_stats, output_dir, "fault_types")

    # Print comparative table
    print_comparison_table(all_stats, mult_sizes)

    # Generate LaTeX comparison table
    write_latex_fault_comparison(all_stats, joinpath(output_dir, "table_fault_comparison_$timestamp.tex"))
end

# ============================================================
# REPORTING
# ============================================================

function print_comparison_table(stats::Vector{CircuitStatistics}, sizes::Vector{Int})
    println("\n" * "="^70)
    println("COMPARATIVE RESULTS BY FAULT TYPE")
    println("="^70)

    for n in sizes
        println("\n--- Multiplier $(n)x$(n) ---")
        @printf("  %-16s %10s %10s %8s %8s %6s\n",
                "Fault", "Mean(s)", "CI95", "Err%", "Terms", "OK")
        println("  " * "-"^62)

        matching = filter(s -> contains(s.circuit_name, "$(n)x$(n)"), stats)
        for s in matching
            fault_id = split(s.circuit_name, "_")[end]
            @printf("  %-16s %10.4f %10.4f %7.2f%% %8.0f %3d/%d\n",
                    fault_id, s.mean_total, s.ci95_total,
                    s.mean_error_rate*100, s.mean_terms,
                    s.n_successful, s.n_runs)
        end
    end
end

function write_latex_fault_comparison(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do io
        println(io, "\\begin{table*}[t]")
        println(io, "\\centering")
        println(io, "\\caption{ASPA rectification results across fault models (\$n=30\$ runs per configuration). SA0: stuck-at-0, SA1: stuck-at-1, OR/XOR/NAND: gate substitution replacing the AND gate at the partial product.}")
        println(io, "\\label{tab:fault_comparison}")
        println(io, "\\small")
        println(io, "\\begin{tabular}{llrrrrrr}")
        println(io, "\\toprule")
        println(io, "Circuit & Fault Model & \$\\bar{t}_{total} \\pm\$ CI\$_{95\\%}\$ (s) & CV (\\%) & Error (\\%) & Terms & Mem (MB) & Success \\\\")
        println(io, "\\midrule")

        prev_circuit = ""
        for s in stats
            parts = split(s.circuit_name, "_")
            circuit_part = join(parts[1:2], "\\_")
            fault_part = join(parts[3:end], "\\_")

            if circuit_part != prev_circuit
                if prev_circuit != ""
                    println(io, "\\midrule")
                end
                prev_circuit = circuit_part
            end

            @printf(io, "%s & %s & %.3f \\(\\pm\\)%.3f & %.1f & %.2f & %.0f & %.0f & %d/%d \\\\\n",
                    circuit_part, fault_part,
                    s.mean_total, s.ci95_total, s.cv_total * 100,
                    s.mean_error_rate * 100, s.mean_terms,
                    s.max_mem_mb, s.n_successful, s.n_runs)
        end

        println(io, "\\bottomrule")
        println(io, "\\end{tabular}")
        println(io, "\\end{table*}")
    end
    println("  LaTeX fault comparison: $filepath")
end

# ============================================================

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
