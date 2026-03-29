# CircuitAlgebra.jl
# Framework para síntesis parcial algebraica de circuitos aritméticos
# Basado en: Sampathkumar 2025, Kaufmann 2025, Gupta 2019
#
# Implementa el algoritmo ASPA (Algebraic Synthesis of Partial Arithmetic)
# para rectificación de circuitos buggy y optimización via don't-care sets.

module CircuitAlgebra

using Combinatorics
using DataStructures
using LinearAlgebra

export Circuit, Gate, GateType, PolynomialGF2
export AND, OR, XOR, NOT, BUF, NAND, NOR, XNOR
export construct_circuit_ideal, compute_care_set, synthesize_patch
export ASPA, verify_rectification, simulate_circuit, poly_to_string, evaluate_poly_gf2

# ============================================================
# TIPOS Y ESTRUCTURAS
# ============================================================

"""
Tipos de compuertas soportadas en el circuito
"""
@enum GateType begin
    AND
    OR
    XOR
    NOT
    BUF
    NAND
    NOR
    XNOR
end

"""
    Gate

Representa una compuerta lógica del circuito.
- `name`: Identificador único
- `type`: Tipo de compuerta
- `inputs`: Variables de entrada
- `output`: Variable de salida
"""
struct Gate
    name::Symbol
    type::GateType
    inputs::Vector{Symbol}
    output::Symbol
end

"""
    Circuit

Representa un circuito combinacional completo.
"""
struct Circuit
    name::String
    primary_inputs::Vector{Symbol}
    primary_outputs::Vector{Symbol}
    gates::Vector{Gate}
    gate_map::Dict{Symbol, Gate}  # output -> gate
end

function Circuit(name::String, inputs::Vector{Symbol},
                outputs::Vector{Symbol}, gates::Vector{Gate})
    gate_map = Dict{Symbol, Gate}()
    for g in gates
        gate_map[g.output] = g
    end
    return Circuit(name, inputs, outputs, gates, gate_map)
end

# ============================================================
# POLINOMIOS DE COMPUERTAS
# ============================================================

"""
    gate_polynomial_coeffs(gate::Gate)

Retorna los coeficientes del polinomio que modela la compuerta.
Para g = f(a, b), retorna (c_g, c_a, c_b, c_ab, c_const) tales que:
    c_g*g + c_a*a + c_b*b + c_ab*ab + c_const = 0

Basado en Definición 10 de Kaufmann-Berthomieu 2025.
"""
function gate_polynomial_coeffs(gate::Gate)
    # Formato: (coef_g, coef_a, coef_b, coef_ab, constante)
    if gate.type == AND
        # g = ab → g - ab = 0
        return (1, 0, 0, -1, 0)
    elseif gate.type == NAND
        # g = ¬(ab) = 1 - ab → g + ab - 1 = 0
        return (1, 0, 0, 1, -1)
    elseif gate.type == OR
        # g = a + b - ab → g - a - b + ab = 0
        return (1, -1, -1, 1, 0)
    elseif gate.type == NOR
        # g = ¬(a∨b) = 1 - a - b + ab → g + a + b - ab - 1 = 0
        return (1, 1, 1, -1, -1)
    elseif gate.type == XOR
        # g = a ⊕ b = a + b - 2ab → g - a - b + 2ab = 0
        return (1, -1, -1, 2, 0)
    elseif gate.type == XNOR
        # g = ¬(a⊕b) = 1 - a - b + 2ab → g + a + b - 2ab - 1 = 0
        return (1, 1, 1, -2, -1)
    elseif gate.type == NOT
        # g = 1 - a → g + a - 1 = 0
        return (1, 1, 0, 0, -1)
    elseif gate.type == BUF
        # g = a → g - a = 0
        return (1, -1, 0, 0, 0)
    else
        error("Tipo de compuerta no soportado: $(gate.type)")
    end
end

# ============================================================
# SIMULACIÓN DE CIRCUITOS
# ============================================================

