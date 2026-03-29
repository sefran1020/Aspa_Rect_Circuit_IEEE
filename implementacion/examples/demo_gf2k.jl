# demo_gf2k.jl
# Demostración del módulo GF2kArithmetic
# Aritmética en campos de Galois para verificación criptográfica

include("../src/GF2kArithmetic.jl")
using .GF2kArithmetic

function main()
    println("="^70)
    println("DEMO: Aritmética en Campos de Galois GF(2^k)")
    println("="^70)
    println()

    # =========================================================
    # 1. GF(2^4) - Campo pequeño para demostración
    # =========================================================
    println("1. Campo GF(2^4) = GF(16)")
    println("="^50)
    println()

    gf16 = GF2k(4)
    println("   Polinomio irreducible: x⁴ + x + 1")
    println("   Orden: $(gf16.order) elementos no-cero")
    println()

    # Operaciones básicas
    a = GF2kElement(5, gf16)   # 5 = 0101 = x² + 1
    b = GF2kElement(3, gf16)   # 3 = 0011 = x + 1

    println("   Elementos de ejemplo:")
    println("   a = 5 = $(element_to_polynomial_string(a))")
    println("   b = 3 = $(element_to_polynomial_string(b))")
    println()

    println("   Operaciones:")
    println("   a + b = $(element_to_polynomial_string(a + b)) = $((a + b).value)")
    println("   a × b = $(element_to_polynomial_string(a * b)) = $((a * b).value)")
    println("   a⁻¹   = $(element_to_polynomial_string(gf_inv(a))) = $(gf_inv(a).value)")
    println("   a / b = $(element_to_polynomial_string(a / b)) = $((a / b).value)")
    println()

    # Verificar inverso
    println("   Verificación: a × a⁻¹ = $((a * gf_inv(a)).value) (debe ser 1)")
    println()

    # Tabla de multiplicación parcial
    println("   Tabla de multiplicación (parcial):")
    println("     ×  |  1   2   3   4   5")
    println("   ----+--------------------")
    for i in 1:5
        row = "    $(i)  |"
        for j in 1:5
            ei = GF2kElement(i, gf16)
            ej = GF2kElement(j, gf16)
            prod = (ei * ej).value
            row *= "  $(lpad(prod, 2))"
        end
        println(row)
    end
    println()

    # =========================================================
    # 2. GF(2^8) - Campo AES
    # =========================================================
    println()
    println("2. Campo GF(2^8) = GF(256) - Campo AES")
    println("="^50)
    println()

    gf256 = GF2k(8)
    println("   Polinomio irreducible: x⁸ + x⁴ + x³ + x + 1")
    println("   Orden: $(gf256.order) elementos no-cero")
    println()

    # Ejemplo con bytes
    x = GF2kElement(0x57, gf256)  # Ejemplo del estándar AES
    y = GF2kElement(0x83, gf256)

    println("   Ejemplo (del estándar AES):")
    println("   x = 0x57 = $(bitstring(UInt8(0x57)))")
    println("   y = 0x83 = $(bitstring(UInt8(0x83)))")
    println()
    println("   x × y = 0x$(string((x * y).value, base=16, pad=2))")
    println("   x⁻¹   = 0x$(string(gf_inv(x).value, base=16, pad=2))")
    println()

    # =========================================================
    # 3. AES S-Box
    # =========================================================
    println()
    println("3. AES S-Box (SubBytes)")
    println("="^50)
    println()

    println("   S-Box = Inversión en GF(2^8) + Transformación Afín")
    println()

    # Algunos valores conocidos de la S-Box
    test_vals = [0x00, 0x01, 0x10, 0x53, 0x7f, 0xff]
    known_sbox = [0x63, 0x7c, 0xca, 0xed, 0xd2, 0x16]

    println("   Verificación de valores conocidos:")
    println("   Input  | S-Box | Esperado | Match")
    println("   -------+-------+----------+------")

    all_correct = true
    for (input, expected) in zip(test_vals, known_sbox)
        result = aes_sbox(UInt8(input))
        match = result == expected ? "✓" : "✗"
        if result != expected
            all_correct = false
        end
        println("   0x$(string(input, base=16, pad=2))  | 0x$(string(result, base=16, pad=2)) |   0x$(string(expected, base=16, pad=2))  |  $match")
    end
    println()

    # Tabla S-Box parcial
    println("   Tabla S-Box (primeras 2 filas):")
    println("        0  1  2  3  4  5  6  7  8  9  a  b  c  d  e  f")
    for row in 0:1
        line = "   $(row)x |"
        for col in 0:15
            input = row * 16 + col
            output = aes_sbox(UInt8(input))
            line *= " $(string(output, base=16, pad=2))"
        end
        println(line)
    end
    println()

    # Verificar que S-Box es biyectiva
    sbox_outputs = Set{UInt8}()
    for i in 0:255
        push!(sbox_outputs, aes_sbox(UInt8(i)))
    end
    println("   S-Box es biyectiva: $(length(sbox_outputs) == 256 ? "✓ Sí" : "✗ No")")
    println()

    # =========================================================
    # 4. Elemento Primitivo y Tablas de Logaritmos
    # =========================================================
    println()
    println("4. Elemento Primitivo y Tablas de Logaritmos")
    println("="^50)
    println()

    g = primitive_element(gf16)
    println("   Elemento primitivo de GF(16): $(g.value)")
    println()

    println("   Potencias del generador:")
    current = GF2kElement(1, gf16)
    print("   ")
    for i in 0:15
        print("g^$i=$(current.value) ")
        current = current * g
        if i == 7
            println()
            print("   ")
        end
    end
    println()
    println()

    # Generar tablas de logaritmos
    log_table, antilog_table = generate_log_tables(gf16)
    println("   Tabla de logaritmos (base g):")
    println("   elem: log")
    for i in 1:15
        println("     $(lpad(i, 2)): $(log_table[i+1])")
    end
    println()

    # =========================================================
    # 5. Verificación de Multiplicador
    # =========================================================
    println()
    println("5. Verificación de Multiplicador GF")
    println("="^50)
    println()

    # Multiplicador correcto
    function correct_mult_gf4(a_bits, b_bits)
        gf = GF2k(4)
        a = bits_to_element(a_bits, gf)
        b = bits_to_element(b_bits, gf)
        c = a * b
        element_to_bits(c)
    end

    # Multiplicador buggy (usa XOR simple en lugar de reducción)
    function buggy_mult_gf4(a_bits, b_bits)
        gf = GF2k(4)
        a_val = sum(a_bits[i] << (i-1) for i in 1:4)
        b_val = sum(b_bits[i] << (i-1) for i in 1:4)
        # Bug: multiplicación entera sin reducción módulo polinomio
        c_val = (a_val * b_val) % 16  # Módulo 16 en lugar de reducción GF
        [(c_val >> i) & 1 for i in 0:3]
    end

    println("   Verificando multiplicador correcto...")
    is_correct = verify_gf_multiplier(correct_mult_gf4, gf16)
    println("   Resultado: $(is_correct ? "✓ CORRECTO" : "✗ INCORRECTO")")
    println()

    println("   Verificando multiplicador buggy...")
    is_buggy = verify_gf_multiplier(buggy_mult_gf4, gf16)
    println("   Resultado: $(is_buggy ? "✓ CORRECTO" : "✗ INCORRECTO (como esperado)")")
    println()

    # Mostrar diferencias
    println("   Ejemplos de diferencia:")
    println("   a × b | Correcto | Buggy")
    println("   ------+----------+------")
    examples = [(3, 5), (7, 11), (15, 15)]
    for (a, b) in examples
        a_bits = [(a >> i) & 1 for i in 0:3]
        b_bits = [(b >> i) & 1 for i in 0:3]

        correct_bits = correct_mult_gf4(a_bits, b_bits)
        buggy_bits = buggy_mult_gf4(a_bits, b_bits)

        correct_val = sum(correct_bits[i] << (i-1) for i in 1:4)
        buggy_val = sum(buggy_bits[i] << (i-1) for i in 1:4)

        status = correct_val == buggy_val ? "" : " ✗"
        println("   $(lpad(a,2)) × $(lpad(b,2)) |    $(lpad(correct_val,2))    |  $(lpad(buggy_val,2))$status")
    end
    println()

    # =========================================================
    # Resumen
    # =========================================================
    println()
    println("="^70)
    println("RESUMEN")
    println("="^70)
    println()
    println("   Módulo GF2kArithmetic implementa:")
    println("   ✓ Campos GF(2^k) para k = 2..16")
    println("   ✓ Operaciones: +, ×, ⁻¹, ^, /")
    println("   ✓ Polinomios irreducibles estándar")
    println("   ✓ AES S-Box (inversión + transformación afín)")
    println("   ✓ Elementos primitivos y tablas de logaritmos")
    println("   ✓ Verificación de multiplicadores GF")
    println()
    println("   Aplicaciones:")
    println("   • Verificación de circuitos AES")
    println("   • Verificación de códigos Reed-Solomon")
    println("   • Criptografía de curvas elípticas")
    println()
end

main()
