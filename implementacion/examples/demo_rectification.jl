# demo_rectification.jl
# Demostración del algoritmo ASPA para rectificación de circuitos
#
# Este ejemplo muestra cómo:
# 1. Crear un circuito sumador con un bug
# 2. Usar ASPA para encontrar el patch corrector
# 3. Verificar la rectificación

# Incluir el módulo
include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Crea un sumador ripple-carry de 2 bits con un bug intencional.
Bug: En la generación de carry, se usa OR en lugar de AND.
"""
function create_buggy_adder()
    # Entradas: a0, a1 (primer operando), b0, b1 (segundo operando)
    inputs = [:a0, :a1, :b0, :b1]

    # Salidas: s0, s1, s2 (suma de 3 bits)
    outputs = [:s0, :s1, :s2]

    gates = Gate[]

    # Bit 0: s0 = a0 XOR b0, c0 = a0 AND b0
    push!(gates, Gate(:xor0, XOR, [:a0, :b0], :s0))
    push!(gates, Gate(:and0, AND, [:a0, :b0], :c0))

    # Bit 1: s1 = a1 XOR b1 XOR c0
    push!(gates, Gate(:xor1_partial, XOR, [:a1, :b1], :xor1_out))
    push!(gates, Gate(:xor1, XOR, [:xor1_out, :c0], :s1))

    # Carry para bit 1: c1 = (a1 AND b1) OR ((a1 XOR b1) AND c0)
    push!(gates, Gate(:and1, AND, [:a1, :b1], :and1_out))
    push!(gates, Gate(:and1_prop, AND, [:xor1_out, :c0], :prop1_out))

    # BUG: Usar OR en lugar de AND para la propagación
    # Correcto sería: :and1_prop → AND
    # Buggy: usamos OR (esto ya está incorrecto en la generación del carry)

    # En realidad, el bug estará en la compuerta de carry final
    # Usamos XOR en lugar de OR para el carry
    push!(gates, Gate(:carry1_bug, XOR, [:and1_out, :prop1_out], :s2))  # BUG: debería ser OR

    return Circuit("buggy_adder_2bit", inputs, outputs, gates)
end

"""
Crea un sumador ripple-carry de 2 bits correcto.
"""
function create_correct_adder()
    inputs = [:a0, :a1, :b0, :b1]
    outputs = [:s0, :s1, :s2]
    gates = Gate[]

    # Bit 0
    push!(gates, Gate(:xor0, XOR, [:a0, :b0], :s0))
    push!(gates, Gate(:and0, AND, [:a0, :b0], :c0))

    # Bit 1
    push!(gates, Gate(:xor1_partial, XOR, [:a1, :b1], :xor1_out))
    push!(gates, Gate(:xor1, XOR, [:xor1_out, :c0], :s1))
    push!(gates, Gate(:and1, AND, [:a1, :b1], :and1_out))
    push!(gates, Gate(:and1_prop, AND, [:xor1_out, :c0], :prop1_out))
    push!(gates, Gate(:carry1, OR, [:and1_out, :prop1_out], :s2))  # Correcto: OR

    return Circuit("correct_adder_2bit", inputs, outputs, gates)
end

"""
Especificación del sumador de 2 bits.
Entradas: (a0, a1, b0, b1) representan a = a1*2 + a0, b = b1*2 + b0
Salida: s = a + b representado como (s0, s1, s2) = s2*4 + s1*2 + s0
"""
function adder_spec(inputs::NTuple{4, Int})
    a0, a1, b0, b1 = inputs
    a = a1 * 2 + a0
    b = b1 * 2 + b0
    s = a + b

    s0 = s & 1
    s1 = (s >> 1) & 1
    s2 = (s >> 2) & 1

    return (s0, s1, s2)
end

"""
Función principal de demostración.
"""
function main()
    println("="^60)
    println("DEMO: Rectificación de Sumador Buggy")
    println("="^60)
    println()

    # 1. Crear circuitos
    println("1. Creando circuitos...")
    buggy_adder = create_buggy_adder()
    correct_adder = create_correct_adder()

    println("   Circuito buggy: $(buggy_adder.name)")
    println("   Compuertas: $(length(buggy_adder.gates))")
    println()

    # 2. Mostrar el bug
    println("2. Verificando comportamiento del circuito buggy...")
    println()
    println("   Entrada (a1,a0,b1,b0) | Buggy Output | Correcto | Match")
    println("   " * "-"^55)

    errors = 0
    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1)
        a0, a1, b0, b1 = bits
        input_vec = [a0, a1, b0, b1]

        buggy_out = simulate_circuit(buggy_adder, input_vec)
        correct_out = simulate_circuit(correct_adder, input_vec)

        match = buggy_out == correct_out ? "✓" : "✗"
        if buggy_out != correct_out
            errors += 1
        end

        # Solo mostrar los que difieren
        if buggy_out != correct_out
            println("   ($a1,$a0,$b1,$b0)            | $(buggy_out)        | $(correct_out)     | $match")
        end
    end

    println()
    println("   Total errores: $errors de 16 casos")
    println()

    # 3. Identificar señal buggy
    println("3. Señal identificada para rectificación: :s2 (carry final)")
    println()

    # 4. Ejecutar ASPA
    println("4. Ejecutando algoritmo ASPA...")
    println()

    modifiable_signals = [:s2]  # Solo rectificamos el carry final
    patches = ASPA(buggy_adder, adder_spec, modifiable_signals)

    # 5. Mostrar patch
    println()
    println("5. Patch generado:")
    for (signal, patch) in patches
        patch_str = poly_to_string(patch, buggy_adder.primary_inputs)
        println("   $signal = $patch_str")
    end
    println()

    # 6. Verificar rectificación
    println("6. Verificando rectificación...")
    is_correct = verify_rectification(buggy_adder, patches, adder_spec)

    println()
    if is_correct
        println("="^60)
        println("ÉXITO: El circuito ha sido rectificado correctamente")
        println("="^60)
    else
        println("="^60)
        println("FALLO: La rectificación no fue exitosa")
        println("="^60)
    end

    return patches
end

# Ejecutar demo
patches = main()
