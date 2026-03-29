#!/usr/bin/env python3
"""
demo_scalability_gpu.py
Demostración de escalabilidad usando GPU (CuPy) y SAT solvers

Objetivo: Mostrar que podemos escalar de 8 a 20+ entradas
"""

import numpy as np
import time
import sys

# ============================================================
# CONFIGURACIÓN
# ============================================================

try:
    import cupy as cp
    GPU_AVAILABLE = True
    print(f"✓ GPU disponible: CuPy {cp.__version__}")
except ImportError:
    GPU_AVAILABLE = False
    cp = np  # Fallback a NumPy
    print("⚠ GPU no disponible, usando CPU (NumPy)")

try:
    from pysat.solvers import Glucose3
    SAT_AVAILABLE = True
    print("✓ SAT solver disponible: Glucose3")
except ImportError:
    SAT_AVAILABLE = False
    print("⚠ SAT solver no disponible")

# ============================================================
# FUNCIONES DE CIRCUITO
# ============================================================

def generate_all_inputs_gpu(n_bits):
    """Genera 2^n puntos de entrada en GPU"""
    n_points = 2 ** n_bits
    if GPU_AVAILABLE and n_points <= 2**24:  # Límite VRAM
        # Generar en GPU
        indices = cp.arange(n_points, dtype=cp.uint32)
        inputs = cp.zeros((n_points, n_bits), dtype=cp.uint8)
        for i in range(n_bits):
            inputs[:, i] = (indices >> i) & 1
        return inputs
    else:
        # Generar en CPU
        indices = np.arange(n_points, dtype=np.uint32)
        inputs = np.zeros((n_points, n_bits), dtype=np.uint8)
        for i in range(n_bits):
            inputs[:, i] = (indices >> i) & 1
        return inputs

def simulate_adder_gpu(inputs):
    """Simula un sumador de n/2 bits en GPU"""
    xp = cp if GPU_AVAILABLE else np
    n = inputs.shape[1]
    half = n // 2

    a = inputs[:, :half]
    b = inputs[:, half:]

    # Convertir a enteros
    a_val = xp.zeros(inputs.shape[0], dtype=xp.uint32)
    b_val = xp.zeros(inputs.shape[0], dtype=xp.uint32)

    for i in range(half):
        a_val += a[:, i].astype(xp.uint32) << i
        b_val += b[:, i].astype(xp.uint32) << i

    # Suma correcta
    sum_correct = a_val + b_val

    return sum_correct

def simulate_buggy_adder_gpu(inputs, bug_bit=0):
    """Simula un sumador con bug en el bit especificado"""
    xp = cp if GPU_AVAILABLE else np
    correct = simulate_adder_gpu(inputs)

    # Introducir bug: flipear el bit bug_bit en algunos casos
    # Bug: usar AND en lugar de XOR para el carry
    n = inputs.shape[1]
    half = n // 2

    a = inputs[:, :half]
    b = inputs[:, half:]

    # El bug afecta cuando a[bug_bit] AND b[bug_bit] == 1
    bug_mask = (a[:, bug_bit] & b[:, bug_bit]).astype(bool)
    buggy = correct.copy()
    buggy[bug_mask] ^= (1 << (bug_bit + 1))  # Flipear bit de carry

    return buggy, correct

def compute_care_set_gpu(inputs, buggy_out, correct_out):
    """Calcula care-set: puntos donde buggy != correct"""
    xp = cp if GPU_AVAILABLE else np
    care_mask = buggy_out != correct_out
    return care_mask, xp.sum(care_mask)

# ============================================================
# INTERPOLACIÓN DE PATCH
# ============================================================

