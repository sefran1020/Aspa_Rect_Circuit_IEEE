"""
benchmark_common.jl
Código compartido entre todos los benchmarks individuales:
structs, estadísticas, exportación CSV/LaTeX, utilidades.
"""

using Printf
using Random
using Statistics
using Dates

# ============================================================
# STRUCTS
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
    mem_mb::Float64  # RSS en MB al finalizar la corrida
end

# ============================================================
# MONITOREO DE MEMORIA
# ============================================================

"""Obtiene el RSS (Resident Set Size) del proceso actual en MB."""
function get_rss_mb()::Float64
    try
        # Linux: leer /proc/self/status
        for line in eachline("/proc/self/status")
            if startswith(line, "VmRSS:")
                # "VmRSS:    123456 kB"
                parts = split(line)
                return parse(Float64, parts[2]) / 1024.0
            end
        end
    catch
    end
    return 0.0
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
    # Memoria
    mean_mem_mb::Float64
    max_mem_mb::Float64
end

# ============================================================
# PARSEO DE ARGUMENTOS
# ============================================================

function parse_bench_args()
    n_runs = 30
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

    return (n_runs=n_runs, samples_multiplier=samples_multiplier, output_dir=output_dir)
end

# ============================================================
# EJECUCIÓN REPETIDA CON GC
# ============================================================

function run_repeated_benchmark(name::String, category::String, n_bits::Int,
                                 search_space::String, bench_func, n_runs::Int)
    results = BenchmarkResult[]

    # Warmup (JIT)
    if n_runs > 1
        @printf("  Warmup %s... ", name)
        t_warmup = time()
        try
            bench_func()
        catch e
            @printf("warmup error: %s\n", e)
        end
        @printf("%.2fs (descartado)\n", time() - t_warmup)
        # Liberar memoria del warmup antes de medir
        GC.gc(true)
        @static if Sys.islinux()
            ccall(:malloc_trim, Cint, (Cint,), 0)
        end
    end

    # Corridas medidas
    for run in 1:n_runs
        @printf("  [%d/%d] %s... ", run, n_runs, name)
        try
            r = bench_func()
            # Liberar memoria y devolver al OS antes de medir
            GC.gc(true)
            @static if Sys.islinux()
                ccall(:malloc_trim, Cint, (Cint,), 0)
            end
            mem = get_rss_mb()
            push!(results, BenchmarkResult(name, category, n_bits, search_space,
                                            run, r.n_errors, r.error_rate,
                                            r.n_terms, r.t_verify, r.t_synthesis,
                                            r.t_total, r.success, mem))
            @printf("%.3fs (err=%.1f%%, terms=%d, mem=%.0fMB) %s\n",
                    r.t_total, r.error_rate*100, r.n_terms, mem,
                    r.success ? "OK" : "FAIL")
        catch e
            @printf("ERROR: %s\n", e)
            GC.gc(true)
            @static if Sys.islinux()
                ccall(:malloc_trim, Cint, (Cint,), 0)
            end
            push!(results, BenchmarkResult(name, category, n_bits, search_space,
                                            run, 0, 0.0, 0, 0.0, 0.0, 0.0, false, get_rss_mb()))
        end
    end

    return results
end

# ============================================================
# ESTADÍSTICAS
# ============================================================

function t_critical(df::Int)
    t_table = Dict(
        1 => 12.706, 2 => 4.303, 3 => 3.182, 4 => 2.776, 5 => 2.571,
        6 => 2.447, 7 => 2.365, 8 => 2.306, 9 => 2.262, 10 => 2.228,
        15 => 2.131, 20 => 2.086, 25 => 2.060, 29 => 2.045, 30 => 2.042,
        40 => 2.021, 50 => 2.009, 60 => 2.000, 100 => 1.984, 120 => 1.980
    )

    haskey(t_table, df) && return t_table[df]

    best_df = 120
    for k in keys(t_table)
        if abs(k - df) < abs(best_df - df)
            best_df = k
        end
    end
    return t_table[best_df]
end

