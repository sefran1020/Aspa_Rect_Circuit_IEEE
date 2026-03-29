# demo_mult_4x4.jl
# Demostración de ASPA con multiplicador 4x4 bits
# Circuito más grande: 8 entradas, 8 salidas

include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Crea un multiplicador array de 4x4 bits con bugs.

Arquitectura: Multiplicador array (shift-and-add)
Entradas: a[3:0], b[3:0] (8 bits total)
Salidas: p[7:0] (8 bits)

Rango: a,b ∈ [0,15], p ∈ [0,225]

Bug intencional: Error en la lógica de carry del bit 4
"""
function create_buggy_mult_4x4()
    # Entradas ordenadas: a0,a1,a2,a3, b0,b1,b2,b3
    inputs = [:a0, :a1, :a2, :a3, :b0, :b1, :b2, :b3]
    outputs = [:p0, :p1, :p2, :p3, :p4, :p5, :p6, :p7]
    gates = Gate[]

    # Productos parciales pp[i][j] = a[i] AND b[j]
    for i in 0:3
        for j in 0:3
            a_sym = Symbol("a$i")
            b_sym = Symbol("b$j")
            pp_sym = Symbol("pp$(i)$(j)")
            push!(gates, Gate(Symbol("gen_pp$(i)$(j)"), AND, [a_sym, b_sym], pp_sym))
        end
    end

    # p0 = pp00 (directo)
    push!(gates, Gate(:out_p0, BUF, [:pp00], :p0))

    # p1 = pp10 XOR pp01
    push!(gates, Gate(:sum_p1, XOR, [:pp10, :pp01], :p1))
    push!(gates, Gate(:carry_p1, AND, [:pp10, :pp01], :c1))

    # p2 = pp20 XOR pp11 XOR pp02 XOR c1
    push!(gates, Gate(:sum_p2_1, XOR, [:pp20, :pp11], :s2_1))
    push!(gates, Gate(:sum_p2_2, XOR, [:pp02, :c1], :s2_2))
    push!(gates, Gate(:sum_p2, XOR, [:s2_1, :s2_2], :p2))
    # Carry simplificado (aproximación para demo)
    push!(gates, Gate(:carry_p2_1, AND, [:pp20, :pp11], :c2_1))
    push!(gates, Gate(:carry_p2_2, AND, [:s2_1, :s2_2], :c2_2))
    push!(gates, Gate(:carry_p2, OR, [:c2_1, :c2_2], :c2))

    # p3 = pp30 XOR pp21 XOR pp12 XOR pp03 XOR c2
    push!(gates, Gate(:sum_p3_1, XOR, [:pp30, :pp21], :s3_1))
    push!(gates, Gate(:sum_p3_2, XOR, [:pp12, :pp03], :s3_2))
    push!(gates, Gate(:sum_p3_3, XOR, [:s3_1, :s3_2], :s3_3))
    push!(gates, Gate(:sum_p3, XOR, [:s3_3, :c2], :p3))
    push!(gates, Gate(:carry_p3_1, AND, [:pp30, :pp21], :c3_1))
    push!(gates, Gate(:carry_p3_2, AND, [:s3_1, :s3_2], :c3_2))
    push!(gates, Gate(:carry_p3_3, AND, [:s3_3, :c2], :c3_3))
    push!(gates, Gate(:carry_p3, OR, [:c3_1, :c3_2], :c3_temp))
    push!(gates, Gate(:carry_p3_f, OR, [:c3_temp, :c3_3], :c3))

    # p4 = pp31 XOR pp22 XOR pp13 XOR c3
    push!(gates, Gate(:sum_p4_1, XOR, [:pp31, :pp22], :s4_1))
    push!(gates, Gate(:sum_p4_2, XOR, [:pp13, :c3], :s4_2))
    # BUG: Usar OR en lugar de XOR
    push!(gates, Gate(:sum_p4_bug, OR, [:s4_1, :s4_2], :p4))  # BUG!
    push!(gates, Gate(:carry_p4_1, AND, [:pp31, :pp22], :c4_1))
    push!(gates, Gate(:carry_p4_2, AND, [:s4_1, :s4_2], :c4_2))
    push!(gates, Gate(:carry_p4, OR, [:c4_1, :c4_2], :c4))

    # p5 = pp32 XOR pp23 XOR c4
    push!(gates, Gate(:sum_p5_1, XOR, [:pp32, :pp23], :s5_1))
    push!(gates, Gate(:sum_p5, XOR, [:s5_1, :c4], :p5))
    push!(gates, Gate(:carry_p5_1, AND, [:pp32, :pp23], :c5_1))
    push!(gates, Gate(:carry_p5_2, AND, [:s5_1, :c4], :c5_2))
    push!(gates, Gate(:carry_p5, OR, [:c5_1, :c5_2], :c5))

    # p6 = pp33 XOR c5
    push!(gates, Gate(:sum_p6, XOR, [:pp33, :c5], :p6))
    push!(gates, Gate(:carry_p6, AND, [:pp33, :c5], :c6))

    # p7 = c6
    push!(gates, Gate(:out_p7, BUF, [:c6], :p7))

    return Circuit("buggy_mult_4x4", inputs, outputs, gates)
end

"""
Especificación del multiplicador 4x4.
"""
function mult_4x4_spec(inputs::NTuple{8, Int})
    a0, a1, a2, a3, b0, b1, b2, b3 = inputs
    a = a0 + 2*a1 + 4*a2 + 8*a3
    b = b0 + 2*b1 + 4*b2 + 8*b3
    p = a * b

    return ntuple(i -> (p >> (i-1)) & 1, 8)
end

function output_to_int(out)
    sum(out[i] * (1 << (i-1)) for i in 1:length(out))
end

function int_to_bits(n, nbits)
    [((n >> i) & 1) for i in 0:(nbits-1)]
end

function main()
    println("="^70)
    println("DEMO: Multiplicador 4x4 bits con Bug")
    println("="^70)
    println()

    # 1. Crear circuito
    println("1. Creando multiplicador 4x4 bits...")
    buggy = create_buggy_mult_4x4()

    println("   Circuito: $(buggy.name)")
    println("   Entradas: $(length(buggy.primary_inputs)) (a[3:0], b[3:0])")
    println("   Salidas: $(length(buggy.primary_outputs)) (p[7:0])")
    println("   Compuertas: $(length(buggy.gates))")
    println()
    println("   Bug: p4 usa OR en lugar de XOR")
    println()

    # 2. Análisis de errores
    println("2. Analizando errores (256 combinaciones)...")
    println()

    errors = 0
    error_examples = []

    for a in 0:15
        for b in 0:15
            bits_a = int_to_bits(a, 4)
            bits_b = int_to_bits(b, 4)
            input_vec = vcat(bits_a, bits_b)
            punto = Tuple(input_vec)

            buggy_out = simulate_circuit(buggy, input_vec)
            correct = collect(mult_4x4_spec(punto))

            if buggy_out != correct
                errors += 1
                buggy_val = output_to_int(buggy_out)
                correct_val = output_to_int(correct)
                if length(error_examples) < 10
                    push!(error_examples, (a, b, buggy_val, correct_val))
                end
            end
        end
    end

    println("   Total errores: $errors de 256 combinaciones")
    println()

    if !isempty(error_examples)
        println("   Ejemplos de errores:")
        println("   a × b  | Buggy | Correcto")
        println("   " * "-"^30)
        for (a, b, buggy_val, correct_val) in error_examples
            println("   $(lpad(a,2)) × $(lpad(b,2)) |  $(lpad(buggy_val,3))  |   $(lpad(correct_val,3))")
        end
        if errors > 10
            println("   ... y $(errors - 10) más")
        end
    end
    println()

    # 3. Ejecutar ASPA
    println("3. Ejecutando ASPA para rectificar :p4...")
    println()

    patches = ASPA(buggy, mult_4x4_spec, [:p4])

    # 4. Mostrar patch
    println()
    println("4. Patch generado:")
    if haskey(patches, :p4)
        patch_str = poly_to_string(patches[:p4], buggy.primary_inputs)
        println("   p4 = $patch_str")
        println("   Términos: $(length(patches[:p4].terms))")
    end
    println()

    # 5. Verificar
    println("5. Verificando rectificación...")
    is_correct = verify_rectification(buggy, patches, mult_4x4_spec)

    println()
    if is_correct
        println("="^70)
        println("ÉXITO: Multiplicador 4x4 rectificado correctamente")
        println("="^70)
    else
        println("="^70)
        println("FALLO: La rectificación no fue completa")
        println("="^70)
    end

    # 6. Verificación de casos específicos
    println()
    println("6. Verificación de casos extremos:")
    println()

    test_cases = [(0,0), (1,1), (15,1), (1,15), (15,15), (7,8), (8,7), (10,10)]
    println("   a × b = p (rectificado)")
    println("   " * "-"^25)

    for (a, b) in test_cases
        bits_a = int_to_bits(a, 4)
        bits_b = int_to_bits(b, 4)
        input_vec = vcat(bits_a, bits_b)
        punto = Tuple(input_vec)

        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        p = output_to_int(out)
        expected = a * b
        status = p == expected ? "✓" : "✗"

        println("   $(lpad(a,2)) × $(lpad(b,2)) = $(lpad(p,3)) $status")
    end

    # 7. Estadísticas del patch
    println()
    println("7. Estadísticas:")
    println()
    println("   ┌────────────────────────────────────────┐")
    println("   │ Métrica              │ Valor           │")
    println("   ├────────────────────────────────────────┤")
    println("   │ Entradas             │ 8 bits          │")
    println("   │ Salidas              │ 8 bits          │")
    println("   │ Compuertas           │ $(length(buggy.gates))             │")
    println("   │ Errores antes        │ $errors/256         │")
    println("   │ Errores después      │ $(is_correct ? 0 : "??")/256         │")
    if haskey(patches, :p4)
        println("   │ Términos en patch    │ $(length(patches[:p4].terms))              │")
    end
    println("   └────────────────────────────────────────┘")

    return patches
end

patches = main()
