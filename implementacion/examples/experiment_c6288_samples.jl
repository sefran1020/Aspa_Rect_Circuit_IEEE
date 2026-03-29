#!/usr/bin/env julia
"""
experiment_c6288_samples.jl — Experiment: c6288 success rate vs sample size
Tests whether increasing sample size (50k, 100k, 200k) improves the 83.3% success rate.
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# Reuse arithmetic and synthesis functions from benchmark_iscas89.jl
include(joinpath(@__DIR__, "benchmark_iscas89.jl"))

const N_RUNS = 30
const SAMPLE_SIZES = [50_000, 100_000, 200_000]

function main()
    println("="^70)
    println("EXPERIMENT: c6288 SUCCESS RATE vs SAMPLE SIZE")
    println("="^70)
    println("Runs per sample size: $N_RUNS")
    println("Sample sizes: $SAMPLE_SIZES")
    println()

    output_dir = joinpath(@__DIR__, "..", "results_estadisticos")
    mkpath(output_dir)
    timestamp = Dates.format(now(), "yyyymmdd_HHMMSS")
    csv_path = joinpath(output_dir, "experiment_c6288_samples_$timestamp.csv")

    open(csv_path, "w") do io
        println(io, "n_samples,run,success,n_errors,error_rate,n_terms,t_verify,t_synthesis,t_total")

        for ns in SAMPLE_SIZES
            println("\n--- c6288 with n_samples=$ns ---")

            # Warmup
            print("  Warmup... ")
            benchmark_c6288_single(n_samples=ns)
            println("done (discarded)")
            GC.gc(true)

            n_success = 0
            for run in 1:N_RUNS
                @printf("  [%d/%d] n_samples=%d... ", run, N_RUNS, ns)
                GC.gc(true)
                r = benchmark_c6288_single(n_samples=ns)
                if r.success; n_success += 1; end
                @printf("%.3fs success=%s errors=%d terms=%d\n",
                        r.t_total, r.success, r.n_errors, r.n_terms)
                println(io, "$ns,$run,$(r.success),$(r.n_errors),$(r.error_rate),$(r.n_terms),$(r.t_verify),$(r.t_synthesis),$(r.t_total)")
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
    @printf("%-12s  %-10s  %-10s\n", "Samples", "Success", "Rate")
    println("-"^36)

    # Re-read CSV for summary
    lines = readlines(csv_path)[2:end]
    for ns in SAMPLE_SIZES
        matching = filter(l -> startswith(l, "$ns,"), lines)
        n_success = count(l -> occursin(",true,", l), matching)
        rate = round(100.0 * n_success / length(matching), digits=1)
        @printf("%-12d  %d/%d       %.1f%%\n", ns, n_success, length(matching), rate)
    end

    println("\nResults saved to: $csv_path")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
