#!/usr/bin/env julia
"""
column_multiplier.jl
Verificación Columnar de Multiplicadores (Kaufmann 2020)

Técnica clave: En lugar de verificar todo el multiplicador (2^2n puntos),
verificamos cada columna de salida independientemente.

Para un multiplicador n×n:
- Salidas: p[0..2n-1]
- Columna k: pk depende de productos parciales + carries

Complejidad: O(n × 2^k) donde k << 2n
"""

using Printf
using LinearAlgebra
import Combinatorics: combinations

# ============================================================
# Configuración
# ============================================================

println("="^70)
println("FASE 2: Verificación Columnar de Multiplicadores")
println("="^70)

CUDA_AVAILABLE = false
try
    using CUDA
    global CUDA_AVAILABLE = CUDA.functional()
    if CUDA_AVAILABLE
        println("✓ CUDA disponible: $(CUDA.name(CUDA.device()))")
    end
catch
    println("⚠ CUDA no disponible, usando CPU")
end

# ============================================================
# Estructuras para Multiplicador Columnar
# ============================================================

"""
Representa una columna del multiplicador.
Cada columna k tiene:
- Productos parciales: {ai·bj : i+j=k}
- Carry de entrada (de columna k-1)
- Suma parcial y carry de salida
"""
struct MultiplierColumn
    index::Int              # Índice de la columna (0, 1, ..., 2n-2)
    partial_products::Vector{Tuple{Int,Int}}  # [(i,j)] donde ai·bj contribuye
    n_bits::Int             # Tamaño del multiplicador
end

"""Genera las columnas de un multiplicador n×n"""
function generate_multiplier_columns(n::Int)
    columns = MultiplierColumn[]

    for k in 0:(2*n - 2)
        # Productos parciales que contribuyen a columna k
        pp = Tuple{Int,Int}[]
        for i in 0:(n-1)
            j = k - i
            if 0 <= j < n
                push!(pp, (i, j))
            end
        end
        push!(columns, MultiplierColumn(k, pp, n))
    end

    return columns
end

"""Muestra estructura del multiplicador"""
function show_multiplier_structure(n::Int)
    columns = generate_multiplier_columns(n)

    println("\nEstructura del multiplicador $(n)×$(n):")
    println("─"^50)

    for col in columns
        pp_str = join(["a$(p[1])·b$(p[2])" for p in col.partial_products], " + ")
        @printf("  p%d = %s\n", col.index, pp_str)
    end
    println("─"^50)
end

# ============================================================
# Verificación Columnar
# ============================================================

"""
Verifica una columna específica del multiplicador.
Retorna: (correcto::Bool, errores::Vector)
"""
function verify_column(col::MultiplierColumn, buggy_circuit_func, n::Int)
    k = col.index
    n_pp = length(col.partial_products)

    # Para la columna k, necesitamos verificar:
    # pk = sum(ai·bj para (i,j) en partial_products) + carry_in
    # También genera carry_out para la siguiente columna

    # Variables relevantes para esta columna:
    # - Bits de a y b que participan en productos parciales
    # - Carry de entrada (si k > 0)

    relevant_a = unique([p[1] for p in col.partial_products])
    relevant_b = unique([p[2] for p in col.partial_products])

    n_relevant = length(relevant_a) + length(relevant_b)

    # Para columnas con carry, necesitamos considerar el carry también
    # Simplificación: verificamos con todas las combinaciones de carry

    errors = Tuple{Vector{Int}, Int, Int}[]  # (inputs, expected, got)

    # Número de puntos a verificar
    n_points = 2^n_relevant
    if k > 0
        n_points *= 2  # carry_in puede ser 0 o 1
    end

    for idx in 0:(n_points - 1)
        # Decodificar índice a bits
        a_bits = zeros(Int, n)
        b_bits = zeros(Int, n)

        bit_idx = 0
        for ai in relevant_a
            a_bits[ai + 1] = (idx >> bit_idx) & 1
            bit_idx += 1
        end
        for bi in relevant_b
            b_bits[bi + 1] = (idx >> bit_idx) & 1
            bit_idx += 1
        end

        carry_in = k > 0 ? (idx >> bit_idx) & 1 : 0

        # Calcular valor esperado de pk
        sum_pp = carry_in
        for (i, j) in col.partial_products
            sum_pp += a_bits[i + 1] * b_bits[j + 1]
        end
        expected_pk = sum_pp & 1  # Bit de salida
        expected_carry = sum_pp >> 1  # Carry para siguiente columna

        # Obtener valor del circuito buggy
        got_pk = buggy_circuit_func(a_bits, b_bits, k, carry_in)

        if got_pk != expected_pk
            push!(errors, (vcat(a_bits, b_bits), expected_pk, got_pk))
        end
    end

    return length(errors) == 0, errors
