# demo_gf_multiplier.jl
# Integración de CircuitAlgebra + GF2kArithmetic
# Verificación y rectificación de multiplicador GF(2^4)

include("../src/CircuitAlgebra.jl")
include("../src/GF2kArithmetic.jl")

using .CircuitAlgebra
using .GF2kArithmetic

"""
Crea un multiplicador GF(2^4) con estructura de circuito.

GF(2^4) con polinomio irreducible p(x) = x⁴ + x + 1

La multiplicación en GF(2^4):
- Primero: multiplicación polinomial (produce hasta grado 6)
- Segundo: reducción módulo p(x)

Entradas: a[3:0], b[3:0] (8 bits)
Salidas: c[3:0] (4 bits = producto en GF(2^4))

Bug intencional: Error en la reducción del término x⁴
"""
function create_buggy_gf4_multiplier()
    inputs = [:a0, :a1, :a2, :a3, :b0, :b1, :b2, :b3]
    outputs = [:c0, :c1, :c2, :c3]
    gates = Gate[]

    # ========================================
    # Paso 1: Productos parciales p[i][j] = a[i] AND b[j]
    # ========================================
    for i in 0:3
        for j in 0:3
            push!(gates, Gate(
                Symbol("pp$(i)$(j)"),
                AND,
                [Symbol("a$i"), Symbol("b$j")],
                Symbol("pp$(i)$(j)")
            ))
        end
    end

    # ========================================
    # Paso 2: Suma de productos por grado (antes de reducción)
    # ========================================
    # d0 = pp00
    push!(gates, Gate(:d0_out, BUF, [:pp00], :d0))

    # d1 = pp01 XOR pp10
    push!(gates, Gate(:d1_xor, XOR, [:pp01, :pp10], :d1))

    # d2 = pp02 XOR pp11 XOR pp20
    push!(gates, Gate(:d2_1, XOR, [:pp02, :pp11], :d2_t1))
    push!(gates, Gate(:d2_2, XOR, [:d2_t1, :pp20], :d2))

    # d3 = pp03 XOR pp12 XOR pp21 XOR pp30
    push!(gates, Gate(:d3_1, XOR, [:pp03, :pp12], :d3_t1))
    push!(gates, Gate(:d3_2, XOR, [:pp21, :pp30], :d3_t2))
    push!(gates, Gate(:d3_3, XOR, [:d3_t1, :d3_t2], :d3))

    # d4 = pp13 XOR pp22 XOR pp31 (coeficiente de x⁴)
    push!(gates, Gate(:d4_1, XOR, [:pp13, :pp22], :d4_t1))
    push!(gates, Gate(:d4_2, XOR, [:d4_t1, :pp31], :d4))

    # d5 = pp23 XOR pp32 (coeficiente de x⁵)
    push!(gates, Gate(:d5_xor, XOR, [:pp23, :pp32], :d5))

    # d6 = pp33 (coeficiente de x⁶)
    push!(gates, Gate(:d6_out, BUF, [:pp33], :d6))

    # ========================================
    # Paso 3: Reducción módulo p(x) = x⁴ + x + 1
    # ========================================
    # x⁴ ≡ x + 1 (mod p(x))
    # x⁵ ≡ x² + x (mod p(x))
    # x⁶ ≡ x³ + x² (mod p(x))
    #
    # c0 = d0 XOR d4        (d4 contribuye 1 por x⁴ ≡ x + 1)
    # c1 = d1 XOR d4 XOR d5 (d4 contribuye x, d5 contribuye x)
    # c2 = d2 XOR d5 XOR d6 (d5 contribuye x², d6 contribuye x²)
    # c3 = d3 XOR d6        (d6 contribuye x³)

    # c0 = d0 XOR d4
    # BUG: Usamos AND en lugar de XOR para la reducción
    push!(gates, Gate(:c0_bug, AND, [:d0, :d4], :c0))  # BUG!

    # c1 = d1 XOR d4 XOR d5
    push!(gates, Gate(:c1_1, XOR, [:d1, :d4], :c1_t1))
    push!(gates, Gate(:c1_2, XOR, [:c1_t1, :d5], :c1))

    # c2 = d2 XOR d5 XOR d6
    push!(gates, Gate(:c2_1, XOR, [:d2, :d5], :c2_t1))
    push!(gates, Gate(:c2_2, XOR, [:c2_t1, :d6], :c2))

    # c3 = d3 XOR d6
    push!(gates, Gate(:c3_xor, XOR, [:d3, :d6], :c3))

    return Circuit("buggy_gf4_mult", inputs, outputs, gates)