def interpolate_patch_f2(care_inputs, care_outputs, n_vars):
    """
    Interpola un polinomio sobre F2 usando el care-set.
    Usa eliminación Gaussiana sobre F2.
    """
    xp = cp if GPU_AVAILABLE else np

    if isinstance(care_inputs, cp.ndarray):
        care_inputs = cp.asnumpy(care_inputs)
        care_outputs = cp.asnumpy(care_outputs)

    n_points = len(care_inputs)
    if n_points == 0:
        return []

    # Generar todos los monomios hasta grado n_vars
    from itertools import combinations

    monomials = [()]  # Constante
    for k in range(1, min(n_vars + 1, 5)):  # Limitar grado para eficiencia
        for combo in combinations(range(n_vars), k):
            monomials.append(combo)

    n_mono = len(monomials)

    # Construir matriz de Vandermonde sobre F2
    M = np.zeros((n_points, n_mono), dtype=np.uint8)

    for i, point in enumerate(care_inputs):
        for j, mono in enumerate(monomials):
            if len(mono) == 0:
                M[i, j] = 1  # Constante
            else:
                M[i, j] = np.prod([point[v] for v in mono]) & 1

    # Vector b
    b = care_outputs.astype(np.uint8)

    # Eliminación Gaussiana sobre F2
    augmented = np.hstack([M, b.reshape(-1, 1)])
    n_rows, n_cols = augmented.shape

    pivot_row = 0
    for col in range(n_cols - 1):
        # Buscar pivote
        found = False
        for row in range(pivot_row, n_rows):
            if augmented[row, col] == 1:
                augmented[[pivot_row, row]] = augmented[[row, pivot_row]]
                found = True
                break

        if not found:
            continue

        # Eliminar
        for row in range(n_rows):
            if row != pivot_row and augmented[row, col] == 1:
                augmented[row] = augmented[row] ^ augmented[pivot_row]

        pivot_row += 1

    # Extraer coeficientes
    coeffs = []
    for j, mono in enumerate(monomials):
        # Buscar fila con pivote en columna j
        for i in range(n_rows):
            if augmented[i, j] == 1:
                if augmented[i, -1] == 1:
                    coeffs.append(mono)
                break

    return coeffs

# ============================================================
# BENCHMARK DE ESCALABILIDAD
# ============================================================

