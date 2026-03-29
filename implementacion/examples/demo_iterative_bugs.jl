# demo_iterative_bugs.jl
# Demostración de rectificación ITERATIVA de múltiples bugs
# Enfoque: corregir un bug a la vez, actualizando el circuito

include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Crea un ALU simple de 2 bits con MÚLTIPLES bugs.
Operaciones: ADD (op=0), XOR (op=1)

Entradas: a0, a1, b0, b1, op
Salidas: r0, r1, r2

Bugs:
  - Bug 1: r0 usa OR en lugar de XOR para la suma
  - Bug 2: r1 tiene un AND extra incorrecto
"""
function create_buggy_alu()
    inputs = [:a0, :a1, :b0, :b1, :op]
    outputs = [:r0, :r1, :r2]
    gates = Gate[]

    # Operación XOR (cuando op=1)
    push!(gates, Gate(:xor_a0b0, XOR, [:a0, :b0], :xor0))
    push!(gates, Gate(:xor_a1b1, XOR, [:a1, :b1], :xor1))

    # Operación ADD (cuando op=0)
    # BUG 1: usa OR en lugar de XOR para bit 0
    push!(gates, Gate(:add0_bug, OR, [:a0, :b0], :add0))  # BUG!
    push!(gates, Gate(:carry0, AND, [:a0, :b0], :c0))

    push!(gates, Gate(:add1_xor, XOR, [:a1, :b1], :add1_partial))
    push!(gates, Gate(:add1, XOR, [:add1_partial, :c0], :add1))

    # Carry para bit 2
    push!(gates, Gate(:and1, AND, [:a1, :b1], :and1_out))
    push!(gates, Gate(:prop1, AND, [:add1_partial, :c0], :prop1_out))
    push!(gates, Gate(:carry1, OR, [:and1_out, :prop1_out], :c1))

    # Multiplexores para seleccionar operación
    # r0 = op ? xor0 : add0
    push!(gates, Gate(:not_op, NOT, [:op], :not_op))
    push!(gates, Gate(:sel0_xor, AND, [:op, :xor0], :sel0_xor))
    push!(gates, Gate(:sel0_add, AND, [:not_op, :add0], :sel0_add))
    push!(gates, Gate(:mux0, OR, [:sel0_xor, :sel0_add], :r0))

    # r1 = op ? xor1 : add1
    # BUG 2: agregamos un AND incorrecto
    push!(gates, Gate(:sel1_xor, AND, [:op, :xor1], :sel1_xor))
    push!(gates, Gate(:sel1_add_bug, AND, [:not_op, :add1, :a0], :sel1_add))  # BUG! AND con a0
    push!(gates, Gate(:mux1, OR, [:sel1_xor, :sel1_add], :r1))

    # r2 = carry (solo para ADD)
    push!(gates, Gate(:sel2, AND, [:not_op, :c1], :r2))

    return Circuit("buggy_alu_2bit", inputs, outputs, gates)
end

"""
Especificación del ALU.
op=0: ADD, op=1: XOR
"""
function alu_spec(inputs::NTuple{5, Int})
    a0, a1, b0, b1, op = inputs
    a = a1 * 2 + a0
    b = b1 * 2 + b0

    if op == 0
        # ADD
        r = a + b
        return (r & 1, (r >> 1) & 1, (r >> 2) & 1)
    else
        # XOR
        r = a ⊻ b
        return (r & 1, (r >> 1) & 1, 0)
    end
end

function output_to_int(out)
    return out[1] + out[2]*2 + out[3]*4
end

function main()
    println("="^70)
    println("DEMO: Rectificación ITERATIVA de Múltiples Bugs")
    println("="^70)
    println()

    # 1. Crear circuito
    println("1. Creando ALU de 2 bits con 2 bugs...")
    buggy = create_buggy_alu()

    println("   Circuito: $(buggy.name)")
    println("   Entradas: a0, a1, b0, b1, op")
    println("   Salidas: r0, r1, r2")
    println("   Operaciones: ADD (op=0), XOR (op=1)")
    println()
    println("   Bugs:")
    println("   • Bug 1: r0 en ADD usa OR en lugar de XOR")
    println("   • Bug 2: r1 en ADD tiene AND extra con a0")
    println()

    # 2. Análisis inicial de errores
    println("2. Análisis inicial de errores...")
    println()

    errors = 0
    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1, 0:1)
        a0, a1, b0, b1, op = bits
        input_vec = [a0, a1, b0, b1, op]
        buggy_out = simulate_circuit(buggy, input_vec)
        correct = collect(alu_spec(bits))
        if buggy_out != correct
            errors += 1
        end
    end
    println("   Total errores: $errors de 32 casos")
    println()

    # 3. Identificar señales buggy
    println("3. Señales a rectificar: [:r0, :r1]")
    println()

    # 4. RECTIFICACIÓN ITERATIVA
    println("4. Ejecutando rectificación ITERATIVA...")
    println()

    all_patches = Dict{Symbol, PolynomialGF2}()

    # Primera iteración: rectificar r0
    println("   ─── Iteración 1: Rectificando r0 ───")
    patches_r0 = ASPA(buggy, alu_spec, [:r0])
    all_patches[:r0] = patches_r0[:r0]

    # Verificar estado intermedio
    errors_after_r0 = 0
    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1, 0:1)
        input_vec = collect(bits)
        punto = bits

        forced = Dict{Symbol, Int}()
        for (signal, patch) in all_patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        correct = collect(alu_spec(bits))
        if out != correct
            errors_after_r0 += 1
        end
    end
    println()
    println("   Estado después de rectificar r0: $errors_after_r0 errores restantes")
    println()

    # Segunda iteración: rectificar r1 (usando el circuito con r0 ya parchado)
    println("   ─── Iteración 2: Rectificando r1 ───")

    # Crear función spec modificada que ya incluye el patch de r0
    function spec_with_r0_patched(inputs::NTuple{5, Int})
        return alu_spec(inputs)
    end

    patches_r1 = ASPA(buggy, spec_with_r0_patched, [:r1])
    all_patches[:r1] = patches_r1[:r1]

    println()

    # 5. Mostrar patches finales
    println("5. Patches generados:")
    println()
    for signal in [:r0, :r1]
        if haskey(all_patches, signal)
            patch_str = poly_to_string(all_patches[signal], buggy.primary_inputs)
            println("   $signal = $patch_str")
        end
    end
    println()

    # 6. Verificación final
    println("6. Verificación final...")

    final_errors = 0
    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1, 0:1)
        input_vec = collect(bits)
        punto = bits

        forced = Dict{Symbol, Int}()
        for (signal, patch) in all_patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        out = simulate_circuit(buggy, input_vec; forced=forced)
        correct = collect(alu_spec(bits))
        if out != correct
            final_errors += 1
        end
    end

    println()
    if final_errors == 0
        println("="^70)
        println("ÉXITO: Todos los bugs rectificados iterativamente")
        println("="^70)
    else
        println("   Errores restantes: $final_errors")
        println("="^70)
        println("PARCIAL: Algunos errores persisten")
        println("="^70)
    end

    # 7. Tabla de resultados
    println()
    println("7. Tabla de verificación (op=0: ADD, op=1: XOR):")
    println()
    println("   ┌─────────────────────────────────────────────────────┐")
    println("   │ ADD (op=0)                    │ XOR (op=1)          │")
    println("   ├─────────────────────────────────────────────────────┤")

    for a in 0:3
        row_add = ""
        row_xor = ""
        for b in 0:3
            a0, a1 = a & 1, (a >> 1) & 1
            b0, b1 = b & 1, (b >> 1) & 1

            # ADD
            punto_add = (a0, a1, b0, b1, 0)
            forced_add = Dict{Symbol, Int}()
            for (signal, patch) in all_patches
                forced_add[signal] = evaluate_poly_gf2(patch, punto_add)
            end
            out_add = simulate_circuit(buggy, [a0, a1, b0, b1, 0]; forced=forced_add)
            r_add = output_to_int(out_add)
            expected_add = a + b
            status_add = r_add == expected_add ? "" : "✗"
            row_add *= "$a+$b=$(lpad(r_add,2))$status_add "

            # XOR
            punto_xor = (a0, a1, b0, b1, 1)
            forced_xor = Dict{Symbol, Int}()
            for (signal, patch) in all_patches
                forced_xor[signal] = evaluate_poly_gf2(patch, punto_xor)
            end
            out_xor = simulate_circuit(buggy, [a0, a1, b0, b1, 1]; forced=forced_xor)
            r_xor = output_to_int(out_xor)
            expected_xor = a ⊻ b
            status_xor = r_xor == expected_xor ? "" : "✗"
        end
        println("   │ $row_add│                     │")
    end
    println("   └─────────────────────────────────────────────────────┘")

    # 8. Resumen
    println()
    println("8. Resumen:")
    println()
    println("   ┌────────┬─────────────────────┬───────────────────────┐")
    println("   │ Señal  │ Bug                 │ Patch                 │")
    println("   ├────────┼─────────────────────┼───────────────────────┤")
    println("   │ r0     │ OR→XOR en ADD       │ $(poly_to_string(all_patches[:r0], buggy.primary_inputs)[1:min(21, end)]) │")
    println("   │ r1     │ AND extra con a0    │ $(poly_to_string(all_patches[:r1], buggy.primary_inputs)[1:min(21, end)]) │")
    println("   └────────┴─────────────────────┴───────────────────────┘")

    return all_patches
end

patches = main()
