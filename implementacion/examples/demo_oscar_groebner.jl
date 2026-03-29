# demo_oscar_groebner.jl
# Bases de Gröbner simbólicas con Oscar.jl
# REQUIERE: WSL (Windows Subsystem for Linux) - No funciona en Windows nativo

using Oscar

"""
Demuestra verificación algebraica de circuitos usando bases de Gröbner.
Este es el enfoque simbólico que escala a circuitos grandes.
"""

function main()
    println("="^70)
    println("DEMO: Bases de Gröbner con Oscar.jl")
    println("="^70)
    println()
    println("Este demo requiere WSL (Linux). Si estás en Windows nativo,")
    println("ejecuta desde WSL: julia demo_oscar_groebner.jl")
    println()

    # ================================================================
    # PARTE 1: Anillo de polinomios sobre GF(2)
    # ================================================================
    println("1. Creando anillo de polinomios sobre GF(2)...")
    println()

    F2 = GF(2)
    println("   Campo base: GF(2) = {0, 1}")
    println()

    # Anillo para multiplicador 2×2
    R, (a0, a1, b0, b1) = polynomial_ring(F2, ["a0", "a1", "b0", "b1"])
    println("   Anillo: $R")
    println("   Variables: a0, a1, b0, b1")
    println()

    # ================================================================
    # PARTE 2: Especificación del multiplicador
    # ================================================================
    println("2. Especificación del multiplicador 2×2...")
    println()

    # Producto: (a1*2 + a0) × (b1*2 + b0) = p3*8 + p2*4 + p1*2 + p0
    p0_spec = a0 * b0
    p1_spec = a0*b1 + a1*b0
    p2_spec = a1*b1
    p3_spec = a0*a1*b0*b1  # Carry de p2 (pero en realidad es 0 para 2×2)

    println("   p0 = $p0_spec")
    println("   p1 = $p1_spec")
    println("   p2 = $p2_spec")
    println("   p3 = $p3_spec")
    println()

    # ================================================================
    # PARTE 3: Ideal del circuito
    # ================================================================
    println("3. Creando ideal del circuito...")
    println()

    # Variables para las salidas del circuito
    S, vars = polynomial_ring(F2, ["a0", "a1", "b0", "b1", "p0", "p1", "p2", "p3"])
    a0, a1, b0, b1, p0, p1, p2, p3 = vars

    # Ideal: relaciones circuito - especificación = 0
    # Si el circuito es correcto, p_i = spec_i
    I_circuit = ideal(S, [
        p0 - a0*b0,
        p1 - (a0*b1 + a1*b0),
        p2 - a1*b1,
        p3 - a0*a1*b0*b1
    ])

    println("   Ideal I_circuit = ⟨")
    for g in gens(I_circuit)
        println("     $g,")
    end
    println("   ⟩")
    println()

    # ================================================================
    # PARTE 4: Base de Gröbner
    # ================================================================
    println("4. Calculando Base de Gröbner...")
    println()

    G = groebner_basis(I_circuit)

    println("   Base de Gröbner:")
    for (i, g) in enumerate(gens(G))
        println("   g$i = $g")
    end
    println()

    # ================================================================
    # PARTE 5: Verificación de circuito buggy
    # ================================================================
    println("5. Verificación de circuito con bug...")
    println()

    # Circuito buggy: p1 usa AND en lugar de XOR
    # p1_buggy = a0*a1*b0*b1 (debería ser a0*b1 + a1*b0)

    # Diferencia entre buggy y correcto
    error_poly = a0*a1*b0*b1 - (a0*b1 + a1*b0)

    println("   Bug: p1 usa AND en lugar de XOR")
    println("   p1_buggy = a0·a1·b0·b1")
    println("   p1_correct = a0·b1 + a1·b0")
    println()
    println("   Error = $error_poly")
    println()

    # Verificar si el error está en el ideal (si es 0, el circuito es correcto)
    remainder = reduce(error_poly, gens(G))
    println("   Reducción módulo base de Gröbner: $remainder")
    println()

    if iszero(remainder)
        println("   ✓ El circuito es correcto (error reduce a 0)")
    else
        println("   ✗ El circuito tiene bug (error no reduce a 0)")
        println("   El patch necesario es: $(-remainder)")
    end
    println()

    # ================================================================
    # PARTE 6: Ideal booleano
    # ================================================================
    println("6. Ideal booleano (x² = x en GF(2))...")
    println()

    # En GF(2), automáticamente x² = x, pero lo mostramos explícitamente
    I_bool = ideal(S, [x^2 - x for x in vars])

    println("   I_bool = ⟨x² - x : x ∈ variables⟩")
    println("   (En GF(2) esto siempre se satisface)")
    println()

    # ================================================================
    # PARTE 7: Ejemplo con GF(2^4)
    # ================================================================
    println("7. Campo GF(2^4) para criptografía...")
    println()

    F16 = GF(2, 4)
    println("   Campo: GF(2^4) = GF(16)")
    println("   Polinomio primitivo usado por Oscar")
    println()

    # Crear anillo sobre GF(2) para verificar irreducibilidad
    R2, t = polynomial_ring(F2, "t")

    # Verificar polinomio irreducible sobre GF(2)
    irred = t^4 + t + 1
    println("   t^4 + t + 1 es irreducible sobre GF(2): $(is_irreducible(irred))")
    println()

    # Operaciones en GF(16)
    a_elem = F16(7)   # 0111
    b_elem = F16(11)  # 1011
    prod = a_elem * b_elem

    println("   7 × 11 en GF(16) = $prod")
    println()

    # ================================================================
    # PARTE 8: Ventajas del enfoque simbólico
    # ================================================================
    println("="^70)
    println("VENTAJAS DEL ENFOQUE SIMBÓLICO (Oscar.jl)")
    println("="^70)
    println()
    println("   ✓ No requiere enumeración exhaustiva")
    println("   ✓ Escala a circuitos con >16 entradas")
    println("   ✓ Pruebas de equivalencia formales")
    println("   ✓ Síntesis de patches algebraicos")
    println("   ✓ Manejo de don't-cares algebraico")
    println()
    println("   Comparación:")
    println("   • Enfoque exhaustivo: O(2^n) - límite ~14 entradas")
    println("   • Enfoque Gröbner: polinomial en tamaño del circuito")
    println()
    println("   Aplicaciones:")
    println("   • Multiplicadores GF(2^8) para AES")
    println("   • Circuitos ISCAS'85 completos")
    println("   • Verificación de datapaths aritméticos")
    println()
    println("="^70)
    println("Demo completado")
    println("="^70)
end

main()