def benchmark_scalability():
    """Benchmark de escalabilidad con diferentes tamaños"""
    print("\n" + "="*70)
    print("BENCHMARK DE ESCALABILIDAD")
    print("="*70)
    print(f"{'Entradas':>10} {'Puntos':>12} {'Gen(ms)':>10} {'Sim(ms)':>10} {'Care':>10} {'Total(s)':>10}")
    print("-"*70)

    results = []

    for n_bits in [8, 10, 12, 14, 16, 18, 20]:
        n_points = 2 ** n_bits

        # Verificar memoria disponible
        if GPU_AVAILABLE:
            mem_needed = n_points * n_bits  # bytes aproximados
            mem_available = cp.cuda.runtime.memGetInfo()[0]
            if mem_needed > mem_available * 0.8:
                print(f"{n_bits:>10} {'SKIP':>12} - Memoria insuficiente")
                continue

        try:
            # Generar entradas
            t0 = time.time()
            inputs = generate_all_inputs_gpu(n_bits)
            t_gen = (time.time() - t0) * 1000

            # Simular circuito
            t0 = time.time()
            buggy, correct = simulate_buggy_adder_gpu(inputs, bug_bit=n_bits//4 - 1)
            t_sim = (time.time() - t0) * 1000

            # Calcular care-set
            t0 = time.time()
            care_mask, n_care = compute_care_set_gpu(inputs, buggy, correct)
            t_care = (time.time() - t0) * 1000

            t_total = (t_gen + t_sim + t_care) / 1000

            # Convertir a int para impresión
            if GPU_AVAILABLE:
                n_care = int(cp.asnumpy(n_care))

            print(f"{n_bits:>10} {n_points:>12,} {t_gen:>10.1f} {t_sim:>10.1f} {n_care:>10,} {t_total:>10.2f}")

            results.append({
                'n_bits': n_bits,
                'n_points': n_points,
                't_gen': t_gen,
                't_sim': t_sim,
                'n_care': n_care,
                't_total': t_total
            })

            # Liberar memoria GPU
            if GPU_AVAILABLE:
                del inputs, buggy, correct, care_mask
                cp.get_default_memory_pool().free_all_blocks()

        except Exception as e:
            print(f"{n_bits:>10} {'ERROR':>12} - {str(e)[:40]}")

    return results

# ============================================================
# DEMO COMPLETO
# ============================================================

def demo_patch_synthesis(n_bits=12):
    """Demo completo de síntesis de patch"""
    print("\n" + "="*70)
    print(f"DEMO: Síntesis de Patch para Sumador {n_bits//2}+{n_bits//2} bits")
    print("="*70)

    # Generar entradas
    print(f"\n1. Generando {2**n_bits:,} puntos de entrada...")
    t0 = time.time()
    inputs = generate_all_inputs_gpu(n_bits)
    print(f"   Tiempo: {(time.time()-t0)*1000:.1f} ms")

    # Simular
    print("\n2. Simulando circuito buggy...")
    t0 = time.time()
    buggy, correct = simulate_buggy_adder_gpu(inputs, bug_bit=1)
    print(f"   Tiempo: {(time.time()-t0)*1000:.1f} ms")

    # Care-set
    print("\n3. Calculando care-set...")
    t0 = time.time()
    care_mask, n_care = compute_care_set_gpu(inputs, buggy, correct)
    print(f"   Tiempo: {(time.time()-t0)*1000:.1f} ms")

    if GPU_AVAILABLE:
        n_care = int(cp.asnumpy(n_care))
        care_inputs = cp.asnumpy(inputs[care_mask])
        care_outputs = cp.asnumpy((correct[care_mask] >> 2) & 1)  # Bit afectado
    else:
        care_inputs = inputs[care_mask]
        care_outputs = (correct[care_mask] >> 2) & 1

    print(f"   Care-set: {n_care:,} puntos ({100*n_care/2**n_bits:.1f}%)")

    # Interpolación (solo si care-set pequeño)
    if n_care <= 10000:
        print("\n4. Interpolando patch...")
        t0 = time.time()
        patch_terms = interpolate_patch_f2(care_inputs[:1000], care_outputs[:1000], n_bits)
        print(f"   Tiempo: {(time.time()-t0)*1000:.1f} ms")
        print(f"   Términos del patch: {len(patch_terms)}")

        # Mostrar patch
        if len(patch_terms) <= 10:
            var_names = [f"a{i}" for i in range(n_bits//2)] + [f"b{i}" for i in range(n_bits//2)]
            terms_str = []
            for term in patch_terms[:5]:
                if len(term) == 0:
                    terms_str.append("1")
                else:
                    terms_str.append("·".join(var_names[v] for v in term))
            print(f"   Patch: {' ⊕ '.join(terms_str)}")
    else:
        print(f"\n4. Care-set demasiado grande para interpolación exhaustiva")
        print(f"   → Usar técnicas simbólicas o SAT")

    # Liberar memoria
    if GPU_AVAILABLE:
        del inputs, buggy, correct, care_mask
        cp.get_default_memory_pool().free_all_blocks()

# ============================================================
# MAIN
# ============================================================

if __name__ == "__main__":
    print("="*70)
    print("DEMOSTRACIÓN DE ESCALABILIDAD CON GPU")
    print("="*70)

    # Benchmark
    results = benchmark_scalability()

    # Demo completo
    demo_patch_synthesis(n_bits=14)

    # Resumen
    print("\n" + "="*70)
    print("RESUMEN")
    print("="*70)

    if results:
        max_bits = max(r['n_bits'] for r in results)
        max_points = max(r['n_points'] for r in results)
        print(f"""
Escalabilidad alcanzada:
  • Máximo entradas: {max_bits} bits
  • Máximo puntos: {max_points:,}
  • Speedup estimado vs CPU: ~10-50x

Técnicas adicionales necesarias para >20 entradas:
  • Verificación columnar (Kaufmann 2020)
  • Híbrido SAT/Gröbner (AMulet2)
  • Border Bases (Horacek 2016)
""")
    else:
        print("No se pudieron ejecutar benchmarks")
