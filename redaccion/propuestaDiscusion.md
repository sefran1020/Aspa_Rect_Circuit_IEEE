# Propuesta: Estructura de Discusión

## 3.1 Interpretación de Resultados Principales (~300 palabras)

**Objetivo:** Contextualizar hallazgos con tono moderado y honesto.

**Contenido propuesto:**
- Tasa de rectificación del 98.3% (708/720 corridas): resultado positivo pero no perfecto, con 12 fallos concentrados en c6288
- Crecimiento temporal lineal a cuadrático (R^2 = 0.997 para modelo cuadrático, α = 1.00 ± 0.23 para ley de potencias): más moderado de lo que podría sugerirse como "subcuadrático"
- Comparación con AMulet2: ASPA es más rápido a partir de 32x32 (3.43 s vs 28.0 s para 128x128), pero esta comparación tiene limitaciones importantes --- AMulet2 provee garantías formales que el muestreo de ASPA no ofrece. Los tiempos no son estrictamente comparables (verificación pura vs verificación + síntesis)
- Reproducibilidad: mediana CV = 6.8%, 15/24 circuitos con CV < 10%. Dos circuitos con CV > 30% por tiempos cercanos a resolución temporal
- Descomposición temporal: en multiplicadores la verificación domina (>97%), en campos de Galois la síntesis domina (>83%). Esto identifica los cuellos de botella reales por categoría

**Tono:** Presentar los datos tal como son. No minimizar las limitaciones ni exagerar las fortalezas.

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("verification time" AND "scalability" AND "multiplier")
```

```
TITLE-ABS-KEY("automatic repair" AND "hardware" AND "synthesis")
```

---

## 3.2 Relación con Literatura Previa (~250 palabras)

**Objetivo:** Contrastar con trabajos relacionados sin tono competitivo.

**Contenido propuesto:**
- AMulet2 (Ritirc et al.): verificación algebraica completa con garantías formales. ASPA cubre un rango mayor (512x512 vs 128x128), pero a costa de reemplazar garantías formales por muestreo. El trade-off es explícito
- Kaufmann et al.: bases de Gröbner para verificación. ASPA adopta un enfoque diferente (columnar + muestreo) que evita el cómputo de Gröbner sobre el circuito completo
- RevSCA-2.0: reconstruye la especificación por ingeniería inversa. ASPA opera en dirección complementaria: dado un error, sintetiza un parche correctivo
- Conexión con síntesis booleana: la interpolación sobre F_2 y la transformada de Möbius para ANF tienen raíces en la teoría de funciones booleanas

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("Ritirc" OR "Biere" AND "multiplier verification")
```

```
TITLE-ABS-KEY("Kaufmann" AND "Gröbner" AND "arithmetic")
```

```
TITLE-ABS-KEY("Boolean synthesis" AND "interpolation")
```

```
TITLE-ABS-KEY("logic synthesis" AND "repair" AND "circuit")
```

---

## 3.3 Implicaciones Prácticas (~200 palabras)

**Objetivo:** Proyectar aplicabilidad con cautela.

