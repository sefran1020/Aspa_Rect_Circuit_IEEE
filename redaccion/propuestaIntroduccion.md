# Propuesta: Estructura de Introducción

## 1.1 Contexto y Motivación (~300 palabras)

**Objetivo:** Establecer la importancia de la verificación de circuitos aritméticos en sistemas críticos.

**Contenido propuesto:**
- Prevalencia de circuitos aritméticos en sistemas embebidos, criptografía, IA
- Consecuencias de errores en multiplicadores (casos: Intel Pentium FDIV, AMD Ryzen)
- Crecimiento de complejidad en diseños modernos (millones de compuertas)
- Limitaciones de simulación exhaustiva: un multiplicador 512x512 tiene espacio 2^{1024}

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("arithmetic circuit" AND "verification" AND ("safety-critical" OR "embedded systems"))
```

```
TITLE-ABS-KEY("multiplier" AND "bug" AND ("hardware" OR "circuit"))
```

```
TITLE-ABS-KEY("formal verification" AND "scalability" AND "digital circuits")
```

---

## 1.2 Problema de Investigación (~200 palabras)

**Objetivo:** Definir el gap entre verificación y rectificación.

**Contenido propuesto:**
- Herramientas actuales (AMulet2, ABC, RevSCA-2.0) solo verifican, no corrigen
- Proceso manual de localización y corrección de errores
- Tiempo de depuración como cuello de botella en diseño
- Necesidad de automatización del ciclo verificar-localizar-corregir
- Ausencia de herramientas que integren verificación con síntesis de parches correctivos

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("circuit debugging" AND "automation" AND "synthesis")
```

```
TITLE-ABS-KEY("error localization" AND ("digital circuit" OR "hardware"))
```

```
TITLE-ABS-KEY("design automation" AND "rectification" AND "arithmetic")
```

---

## 1.3 Estado del Arte Resumido (~250 palabras)

**Objetivo:** Posicionar ASPA respecto a herramientas existentes, con tono factual.

**Contenido propuesto:**
- Verificación basada en BDD/SAT (ABC, limitaciones de escalabilidad)
- Verificación algebraica (AMulet2 hasta 128x128, Polybori hasta 32x32 --- solo verifican)
- Ingeniería inversa (RevSCA-2.0 hasta 64x64 --- reconstrucción, no corrección)
- Gap identificado: ninguna herramienta reportada integra verificación + síntesis de parches
- Nota: las garantías formales de completitud (bases de Gröbner) no están presentes en enfoques basados en muestreo --- esto se reconoce como trade-off

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("algebraic verification" AND "multiplier" AND "Gröbner")
```

```
TITLE-ABS-KEY("AMulet" OR "Polybori" OR "RevSCA") AND "circuit"
```

```
TITLE-ABS-KEY("BDD" OR "SAT" AND "arithmetic circuit" AND "verification")
```

```
TITLE-ABS-KEY("computer algebra" AND "hardware verification")
```

---

## 1.4 Contribución y Aporte (~200 palabras)

**Objetivo:** Declarar contribuciones específicas del trabajo, con tono moderado.

**Contenido propuesto:**
- **C1:** Framework integrado verificación-localización-síntesis para circuitos aritméticos
- **C2:** Técnica de verificación columnar con crecimiento temporal lineal a cuadrático (R^2 = 0.997, 13 tamaños evaluados)
- **C3:** Síntesis de parches mediante interpolación algebraica sobre F_2, incluyendo transformada de Möbius para care-sets completos
- **C4:** Extensión a campos de Galois GF(2^k) con verificación exhaustiva
- **C5:** Evaluación estadística sobre 24 circuitos con 30 corridas por circuito, incluyendo multiplicadores hasta 512x512 bits, benchmarks ISCAS'85/89, sumadores y campos de Galois

**Nota de tono:** No afirmar "primera herramienta" sin cualificación; usar "hasta donde conocemos" o "en el conjunto de herramientas evaluadas". Reconocer que la verificación basada en muestreo no ofrece las garantías formales de enfoques como AMulet2.

**Cadenas de búsqueda Scopus:**

```
TITLE-ABS-KEY("patch synthesis" AND "circuit" AND "automatic")
```

```
TITLE-ABS-KEY("Galois field" AND "multiplier" AND "verification")
```

```
TITLE-ABS-KEY("interpolation" AND "Boolean function" AND "synthesis")
```

---

## 1.5 Estructura del Artículo (~50 palabras)

**Contenido propuesto:** Breve descripción de secciones restantes.

*(No requiere búsqueda bibliográfica)*

---

## Cadenas Consolidadas para Introducción

### Verificación de Circuitos Aritméticos
```
TITLE-ABS-KEY("arithmetic circuit" AND "formal verification")
```

### Errores en Hardware
```
TITLE-ABS-KEY("multiplier" AND "bug" AND "hardware")
```

### Herramientas del Estado del Arte
```
TITLE-ABS-KEY("AMulet" OR "Polybori") AND "multiplier"
```
