#!/usr/bin/env julia
"""
experiment_random_position.jl — Experiment: error position sensitivity
Tests ASPA on a 32x32 multiplier with errors at 5 non-central positions.
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# Reuse arithmetic and synthesis functions from benchmark_mult.jl
include(joinpath(@__DIR__, "benchmark_mult.jl"))

const N_RUNS = 30
const MULT_SIZE = 32

# 5 non-central positions covering different regions of the multiplier
const BUG_POSITIONS = [
    (3, 5),    # lower-left corner region
    (7, 24),   # lower-right region
    (28, 2),   # upper-left region
    (20, 25),  # upper-right region
    (10, 15),  # off-center but not central
]

function main()
    println("="^70)
    println("EXPERIMENT: ERROR POSITION SENSITIVITY ($(MULT_SIZE)x$(MULT_SIZE))")
    println("="^70)
    println("Runs per position: $N_RUNS")
    println("Positions: $BUG_POSITIONS")
    println("Central position (reference): ($(MULT_SIZE÷2), $(MULT_SIZE÷2))")
    println()

    n = MULT_SIZE
    n_samples = get_n_samples_mult(2*n, 1.0)

    output_dir = joinpath(@__DIR__, "..", "results_estadisticos")
    mkpath(output_dir)
    timestamp = Dates.format(now(), "yyyymmdd_HHMMSS")
    csv_path = joinpath(output_dir, "experiment_random_position_$timestamp.csv")

    open(csv_path, "w") do io
        println(io, "bug_i,bug_j,bug_column,run,success,n_errors,error_rate,n_terms,t_verify,t_synthesis,t_total")

        for (bug_i, bug_j) in BUG_POSITIONS
            println("\n--- Bug at position ($bug_i, $bug_j), column $(bug_i+bug_j) ---")

            buggy_func(a, b) = mult_buggy(a, b, bug_i, bug_j)

            # Warmup
            print("  Warmup... ")
            benchmark_single_run(n, mult_correct, buggy_func; n_samples=n_samples)
            println("done (discarded)")
            GC.gc(true)

            n_success = 0
            for run in 1:N_RUNS
                @printf("  [%d/%d] pos=(%d,%d)... ", run, N_RUNS, bug_i, bug_j)
                GC.gc(true)
                r = benchmark_single_run(n, mult_correct, buggy_func; n_samples=n_samples)
                if r.success; n_success += 1; end
                @printf("%.3fs success=%s err=%.1f%% terms=%d\n",
                        r.t_total, r.success, r.error_rate*100, r.n_terms)
                println(io, "$bug_i,$bug_j,$(bug_i+bug_j),$run,$(r.success),$(r.n_errors),$(r.error_rate),$(r.n_terms),$(r.t_verify),$(r.t_synthesis),$(r.t_total)")
                flush(io)
            end

            rate = round(100.0 * n_success / N_RUNS, digits=1)
            println("  → Success rate: $n_success/$N_RUNS ($rate%)")
            GC.gc(true)
        end
    end

    # Summary table
    println("\n" * "="^70)
    println("SUMMARY")
    println("="^70)
    @printf("%-12s  %-8s  %-10s  %-10s\n", "Position", "Column", "Success", "Rate")
    println("-"^44)

    lines = readlines(csv_path)[2:end]
    for (bug_i, bug_j) in BUG_POSITIONS
        matching = filter(l -> startswith(l, "$bug_i,$bug_j,"), lines)
        n_success = count(l -> occursin(",true,", l), matching)
        rate = round(100.0 * n_success / length(matching), digits=1)
        @printf("(%2d,%2d)       %-8d  %d/%d       %.1f%%\n",
                bug_i, bug_j, bug_i+bug_j, n_success, length(matching), rate)
    end

    println("\nResults saved to: $csv_path")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
