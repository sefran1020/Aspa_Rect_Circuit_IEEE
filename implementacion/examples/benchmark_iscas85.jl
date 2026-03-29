#!/usr/bin/env julia
"""
benchmark_iscas85.jl — Benchmark individual: ISCAS'85
Usa CircuitAlgebra.jl para simulación y ASPA.
Uso: julia benchmark_iscas85.jl [--runs N] [--quick]
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# Cargar CircuitAlgebra
include(joinpath(@__DIR__, "..", "src", "CircuitAlgebra.jl"))
using .CircuitAlgebra

# ============================================================
# CIRCUITOS ISCAS'85
# ============================================================

function benchmark_c17_single()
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

    t_synth_start = time()
    patches = ASPA(buggy_circuit, c17_spec, [:n22, :n23])
    t_synthesis = time() - t_synth_start

    total_terms = sum(length(p.terms) for (_, p) in patches; init=0)
    success = verify_rectification(buggy_circuit, patches, c17_spec)
    t_total = time() - t_total_start

    return (n_errors=errors, error_rate=errors/32, n_terms=total_terms,
            t_verify=t_verify, t_synthesis=t_synthesis,
            t_total=t_total, success=success)
end

function benchmark_c432_single()
    inputs = [Symbol("in$i") for i in 1:8]
    outputs = [:out1, :out2]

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
# MAIN
# ============================================================

function main()
    config = parse_bench_args()
    n_runs = config.n_runs

    println("="^70)
    println("BENCHMARK: ISCAS'85 - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^70)
    @printf("Configuración: %d corridas\n", n_runs)

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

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
        GC.gc(true)
    end

    export_results(all_results, all_stats, config.output_dir, "iscas85")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
