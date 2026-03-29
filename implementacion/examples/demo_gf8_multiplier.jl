# demo_gf8_multiplier.jl
# Multiplicador GF(2^8) para verificación de AES
# Campo: GF(2^8) con p(x) = x^8 + x^4 + x^3 + x + 1 (AES)

include("../src/CircuitAlgebra.jl")
include("../src/GF2kArithmetic.jl")

using .CircuitAlgebra
using .GF2kArithmetic

"""
Especificación del multiplicador GF(2^8) usando GF2kArithmetic.
Entradas: 16 bits (a[7:0], b[7:0])
Salidas: 8 bits (c[7:0])
"""
function gf8_mult_spec(inputs::NTuple{16, Int})
    # Primeros 8 bits: a, siguientes 8: b
    a_val = sum(inputs[i] << (i-1) for i in 1:8)
    b_val = sum(inputs[i] << (i-9) for i in 9:16)

    gf256 = GF2k(8)
    a_elem = GF2kElement(a_val, gf256)
    b_elem = GF2kElement(b_val, gf256)
    c_elem = a_elem * b_elem

    return ntuple(i -> Int((c_elem.value >> (i-1)) & 1), 8)
end

"""
Crea un multiplicador GF(2^8) simplificado con bug.
Para 16 entradas, el circuito completo sería muy grande.
Usamos una representación donde las salidas son "buggy" y
ASPA las corrige con patches.
"""
function create_buggy_gf8_multiplier()
    # Entradas: a0-a7, b0-b7
    inputs = [Symbol("a$i") for i in 0:7]
    append!(inputs, [Symbol("b$i") for i in 0:7])

    outputs = [Symbol("c$i") for i in 0:7]
    gates = Gate[]

    # Productos parciales (64 en total)
    for i in 0:7
        for j in 0:7
            push!(gates, Gate(
                Symbol("pp$(i)_$(j)"),
                AND,
                [Symbol("a$i"), Symbol("b$j")],
                Symbol("pp$(i)_$(j)")
            ))
        end
    end

    # Salidas buggy (implementación incorrecta simplificada)
    # c0 = pp0_0 (solo producto parcial, falta reducción)
    push!(gates, Gate(:c0_bug, BUF, [:pp0_0], :c0))

    # c1-c7: implementación incorrecta (solo XOR de algunos términos)
    push!(gates, Gate(:c1_bug, XOR, [:pp0_1, :pp1_0], :c1))
    push!(gates, Gate(:c2_bug, XOR, [:pp0_2, :pp2_0], :c2))
    push!(gates, Gate(:c3_bug, XOR, [:pp0_3, :pp3_0], :c3))
    push!(gates, Gate(:c4_bug, XOR, [:pp0_4, :pp4_0], :c4))
    push!(gates, Gate(:c5_bug, XOR, [:pp0_5, :pp5_0], :c5))
    push!(gates, Gate(:c6_bug, XOR, [:pp0_6, :pp6_0], :c6))
    push!(gates, Gate(:c7_bug, XOR, [:pp0_7, :pp7_0], :c7))

    return Circuit("buggy_gf8_mult", inputs, outputs, gates)
end

function bits_to_int(bits)
    sum(bits[i] << (i-1) for i in 1:length(bits))
end

function int_to_bits(n, nbits)
    [(n >> i) & 1 for i in 0:(nbits-1)]
end