end

"""
Especificación del multiplicador GF(2^4) usando GF2kArithmetic.
"""
function gf4_mult_spec(inputs::NTuple{8, Int})
    a0, a1, a2, a3, b0, b1, b2, b3 = inputs

    # Crear campo GF(2^4)
    gf16 = GF2k(4)

    # Convertir a elementos del campo
    a_val = a0 + 2*a1 + 4*a2 + 8*a3
    b_val = b0 + 2*b1 + 4*b2 + 8*b3

    a_elem = GF2kElement(a_val, gf16)
    b_elem = GF2kElement(b_val, gf16)

    # Multiplicación en GF(2^4)
    c_elem = a_elem * b_elem
    c_val = c_elem.value

    # Convertir resultado a bits
    c0 = c_val & 1
    c1 = (c_val >> 1) & 1
    c2 = (c_val >> 2) & 1
    c3 = (c_val >> 3) & 1

    return (c0, c1, c2, c3)
end

function bits_to_int(bits)
    sum(bits[i] << (i-1) for i in 1:length(bits))
end

function int_to_bits(n, nbits)
    [(n >> i) & 1 for i in 0:(nbits-1)]
end

function main()
    println("="^70)
    println("DEMO: Multiplicador GF(2^4) - Integración Completa")
    println("="^70)
    println()

    # Información del campo
    gf16 = GF2k(4)
    println("1. Campo GF(2^4)")
    println("   Polinomio irreducible: x⁴ + x + 1")
    println("   Elementos: 0-15 (16 elementos)")
    println("   Orden multiplicativo: $(gf16.order)")
    println()

    # Crear circuito
    println("2. Creando circuito multiplicador GF(2^4)...")
    buggy = create_buggy_gf4_multiplier()
    println("   Circuito: $(buggy.name)")
    println("   Entradas: 8 (a[3:0], b[3:0])")
    println("   Salidas: 4 (c[3:0])")
    println("   Compuertas: $(length(buggy.gates))")
    println()
    println("   Bug: c0 usa AND en lugar de XOR para reducción")
    println()

    # Análisis de errores
    println("3. Analizando errores contra especificación GF(2^4)...")
    println()

    errors = 0
    error_examples = []

    for a in 0:15
        for b in 0:15
            bits_a = int_to_bits(a, 4)
            bits_b = int_to_bits(b, 4)
            input_vec = vcat(bits_a, bits_b)
            punto = Tuple(input_vec)

            # Resultado del circuito
            circuit_out = simulate_circuit(buggy, input_vec)
            circuit_val = bits_to_int(circuit_out)

            # Resultado esperado (GF multiplication)
            correct = collect(gf4_mult_spec(punto))
            correct_val = bits_to_int(correct)

            if circuit_out != correct
                errors += 1
                if length(error_examples) < 8
                    push!(error_examples, (a, b, circuit_val, correct_val))
                end
            end
        end
    end

    println("   Total errores: $errors de 256 multiplicaciones")
    println()

    if !isempty(error_examples)
        println("   Ejemplos de errores (representación polinomial):")
        println("   a ⊗ b  | Circuito | Correcto")
        println("   " * "-"^35)
        for (a, b, circ, corr) in error_examples
            a_str = element_to_polynomial_string(GF2kElement(a, gf16))
            b_str = element_to_polynomial_string(GF2kElement(b, gf16))
            println("   $(lpad(a,2)) ⊗ $(lpad(b,2)) |    $(lpad(circ,2))    |    $(lpad(corr,2))")
        end
    end
    println()

    # Ejecutar ASPA
    println("4. Ejecutando ASPA para rectificar...")
    println()

    patches = ASPA(buggy, gf4_mult_spec, [:c0])

    # Mostrar patch
    println()
    println("5. Patch generado:")
    if haskey(patches, :c0)
        patch_str = poly_to_string(patches[:c0], buggy.primary_inputs)
        println("   c0 = $patch_str")
        println("   Términos: $(length(patches[:c0].terms))")
    end
    println()

    # Verificar rectificación
    println("6. Verificando rectificación...")
    is_correct = verify_rectification(buggy, patches, gf4_mult_spec)

    println()
    if is_correct
        println("="^70)
        println("ÉXITO: Multiplicador GF(2^4) rectificado")
        println("="^70)
    else
        println("="^70)
        println("FALLO: La rectificación no fue completa")
        println("="^70)
    end

    # Tabla de multiplicación GF(2^4)
    println()
    println("7. Tabla de multiplicación GF(2^4) (rectificada):")
    println()

    # Header
    print("    ⊗ |")
    for b in 0:15
        print(lpad(b, 4))
    end
    println()
    println("   ---+" * "-"^64)

    all_ok = true
    for a in 0:15
        print("   $(lpad(a,2)) |")
        for b in 0:15
            bits_a = int_to_bits(a, 4)
            bits_b = int_to_bits(b, 4)
            input_vec = vcat(bits_a, bits_b)
            punto = Tuple(input_vec)

            # Aplicar patch
            forced = Dict{Symbol, Int}()
            for (signal, patch) in patches
                forced[signal] = evaluate_poly_gf2(patch, punto)
            end

            out = simulate_circuit(buggy, input_vec; forced=forced)
            result = bits_to_int(out)

            # Verificar
            expected = (GF2kElement(a, gf16) * GF2kElement(b, gf16)).value
            if result != expected
                all_ok = false
                print("  $(lpad(result,2))✗")
            else
                print(lpad(result, 4))
            end
        end
        println()
    end

    println()
    if all_ok
        println("   ✓ Todas las 256 multiplicaciones correctas")
    end

    # Propiedades algebraicas
    println()
    println("8. Verificando propiedades algebraicas:")
    println()

    # Identidad: a ⊗ 1 = a
    identity_ok = true
    for a in 0:15
        bits_a = int_to_bits(a, 4)
        bits_1 = int_to_bits(1, 4)
        input_vec = vcat(bits_a, bits_1)
        punto = Tuple(input_vec)

        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        result = bits_to_int(out)

        if result != a
            identity_ok = false
            break
        end
    end
    println("   Identidad (a ⊗ 1 = a): $(identity_ok ? "✓" : "✗")")

    # Conmutatividad: a ⊗ b = b ⊗ a
    commut_ok = true
    for a in 0:15, b in 0:15
        # a ⊗ b
        input1 = vcat(int_to_bits(a, 4), int_to_bits(b, 4))
        punto1 = Tuple(input1)
        forced1 = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced1[signal] = evaluate_poly_gf2(patch, punto1)
        end
        out1 = simulate_circuit(buggy, input1; forced=forced1)
        r1 = bits_to_int(out1)

        # b ⊗ a
        input2 = vcat(int_to_bits(b, 4), int_to_bits(a, 4))
        punto2 = Tuple(input2)
        forced2 = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced2[signal] = evaluate_poly_gf2(patch, punto2)
        end
        out2 = simulate_circuit(buggy, input2; forced=forced2)
        r2 = bits_to_int(out2)

        if r1 != r2
            commut_ok = false
            break
        end
    end
    println("   Conmutatividad (a ⊗ b = b ⊗ a): $(commut_ok ? "✓" : "✗")")

    # Elemento neutro absorbente: a ⊗ 0 = 0
    zero_ok = true
    for a in 0:15
        bits_a = int_to_bits(a, 4)
        bits_0 = int_to_bits(0, 4)
        input_vec = vcat(bits_a, bits_0)
        punto = Tuple(input_vec)

        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        result = bits_to_int(out)

        if result != 0
            zero_ok = false
            break
        end
    end
    println("   Cero absorbente (a ⊗ 0 = 0): $(zero_ok ? "✓" : "✗")")

    # Resumen
    println()
    println("="^70)
    println("RESUMEN")
    println("="^70)
    println()
    println("   Multiplicador GF(2^4) con polinomio x⁴ + x + 1")
    println("   Bug en reducción: AND en lugar de XOR")
    println("   Errores originales: $errors/256")
    println("   Rectificación: $(is_correct ? "✓ EXITOSA" : "✗ FALLIDA")")
    println()
    println("   El framework integra:")
    println("   • CircuitAlgebra.jl - Síntesis de patches")
    println("   • GF2kArithmetic.jl - Especificación algebraica")
    println()

    return patches
end

patches = main()