"""
    simulate_circuit(circuit::Circuit, inputs::Vector{Int};
                    forced::Dict{Symbol,Int}=Dict{Symbol,Int}())

Simula el circuito con las entradas dadas.
Opcionalmente, fuerza valores en señales internas (para análisis de sensibilidad).
"""
function simulate_circuit(circuit::Circuit, inputs::Vector{Int};
                         forced::Dict{Symbol,Int}=Dict{Symbol,Int}())
    @assert length(inputs) == length(circuit.primary_inputs)

    values = Dict{Symbol, Int}()

    # Asignar entradas primarias
    for (i, inp) in enumerate(circuit.primary_inputs)
        values[inp] = inputs[i]
    end

    # Aplicar valores forzados
    for (sig, val) in forced
        values[sig] = val
    end

    # Evaluar compuertas en orden topológico
    # (asumiendo que gates está ordenado topológicamente)
    for gate in circuit.gates
        if haskey(forced, gate.output)
            continue  # Skip si está forzado
        end

        a = values[gate.inputs[1]]
        b = length(gate.inputs) > 1 ? values[gate.inputs[2]] : 0

        if gate.type == AND
            values[gate.output] = a & b
        elseif gate.type == OR
            values[gate.output] = a | b
        elseif gate.type == XOR
            values[gate.output] = a ⊻ b
        elseif gate.type == NOT
            values[gate.output] = 1 - a
        elseif gate.type == BUF
            values[gate.output] = a
        elseif gate.type == NAND
            values[gate.output] = 1 - (a & b)
        elseif gate.type == NOR
            values[gate.output] = 1 - (a | b)
        elseif gate.type == XNOR
            values[gate.output] = 1 - (a ⊻ b)
        end
    end

    # Retornar valores de salida
    return [values[o] for o in circuit.primary_outputs]
end

# ============================================================
# ANÁLISIS DE SENSIBILIDAD Y CARE-SETS
# ============================================================

"""
    forward_influence_cone(circuit::Circuit, signal::Symbol)

Calcula el cono de influencia hacia adelante de una señal.
Retorna el conjunto de señales que pueden ser afectadas por `signal`.
"""
function forward_influence_cone(circuit::Circuit, signal::Symbol)
    cone = Set{Symbol}([signal])
    changed = true

    while changed
        changed = false
        for gate in circuit.gates
            if gate.output ∉ cone
                if any(inp ∈ cone for inp in gate.inputs)
                    push!(cone, gate.output)
                    changed = true
                end
            end
        end
    end

    return cone
end

"""
    compute_care_set(circuit::Circuit, signal::Symbol, spec_func::Function)

Calcula el care-set de una señal: conjunto de entradas donde la señal afecta las salidas.

Implementa el Teorema 2 de la propuesta:
Care(s) = V(I_cone(s)) ∩ V(I_sens)
"""
function compute_care_set(circuit::Circuit, signal::Symbol, spec_func::Function)
    n = length(circuit.primary_inputs)
    care_set = Set{NTuple}()

    # Enumerar todas las entradas posibles
    for bits in Iterators.product(fill(0:1, n)...)
        input_vec = collect(bits)

        # Simular con signal = 0
        out_0 = simulate_circuit(circuit, input_vec; forced=Dict(signal => 0))

        # Simular con signal = 1
        out_1 = simulate_circuit(circuit, input_vec; forced=Dict(signal => 1))

        # Si las salidas difieren, la entrada está en el care-set
        if out_0 != out_1
            push!(care_set, Tuple(input_vec))
        end
    end

    return care_set
end

"""
    compute_dont_care_set(circuit::Circuit, signal::Symbol, spec_func::Function)

Calcula el don't-care set: complemento del care-set.
"""
function compute_dont_care_set(circuit::Circuit, signal::Symbol, spec_func::Function)
    n = length(circuit.primary_inputs)
    care = compute_care_set(circuit, signal, spec_func)

    dc_set = Set{NTuple}()
    for bits in Iterators.product(fill(0:1, n)...)
        punto = Tuple(bits)
        if punto ∉ care
            push!(dc_set, punto)
        end
    end

    return dc_set
