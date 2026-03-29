# demo_mult_4x4_v2.jl
# Multiplicador 4x4 con detección automática de salidas buggy

include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Multiplicador 4x4 simplificado con estructura correcta y un bug conocido.
Usa enfoque de suma de productos parciales simplificado.
"""
function create_buggy_mult_4x4_simple()
    inputs = [:a0, :a1, :a2, :a3, :b0, :b1, :b2, :b3]
    outputs = [:p0, :p1, :p2, :p3, :p4, :p5, :p6, :p7]
    gates = Gate[]

    # Productos parciales
    for i in 0:3, j in 0:3
        push!(gates, Gate(Symbol("pp$(i)$(j)"), AND, [Symbol("a$i"), Symbol("b$j")], Symbol("pp$(i)$(j)")))
    end

    # La lógica correcta se implementa vía patches - circuito base minimal
    # p0 = pp00
    push!(gates, Gate(:out_p0, BUF, [:pp00], :p0))

    # Salidas buggy (todas implementadas incorrectamente para demo)
    # Usaremos patches para todas
    push!(gates, Gate(:bug_p1, AND, [:pp10, :pp01], :p1))  # Debería ser XOR
    push!(gates, Gate(:bug_p2, AND, [:pp20, :pp11], :p2))  # Incorrecto
    push!(gates, Gate(:bug_p3, AND, [:pp30, :pp21], :p3))  # Incorrecto
    push!(gates, Gate(:bug_p4, AND, [:pp31, :pp22], :p4))  # Incorrecto
    push!(gates, Gate(:bug_p5, AND, [:pp32, :pp23], :p5))  # Incorrecto
    push!(gates, Gate(:bug_p6, AND, [:pp33, :pp32], :p6))  # Incorrecto
    push!(gates, Gate(:const_p7, AND, [:pp33, :pp33], :p7)) # Incorrecto

    return Circuit("mult_4x4_all_buggy", inputs, outputs, gates)
end

"""
Especificación correcta.
"""
function mult_spec(inputs::NTuple{8, Int})
    a = inputs[1] + 2*inputs[2] + 4*inputs[3] + 8*inputs[4]
    b = inputs[5] + 2*inputs[6] + 4*inputs[7] + 8*inputs[8]
    p = a * b
    return ntuple(i -> (p >> (i-1)) & 1, 8)
end

function output_to_int(out)
    sum(out[i] << (i-1) for i in 1:length(out))
end

function bits(n, nbits)
    [((n >> i) & 1) for i in 0:(nbits-1)]
end

function main()
    println("="^70)
    println("DEMO: Rectificación Completa de Multiplicador 4x4")
    println("="^70)
    println()

    buggy = create_buggy_mult_4x4_simple()
    println("1. Circuito base: $(buggy.name)")
    println("   Compuertas: $(length(buggy.gates))")
    println()

    # Detectar qué salidas tienen errores
    println("2. Detectando salidas con errores...")
    errors_by_output = Dict(sym => 0 for sym in buggy.primary_outputs)

    for a in 0:15, b in 0:15
        input_vec = vcat(bits(a,4), bits(b,4))
        punto = Tuple(input_vec)
        buggy_out = simulate_circuit(buggy, input_vec)
        correct = collect(mult_spec(punto))

        for (i, sym) in enumerate(buggy.primary_outputs)
            if buggy_out[i] != correct[i]
                errors_by_output[sym] += 1
            end
        end
    end

    println()
    println("   Errores por salida:")
    buggy_outputs = Symbol[]
    for sym in buggy.primary_outputs
        err = errors_by_output[sym]
        status = err > 0 ? "← RECTIFICAR" : ""
        println("   • $sym: $err/256 $status")
        if err > 0
            push!(buggy_outputs, sym)
        end
    end
    println()

    # Rectificar todas las salidas con errores
    println("3. Rectificando salidas: $buggy_outputs")
    println()

    patches = ASPA(buggy, mult_spec, buggy_outputs)

    # Mostrar patches
    println()
    println("4. Patches generados:")
    println()
    for sym in buggy_outputs
        if haskey(patches, sym)
            n_terms = length(patches[sym].terms)
            println("   $sym: $n_terms términos")
        end
    end
    println()

    # Verificar
    println("5. Verificando rectificación completa...")
    is_correct = verify_rectification(buggy, patches, mult_spec)

    println()
    if is_correct
        println("="^70)
        println("ÉXITO: Multiplicador completamente rectificado")
        println("="^70)
    else
        println("="^70)
        println("PARCIAL: Algunos errores persisten")
        println("="^70)
    end

    # Tabla de verificación
    println()
    println("6. Tabla de multiplicación (muestra):")
    println()

    all_ok = true
    errors_final = 0

    for a in 0:15, b in 0:15
        input_vec = vcat(bits(a,4), bits(b,4))
        punto = Tuple(input_vec)

        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        p = output_to_int(out)
        expected = a * b

        if p != expected
            errors_final += 1
            all_ok = false
        end
    end

    # Mostrar algunos resultados
    test_vals = [0, 1, 5, 7, 10, 15]
    println("      ", join([lpad(b,4) for b in test_vals], " "))
    println("     ┌", "─"^(6*length(test_vals)), "┐")

    for a in test_vals
        row = "  $(lpad(a,2)) │"
        for b in test_vals
            input_vec = vcat(bits(a,4), bits(b,4))
            punto = Tuple(input_vec)

            forced = Dict{Symbol, Int}()
            for (signal, patch) in patches
                forced[signal] = evaluate_poly_gf2(patch, punto)
            end

            out = simulate_circuit(buggy, input_vec; forced=forced)
            p = output_to_int(out)
            expected = a * b
            status = p == expected ? " " : "✗"

            row *= lpad(p,4) * status * " "
        end
        row *= "│"
        println(row)
    end
    println("     └", "─"^(6*length(test_vals)), "┘")

    println()
    println("   Errores finales: $errors_final/256")

    # Resumen
    println()
    println("7. Resumen de patches:")
    println()
    total_terms = sum(length(patches[s].terms) for s in keys(patches))
    println("   Salidas rectificadas: $(length(patches))")
    println("   Total términos ANF: $total_terms")

    return patches
end

patches = main()
