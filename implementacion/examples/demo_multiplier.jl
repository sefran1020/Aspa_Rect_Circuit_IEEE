# demo_multiplier.jl
# Demostración del algoritmo ASPA para rectificación de un multiplicador

include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Crea un multiplicador de 2x2 bits con un bug intencional.
Entradas: a0, a1 (2 bits), b0, b1 (2 bits)
Salidas: p0, p1, p2, p3 (4 bits = producto)

Arquitectura:
    a1 a0
  x b1 b0
  --------
    a1b0 a0b0        (productos parciales fila 0)
  a1b1 a0b1          (productos parciales fila 1, desplazados)
  ----------------
  p3   p2   p1   p0

Bug: En la compuerta que genera parte de p2, usamos OR en lugar de AND.
"""
function create_buggy_multiplier()
    inputs = [:a0, :a1, :b0, :b1]
    outputs = [:p0, :p1, :p2, :p3]
    gates = Gate[]

    # Productos parciales (todos correctos)
    push!(gates, Gate(:pp00, AND, [:a0, :b0], :a0b0))  # p0 directo
    push!(gates, Gate(:pp10, AND, [:a1, :b0], :a1b0))
    push!(gates, Gate(:pp01, AND, [:a0, :b1], :a0b1))
    push!(gates, Gate(:pp11, AND, [:a1, :b1], :a1b1))

    # p0 = a0·b0 (directo)
    push!(gates, Gate(:out_p0, BUF, [:a0b0], :p0))

    # p1 = a1b0 XOR a0b1
    push!(gates, Gate(:xor_p1, XOR, [:a1b0, :a0b1], :p1))

    # carry de p1: c1 = a1b0 AND a0b1
    push!(gates, Gate(:carry1, AND, [:a1b0, :a0b1], :c1))

    # p2 = a1b1 XOR c1
    # BUG: Usamos OR en lugar de XOR aquí
    push!(gates, Gate(:xor_p2_bug, OR, [:a1b1, :c1], :p2))  # BUG!

    # p3 = a1b1 AND c1 (carry de p2)
    push!(gates, Gate(:carry2, AND, [:a1b1, :c1], :p3))

    return Circuit("buggy_multiplier_2x2", inputs, outputs, gates)
end

"""
Crea un multiplicador de 2x2 bits correcto.
"""
function create_correct_multiplier()
    inputs = [:a0, :a1, :b0, :b1]
    outputs = [:p0, :p1, :p2, :p3]
    gates = Gate[]

    # Productos parciales
    push!(gates, Gate(:pp00, AND, [:a0, :b0], :a0b0))
    push!(gates, Gate(:pp10, AND, [:a1, :b0], :a1b0))
    push!(gates, Gate(:pp01, AND, [:a0, :b1], :a0b1))
    push!(gates, Gate(:pp11, AND, [:a1, :b1], :a1b1))

    # p0
    push!(gates, Gate(:out_p0, BUF, [:a0b0], :p0))

    # p1
    push!(gates, Gate(:xor_p1, XOR, [:a1b0, :a0b1], :p1))

    # carry de p1
    push!(gates, Gate(:carry1, AND, [:a1b0, :a0b1], :c1))

    # p2 = a1b1 XOR c1 (CORRECTO)
    push!(gates, Gate(:xor_p2, XOR, [:a1b1, :c1], :p2))

    # p3
    push!(gates, Gate(:carry2, AND, [:a1b1, :c1], :p3))

    return Circuit("correct_multiplier_2x2", inputs, outputs, gates)
end

"""
Especificación del multiplicador de 2x2 bits.
"""
function multiplier_spec(inputs::NTuple{4, Int})
    a0, a1, b0, b1 = inputs
    a = a1 * 2 + a0  # 0-3
    b = b1 * 2 + b0  # 0-3
    p = a * b        # 0-9

    p0 = p & 1
    p1 = (p >> 1) & 1
    p2 = (p >> 2) & 1
    p3 = (p >> 3) & 1

    return (p0, p1, p2, p3)
end

"""
Función principal de demostración.
"""
function main()
    println("="^60)
    println("DEMO: Rectificación de Multiplicador Buggy (2x2 bits)")
    println("="^60)
    println()

    # 1. Crear circuitos
    println("1. Creando circuitos...")
    buggy = create_buggy_multiplier()
    correct = create_correct_multiplier()

    println("   Circuito buggy: $(buggy.name)")
    println("   Compuertas: $(length(buggy.gates))")
    println("   Bug: p2 usa OR en lugar de XOR")
    println()

    # 2. Mostrar tabla de verdad comparativa
    println("2. Comparando comportamiento...")
    println()
    println("   a(a1,a0) × b(b1,b0) | Buggy    | Correcto | Match")
    println("   " * "-"^52)

    errors = 0
    error_cases = []

    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1)
        a0, a1, b0, b1 = bits
        input_vec = [a0, a1, b0, b1]

        buggy_out = simulate_circuit(buggy, input_vec)
        correct_out = simulate_circuit(correct, input_vec)

        a = a1 * 2 + a0
        b = b1 * 2 + b0

        buggy_val = buggy_out[4]*8 + buggy_out[3]*4 + buggy_out[2]*2 + buggy_out[1]
        correct_val = correct_out[4]*8 + correct_out[3]*4 + correct_out[2]*2 + correct_out[1]

        if buggy_out != correct_out
            errors += 1
            push!(error_cases, (a, b, buggy_val, correct_val))
            match = "✗"
            println("   $a($a1,$a0) × $b($b1,$b0)     |    $buggy_val    |    $correct_val     | $match")
        end
    end

    println()
    println("   Total errores: $errors de 16 casos")
    println()

    if errors == 0
        println("   ⚠ No se detectaron errores - verificando bug...")
    end

    # 3. Identificar señal buggy
    println("3. Señal identificada para rectificación: :p2")
    println()

    # 4. Ejecutar ASPA
    println("4. Ejecutando algoritmo ASPA...")
    println()

    modifiable_signals = [:p2]
    patches = ASPA(buggy, multiplier_spec, modifiable_signals)

    # 5. Mostrar patch
    println()
    println("5. Patch generado:")
    for (signal, patch) in patches
        patch_str = poly_to_string(patch, buggy.primary_inputs)
        println("   $signal = $patch_str")
    end
    println()

    # 6. Interpretar el patch
    println("6. Interpretación del patch:")
    println("   El patch representa la función correcta para p2")
    println("   en términos de las entradas primarias (a0, a1, b0, b1)")
    println()

    # 7. Verificar rectificación
    println("7. Verificando rectificación...")
    is_correct = verify_rectification(buggy, patches, multiplier_spec)

    println()
    if is_correct
        println("="^60)
        println("ÉXITO: El multiplicador ha sido rectificado correctamente")
        println("="^60)
    else
        println("="^60)
        println("FALLO: La rectificación no fue exitosa")
        println("="^60)
    end

    # 8. Mostrar tabla final verificada
    println()
    println("8. Verificación final - Tabla de multiplicación:")
    println()
    println("   a × b = p (usando patch)")
    println("   " * "-"^25)

    for a in 0:3
        for b in 0:3
            a0, a1 = a & 1, (a >> 1) & 1
            b0, b1 = b & 1, (b >> 1) & 1

            punto = (a0, a1, b0, b1)

            # Calcular patch
            forced = Dict{Symbol, Int}()
            for (signal, patch) in patches
                forced[signal] = evaluate_poly_gf2(patch, punto)
            end

            output = simulate_circuit(buggy, [a0, a1, b0, b1]; forced=forced)
            p = output[4]*8 + output[3]*4 + output[2]*2 + output[1]

            expected = a * b
            status = p == expected ? "✓" : "✗"

            println("   $a × $b = $p $status")
        end
    end

    return patches
end

# Ejecutar demo
patches = main()