function compute_statistics(results::Vector{BenchmarkResult})
    n = length(results)
    times_total = [r.t_total for r in results]
    times_verify = [r.t_verify for r in results]
    times_synth = [r.t_synthesis for r in results]
    error_rates = [r.error_rate for r in results]
    terms = [Float64(r.n_terms) for r in results]
    n_successful = sum(r.success for r in results)

    m_total = mean(times_total)
    s_total = n > 1 ? std(times_total) : 0.0
    cv_total = m_total > 0 ? s_total / m_total : 0.0

    ci95 = if n > 1
        t_val = t_critical(n - 1)
        t_val * s_total / sqrt(n)
    else
        0.0
    end

    mem_values = [r.mem_mb for r in results]

    return CircuitStatistics(
        results[1].circuit_name, results[1].category,
        results[1].n_bits, results[1].search_space,
        n, n_successful,
        m_total, s_total, ci95, median(times_total),
        minimum(times_total), maximum(times_total), cv_total,
        mean(times_verify), n > 1 ? std(times_verify) : 0.0,
        mean(times_synth), n > 1 ? std(times_synth) : 0.0,
        mean(error_rates), mean(terms),
        mean(mem_values), maximum(mem_values)
    )
end

# ============================================================
# EXPORTACIÓN CSV
# ============================================================

function write_csv_raw(results::Vector{BenchmarkResult}, filepath::String)
    open(filepath, "w") do io
        println(io, "circuit,category,n_bits,search_space,run,n_errors,error_rate,n_terms,t_verify,t_synthesis,t_total,success,mem_mb")
        for r in results
            @printf(io, "%s,%s,%d,%s,%d,%d,%f,%d,%f,%f,%f,%s,%.1f\n",
                    r.circuit_name, r.category, r.n_bits, r.search_space,
                    r.run_id, r.n_errors, r.error_rate, r.n_terms,
                    r.t_verify, r.t_synthesis, r.t_total,
                    r.success ? "true" : "false", r.mem_mb)
        end
    end
    println("  CSV raw: $filepath ($(length(results)) filas)")
end