function main()
    println("="^70)
    println("DEMO: Multiplicador GF(2^8) - Campo AES")
    println("="^70)
    println()

    # Información del campo
    gf256 = GF2k(8)
    println("1. Campo GF(2^8)")
    println("   Polinomio irreducible: x⁸ + x⁴ + x³ + x + 1")
    println("   Elementos: 0-255 (256 elementos)")
    println("   Usado en: AES (SubBytes, MixColumns)")
    println()

    # Crear circuito
    println("2. Creando circuito multiplicador GF(2^8)...")
    buggy = create_buggy_gf8_multiplier()
    println("   Circuito: $(buggy.name)")
    println("   Entradas: $(length(buggy.primary_inputs)) (a[7:0], b[7:0])")
    println("   Salidas: $(length(buggy.primary_outputs)) (c[7:0])")
    println("   Compuertas: $(length(buggy.gates))")
    println()

    # Análisis de errores (muestreo - 256² = 65536 es grande)
    println("3. Analizando errores (muestreo de 1000 casos)...")
    println()

    errors = 0
    samples = 1000
    error_examples = []

    for _ in 1:samples
        a = rand(0:255)
        b = rand(0:255)

        bits_a = int_to_bits(a, 8)
        bits_b = int_to_bits(b, 8)
        input_vec = vcat(bits_a, bits_b)
        punto = Tuple(input_vec)

        circuit_out = simulate_circuit(buggy, input_vec)
        circuit_val = bits_to_int(circuit_out)

        correct = collect(gf8_mult_spec(punto))
        correct_val = bits_to_int(correct)

        if circuit_out != correct
            errors += 1
            if length(error_examples) < 5
                push!(error_examples, (a, b, circuit_val, correct_val))
            end
        end
    end

    error_rate = round(100 * errors / samples, digits=1)
    println("   Errores en muestra: $errors/$samples ($error_rate%)")
    println()

    if !isempty(error_examples)
        println("   Ejemplos de errores:")
        println("   a ⊗ b (hex) | Circuito | Correcto")
        println("   " * "-"^40)
        for (a, b, circ, corr) in error_examples
            println("   0x$(string(a, base=16, pad=2)) ⊗ 0x$(string(b, base=16, pad=2))  |   0x$(string(circ, base=16, pad=2))   |   0x$(string(corr, base=16, pad=2))")
        end
    end
    println()

    # Detectar salidas con errores
    println("4. Detectando salidas con errores...")

    errors_by_output = Dict(sym => 0 for sym in buggy.primary_outputs)
    test_samples = 500

    for _ in 1:test_samples
        a, b = rand(0:255), rand(0:255)
        bits_a = int_to_bits(a, 8)
        bits_b = int_to_bits(b, 8)
        input_vec = vcat(bits_a, bits_b)
        punto = Tuple(input_vec)

        circuit_out = simulate_circuit(buggy, input_vec)
        correct = collect(gf8_mult_spec(punto))

        for (i, sym) in enumerate(buggy.primary_outputs)
            if circuit_out[i] != correct[i]
                errors_by_output[sym] += 1
            end
        end
    end

    println()
    buggy_outputs = Symbol[]
    for sym in buggy.primary_outputs
        err = errors_by_output[sym]
        pct = round(100 * err / test_samples, digits=1)
        status = err > 0 ? "← RECTIFICAR" : ""
        println("   $sym: $err/$test_samples ($pct%) $status")
        if err > 0
            push!(buggy_outputs, sym)
        end
    end
    println()

    # Ejecutar ASPA para todas las salidas buggy
    println("5. Ejecutando ASPA para $(length(buggy_outputs)) salidas...")
    println("   (Esto puede tomar un momento debido al tamaño del espacio)")
    println()

    # Debido al tamaño (2^16 puntos), usamos muestreo para el care-set
    # Aquí usamos el ASPA estándar que enumera todo
    patches = ASPA(buggy, gf8_mult_spec, buggy_outputs)

    # Mostrar estadísticas de patches
    println()
    println("6. Patches generados:")
    println()
    total_terms = 0
    for sym in buggy_outputs
        if haskey(patches, sym)
            n_terms = length(patches[sym].terms)
            total_terms += n_terms
            println("   $sym: $n_terms términos")
        end
    end
    println()
    println("   Total términos ANF: $total_terms")
    println()

    # Verificar con muestreo
    println("7. Verificando rectificación (muestreo de 1000 casos)...")

    verify_errors = 0
    verify_samples = 1000

    for _ in 1:verify_samples
        a, b = rand(0:255), rand(0:255)
        bits_a = int_to_bits(a, 8)
        bits_b = int_to_bits(b, 8)
        input_vec = vcat(bits_a, bits_b)
        punto = Tuple(input_vec)

        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        expected = collect(gf8_mult_spec(punto))

        if out != expected
            verify_errors += 1
        end
    end

    println()
    if verify_errors == 0
        println("="^70)
        println("ÉXITO: Multiplicador GF(2^8) rectificado")
        println("       $verify_samples muestras verificadas sin errores")
        println("="^70)
    else
        println("="^70)
        println("PARCIAL: $verify_errors errores en $verify_samples muestras")
        println("="^70)
    end

    # Casos de prueba específicos de AES
    println()
    println("8. Casos de prueba AES (valores del estándar):")
    println()

    aes_tests = [
        (0x57, 0x83),  # Ejemplo del estándar FIPS-197
        (0x02, 0x87),  # MixColumns: multiplicar por 2
        (0x03, 0x6e),  # MixColumns: multiplicar por 3
        (0x01, 0xff),  # Identidad
        (0x00, 0xab),  # Cero
    ]

    println("   a ⊗ b    | Resultado | Esperado | Match")
    println("   " * "-"^45)

    for (a, b) in aes_tests
        bits_a = int_to_bits(a, 8)
        bits_b = int_to_bits(b, 8)
        input_vec = vcat(bits_a, bits_b)
        punto = Tuple(input_vec)

        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        result = bits_to_int(out)

        expected = (GF2kElement(a, gf256) * GF2kElement(b, gf256)).value
        match = result == expected ? "✓" : "✗"

        println("   0x$(string(a, base=16, pad=2)) ⊗ 0x$(string(b, base=16, pad=2)) |   0x$(string(result, base=16, pad=2))   |   0x$(string(expected, base=16, pad=2))   |  $match")
    end

    # Resumen
    println()
    println("="^70)
    println("RESUMEN - Multiplicador GF(2^8)")
    println("="^70)
    println()
    println("   Campo: GF(2^8) con polinomio AES")
    println("   Entradas: 16 bits")
    println("   Salidas: 8 bits (todas rectificadas)")
    println("   Total términos ANF: $total_terms")
    println()
    println("   Aplicaciones:")
    println("   • AES SubBytes (parte de S-Box)")
    println("   • AES MixColumns (multiplicación por 2, 3)")
    println("   • Códigos Reed-Solomon")
    println()

    return patches
end

patches = main()
