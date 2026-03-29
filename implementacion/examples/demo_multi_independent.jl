# demo_multi_independent.jl
# Demostración de ASPA con múltiples bugs INDEPENDIENTES
# Cada bug afecta una salida diferente sin dependencias

include("../src/CircuitAlgebra.jl")
using .CircuitAlgebra

"""
Circuito: Comparador + Paridad de 2 bits con 2 bugs independientes

Entradas: a0, a1, b0, b1 (dos números de 2 bits)
Salidas:
  - eq: 1 si a == b
  - gt: 1 si a > b
  - par: 1 si a tiene paridad impar (número impar de 1s)

Bugs:
  - Bug 1: eq usa OR en lugar de AND
  - Bug 2: gt usa XOR en lugar de AND en una compuerta
"""
function create_buggy_comparator()
    inputs = [:a0, :a1, :b0, :b1]
    outputs = [:eq, :gt, :par]
    gates = Gate[]

    # --- Igualdad: eq = (a0 XNOR b0) AND (a1 XNOR b1) ---
    push!(gates, Gate(:xnor0, XNOR, [:a0, :b0], :eq0))  # a0 == b0
    push!(gates, Gate(:xnor1, XNOR, [:a1, :b1], :eq1))  # a1 == b1
    # BUG 1: Usa OR en lugar de AND
    push!(gates, Gate(:eq_bug, OR, [:eq0, :eq1], :eq))  # BUG!

    # --- Mayor que: gt = (a1 > b1) OR ((a1 == b1) AND (a0 > b0)) ---
    # a1 > b1 significa a1=1, b1=0
    push!(gates, Gate(:not_b1, NOT, [:b1], :not_b1))
    push!(gates, Gate(:a1_gt_b1, AND, [:a1, :not_b1], :a1_gt))

    # a0 > b0
    push!(gates, Gate(:not_b0, NOT, [:b0], :not_b0))
    push!(gates, Gate(:a0_gt_b0, AND, [:a0, :not_b0], :a0_gt))

    # (a1 == b1) AND (a0 > b0)
    # BUG 2: Usa XOR en lugar de AND
    push!(gates, Gate(:cond_bug, XOR, [:eq1, :a0_gt], :cond))  # BUG!

    push!(gates, Gate(:gt_out, OR, [:a1_gt, :cond], :gt))

    # --- Paridad de a: par = a0 XOR a1 ---
    push!(gates, Gate(:par_out, XOR, [:a0, :a1], :par))  # Correcto

    return Circuit("buggy_comparator", inputs, outputs, gates)
end

"""
Especificación correcta del comparador.
"""
function comparator_spec(inputs::NTuple{4, Int})
    a0, a1, b0, b1 = inputs
    a = a1 * 2 + a0
    b = b1 * 2 + b0

    eq = (a == b) ? 1 : 0
    gt = (a > b) ? 1 : 0
    par = (a0 ⊻ a1)  # Paridad

    return (eq, gt, par)
end

