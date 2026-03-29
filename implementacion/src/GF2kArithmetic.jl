# GF2kArithmetic.jl
# Aritmética sobre campos de Galois GF(2^k)
# Para verificación de circuitos criptográficos (AES, etc.)
#
# Basado en: Ito et al. 2021, Su et al. 2018

module GF2kArithmetic

export GF2k, GF2kElement
export gf_add, gf_mul, gf_inv, gf_pow, gf_div
export irreducible_poly, primitive_element
export element_to_bits, bits_to_element
export aes_sbox, aes_inv_sbox, generate_aes_sbox_table
export verify_gf_multiplier
export element_to_polynomial_string, generate_log_tables

# ============================================================
# POLINOMIOS IRREDUCIBLES ESTÁNDAR
# ============================================================

"""
Polinomios irreducibles estándar para GF(2^k).
Representados como enteros donde el bit i corresponde al coeficiente de x^i.
"""
const IRREDUCIBLE_POLYS = Dict{Int, UInt64}(
    2 => 0b111,           # x² + x + 1
    3 => 0b1011,          # x³ + x + 1
    4 => 0b10011,         # x⁴ + x + 1
    5 => 0b100101,        # x⁵ + x² + 1
    6 => 0b1000011,       # x⁶ + x + 1
    7 => 0b10000011,      # x⁷ + x + 1
    8 => 0b100011011,     # x⁸ + x⁴ + x³ + x + 1 (AES)
    9 => 0b1000010001,    # x⁹ + x⁴ + 1
    10 => 0b10000001001,  # x¹⁰ + x³ + 1
    11 => 0b100000000101, # x¹¹ + x² + 1
    12 => 0b1000001010011,# x¹² + x⁶ + x⁴ + x + 1
    16 => 0b10001000000001011, # x¹⁶ + x¹² + x³ + x + 1
)

"""
    irreducible_poly(k::Int) -> UInt64

Retorna el polinomio irreducible estándar para GF(2^k).
"""
function irreducible_poly(k::Int)
    if haskey(IRREDUCIBLE_POLYS, k)
        return IRREDUCIBLE_POLYS[k]
    else
        error("No hay polinomio irreducible predefinido para GF(2^$k)")
    end
end

# ============================================================
# ESTRUCTURA DEL CAMPO
# ============================================================

"""
    GF2k

Representa el campo finito GF(2^k).
"""
struct GF2k
    k::Int                    # Extensión del campo
    modulus::UInt64          # Polinomio irreducible
    order::UInt64            # 2^k - 1 (orden del grupo multiplicativo)

    function GF2k(k::Int)
        if k < 1 || k > 16
            error("k debe estar entre 1 y 16")
        end
        modulus = irreducible_poly(k)
        order = (UInt64(1) << k) - 1
        new(k, modulus, order)
    end
end

"""
    GF2kElement

Elemento del campo GF(2^k).
"""
struct GF2kElement
    value::UInt64
    field::GF2k

    function GF2kElement(value::Integer, field::GF2k)
        # Reducir módulo 2^k
        mask = (UInt64(1) << field.k) - 1
        new(UInt64(value) & mask, field)
    end
end

# Mostrar elementos de forma legible
function Base.show(io::IO, e::GF2kElement)
    print(io, "GF(2^$(e.field.k))[$(e.value)]")
end

# ============================================================
# OPERACIONES BÁSICAS
# ============================================================

"""
    gf_add(a::GF2kElement, b::GF2kElement) -> GF2kElement

Suma en GF(2^k): XOR de coeficientes.
"""
function gf_add(a::GF2kElement, b::GF2kElement)
    @assert a.field.k == b.field.k "Campos incompatibles"
    GF2kElement(a.value ⊻ b.value, a.field)
end

# Operador sobrecargado
Base.:+(a::GF2kElement, b::GF2kElement) = gf_add(a, b)
Base.:-(a::GF2kElement, b::GF2kElement) = gf_add(a, b)  # En GF(2^k), + = -

"""
    gf_mul(a::GF2kElement, b::GF2kElement) -> GF2kElement

Multiplicación en GF(2^k) usando reducción polinomial.
"""
function gf_mul(a::GF2kElement, b::GF2kElement)
    @assert a.field.k == b.field.k "Campos incompatibles"

    field = a.field
    result = UInt64(0)
    av = a.value
    bv = b.value
    modulus = field.modulus
    k = field.k

    # Multiplicación polinomial con reducción
    while bv != 0
        if (bv & 1) != 0
            result ⊻= av
        end
        bv >>= 1
        av <<= 1
        # Reducir si el grado excede k-1
        if (av & (UInt64(1) << k)) != 0
            av ⊻= modulus
        end
    end

    GF2kElement(result, field)