end

# ============================================================
# SÍNTESIS DE PATCHES
# ============================================================

"""
    PolynomialGF2

Representación de un polinomio sobre GF(2) en forma ANF (Algebraic Normal Form).
Los monomios se representan como conjuntos de índices de variables.
"""
struct PolynomialGF2
    n_vars::Int
    terms::Set{Set{Int}}  # Cada término es un conjunto de índices
end

function Base.zero(::Type{PolynomialGF2}, n::Int)
    return PolynomialGF2(n, Set{Set{Int}}())
end

function Base.one(::Type{PolynomialGF2}, n::Int)
    return PolynomialGF2(n, Set([Set{Int}()]))  # Constante 1
end

"""
    evaluate_poly_gf2(p::PolynomialGF2, point::NTuple)

Evalúa un polinomio GF(2) en un punto.
"""
function evaluate_poly_gf2(p::PolynomialGF2, point::NTuple)
    result = 0
    for term in p.terms
        val = 1
        for idx in term
            val &= point[idx]
        end
        result ⊻= val
    end
    return result
end

"""
    synthesize_anf_moebius(spec_func::Function, n_vars::Int)

Sintetiza un polinomio sobre GF(2) usando la transformada de Möbius.
Calcula la ANF (Algebraic Normal Form) en O(n × 2^n) tiempo y O(2^n) espacio.
Requiere que el care-set sea el espacio completo {0,1}^n.
"""
function synthesize_anf_moebius(spec_func::Function, n_vars::Int)
    N = 1 << n_vars  # 2^n

    # Paso 1: Construir tabla de verdad
    tt = BitVector(undef, N)
    for i in 0:N-1
        point = Tuple((i >> k) & 1 for k in 0:n_vars-1)
        tt[i+1] = isodd(spec_func(point))
    end

    # Paso 2: Transformada de Möbius (butterfly) para obtener coeficientes ANF
    # a_S = ⊕_{T ⊆ S} f(T)
    anf = copy(tt)
    for i in 0:n_vars-1
        step = 1 << i
        for j in 0:N-1
            if (j >> i) & 1 == 1
                anf[j+1] = xor(anf[j+1], anf[j - step + 1])
            end
        end
    end

    # Paso 3: Convertir coeficientes ANF a PolynomialGF2
    result_terms = Set{Set{Int}}()
    for i in 0:N-1
        if anf[i+1]
            # El índice i codifica el monomio: bit k encendido → variable k+1
            term = Set{Int}()
            for k in 0:n_vars-1
                if (i >> k) & 1 == 1
                    push!(term, k + 1)
                end
            end
            push!(result_terms, term)
        end
    end

    return PolynomialGF2(n_vars, result_terms)
end

