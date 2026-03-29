#!/usr/bin/env julia
"""
benchmark_gf.jl — Benchmark individual: Galois Field GF(2^k)
Usa CircuitAlgebra.jl y GF2kArithmetic.jl.
Uso: julia benchmark_gf.jl [--runs N] [--quick]
"""

include(joinpath(@__DIR__, "benchmark_common.jl"))

# Cargar dependencias
include(joinpath(@__DIR__, "..", "src", "CircuitAlgebra.jl"))
using .CircuitAlgebra

include(joinpath(@__DIR__, "..", "src", "GF2kArithmetic.jl"))
using .GF2kArithmetic

# ============================================================
# GF(2^4)
# ============================================================

function benchmark_gf4_single()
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

# ============================================================
# GF(2^8)
# ============================================================

function benchmark_gf8_single()
    k = 8
    inputs = vcat([Symbol("a$i") for i in 0:k-1], [Symbol("b$i") for i in 0:k-1])
    outputs = [Symbol("c$i") for i in 0:k-1]
    gates = Gate[]

    for i in 0:k-1, j in 0:k-1
        push!(gates, Gate(Symbol("pp$(i)_$(j)"), AND,
                          [Symbol("a$i"), Symbol("b$j")], Symbol("pp$(i)_$(j)")))
    end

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
            prev = terms[1]
            for t in 2:length(terms)-1
                temp = Symbol("d$(m)_t$t")
                push!(gates, Gate(Symbol("d$(m)_xor$t"), XOR, [prev, terms[t]], temp))
                prev = temp
            end
            push!(gates, Gate(Symbol("d$(m)_final"), XOR, [prev, terms[end]], Symbol("d$m")))
        end
    end

    gf256 = GF2k(k)
    modulus = gf256.modulus
    irr_coeffs = [(Int(modulus) >> i) & 1 for i in 0:k]

    reduction = Dict{Int, Vector{Int}}()
    for deg in k:2*(k-1)
        poly = zeros(Int, 2*k + 1)
        poly[deg+1] = 1
        while true
            highest = findlast(x -> x == 1, poly)
            highest === nothing && break
            highest <= k && break
            shift = highest - k - 1
            for idx in 0:k
                if irr_coeffs[idx+1] == 1
                    poly[idx + shift + 1] ⊻= 1
                end
            end
        end
        reduction[deg] = [i for i in 0:k-1 if poly[i+1] == 1]
    end

    bug_degree = 2*(k-1)

    for i in 0:k-1
        contrib = [Symbol("d$i")]
        for deg in k:2*(k-1)
            if i in reduction[deg]
                push!(contrib, Symbol("d$deg"))
            end
        end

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
# MAIN
# ============================================================

function main()
    config = parse_bench_args()
    n_runs = config.n_runs

    println("="^70)
    println("BENCHMARK: GALOIS FIELD GF(2^k) - $(Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))")
    println("="^70)
    @printf("Configuración: %d corridas\n", n_runs)

    all_results = BenchmarkResult[]
    all_stats = CircuitStatistics[]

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
        GC.gc(true)
    end

    export_results(all_results, all_stats, config.output_dir, "gf")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