end

"""
Verifica todas las columnas del multiplicador.
Retorna: Dict con resultados por columna
"""
function verify_multiplier_columnwise(n::Int, buggy_circuit_func)
    columns = generate_multiplier_columns(n)
    results = Dict{Int, NamedTuple}()

    println("\nVerificación columnar:")
    println("─"^50)

    total_errors = 0

    for col in columns
        t0 = time()
        correct, errors = verify_column(col, buggy_circuit_func, n)
        t_elapsed = time() - t0

        n_pp = length(col.partial_products)
        status = correct ? "✓" : "✗ ($(length(errors)) errores)"

        @printf("  Columna %2d: %2d productos parciales, %s, %.1f ms\n",
                col.index, n_pp, status, t_elapsed * 1000)

        results[col.index] = (
            correct = correct,
            n_errors = length(errors),
            errors = errors,
            time = t_elapsed
        )

        total_errors += length(errors)
    end

    println("─"^50)
    @printf("Total: %d columnas, %d errores\n", length(columns), total_errors)

    return results
end

# ============================================================
# Simulador de Multiplicador con Bug
# ============================================================

"""
Crea un multiplicador n×n con un bug en una columna específica.
Bug: En la columna bug_col, usa AND en lugar de XOR para sumar productos parciales.
"""
function create_buggy_multiplier(n::Int, bug_col::Int)
    columns = generate_multiplier_columns(n)

    function buggy_mult(a_bits, b_bits, col_idx, carry_in)
        col = columns[col_idx + 1]

        # Calcular productos parciales
        products = [a_bits[i + 1] * b_bits[j + 1] for (i, j) in col.partial_products]

        if col_idx == bug_col
            # BUG: usar AND para combinar productos en lugar de XOR
            if length(products) >= 2
                result = products[1]
                for p in products[2:end]
                    result &= p  # BUG: debería ser XOR
                end
                result = (result + carry_in) & 1
            else
                result = (sum(products) + carry_in) & 1
            end
        else
            # Correcto: XOR de todos los productos + carry
            result = (sum(products) + carry_in) & 1
        end

        return result
    end

    return buggy_mult
end

"""Multiplicador correcto para referencia"""
function correct_multiplier(n::Int)
    function mult(a_bits, b_bits)
        a = sum(a_bits[i] << (i-1) for i in 1:n)
        b = sum(b_bits[i] << (i-1) for i in 1:n)
        return a * b
    end
    return mult
end

# ============================================================
# Síntesis de Patch Columnar
# ============================================================

"""
Sintetiza un patch para una columna específica usando el care-set.
"""
function synthesize_column_patch(col::MultiplierColumn, errors, n::Int)
    if isempty(errors)
        return "1"  # Sin errores, patch trivial
    end

    # Variables relevantes para esta columna
    relevant_a = unique([p[1] for p in col.partial_products])
    relevant_b = unique([p[2] for p in col.partial_products])

    n_vars = length(relevant_a) + length(relevant_b)
    if col.index > 0
        n_vars += 1  # carry_in
    end

    # Construir care-set
    care_inputs = zeros(UInt8, length(errors), n_vars)
    care_values = zeros(UInt8, length(errors))

    for (i, (inputs, expected, got)) in enumerate(errors)
        idx = 1
        for ai in relevant_a
            care_inputs[i, idx] = inputs[ai + 1]
            idx += 1
        end
        for bi in relevant_b
            care_inputs[i, idx] = inputs[n + bi + 1]
            idx += 1
        end
        # carry_in ya está implícito en el error
        care_values[i] = expected
    end

    # Síntesis usando Gauss F2
    patch = synthesize_patch_gauss(care_inputs, care_values, n_vars)

    return patch
end