**Contenido propuesto:**
- ASPA procesa multiplicadores de hasta 512x512 bits en ~23 s con ~1 GB de memoria, lo cual es factible en estaciones de trabajo convencionales
- La localización de errores a nivel de columna y la síntesis automática de parches pueden asistir el flujo de depuración, incluso si el diseñador opta por no aplicar el parche directamente
- El soporte para GF(2^8) con el polinomio de AES tiene relevancia para verificación de circuitos criptográficos
- **Cautela necesaria:** Los resultados corresponden a multiplicadores de array con errores stuck-at. La generalización a arquitecturas industriales (Wallace, Booth, FPGA optimizados) requiere trabajo adicional. La ausencia de garantías formales de completitud limita la aplicabilidad en contextos donde se requiere verificación exhaustiva

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("EDA" AND "verification" AND "debug")
```

```
TITLE-ABS-KEY("cryptographic circuit" AND "verification" AND "synthesis")
```

```
TITLE-ABS-KEY("industrial" AND "formal verification" AND "adoption")
```

---

## 3.4 Limitaciones y Amenazas a la Validez (~300 palabras)

**Objetivo:** Discusión franca de restricciones. Esta sección debe ser sustancial para ganar credibilidad con revisores.

**Contenido propuesto:**

- **Validez interna:**
  - 30 corridas con CI 95% proporcionan caracterización estadística adecuada (mediana CV = 6.8%)
  - El test de Shapiro-Wilk muestra que solo 3/24 distribuciones son normales, lo cual debe reconocerse al interpretar las medias
  - 16/24 circuitos presentan outliers por IQR; impacto máximo en la media: 12.4%

- **Validez externa:**
  - 24 circuitos es una muestra más amplia que los 18 originales, pero sigue siendo limitada frente a la diversidad de diseños industriales
  - Solo multiplicadores de array; arquitecturas Wallace, Booth y optimizaciones FPGA/ASIC quedan fuera
  - Solo errores stuck-at; otros modelos de falla no evaluados

- **Completitud:**
  - El muestreo (30,000 vectores/columna) no ofrece garantías formales. Errores con p < 10^{-4} pueden pasar desapercibidos
  - Para GF(2^k) la verificación es exhaustiva (espacio 2^{16}), pero esto no escala a campos mayores

- **Circuito c6288:**
  - Tasa de éxito 83.3% (25/30), la menor del conjunto. Sugiere sensibilidad del algoritmo a circuitos con estructura densa e irregular
  - Requiere investigación específica

- **Optimalidad de parches:**
  - No se garantiza minimalidad de los parches sintetizados
  - Un parche de 978 términos (Mult 16x16) puede no ser la corrección más compacta posible

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("benchmark" AND "circuit" AND "representativeness")
```

```
TITLE-ABS-KEY("fault model" AND "stuck-at" AND "coverage")
```

```
TITLE-ABS-KEY("memory" AND "scalability" AND "verification")
```

---

## 3.5 Trabajo Futuro (~200 palabras)

**Objetivo:** Delinear direcciones concretas, motivadas por las limitaciones identificadas.

**Contenido propuesto:**
- **Completitud:** Combinación de muestreo para localización rápida con verificación algebraica formal (Gröbner) para confirmación. Esto abordaría la limitación más fundamental del enfoque actual
- **Arquitecturas:** Extensión a árboles de Wallace, multiplicadores de Booth y diseños FPGA optimizados. Requiere adaptación de la técnica columnar a estructuras no regulares
- **Modelos de falla:** Evaluación sobre bridging faults, errores de acarreo, errores múltiples
- **Escalabilidad GF:** Extensión a GF(2^{16}) y campos mayores, donde la verificación exhaustiva se vuelve intratable y se necesitarían técnicas de muestreo o verificación simbólica
- **Optimización de parches:** Integración con herramientas de minimización lógica para reducir la complejidad de implementación
- **c6288:** Investigación del 16.7% de fallos para mejorar robustez en circuitos no regulares

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("Wallace tree" OR "Booth multiplier" AND "verification")
```

```
TITLE-ABS-KEY("hybrid verification" AND "formal" AND "simulation")
```

```
TITLE-ABS-KEY("commercial EDA" AND "formal verification" AND "integration")
```

---

## Cadenas Consolidadas para Discusión

### Comparación con Estado del Arte
```
TITLE-ABS-KEY("AMulet" AND "multiplier" AND "verification")
```

### Rectificación y Reparación
```
TITLE-ABS-KEY("circuit repair" OR "circuit rectification")
```

### Aplicaciones Industriales
```
TITLE-ABS-KEY("industrial" AND "arithmetic circuit" AND "verification")
```

### Benchmarks
```
TITLE-ABS-KEY("ISCAS" AND "benchmark" AND "verification")
```

### Arquitecturas de Multiplicadores
```
TITLE-ABS-KEY("Wallace" OR "Booth" OR "array multiplier" AND "verification")
```
