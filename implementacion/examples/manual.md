# Manual de Ejecucion de Benchmarks

## Requisitos

```bash
cd ~/algconmut/realizaranalisis/julia_implementation
julia setup.jl
```

## Argumentos comunes

| Argumento | Default | Descripcion |
|-----------|---------|-------------|
| `--runs N` | 30 | Cantidad de corridas |
| `--quick` | - | Modo rapido (3 corridas) |
| `--samples-multiplier X` | 1.0 | Escala la cantidad de muestras |
| `--output DIR` | `results_estadisticos/` | Directorio de salida |

## Ejecucion individual (recomendado)

Ejecutar cada experimento como proceso independiente para evitar acumulacion de memoria.

### Multiplicadores

```bash
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 8
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 16
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 32
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 40
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 48
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 56
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 64
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 80
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 96
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 112
julia realizaranalisis/julia_implementation/examples/benchmark_mult.jl --size 128
```

### Sumadores

```bash
julia realizaranalisis/julia_implementation/examples/benchmark_adder.jl
```

### ISCAS'85

```bash
julia realizaranalisis/julia_implementation/examples/benchmark_iscas85.jl
```

### ISCAS'89

```bash
julia realizaranalisis/julia_implementation/examples/benchmark_iscas89.jl
```

### Galois Field

```bash
julia realizaranalisis/julia_implementation/examples/benchmark_gf.jl
```

## Salida

Los resultados se guardan en `realizaranalisis/julia_implementation/results_estadisticos/`:

- `raw_<categoria>_<timestamp>.csv` — Datos crudos (1 fila por corrida)
- `stats_<categoria>_<timestamp>.csv` — Estadisticas agregadas
- `table_<categoria>_<timestamp>.tex` — Tabla LaTeX resumen
- `table_detailed_<categoria>_<timestamp>.tex` — Desglose de tiempos
- `table_scalability_<categoria>_<timestamp>.tex` — Analisis de escalabilidad

## Notas

- Cada comando lanza un proceso Julia independiente que libera toda la memoria al terminar.
- Los multiplicadores se separan por `--size` porque son los mas pesados en memoria.
- Para validacion rapida agregar `--quick` a cualquier comando (ejecuta solo 3 corridas).
- Para la ejecucion final del paper usar 30 corridas (default) sin `--quick`.