"""
    synthesize_patch_gf2(spec_func::Function, care_set::Set, n_vars::Int)

Sintetiza un patch sobre GF(2) usando interpolación de Lagrange.
El patch satisface: patch(v) = spec(v) para todo v ∈ care_set.

Si el care-set es completo (2^n puntos), usa la transformada de Möbius O(n × 2^n).
Si no, usa eliminación gaussiana sobre BitMatrix.

Basado en Teorema 2.8 de Sampathkumar 2025.
"""
function synthesize_patch_gf2(spec_func::Function, care_set::Set, n_vars::Int)
    if isempty(care_set)
        return zero(PolynomialGF2, n_vars)
    end

    # Fast-path: si el care-set es completo, usar transformada de Möbius O(n × 2^n)
    if length(care_set) == (1 << n_vars)
        return synthesize_anf_moebius(spec_func, n_vars)
    end

    # Generar todos los monomios posibles (hasta grado n_vars)
    monomios = [Set{Int}()]  # Constante
    for k in 1:n_vars
        for combo in combinations(1:n_vars, k)
            push!(monomios, Set(combo))
        end
    end

    # Construir sistema de ecuaciones sobre GF(2)
    care_list = collect(care_set)
    m = length(care_list)
    n = length(monomios)

    M = falses(m, n)
    b = falses(m)

    for (i, punto) in enumerate(care_list)
        for (j, mon) in enumerate(monomios)
            # Evaluar monomio en punto
            val = true
            for idx in mon
                val &= (punto[idx] == 1)
            end
            M[i, j] = val
        end
        b[i] = isodd(spec_func(punto))
    end

    # Resolver sistema sobre GF(2) usando eliminación gaussiana
    coeffs = solve_gf2_system(M, b)

    if coeffs === nothing
        error("No existe patch que satisfaga el care-set")
    end

    # Construir polinomio resultado
    result_terms = Set{Set{Int}}()
    for (j, c) in enumerate(coeffs)
        if c == 1
            push!(result_terms, monomios[j])
        end
    end

    return PolynomialGF2(n_vars, result_terms)
end

"""
    solve_gf2_system(M::BitMatrix, b::BitVector)

Resuelve un sistema lineal sobre GF(2) usando eliminación gaussiana.
Usa BitMatrix para minimizar uso de memoria (1 bit por elemento).
"""
function solve_gf2_system(M::BitMatrix, b::BitVector)
    m, n = size(M)
    # Matriz aumentada usando BitMatrix
    aug = hcat(M, b)

    # Eliminación hacia adelante
    pivot_col = 1
    for row in 1:m
        if pivot_col > n
            break
        end

        # Buscar pivote
        pivot_row = nothing
        for i in row:m
            if aug[i, pivot_col]
                pivot_row = i
                break
            end
        end

        if pivot_row === nothing
            pivot_col += 1
            continue
        end

        # Intercambiar filas
        if pivot_row != row
            tmp = aug[row, :] .⊻ false  # copia
            aug[row, :] .= aug[pivot_row, :]
            aug[pivot_row, :] .= tmp
        end

        # Eliminar usando XOR por fila (vectorizado, 64 bits a la vez en BitMatrix)
        row_vec = aug[row, :]
        for i in 1:m
            if i != row && aug[i, pivot_col]
                aug[i, :] .= aug[i, :] .⊻ row_vec
            end
        end

        pivot_col += 1
    end

    # Verificar consistencia y extraer solución
    solution = zeros(Int, n)
    for row in 1:m
        pivot = findfirst(aug[row, 1:n])
        if pivot === nothing
            if aug[row, end]
                return nothing  # Sistema inconsistente
            end
        else
            solution[pivot] = aug[row, end] ? 1 : 0
        end
    end

    return solution
end

# ============================================================
# ALGORITMO ASPA PRINCIPAL
# ============================================================

