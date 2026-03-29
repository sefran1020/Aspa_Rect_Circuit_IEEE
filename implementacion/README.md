# ASPA Implementation

Julia and Python implementation of the ASPA framework for algebraic verification and automatic rectification of arithmetic circuits.

## Architecture

```
implementacion/
|
|-- src/                             Core library (algorithm implementations)
|   |-- CircuitAlgebra.jl            Main module: circuit modeling, ASPA algorithm,
|   |                                patch synthesis (Gaussian elimination + Mobius transform),
|   |                                GF(2) arithmetic, simulation engine
|   +-- GF2kArithmetic.jl            Galois field GF(2^k) operations: multiplication,
|                                    reduction modulo irreducible polynomial, AES support
|
|-- examples/                        All executable scripts
|   |-- benchmark_*.jl               Statistical benchmarks (one per circuit category)
|   |-- experiment_*.jl              Targeted experiments for specific paper claims
|   |-- demo_*.jl                    Introductory demonstrations
|   |-- *.py                         Python-based implementations and analysis
|   +-- benchmark_common.jl          Shared utilities (argument parsing, CSV, statistics)
|
|-- results_estadisticos/            Experimental data (CSV + LaTeX)
|-- analysis_output/                 Generated figures and tables
|-- setup.jl                         Dependency installer
+-- analysis_estadistico_completo.py Statistical analysis pipeline
```

## Core modules

### CircuitAlgebra.jl (`src/`)

The main module implements:

| Component | Function | Description |
|---|---|---|
| Circuit modeling | `Circuit`, `Gate`, `simulate_circuit()` | Gate-level netlist representation and simulation |
| Gate polynomials | `gate_polynomial()` | Maps AND, OR, XOR, NOT to F_2 polynomials |
| Care-set computation | `compute_care_set()` | Identifies input vectors where flipping a signal changes the output |
| Patch synthesis | `synthesize_patch_gf2()` | Interpolation via Gaussian elimination over GF(2) using BitMatrix |
| Mobius transform | `synthesize_anf_moebius()` | O(n * 2^n) ANF computation for complete care-sets |
| GF(2) solver | `solve_gf2_system()` | Gaussian elimination on BitMatrix (1 bit/element, 64-bit word XOR) |
| ASPA pipeline | `ASPA()` | Complete verify-localize-synthesize pipeline |

### GF2kArithmetic.jl (`src/`)

Galois field extension for cryptographic circuits:

- Support for GF(2^k), k in {1, ..., 16}
- Standard irreducible polynomials (AES: x^8 + x^4 + x^3 + x + 1)
- Bitwise multiplication and modular reduction
- Integration with the column-wise verification pipeline

## Benchmark scripts

### Statistical benchmarks (paper Table 1)

Each benchmark script follows the same protocol: n=30 independent runs, warm-up run discarded, forced GC between runs, fixed seed.

| Script | Circuits | Paper section |
|---|---|---|
| `benchmark_mult.jl` | Multipliers 8x8 to 512x512 (13 sizes) | Sec. 3.3 |
| `benchmark_iscas89.jl` | c6288, c499, c880, c1355, c1908 | Sec. 3.5 |
| `benchmark_iscas85.jl` | c17, c432 | Sec. 3.5 |
| `benchmark_adder.jl` | 8-bit, 12-bit adders | Sec. 3.6 |
| `benchmark_gf.jl` | GF(2^4), GF(2^8) multipliers | Sec. 3.6 |
| `benchmark_estadistico.jl` | All 24 circuits (master script) | All of Sec. 3 |

### Experiments (paper Tables 2, specific claims)

| Script | What it tests | Paper section |
|---|---|---|
| `experiment_fault_types.jl` | 5 fault models x 5 multiplier sizes (750 runs) | Sec. 3.3.5 |
| `experiment_random_position.jl` | 5 fault positions on 32x32 (150 runs) | Sec. 3.3.4 |
| `experiment_c6288_samples.jl` | Sample size sensitivity: 50k, 100k, 200k | Sec. 3.5 |

### Demos (quick validation)

| Script | What it demonstrates |
|---|---|
| `demo_rectification.jl` | Basic: 2-bit adder with SA0 fault, full ASPA pipeline |
| `demo_multiplier.jl` | 2x2 multiplier rectification |
| `demo_mult_4x4_v2.jl` | 4x4 multiplier with column-wise analysis |
| `demo_gf_multiplier.jl` | GF(2^4) multiplier with exhaustive verification |
| `demo_gf8_multiplier.jl` | GF(2^8) multiplier (AES polynomial) |
| `demo_oscar_groebner.jl` | Grobner basis verification via Oscar.jl |

## Running the code

### Quick start

```bash
# Install Julia dependencies
julia setup.jl

# Run a basic demo
cd examples
julia demo_rectification.jl

# Run a single multiplier benchmark (quick)
julia benchmark_mult.jl --runs 1 --quick

# Run full statistical evaluation (30 runs, all multiplier sizes)
julia benchmark_mult.jl --runs 30
```

### Command-line options (benchmark scripts)

```
--runs N              Number of independent runs per circuit (default: 30)
--quick               Use reduced sample sizes for faster execution
--samples-multiplier X  Multiply default sample sizes by X (default: 1.0)
--size N              Run only multiplier size NxN (benchmark_mult.jl only)
```

### Full reproduction

```bash
# Step 1: Run all benchmarks (produces CSV files in results_estadisticos/)
cd examples
julia benchmark_estadistico.jl

# Step 2: Run experiments
julia experiment_fault_types.jl
julia experiment_random_position.jl
julia experiment_c6288_samples.jl

# Step 3: Statistical analysis and figure generation
cd ..
python analysis_estadistico_completo.py
# Outputs: analysis_output/figures/*.pdf, analysis_output/tables/*.tex
```

## Data files

### results_estadisticos/

| Pattern | Content |
|---|---|
| `stats_mult_*.csv` | Per-circuit summary: mean, CI_95, CV, median, IQR, min, max |
| `raw_mult_*.csv` | Individual measurements: 30 rows per circuit, all metrics |
| `experiment_fault_*.csv` | Fault model experiment raw data |
| `table_*.tex` | Generated LaTeX table fragments (importable into paper) |

### analysis_output/

| File | Paper reference |
|---|---|
| `figures/fig_scalability_regression.pdf` | Figure 2 |
| `figures/fig_boxplot_by_category.pdf` | Supplementary |
| `figures/fig_time_decomposition.pdf` | Supports Sec. 3.3.2 |
| `figures/fig_memory_scaling.pdf` | Supports Sec. 3.4 |
| `tables/tab_consolidated_results.tex` | Table 1 |
| `tables/tab_normality.tex` | Supports Sec. 3.7 |
| `tables/tab_outliers.tex` | Supports Sec. 3.7 |
| `summary_report.txt` | Full text summary of statistical analysis |

## Dependencies

### Required

- Julia >= 1.6
- `Combinatorics.jl` -- monomial enumeration for patch synthesis
- `DataStructures.jl` -- ordered collections for circuit processing

### Optional

- `Oscar.jl` -- Grobner basis computation for post-rectification verification
- `Nemo.jl` -- efficient finite field arithmetic
- `CUDA.jl` -- GPU-accelerated test vector generation
- Python 3.10+ with `numpy`, `scipy`, `matplotlib`, `pandas` -- statistical analysis only