function write_csv_stats(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do io
        println(io, "circuit,category,n_bits,search_space,n_runs,n_successful,mean_total,std_total,ci95_total,median_total,min_total,max_total,cv_total,mean_verify,std_verify,mean_synthesis,std_synthesis,mean_error_rate,mean_terms,mean_mem_mb,max_mem_mb")
        for s in stats
            @printf(io, "%s,%s,%d,%s,%d,%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.4f,%.6f,%.6f,%.6f,%.6f,%.6f,%.1f,%.1f,%.1f\n",
                    s.circuit_name, s.category, s.n_bits, s.search_space,
                    s.n_runs, s.n_successful,
                    s.mean_total, s.std_total, s.ci95_total, s.median_total,
                    s.min_total, s.max_total, s.cv_total,
                    s.mean_verify, s.std_verify,
                    s.mean_synthesis, s.std_synthesis,
                    s.mean_error_rate, s.mean_terms,
                    s.mean_mem_mb, s.max_mem_mb)
        end
    end
    println("  CSV stats: $filepath")
end

# ============================================================
# EXPORTACIÓN LATEX
# ============================================================

function write_latex_table(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do io
        println(io, "\\begin{table}[htbp]")
        println(io, "\\centering")
        println(io, "\\caption{ASPA Benchmark Results}")
        println(io, "\\begin{tabular}{llrrrrr}")
        println(io, "\\toprule")
        println(io, "Circuit & Category & Bits & Mean (s) & \\(\\pm\\) CI95 & CV (\\%) & Success \\\\")
        println(io, "\\midrule")
        for s in stats
            @printf(io, "%s & %s & %d & %.4f & \\(\\pm\\)%.4f & %.1f & %d/%d \\\\\n",
                    replace(s.circuit_name, "_" => "\\_"),
                    s.category, s.n_bits,
                    s.mean_total, s.ci95_total, s.cv_total * 100,
                    s.n_successful, s.n_runs)
        end
        println(io, "\\bottomrule")
        println(io, "\\end{tabular}")
        println(io, "\\end{table}")
    end
    println("  LaTeX table: $filepath")
end

function write_latex_detailed(stats::Vector{CircuitStatistics}, filepath::String)
    open(filepath, "w") do io
        println(io, "\\begin{table}[htbp]")
        println(io, "\\centering")
        println(io, "\\caption{ASPA Detailed Timing Breakdown}")
        println(io, "\\begin{tabular}{llrrrrrrr}")
        println(io, "\\toprule")
        println(io, "Circuit & Space & Verify (s) & Synth (s) & Total (s) & Err (\\%) & Terms & Mem (MB) \\\\")
        println(io, "\\midrule")
        for s in stats
            @printf(io, "%s & \$%s\$ & %.4f & %.4f & %.4f & %.2f & %.0f & %.0f \\\\\n",
                    replace(s.circuit_name, "_" => "\\_"),
                    s.search_space,
                    s.mean_verify, s.mean_synthesis, s.mean_total,
                    s.mean_error_rate * 100, s.mean_terms, s.max_mem_mb)
        end
        println(io, "\\bottomrule")
        println(io, "\\end{tabular}")
        println(io, "\\end{table}")
    end
    println("  LaTeX detailed: $filepath")
end

function write_latex_scalability(stats::Vector{CircuitStatistics}, filepath::String)
    mult_stats = filter(s -> s.category in ["mult", "scalability"], stats)
    isempty(mult_stats) && return

    open(filepath, "w") do io
        println(io, "\\begin{table}[htbp]")
        println(io, "\\centering")
        println(io, "\\caption{ASPA Scalability Analysis - Multipliers}")
        println(io, "\\begin{tabular}{lrrrrrr}")
        println(io, "\\toprule")
        println(io, "Circuit & Space & Mean (s) & Median (s) & Min (s) & Max (s) & CV (\\%) \\\\")
        println(io, "\\midrule")
        for s in mult_stats
            @printf(io, "%s & \$%s\$ & %.4f & %.4f & %.4f & %.4f & %.1f \\\\\n",
                    replace(s.circuit_name, "_" => "\\_"),
                    s.search_space,
                    s.mean_total, s.median_total, s.min_total, s.max_total,
                    s.cv_total * 100)
        end
        println(io, "\\bottomrule")
        println(io, "\\end{tabular}")
        println(io, "\\end{table}")
    end
    println("  LaTeX scalability: $filepath")
end

# ============================================================
# RESUMEN EN CONSOLA
# ============================================================

function print_summary(stats::Vector{CircuitStatistics})
    println("\n" * "="^70)
    println("RESUMEN DE RESULTADOS")
    println("="^70)
    @printf("%-20s %-10s %6s %10s %10s %6s %8s %8s\n",
            "Circuit", "Category", "Bits", "Mean(s)", "±CI95", "CV%", "Success", "MaxMem")
    println("-"^80)
    for s in stats
        @printf("%-20s %-10s %6d %10.4f %10.4f %5.1f%% %4d/%d %6.0fMB\n",
                s.circuit_name, s.category, s.n_bits,
                s.mean_total, s.ci95_total, s.cv_total*100,
                s.n_successful, s.n_runs, s.max_mem_mb)
    end
end

function print_timing_breakdown(stats::Vector{CircuitStatistics})
    println("\nDesglose de tiempos:")
    @printf("%-20s %10s %10s %10s %10s %10s\n",
            "Circuit", "Verify(s)", "Synth(s)", "Total(s)", "Err%", "AvgMem(MB)")
    println("-"^72)
    for s in stats
        @printf("%-20s %10.4f %10.4f %10.4f %9.2f%% %10.0f\n",
                s.circuit_name, s.mean_verify, s.mean_synthesis,
                s.mean_total, s.mean_error_rate*100, s.mean_mem_mb)
    end
end

# ============================================================
# EXPORTAR TODO Y GUARDAR
# ============================================================

function export_results(all_results::Vector{BenchmarkResult},
                        all_stats::Vector{CircuitStatistics},
                        output_dir::String, category_tag::String)
    isempty(all_results) && return

    mkpath(output_dir)
    timestamp = Dates.format(now(), "yyyymmdd_HHMMSS")

    println("\n" * "="^70)
    println("EXPORTANDO RESULTADOS ($category_tag)")
    println("="^70)

    write_csv_raw(all_results, joinpath(output_dir, "raw_$(category_tag)_$(timestamp).csv"))
    write_csv_stats(all_stats, joinpath(output_dir, "stats_$(category_tag)_$(timestamp).csv"))
    write_latex_table(all_stats, joinpath(output_dir, "table_$(category_tag)_$(timestamp).tex"))
    write_latex_detailed(all_stats, joinpath(output_dir, "table_detailed_$(category_tag)_$(timestamp).tex"))
    write_latex_scalability(all_stats, joinpath(output_dir, "table_scalability_$(category_tag)_$(timestamp).tex"))

    print_summary(all_stats)
    print_timing_breakdown(all_stats)

    println("\nResultados en: $output_dir")
end