"""
    ASPA(circuit::Circuit, spec_func::Function, modifiable_signals::Vector{Symbol})

Algoritmo de Síntesis Parcial Algebraica (ASPA).
Encuentra patches para las señales modificables que rectifican el circuito.

Implementa el algoritmo de Sampathkumar 2025 con mejoras de Kaufmann 2025.

# Arguments
- `circuit`: Circuito (posiblemente buggy) a rectificar
- `spec_func`: Función de especificación correcta
- `modifiable_signals`: Señales donde se pueden aplicar patches

# Returns
- `Dict{Symbol, PolynomialGF2}`: Patches para cada señal
"""
function ASPA(circuit::Circuit, spec_func::Function,
             modifiable_signals::Vector{Symbol})

    println("="^60)
    println("ASPA: Síntesis Parcial Algebraica")
    println("="^60)
    println("Circuito: $(circuit.name)")
    println("Entradas: $(length(circuit.primary_inputs))")
    println("Compuertas: $(length(circuit.gates))")
    println("Señales modificables: $modifiable_signals")
    println()

    n = length(circuit.primary_inputs)
    patches = Dict{Symbol, PolynomialGF2}()

    for (i, signal) in enumerate(modifiable_signals)
        println("[$i/$(length(modifiable_signals))] Procesando señal: $signal")

        # Paso 1: Calcular cono de influencia
        cone = forward_influence_cone(circuit, signal)
        println("  Cono de influencia: $(length(cone)) señales")

        # Paso 2: Calcular care-set
        care_set = compute_care_set(circuit, signal, spec_func)
        println("  Care-set: $(length(care_set)) puntos")

        # Paso 3: Calcular don't-care set
        dc_set = compute_dont_care_set(circuit, signal, spec_func)
        println("  Don't-care set: $(length(dc_set)) puntos")

        # Paso 4: Sintetizar patch
        println("  Sintetizando patch...")

        # Función objetivo: valor correcto de la señal según spec
        # Si la señal es una salida primaria, usamos directamente la especificación
        is_primary_output = signal in circuit.primary_outputs
        output_index = is_primary_output ? findfirst(==(signal), circuit.primary_outputs) : nothing

        function target_func(point)
            correct_output = spec_func(point)

            if is_primary_output && output_index !== nothing
                # Para salidas primarias: el patch es directamente el valor de la spec
                return correct_output[output_index]
            else
                # Para señales internas: determinar qué valor produce la salida correcta
                out_0 = simulate_circuit(circuit, collect(point); forced=Dict(signal => 0))
                out_1 = simulate_circuit(circuit, collect(point); forced=Dict(signal => 1))

                if out_0 == collect(correct_output)
                    return 0
                elseif out_1 == collect(correct_output)
                    return 1
                else
                    return 0  # Default
                end
            end
        end

        patch = synthesize_patch_gf2(target_func, care_set, n)
        println("  Patch: $(length(patch.terms)) términos")

        patches[signal] = patch
    end

    println()
    println("="^60)
    println("ASPA completado")
    println("="^60)

    return patches
end

# ============================================================
# VERIFICACIÓN
# ============================================================

"""
    verify_rectification(circuit::Circuit, patches::Dict{Symbol, PolynomialGF2},
                        spec_func::Function)

Verifica que los patches rectifican correctamente el circuito.
"""
function verify_rectification(circuit::Circuit,
                             patches::Dict{Symbol, PolynomialGF2},
                             spec_func::Function)
    n = length(circuit.primary_inputs)
    errors = 0

    for bits in Iterators.product(fill(0:1, n)...)
        input_vec = collect(bits)
        punto = Tuple(bits)

        # Calcular valores forzados de los patches
        forced = Dict{Symbol, Int}()
        for (signal, patch) in patches
            forced[signal] = evaluate_poly_gf2(patch, punto)
        end

        # Simular circuito con patches
        output = simulate_circuit(circuit, input_vec; forced=forced)

        # Comparar con especificación
        expected = collect(spec_func(punto))

        if output != expected
            errors += 1
            if errors <= 3
                println("Error en punto $punto: output=$output, expected=$expected")
            end
        end
    end

    if errors == 0
        println("✓ Verificación exitosa: circuito rectificado correctamente")
        return true
    else
        println("✗ Verificación fallida: $errors errores de $(2^n) casos")
        return false
    end
end

"""
    poly_to_string(p::PolynomialGF2, var_names::Vector{Symbol})

Convierte un polinomio a representación string legible.
"""
function poly_to_string(p::PolynomialGF2, var_names::Vector{Symbol})
    if isempty(p.terms)
        return "0"
    end

    parts = String[]
    for term in p.terms
        if isempty(term)
            push!(parts, "1")
        else
            vars = join([string(var_names[i]) for i in sort(collect(term))], "·")
            push!(parts, vars)
        end
    end

    return join(parts, " ⊕ ")
end

end  # module CircuitAlgebra
