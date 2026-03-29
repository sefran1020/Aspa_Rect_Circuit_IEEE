# demo_multiple_bugs.jl
# Demostración de ASPA con múltiples bugs simultáneos

include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Crea un multiplicador de 2x2 bits con MÚLTIPLES bugs.

Bug 1: p1 usa AND en lugar de XOR
Bug 2: p2 usa OR en lugar de XOR
Bug 3: p3 usa OR en lugar de AND
"""
function create_multi_buggy_multiplier()
    inputs = [:a0, :a1, :b0, :b1]
    outputs = [:p0, :p1, :p2, :p3]
    gates = Gate[]

    # Productos parciales (correctos)
    push!(gates, Gate(:pp00, AND, [:a0, :b0], :a0b0))
    push!(gates, Gate(:pp10, AND, [:a1, :b0], :a1b0))
    push!(gates, Gate(:pp01, AND, [:a0, :b1], :a0b1))
    push!(gates, Gate(:pp11, AND, [:a1, :b1], :a1b1))

    # p0 = a0·b0 (correcto)
    push!(gates, Gate(:out_p0, BUF, [:a0b0], :p0))

    # BUG 1: p1 usa AND en lugar de XOR
    push!(gates, Gate(:bug_p1, AND, [:a1b0, :a0b1], :p1))  # BUG!

    # carry de p1 (correcto internamente, pero p1 está mal)
    push!(gates, Gate(:carry1, AND, [:a1b0, :a0b1], :c1))

    # BUG 2: p2 usa OR en lugar de XOR
    push!(gates, Gate(:bug_p2, OR, [:a1b1, :c1], :p2))  # BUG!

    # BUG 3: p3 usa OR en lugar de AND
    push!(gates, Gate(:bug_p3, OR, [:a1b1, :c1], :p3))  # BUG!

    return Circuit("multi_buggy_multiplier", inputs, outputs, gates)
end

"""
Crea un multiplicador correcto para comparación.
"""
function create_correct_multiplier()
    inputs = [:a0, :a1, :b0, :b1]
    outputs = [:p0, :p1, :p2, :p3]
    gates = Gate[]

    push!(gates, Gate(:pp00, AND, [:a0, :b0], :a0b0))
    push!(gates, Gate(:pp10, AND, [:a1, :b0], :a1b0))
    push!(gates, Gate(:pp01, AND, [:a0, :b1], :a0b1))
    push!(gates, Gate(:pp11, AND, [:a1, :b1], :a1b1))

    push!(gates, Gate(:out_p0, BUF, [:a0b0], :p0))
    push!(gates, Gate(:xor_p1, XOR, [:a1b0, :a0b1], :p1))  # Correcto
    push!(gates, Gate(:carry1, AND, [:a1b0, :a0b1], :c1))
    push!(gates, Gate(:xor_p2, XOR, [:a1b1, :c1], :p2))    # Correcto
    push!(gates, Gate(:and_p3, AND, [:a1b1, :c1], :p3))    # Correcto

    return Circuit("correct_multiplier", inputs, outputs, gates)
end

"""
Especificación del multiplicador.
"""
function multiplier_spec(inputs::NTuple{4, Int})
    a0, a1, b0, b1 = inputs
    a = a1 * 2 + a0
    b = b1 * 2 + b0
    p = a * b

    return (p & 1, (p >> 1) & 1, (p >> 2) & 1, (p >> 3) & 1)
end

"""
Convierte salida a entero.
"""
function output_to_int(out)
    return out[1] + out[2]*2 + out[3]*4 + out[4]*8
end

function main()
    println("="^65)
    println("DEMO: Rectificación con MÚLTIPLES BUGS")
    println("="^65)
    println()

    # 1. Crear circuitos
    println("1. Creando circuito con 3 bugs...")
    buggy = create_multi_buggy_multiplier()
    correct = create_correct_multiplier()

    println("   Circuito: $(buggy.name)")
    println("   Compuertas: $(length(buggy.gates))")
    println()
    println("   Bugs introducidos:")
    println("   • Bug 1: p1 usa AND en lugar de XOR")
    println("   • Bug 2: p2 usa OR en lugar de XOR")
    println("   • Bug 3: p3 usa OR en lugar de AND")
    println()

    # 2. Análisis de errores por salida
    println("2. Analizando impacto de cada bug...")
    println()

    errors_by_output = Dict(:p0 => 0, :p1 => 0, :p2 => 0, :p3 => 0)
    total_errors = 0
    error_details = []

    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1)
        a0, a1, b0, b1 = bits
        input_vec = [a0, a1, b0, b1]

        buggy_out = simulate_circuit(buggy, input_vec)
        correct_out = simulate_circuit(correct, input_vec)

        a = a1 * 2 + a0
        b = b1 * 2 + b0

        if buggy_out != correct_out
            total_errors += 1
            for (i, sym) in enumerate([:p0, :p1, :p2, :p3])
                if buggy_out[i] != correct_out[i]
                    errors_by_output[sym] += 1
                end
            end
            push!(error_details, (a, b, output_to_int(buggy_out), output_to_int(correct_out)))
        end
    end

    println("   Errores por señal de salida:")
    for sym in [:p0, :p1, :p2, :p3]
        println("   • $sym: $(errors_by_output[sym]) casos incorrectos")
    end
    println()
    println("   Total combinaciones con error: $total_errors de 16")
    println()

    # 3. Mostrar algunos casos de error
    println("3. Ejemplos de errores:")
    println()
    println("   a × b | Buggy | Correcto")
    println("   " * "-"^28)
    for (i, (a, b, buggy_val, correct_val)) in enumerate(error_details)
        if i <= 8
            println("   $a × $b  |   $buggy_val   |    $correct_val")
        end
    end
    if length(error_details) > 8
        println("   ... y $(length(error_details) - 8) más")
    end
    println()

    # 4. Ejecutar ASPA para múltiples señales
    println("4. Ejecutando ASPA para rectificar [:p1, :p2, :p3]...")
    println()

    modifiable_signals = [:p1, :p2, :p3]
    patches = ASPA(buggy, multiplier_spec, modifiable_signals)

    # 5. Mostrar patches
    println()
    println("5. Patches generados:")
    println()
    for signal in [:p1, :p2, :p3]
        if haskey(patches, signal)
            patch_str = poly_to_string(patches[signal], buggy.primary_inputs)
            println("   $signal = $patch_str")
        end
    end
    println()

    # 6. Verificar rectificación
    println("6. Verificando rectificación completa...")
    is_correct = verify_rectification(buggy, patches, multiplier_spec)

    println()
    if is_correct
        println("="^65)
        println("ÉXITO: Todos los bugs han sido rectificados")
        println("="^65)
    else
        println("="^65)
        println("FALLO: La rectificación no fue completa")
        println("="^65)
    end

    # 7. Tabla de verificación final
    println()
    println("7. Tabla de multiplicación rectificada:")
    println()
    println("   a × b = p")
    println("   " * "-"^12)

    all_correct = true
    for a in 0:3
        row = "   "
        for b in 0:3
            a0, a1 = a & 1, (a >> 1) & 1
            b0, b1 = b & 1, (b >> 1) & 1
            punto = (a0, a1, b0, b1)

            forced = Dict{Symbol, Int}()
            for (signal, patch) in patches
                forced[signal] = evaluate_poly_gf2(patch, punto)
            end

            output = simulate_circuit(buggy, [a0, a1, b0, b1]; forced=forced)
            p = output_to_int(output)
            expected = a * b

            if p != expected
                all_correct = false
                row *= "$a×$b=$(p)✗ "
            else
                row *= "$a×$b=$(lpad(p,2)) "
            end
        end
        println(row)
    end

    println()
    if all_correct
        println("   ✓ Todas las 16 multiplicaciones son correctas")
    end

    # 8. Resumen de patches
    println()
    println("8. Resumen de rectificación:")
    println()
    println("   ┌─────────┬──────────────┬─────────────────────────────┐")
    println("   │ Señal   │ Bug Original │ Patch Corrector             │")
    println("   ├─────────┼──────────────┼─────────────────────────────┤")

    bug_desc = Dict(
        :p1 => "AND→XOR",
        :p2 => "OR→XOR",
        :p3 => "OR→AND"
    )

    for signal in [:p1, :p2, :p3]
        if haskey(patches, signal)
            patch_str = poly_to_string(patches[signal], buggy.primary_inputs)
            # Truncar si es muy largo
            if length(patch_str) > 25
                patch_str = patch_str[1:22] * "..."
            end
            println("   │ $signal      │ $(rpad(bug_desc[signal], 12)) │ $(rpad(patch_str, 27)) │")
        end
    end
    println("   └─────────┴──────────────┴─────────────────────────────┘")

    return patches
end

# Ejecutar
patches = main()
