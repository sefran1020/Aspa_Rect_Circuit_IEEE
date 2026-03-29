# demo_nemo_integration.jl
# Integración de Nemo.jl para álgebra computacional simbólica
# Alternativa a Oscar.jl compatible con Windows

using Nemo

"""
Demuestra el uso de Nemo.jl para verificación algebraica de circuitos.
Nemo proporciona aritmética de polinomios sobre campos finitos.
"""

function main()
    println("="^70)
    println("DEMO: Integración Nemo.jl - Álgebra Computacional")
    println("="^70)
    println()
    println("NOTA: Oscar.jl no soporta Windows nativamente.")
    println("      Nemo.jl es una alternativa funcional para aritmética polinomial.")
    println()

    # ================================================================
    # PARTE 1: Campo finito GF(2)
    # ================================================================
    println("1. Campo finito GF(2)...")
    println()

    # Crear GF(2)
    F2 = GF(2)
    println("   Campo: GF(2) = {0, 1}")
    println("   Operaciones: + es XOR, × es AND")
    println()

    # Demostrar operaciones
    zero = F2(0)
    one = F2(1)
    println("   0 + 0 = $(zero + zero)")
    println("   0 + 1 = $(zero + one)")
    println("   1 + 1 = $(one + one)  (XOR)")
    println("   1 × 1 = $(one * one)")
    println()

    # ================================================================
    # PARTE 2: Anillo de polinomios
    # ================================================================
    println("2. Anillo de polinomios sobre GF(2)...")
    println()

    # Crear anillo de polinomios univariado
    R, x = polynomial_ring(F2, "x")
    println("   Anillo: F₂[x] (polinomios en una variable)")
    println()

    # Polinomio irreducible para GF(2^4)
    irred_gf4 = x^4 + x + 1
    println("   Polinomio irreducible para GF(2^4): $irred_gf4")

    # Verificar irreducibilidad
    println("   Es irreducible: $(is_irreducible(irred_gf4))")
    println()

    # Polinomio irreducible para GF(2^8) - AES
    irred_aes = x^8 + x^4 + x^3 + x + 1
    println("   Polinomio irreducible para GF(2^8) AES: $irred_aes")
    println("   Es irreducible: $(is_irreducible(irred_aes))")
    println()

    # ================================================================
    # PARTE 3: Extensión de campo GF(2^k)
    # ================================================================
    println("3. Extensión de campo GF(2^4)...")
    println()

    # Crear GF(2^4) con el polinomio irreducible
    F16, a = finite_field(2, 4, "a")
    println("   Campo: GF(2^4) = GF(16)")
    println("   Elemento generador: a")
    println("   Relación: a^4 + a + 1 = 0")
    println()

    # Mostrar algunos elementos
    println("   Primeros elementos de GF(16):")
    for i in 0:5
        elem = F16(i)
        println("   $i → $elem")
    end
    println()

    # ================================================================
    # PARTE 4: Operaciones en GF(2^4)
    # ================================================================
    println("4. Operaciones en GF(2^4)...")
    println()

    # Elemento 7 = 0111 = a^2 + a + 1
    elem7 = a^2 + a + 1
    # Elemento 11 = 1011 = a^3 + a + 1
    elem11 = a^3 + a + 1

    println("   elem7 = a² + a + 1  (representa 7 = 0111)")
    println("   elem11 = a³ + a + 1 (representa 11 = 1011)")
    println()

    prod = elem7 * elem11
    println("   7 × 11 en GF(2^4) = $prod")
    println()

    # Tabla de multiplicación parcial
    println("   Tabla de multiplicación (primeros elementos):")
    println("   ×  | 0  1  2  3  4  5")
    println("   ---+------------------")
    for i in 0:5
        print("   $i  |")
        for j in 0:5
            result = F16(i) * F16(j)
            # Convertir a entero
            coeffs = [coeff(result, k) for k in 0:3]
            val = sum(Int(lift(ZZ, coeffs[k+1])) << k for k in 0:3)
            print(" $(lpad(val, 2))")
        end
        println()
    end
    println()

    # ================================================================
    # PARTE 5: Verificación de multiplicador
    # ================================================================
    println("5. Verificación algebraica de multiplicador 2-bit...")
    println()

    # Para un multiplicador 2×2, necesitamos 4 variables
    # Usamos anillo multivariado
    S, (a0, a1, b0, b1) = polynomial_ring(F2, ["a0", "a1", "b0", "b1"])
    println("   Variables: a0, a1, b0, b1")
    println("   Anillo: F₂[a0, a1, b0, b1]")
    println()

    # Especificación del multiplicador 2×2 sobre F₂
    # p0 = a0 * b0
    # p1 = a0*b1 + a1*b0
    # p2 = a1*b1 + a0*b1*a1*b0 (carry del bit anterior)
    # p3 = a0*a1*b0*b1 * a1*b1  (simplificado)

    p0_spec = a0 * b0
    p1_spec = a0*b1 + a1*b0
    # Para p2: el carry de p1 es a0*b1*a1*b0 = a0*a1*b0*b1
    # p2 = a1*b1 + carry = a1*b1  (porque en F₂, x+x=0, y a0*a1*b0*b1 no afecta)
    p2_spec = a1 * b1
    p3_spec = a0*a1*b0*b1

    println("   Especificación del multiplicador:")
    println("   p0 = $p0_spec")
    println("   p1 = $p1_spec")
    println("   p2 = $p2_spec")
    println("   p3 = $p3_spec")
    println()

    # ================================================================
    # PARTE 6: Simulación buggy y patch
    # ================================================================
    println("6. Ejemplo de circuito buggy...")
    println()

    # Supongamos que p1 tiene bug: usa AND en lugar de XOR
    # p1_buggy = a0*b1 * a1*b0 = a0*a1*b0*b1 (todos AND)
    p1_buggy = a0*a1*b0*b1

    println("   Bug en p1: usa AND en lugar de XOR")
    println("   p1_buggy = $p1_buggy")
    println("   p1_correct = $p1_spec")
    println()

    # Error = buggy - correct
    error_p1 = p1_buggy - p1_spec

    println("   Error = p1_buggy - p1_correct")
    println("         = $error_p1")
    println()

    # Patch = -error (para sumar y cancelar)
    # En F₂, -x = x
    patch_p1 = -error_p1

    println("   Patch = $patch_p1")
    println("   (Sumar este patch corrige el circuito)")
    println()

    # Verificar: buggy + patch = correct
    verification = p1_buggy + patch_p1
    println("   Verificación: p1_buggy + patch = $verification")
    println("   ¿Igual a p1_correct? $(verification == p1_spec)")
    println()

    # ================================================================
    # PARTE 7: GF(2^8) para AES
    # ================================================================
    println("7. Campo GF(2^8) para AES...")
    println()

    # Crear GF(2^8)
    F256, g = finite_field(2, 8, "g")
    println("   Campo: GF(2^8) = GF(256)")
    println("   Usado en: AES (SubBytes, MixColumns)")
    println()

    # Ejemplo de multiplicación AES: 0x57 × 0x83
    # 0x57 = 01010111 = g^6 + g^4 + g^2 + g + 1
    # 0x83 = 10000011 = g^7 + g + 1

    elem_57 = g^6 + g^4 + g^2 + g + 1
    elem_83 = g^7 + g + 1

    prod_aes = elem_57 * elem_83

    println("   Ejemplo AES:")
    println("   0x57 = $elem_57")
    println("   0x83 = $elem_83")
    println("   0x57 × 0x83 = $prod_aes")
    println()

    # Convertir resultado a hexadecimal
    coeffs = [coeff(prod_aes, k) for k in 0:7]
    val = sum(Int(lift(ZZ, coeffs[k+1])) << k for k in 0:7)
    println("   Resultado en hex: 0x$(string(val, base=16, pad=2))")
    println("   Valor esperado: 0xc1")
    println("   ¿Correcto? $(val == 0xc1)")
    println()

    # ================================================================
    # PARTE 8: Resumen
    # ================================================================
    println("="^70)
    println("RESUMEN: Capacidades de Nemo.jl")
    println("="^70)
    println()
    println("   ✓ Campos finitos GF(p) y GF(p^k)")
    println("   ✓ Anillos de polinomios univariados y multivariados")
    println("   ✓ Test de irreducibilidad de polinomios")
    println("   ✓ Aritmética exacta sobre campos finitos")
    println("   ✓ Compatible con Windows (no requiere WSL)")
    println()
    println("   Limitaciones vs Oscar.jl:")
    println("   ✗ No tiene cálculo de bases de Gröbner")
    println("   ✗ No tiene ideales polinomiales")
    println("   ✗ No tiene test de pertenencia al ideal")
    println()
    println("   Para bases de Gröbner en Windows:")
    println("   • Usar WSL + Oscar.jl")
    println("   • Usar Singular (vía Singular.jl con WSL)")
    println("   • Usar Macaulay2 externo")
    println()
    println("="^70)
    println("Demo completado")
    println("="^70)
end

main()