"""Eliminación Gaussiana sobre F2 para síntesis de patch"""
function synthesize_patch_gauss(care_inputs::Matrix{UInt8}, care_values::Vector{UInt8}, n_vars::Int)
    n_care = size(care_inputs, 1)

    if n_care == 0
        return "0"
    end

    # Generar monomios hasta grado 2
    max_degree = min(2, n_vars)
    monomials = Vector{Vector{Int}}()
    push!(monomials, Int[])  # Constante

    for d in 1:max_degree
        for vars_combo in combinations(1:n_vars, d)
            push!(monomials, collect(vars_combo))
        end
    end

    n_mono = length(monomials)

    # Limitar puntos
    if n_care > n_mono * 2
        indices = rand(1:n_care, n_mono * 2)
        care_inputs = care_inputs[indices, :]
        care_values = care_values[indices]
        n_care = length(indices)
    end

    # Matriz de Vandermonde
    M = zeros(UInt8, n_care, n_mono)
    for i in 1:n_care
        for j in 1:n_mono
            vars = monomials[j]
            if isempty(vars)
                M[i, j] = 1
            else
                val = UInt8(1)
                for v in vars
                    val &= care_inputs[i, v]
                end
                M[i, j] = val
            end
        end
    end

    # Eliminación Gaussiana
    A = hcat(M, care_values)
    n_rows, n_cols = size(A)

    pivot_row = 1
    pivot_cols = Int[]

    for col in 1:(n_cols-1)
        found = false
        for row in pivot_row:n_rows
            if A[row, col] == 1
                A[[pivot_row, row], :] = A[[row, pivot_row], :]
                found = true
                break
            end
        end

        if !found
            continue
        end

        push!(pivot_cols, col)

        for row in 1:n_rows
            if row != pivot_row && A[row, col] == 1
                A[row, :] .⊻= A[pivot_row, :]
            end
        end

        pivot_row += 1
    end

    # Extraer términos
    terms = String[]
    for (i, col) in enumerate(pivot_cols)
        if A[i, end] == 1
            vars = monomials[col]
            if isempty(vars)
                push!(terms, "1")
            else
                push!(terms, join(["x$v" for v in vars], "·"))
            end
        end
    end

    return isempty(terms) ? "0" : join(terms, " ⊕ ")
end

# ============================================================
# Demo Principal
# ============================================================

function demo_column_verification()
    println("\n" * "="^70)
    println("DEMO: Verificación Columnar")
    println("="^70)

    results = []

    for n in [4, 6, 8]
        println("\n" * "─"^70)
        @printf("Multiplicador %d×%d (%d salidas)\n", n, n, 2*n - 1)
        println("─"^70)

        # Mostrar estructura
        if n <= 4
            show_multiplier_structure(n)
        end

        # Crear multiplicador con bug en columna n÷2
        bug_col = n ÷ 2
        @printf("\nBug insertado en columna %d\n", bug_col)

        buggy_mult = create_buggy_multiplier(n, bug_col)

        t0 = time()

        # Verificar columnas
        col_results = verify_multiplier_columnwise(n, buggy_mult)

        # Encontrar columna con errores
        for (col_idx, res) in col_results
            if !res.correct
                println("\nSintetizando patch para columna $col_idx...")
                columns = generate_multiplier_columns(n)
                patch = synthesize_column_patch(columns[col_idx + 1], res.errors, n)
                @printf("  Patch: %s\n", patch)
            end
        end

        t_total = time() - t0

        # Comparar con verificación exhaustiva
        n_exhaustive = 2^(2*n)
        n_columnar = sum(2^(length(col.partial_products) + (col.index > 0 ? 1 : 0))
                        for col in generate_multiplier_columns(n))

        @printf("\nComparación de complejidad:\n")
        @printf("  Exhaustiva: 2^%d = %s puntos\n", 2*n,
                n_exhaustive >= 1_000_000 ? "$(n_exhaustive ÷ 1_000_000)M" : "$n_exhaustive")
        @printf("  Columnar:   %d puntos (%.1fx reducción)\n",
                n_columnar, n_exhaustive / n_columnar)
        @printf("  Tiempo: %.2f s\n", t_total)

        push!(results, (n=n, time=t_total, reduction=n_exhaustive / n_columnar))
    end

    # Resumen
    println("\n" * "="^70)
    println("RESUMEN")
    println("="^70)

    @printf("\n%6s %15s %15s %12s\n", "n×n", "Exhaustiva", "Columnar", "Reducción")
    println("-"^55)
    for r in results
        n_exh = 2^(2*r.n)
        @printf("%4d×%d %15s %15d %12.0fx\n",
                r.n, r.n,
                n_exh >= 1_000_000 ? "$(n_exh ÷ 1_000_000)M" : "$n_exh",
                Int(n_exh / r.reduction),
                r.reduction)
    end

    return results
end

# ============================================================
# Main
# ============================================================

if abspath(PROGRAM_FILE) == @__FILE__
    results = demo_column_verification()

    println("\n" * "="^70)
    println("FASE 2: Verificación Columnar Completada")
    println("="^70)
    println("""
Ventajas de la técnica columnar:
  ✓ Reducción exponencial de complejidad
  ✓ Cada columna se verifica independientemente
  ✓ Patches localizados por columna
  ✓ Escalable a multiplicadores grandes

Aplicabilidad:
  • Multiplicadores enteros
  • Multiplicadores GF(2^k)
  • Circuitos con estructura regular

Próximos pasos:
  • Integrar con CUDA para columnas grandes
  • Combinar con SAT para patches complejos
  • Aplicar a multiplicador 16×16
""")
end