end

Base.:*(a::GF2kElement, b::GF2kElement) = gf_mul(a, b)

"""
    gf_pow(a::GF2kElement, n::Integer) -> GF2kElement

Exponenciación en GF(2^k) usando cuadrados repetidos.
"""
function gf_pow(a::GF2kElement, n::Integer)
    if n == 0
        return GF2kElement(1, a.field)
    end
    if n < 0
        a = gf_inv(a)
        n = -n
    end

    result = GF2kElement(1, a.field)
    base = a

    while n > 0
        if (n & 1) != 0
            result = result * base
        end
        base = base * base
        n >>= 1
    end

    result
end

Base.:^(a::GF2kElement, n::Integer) = gf_pow(a, n)

"""
    gf_inv(a::GF2kElement) -> GF2kElement

Inverso multiplicativo en GF(2^k).
Usa el teorema de Fermat: a^(-1) = a^(2^k - 2)
"""
function gf_inv(a::GF2kElement)
    if a.value == 0
        error("No existe inverso de cero")
    end
    # a^(-1) = a^(2^k - 2) en GF(2^k)
    gf_pow(a, a.field.order - 1)
end

"""
    gf_div(a::GF2kElement, b::GF2kElement) -> GF2kElement

División en GF(2^k).
"""
function gf_div(a::GF2kElement, b::GF2kElement)
    a * gf_inv(b)
end

Base.:/(a::GF2kElement, b::GF2kElement) = gf_div(a, b)

# ============================================================
# CONVERSIONES
# ============================================================

"""
    element_to_bits(e::GF2kElement) -> Vector{Int}

Convierte un elemento a su representación en bits.
"""
function element_to_bits(e::GF2kElement)
    bits = zeros(Int, e.field.k)
    v = e.value
    for i in 1:e.field.k
        bits[i] = v & 1
        v >>= 1
    end
    bits
end

"""
    bits_to_element(bits::Vector{Int}, field::GF2k) -> GF2kElement

Convierte bits a un elemento del campo.
"""
function bits_to_element(bits::Vector{Int}, field::GF2k)
    value = UInt64(0)
    for i in 1:min(length(bits), field.k)
        if bits[i] != 0
            value |= (UInt64(1) << (i-1))
        end
    end
    GF2kElement(value, field)
end

"""
    primitive_element(field::GF2k) -> GF2kElement

Encuentra un elemento primitivo (generador) del campo.
"""
function primitive_element(field::GF2k)
    # Para la mayoría de los polinomios irreducibles estándar,
    # x (representado como 2) es un elemento primitivo
    candidate = GF2kElement(2, field)

    # Verificar que genera todo el grupo
    order = field.order
    if gf_pow(candidate, order).value == 1
        # Verificar que no es de orden menor
        for d in [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31]
            if order % d == 0
                if gf_pow(candidate, order ÷ d).value == 1
                    # Buscar otro candidato
                    for v in 3:field.order
                        candidate = GF2kElement(v, field)
                        is_primitive = true
                        for d2 in [2, 3, 5, 7, 11, 13]
                            if order % d2 == 0 && gf_pow(candidate, order ÷ d2).value == 1
                                is_primitive = false
                                break
                            end
                        end
                        if is_primitive && gf_pow(candidate, order).value == 1
                            return candidate
                        end
                    end
                end
            end
        end
    end

    candidate
end

# ============================================================
# AES S-BOX
# ============================================================

"""
    aes_affine_transform(b::UInt8) -> UInt8

Transformación afín de AES sobre GF(2).
b'[i] = b[i] ⊕ b[(i+4)%8] ⊕ b[(i+5)%8] ⊕ b[(i+6)%8] ⊕ b[(i+7)%8] ⊕ c[i]
donde c = 0x63 = 01100011
"""
function aes_affine_transform(b::UInt8)
    result = UInt8(0)
    c = UInt8(0x63)

    for i in 0:7
        # Extraer bits en las posiciones requeridas
        bit_i   = (b >> i) & 1
        bit_i4  = (b >> ((i + 4) % 8)) & 1
        bit_i5  = (b >> ((i + 5) % 8)) & 1
        bit_i6  = (b >> ((i + 6) % 8)) & 1
        bit_i7  = (b >> ((i + 7) % 8)) & 1
        c_i     = (c >> i) & 1

        # XOR de todos los bits
        new_bit = bit_i ⊻ bit_i4 ⊻ bit_i5 ⊻ bit_i6 ⊻ bit_i7 ⊻ c_i
        result |= (new_bit << i)
    end

    result