function main()
    println("="^70)
    println("DEMO: Múltiples Bugs INDEPENDIENTES")
    println("="^70)
    println()

    # 1. Crear circuito
    println("1. Circuito: Comparador + Paridad de 2 bits")
    buggy = create_buggy_comparator()

    println("   Entradas: a (a1,a0), b (b1,b0)")
    println("   Salidas:")
    println("     • eq: a == b")
    println("     • gt: a > b")
    println("     • par: paridad de a")
    println()
    println("   Bugs independientes:")
    println("     • Bug 1 (eq): OR en lugar de AND")
    println("     • Bug 2 (gt): XOR en lugar de AND")
    println()

    # 2. Análisis de errores por salida
    println("2. Análisis de errores por señal:")
    println()

    errors_eq = 0
    errors_gt = 0
    errors_par = 0

    println("   a | b | eq_bug eq_ok | gt_bug gt_ok | par")
    println("   " * "-"^47)

    for bits in Iterators.product(0:1, 0:1, 0:1, 0:1)
        a0, a1, b0, b1 = bits
        input_vec = [a0, a1, b0, b1]
        a = a1 * 2 + a0
        b = b1 * 2 + b0

        buggy_out = simulate_circuit(buggy, input_vec)
        correct = collect(comparator_spec(bits))

        eq_match = buggy_out[1] == correct[1] ? "✓" : "✗"
        gt_match = buggy_out[2] == correct[2] ? "✓" : "✗"
        par_match = buggy_out[3] == correct[3] ? "✓" : "✗"

        if buggy_out[1] != correct[1]; errors_eq += 1; end
        if buggy_out[2] != correct[2]; errors_gt += 1; end
        if buggy_out[3] != correct[3]; errors_par += 1; end

        # Solo mostrar errores
        if buggy_out != correct
            println("   $a | $b |   $(buggy_out[1])    $(correct[1])  $eq_match |   $(buggy_out[2])    $(correct[2])  $gt_match |  $(buggy_out[3]) $par_match")
        end
    end

    println()
    println("   Resumen de errores:")
    println("     • eq: $errors_eq/16 casos incorrectos")
    println("     • gt: $errors_gt/16 casos incorrectos")
    println("     • par: $errors_par/16 casos incorrectos (sin bug)")
    println()

    # 3. Ejecutar ASPA para múltiples señales
    println("3. Ejecutando ASPA para [:eq, :gt]...")
    println()

    patches = ASPA(buggy, comparator_spec, [:eq, :gt])

    # 4. Mostrar patches
    println()
    println("4. Patches generados:")
    println()
    for signal in [:eq, :gt]
        if haskey(patches, signal)
            patch_str = poly_to_string(patches[signal], buggy.primary_inputs)
            println("   $signal = $patch_str")
        end
    end
    println()

    # 5. Interpretación matemática
    println("5. Interpretación de los patches:")
    println()
    println("   eq = 1 cuando a == b, es decir:")
    println("     • (a0=0,a1=0,b0=0,b1=0) → 0==0 ✓")
    println("     • (a0=1,a1=0,b0=1,b1=0) → 1==1 ✓")
    println("     • (a0=0,a1=1,b0=0,b1=1) → 2==2 ✓")
    println("     • (a0=1,a1=1,b0=1,b1=1) → 3==3 ✓")
    println()
    println("   gt = 1 cuando a > b")
    println()

    # 6. Verificación final
    println("6. Verificando rectificación...")
    is_correct = verify_rectification(buggy, patches, comparator_spec)

    println()
    if is_correct
        println("="^70)
        println("ÉXITO: Ambos bugs rectificados simultáneamente")
        println("="^70)
    else
        println("="^70)
        println("FALLO: La rectificación no fue completa")
        println("="^70)
    end

    # 7. Tabla final
    println()
    println("7. Tabla de verificación completa:")
    println()
    println("   a | b | eq | gt | par")
    println("   " * "-"^24)

    all_ok = true
    for a in 0:3
        for b in 0:3
            a0, a1 = a & 1, (a >> 1) & 1
            b0, b1 = b & 1, (b >> 1) & 1
            punto = (a0, a1, b0, b1)

            forced = Dict{Symbol, Int}()
            for (signal, patch) in patches
                forced[signal] = evaluate_poly_gf2(patch, punto)
            end

            out = simulate_circuit(buggy, [a0, a1, b0, b1]; forced=forced)
            expected = collect(comparator_spec(punto))

            status = out == expected ? "✓" : "✗"
            if out != expected
                all_ok = false
            end

            println("   $a | $b |  $(out[1]) |  $(out[2]) |  $(out[3])  $status")
        end
    end

    println()
    if all_ok
        println("   ✓ Todas las 16 combinaciones correctas")
    end

    # 8. Resumen de rectificación
    println()
    println("8. Resumen:")
    println()
    println("   ┌────────┬────────────────┬──────────────────────────────────────┐")
    println("   │ Señal  │ Bug            │ Patch Corrector                      │")
    println("   ├────────┼────────────────┼──────────────────────────────────────┤")

    for signal in [:eq, :gt]
        if haskey(patches, signal)
            bug_desc = signal == :eq ? "OR→AND" : "XOR→AND"
            patch_str = poly_to_string(patches[signal], buggy.primary_inputs)
            println("   │ $signal     │ $bug_desc         │ $(rpad(patch_str, 36)) │")
        end
    end
    println("   └────────┴────────────────┴──────────────────────────────────────┘")

    return patches
end

patches = main()
