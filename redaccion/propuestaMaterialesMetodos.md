# Propuesta: Estructura de Materiales y Métodos

## 2.1 Visión General del Framework ASPA (~200 palabras)

**Objetivo:** Presentar arquitectura de alto nivel.

**Contenido propuesto:**
- Pipeline de tres fases: Modelado → Verificación → Síntesis
- Entrada: netlist del circuito + especificación polinomial
- Salida: veredicto (correcto/incorrecto) + parches correctivos si aplica
- Diagrama de flujo del framework
- Instrumentación directa de tiempos por fase (verificación y síntesis medidas por separado)

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("verification framework" AND "synthesis" AND "arithmetic")
```

```
TITLE-ABS-KEY("circuit netlist" AND "polynomial" AND "specification")
```

---

## 2.2 Modelado Algebraico del Circuito (~300 palabras)

**Objetivo:** Describir representación polinomial.

**Contenido propuesto:**
- Traducción de compuertas a polinomios sobre F_2
- Construcción del ideal del circuito J_C
- Representación de la especificación como polinomio S(x,y)
- Condición de correctitud: S ∈ √J_C

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("polynomial model" AND "circuit" AND "Boolean")
```

```
TITLE-ABS-KEY("ideal" AND "circuit" AND "algebraic")
```

```
TITLE-ABS-KEY("gate" AND "polynomial" AND "F2" OR "GF(2)")
```

---

## 2.3 Verificación Columnar (~350 palabras)

**Objetivo:** Detallar técnica de verificación por columnas.

**Contenido propuesto:**
- Descomposición del multiplicador en columnas de productos parciales
- Muestreo estratificado: 30,000 vectores por columna
- Detección de discrepancias columna por columna
- Propagación del error a través del acarreo
- Complejidad: O(n·m) donde n=columnas, m=muestras
- **Honestidad sobre limitaciones:** El muestreo no provee garantías formales de completitud. Errores con p < 10^{-4} tienen probabilidad no despreciable de no ser detectados. Esto se reconoce como trade-off frente a enfoques basados en bases de Gröbner

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("column" AND "multiplier" AND "verification")
```

```
TITLE-ABS-KEY("sampling" AND "verification" AND "circuit")
```

```
TITLE-ABS-KEY("partial product" AND "multiplier" AND "column")
```

```
TITLE-ABS-KEY("carry propagation" AND "error" AND "arithmetic")
```

---

## 2.4 Síntesis de Parches por Interpolación (~400 palabras)

**Objetivo:** Describir algoritmo de síntesis.

**Contenido propuesto:**
- Definición del care-set y don't-care set
- Formulación del problema de interpolación sobre F_2
- Dos algoritmos de síntesis según el tamaño del care-set:
  - **Care-set completo (|care| = 2^n):** Transformada de Möbius para c��lculo de ANF en O(n · 2^n) tiempo y O(2^n) espacio. Aplicable cuando no hay don't-cares (e.g., campos de Galois)
  - **Care-set parcial:** Eliminación gaussiana sobre BitMatrix (1 bit por elemento) en O(|care|^2 · n_vars) para construcción + O(|care|^3) para resolución. El uso de BitMatrix reduce el consumo de memoria 64x respecto a representación con enteros
- Construcción de la función de parche
- Representación en forma normal algebraica (ANF)
- **Nota sobre optimalidad:** Los parches priorizan correctitud sobre minimalidad; no se garantiza que sean óptimos en número de términos

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("Boolean interpolation" AND "synthesis")
```

```
TITLE-ABS-KEY("care set" AND "don't care" AND "Boolean")
```

```
TITLE-ABS-KEY("algebraic normal form" AND "ANF" AND "synthesis")
```

```
TITLE-ABS-KEY("Reed-Muller" OR "ANF" AND "Boolean function")
```

```
TITLE-ABS-KEY("Mobius transform" AND "Boolean" AND "algebraic")
```

---

## 2.5 Extensión a Campos de Galois (~200 palabras)

**Objetivo:** Describir adaptación para GF(2^k).

**Contenido propuesto:**
- Representación de elementos de GF(2^k) como vectores de bits
- Polinomio irreducible como parámetro del campo
- Reducción modular en la especificación
- Aplicación a multiplicadores AES (GF(2^8), polinomio x^8 + x^4 + x^3 + x + 1)
- Síntesis mediante transformada de Möbius sobre el espacio completo 2^{16}, con verificación exhaustiva posterior
- GF(2^4): 4 términos ANF, 3.8 ms; GF(2^8): 151 términos ANF, 15.4 s

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("Galois field" AND "multiplier" AND "AES")
```

```
TITLE-ABS-KEY("GF(2^8)" AND "circuit" AND "verification")
```

```
TITLE-ABS-KEY("irreducible polynomial" AND "finite field" AND "hardware")
```

---

## 2.6 Protocolo Experimental (~250 palabras)

**Objetivo:** Describir metodología de evaluación con rigor estadístico.

**Contenido propuesto:**
- 24 circuitos en 5 categorías: multiplicadores (8x8 a 512x512), ISCAS'85, ISCAS'89, sumadores, Galois Field
- 30 corridas independientes por circuito, con corrida de calentamiento descartada
- Liberación de memoria entre corridas (GC.gc + malloc_trim)
- Métricas: media, CI 95% (t de Student, 29 g.l.), CV%, descomposición temporal por fase
- Instrumentación directa del código (no perfilado informal)
- Semilla fija para reproducibilidad del muestreo
- Test de Shapiro-Wilk para verificar normalidad (3/24 normales → justifica métodos no paramétricos donde aplica)
- Protocolo de inyección de errores: stuck-at-0 en producto parcial central para multiplicadores, sustitución de compuertas para ISCAS

**Nota de alineamiento con debilidades:** Este protocolo responde directamente a las debilidades de ausencia de repeticiones estadísticas y perfilado informal. Los 30 corridas con CI 95% y la instrumentación directa por fase reemplazan las mediciones únicas y los valores aproximados.

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("benchmark methodology" AND "statistical" AND "hardware")
```

```
TITLE-ABS-KEY("confidence interval" AND "performance" AND "circuit")
```

---

## 2.7 Implementación (~150 palabras)

**Objetivo:** Describir stack tecnológico.

**Contenido propuesto:**
- Julia 1.12.4 como lenguaje de implementación
- Oscar.jl para álgebra computacional
- Nemo.jl para aritmética de campos finitos
- CUDA.jl para aceleración de muestreo
- BitMatrix para sistemas lineales sobre F_2 (reducción de memoria 64x)
- Transformada de Möbius para ANF en care-sets completos
- Justificación de elecciones tecnológicas

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("Julia" AND "computer algebra" AND "verification")
```

```
TITLE-ABS-KEY("Oscar" OR "Singular" OR "Nemo" AND "polynomial")
```

---

## Cadenas Consolidadas para Materiales y Métodos

### Modelado Algebraico
```
TITLE-ABS-KEY("polynomial" AND "Boolean" AND "circuit" AND "model")
```

### Verificación Columnar
```
TITLE-ABS-KEY("column-wise" OR "columnar" AND "multiplier" AND "verification")
```

### Interpolación y Síntesis
```
TITLE-ABS-KEY("interpolation" AND "Boolean" AND "synthesis")
```

### Campos de Galois
```
TITLE-ABS-KEY("Galois field multiplier" AND "verification")
```

### Álgebra Computacional
```
TITLE-ABS-KEY("Gröbner basis" AND "circuit" AND "verification")
```
