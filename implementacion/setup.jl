# setup.jl
# Script de configuración para CircuitAlgebra.jl
# Ejecutar: julia setup.jl

println("="^60)
println("SETUP: CircuitAlgebra.jl - Síntesis Parcial Algebraica")
println("="^60)
println()

# Verificar versión de Julia
println("Julia version: ", VERSION)
if VERSION < v"1.6"
    @warn "Se recomienda Julia 1.6 o superior"
end
println()

# Instalar dependencias
println("Instalando dependencias...")
using Pkg

dependencies = [
    "Combinatorics",
    "DataStructures"
]

for dep in dependencies
    println("  Instalando $dep...")
    try
        Pkg.add(dep)
        println("    ✓ $dep instalado")
    catch e
        println("    ✗ Error instalando $dep: $e")
    end
end

println()
println("="^60)
println("VERIFICACIÓN")
println("="^60)
println()

# Verificar que se pueden cargar
println("Verificando módulos...")
try
    using Combinatorics
    println("  ✓ Combinatorics OK")
catch
    println("  ✗ Combinatorics FALLO")
end

try
    using DataStructures
    println("  ✓ DataStructures OK")
catch
    println("  ✗ DataStructures FALLO")
end

try
    using LinearAlgebra
    println("  ✓ LinearAlgebra OK (stdlib)")
catch
    println("  ✗ LinearAlgebra FALLO")
end

println()
println("="^60)
println("PRUEBA RÁPIDA")
println("="^60)
println()

# Intentar cargar CircuitAlgebra
println("Cargando CircuitAlgebra.jl...")
try
    include("src/CircuitAlgebra.jl")
    using .CircuitAlgebra
    println("  ✓ CircuitAlgebra cargado correctamente")

    # Prueba básica
    println()
    println("Ejecutando prueba básica...")

    # Crear circuito simple: AND gate
    gates = [Gate(:g1, AND, [:a, :b], :out)]
    circuit = Circuit("test_and", [:a, :b], [:out], gates)

    # Simular
    result = simulate_circuit(circuit, [1, 1])
    expected = [1]

    if result == expected
        println("  ✓ Simulación AND(1,1) = 1 correcta")
    else
        println("  ✗ Simulación incorrecta: esperado $expected, obtenido $result")
    end

    result = simulate_circuit(circuit, [1, 0])
    expected = [0]

    if result == expected
        println("  ✓ Simulación AND(1,0) = 0 correcta")
    else
        println("  ✗ Simulación incorrecta: esperado $expected, obtenido $result")
    end

catch e
    println("  ✗ Error cargando CircuitAlgebra: $e")
    println()
    println("Detalles del error:")
    showerror(stdout, e, catch_backtrace())
end

println()
println("="^60)
println("SIGUIENTE PASO")
println("="^60)
println()
println("Para ejecutar la demo completa:")
println("  cd examples")
println("  julia demo_rectification.jl")
println()
println("O desde Julia REPL:")
println("  include(\"examples/demo_rectification.jl\")")
println()