end

"""
    aes_sbox(input::UInt8) -> UInt8

Calcula la S-Box de AES: inversión en GF(2^8) + transformación afín.
"""
function aes_sbox(input::UInt8)
    gf8 = GF2k(8)

    if input == 0
        # Caso especial: inv(0) se define como 0
        inv_val = UInt8(0)
    else
        elem = GF2kElement(input, gf8)
        inv_elem = gf_inv(elem)
        inv_val = UInt8(inv_elem.value)
    end

    aes_affine_transform(inv_val)
end

"""
    aes_inv_sbox(input::UInt8) -> UInt8

Calcula la S-Box inversa de AES.
"""
function aes_inv_sbox(input::UInt8)
    # Inverso de la transformación afín
    b = input
    result = UInt8(0)
    for i in 0:7
        bit = 0
        # Matriz inversa
        for j in [0, 2, 5, 7]  # Posiciones de 1s en la matriz inversa
            if ((b >> ((i + j) % 8)) & 1) != 0
                bit ⊻= 1
            end
        end
        bit ⊻= ((0x05 >> i) & 1)  # Constante inversa
        result |= (bit << i)
    end

    # Inversión en GF(2^8)
    gf8 = GF2k(8)
    if result == 0
        return UInt8(0)
    else
        elem = GF2kElement(result, gf8)
        inv_elem = gf_inv(elem)
        return UInt8(inv_elem.value)
    end
end

"""
    generate_aes_sbox_table() -> Vector{UInt8}

Genera la tabla completa de S-Box de AES.
"""
function generate_aes_sbox_table()
    [aes_sbox(UInt8(i)) for i in 0:255]
end

# ============================================================
# VERIFICACIÓN DE MULTIPLICADORES GF
# ============================================================

"""
    verify_gf_multiplier(mult_func::Function, field::GF2k) -> Bool

Verifica que una función implementa correctamente la multiplicación en GF(2^k).
mult_func debe tomar dos vectores de bits y retornar un vector de bits.
"""
function verify_gf_multiplier(mult_func::Function, field::GF2k)
    k = field.k
    errors = 0

    for a in 0:(2^k - 1)
        for b in 0:(2^k - 1)
            # Resultado esperado
            elem_a = GF2kElement(a, field)
            elem_b = GF2kElement(b, field)
            expected = (elem_a * elem_b).value

            # Resultado del circuito
            bits_a = [(a >> i) & 1 for i in 0:(k-1)]
            bits_b = [(b >> i) & 1 for i in 0:(k-1)]
            result_bits = mult_func(bits_a, bits_b)
            result = sum(result_bits[i] << (i-1) for i in 1:length(result_bits))

            if result != expected
                errors += 1
            end
        end
    end

    errors == 0
end

# ============================================================
# REPRESENTACIÓN POLINOMIAL
# ============================================================

"""
    element_to_polynomial_string(e::GF2kElement) -> String

Representa un elemento como polinomio en α.
"""
function element_to_polynomial_string(e::GF2kElement)
    if e.value == 0
        return "0"
    end

    terms = String[]
    v = e.value
    for i in 0:(e.field.k - 1)
        if (v >> i) & 1 != 0
            if i == 0
                push!(terms, "1")
            elseif i == 1
                push!(terms, "α")
            else
                push!(terms, "α^$i")
            end
        end
    end

    join(terms, " + ")
end

# ============================================================
# TABLA DE LOGARITMOS Y ANTILOGARITMOS
# ============================================================

"""
    generate_log_tables(field::GF2k) -> (Vector{Int}, Vector{Int})

Genera tablas de logaritmo y antilogaritmo para multiplicación rápida.
"""
function generate_log_tables(field::GF2k)
    n = 2^field.k
    log_table = fill(-1, n)
    antilog_table = zeros(Int, n)

    g = primitive_element(field)
    current = GF2kElement(1, field)

    for i in 0:(n - 2)
        antilog_table[i + 1] = current.value
        log_table[current.value + 1] = i
        current = current * g
    end

    (log_table, antilog_table)
end

end # module
