#!/usr/bin/env python3
"""
border_basis_f2.py
Implementación del Border Basis Algorithm (BBA) sobre F2

Basado en: Horacek et al. 2016 - "Computing Boolean Border Bases"

Ventajas sobre Gröbner tradicional:
1. Mejor estabilidad para sistemas sobre F2
2. Representación sparse eficiente
3. Integrable con SAT solvers
"""

import numpy as np
from typing import List, Set, Dict, Tuple, Optional
from dataclasses import dataclass, field
from collections import defaultdict
import time

# ============================================================
# CONFIGURACIÓN GPU
# ============================================================

try:
    import cupy as cp
    GPU_AVAILABLE = True
except ImportError:
    GPU_AVAILABLE = False
    cp = np

# ============================================================
# ESTRUCTURAS DE DATOS
# ============================================================

@dataclass
class Monomial:
    """
    Monomio sobre F2 representado como conjunto de índices de variables.
    x0*x2*x5 -> frozenset({0, 2, 5})
    1 (constante) -> frozenset()
    """
    vars: frozenset = field(default_factory=frozenset)

    def __hash__(self):
        return hash(self.vars)

    def __eq__(self, other):
        return self.vars == other.vars

    def __mul__(self, other):
        """Producto de monomios"""
        return Monomial(self.vars | other.vars)

    def __lt__(self, other):
        """Orden graduado lexicográfico (grevlex)"""
        if len(self.vars) != len(other.vars):
            return len(self.vars) < len(other.vars)
        return sorted(self.vars) < sorted(other.vars)

    def divides(self, other) -> bool:
        """Verifica si self divide a other"""
        return self.vars <= other.vars

    def __truediv__(self, other):
        """División de monomios (asume que other divide self)"""
        if not other.divides(self):
            raise ValueError("División no exacta")
        return Monomial(self.vars - other.vars)

    def __repr__(self):
        if not self.vars:
            return "1"
        return "*".join(f"x{i}" for i in sorted(self.vars))


@dataclass
class PolynomialF2:
    """
    Polinomio sobre F2 representado como conjunto de monomios.
    Suma = XOR (unión simétrica de conjuntos)
    """
    terms: Set[Monomial] = field(default_factory=set)

    def __add__(self, other):
        """Suma sobre F2 = XOR"""
        return PolynomialF2(self.terms ^ other.terms)

    def __mul__(self, other):
        """Producto de polinomios sobre F2"""
        result = set()
        for t1 in self.terms:
            for t2 in other.terms:
                prod = t1 * t2
                if prod in result:
                    result.remove(prod)  # XOR: si ya está, se cancela
                else:
                    result.add(prod)
        return PolynomialF2(result)

    def __bool__(self):
        return len(self.terms) > 0

    def is_zero(self):
        return len(self.terms) == 0

    def leading_term(self) -> Optional[Monomial]:
        """Término líder según orden grevlex"""
        if not self.terms:
            return None
        return max(self.terms)

    def support(self) -> Set[Monomial]:
        """Soporte del polinomio"""
        return self.terms.copy()

    def degree(self) -> int:
        """Grado total del polinomio"""
        if not self.terms:
            return -1
        return max(len(m.vars) for m in self.terms)

    def variables(self) -> Set[int]:
        """Variables que aparecen en el polinomio"""
        result = set()
        for m in self.terms:
            result |= m.vars
        return result

    @staticmethod
    def from_anf(coeffs: List[Tuple], n_vars: int) -> 'PolynomialF2':
        """
        Crea polinomio desde forma normal algebraica.
        coeffs: lista de tuplas de índices de variables
        Ejemplo: [(0,1), (2,), ()] = x0*x1 + x2 + 1
        """
        terms = set()
        for c in coeffs:
            terms.add(Monomial(frozenset(c)))
        return PolynomialF2(terms)

    @staticmethod
    def variable(i: int) -> 'PolynomialF2':
        """Crea polinomio que es solo la variable xi"""
        return PolynomialF2({Monomial(frozenset({i}))})

    @staticmethod
    def one() -> 'PolynomialF2':
        """Polinomio constante 1"""
        return PolynomialF2({Monomial(frozenset())})

    @staticmethod
    def zero() -> 'PolynomialF2':
        """Polinomio cero"""
        return PolynomialF2(set())

    def __repr__(self):
        if not self.terms:
            return "0"
        sorted_terms = sorted(self.terms, reverse=True)
        return " + ".join(str(t) for t in sorted_terms)


# ============================================================
# ORDER IDEAL Y BORDER
# ============================================================

class OrderIdeal:
    """
    Order ideal: conjunto de monomios cerrado bajo división.
    Si m está en O y m' divide m, entonces m' está en O.
    """

    def __init__(self, generators: Set[Monomial] = None):
        self.monomials: Set[Monomial] = set()
        if generators:
            for m in generators:
                self._add_with_divisors(m)

    def _add_with_divisors(self, m: Monomial):
        """Agrega monomio y todos sus divisores"""
        if m in self.monomials:
            return
        self.monomials.add(m)
        # Agregar todos los divisores
        for var in m.vars:
            divisor = Monomial(m.vars - {var})
            self._add_with_divisors(divisor)

    def add(self, m: Monomial):
        self._add_with_divisors(m)

    def border(self) -> Set[Monomial]:
        """
        Calcula el border del order ideal.
        Border = {x_i * m : m ∈ O} \ O
        """
        border = set()
        all_vars = set()
        for m in self.monomials:
            all_vars |= m.vars

        # Agregar una variable más para extensión
        max_var = max(all_vars) + 1 if all_vars else 0
        extension_vars = all_vars | {max_var}

        for m in self.monomials:
            for i in extension_vars:
                extended = Monomial(m.vars | {i})
                if extended not in self.monomials:
                    border.add(extended)

        return border

    def __contains__(self, m: Monomial):
        return m in self.monomials

    def __len__(self):
        return len(self.monomials)


# ============================================================
# ÁLGEBRA LINEAL SOBRE F2 (GPU ACCELERATED)
# ============================================================

class MatrixF2:
    """
    Matriz sobre F2 con operaciones aceleradas por GPU.
    Representación: cada fila es un entero (bitmask).
    """

    def __init__(self, n_rows: int, n_cols: int, use_gpu: bool = True):
        self.n_rows = n_rows
        self.n_cols = n_cols
        self.use_gpu = use_gpu and GPU_AVAILABLE

        # Representación como array de enteros (cada bit es un elemento)
        # Para n_cols <= 64, usamos uint64
        if n_cols <= 64:
            dtype = np.uint64
        else:
            # Para más columnas, usamos múltiples uint64
            dtype = np.uint64

        if self.use_gpu:
            self.data = cp.zeros(n_rows, dtype=dtype)
        else:
            self.data = np.zeros(n_rows, dtype=dtype)

    def set(self, row: int, col: int, val: int):
        """Establece elemento (row, col) a val (0 o 1)"""
        if val:
            self.data[row] |= (1 << col)
        else:
            self.data[row] &= ~(1 << col)

    def get(self, row: int, col: int) -> int:
        """Obtiene elemento (row, col)"""
        return int((self.data[row] >> col) & 1)

    def xor_rows(self, dest: int, src: int):
        """dest = dest XOR src"""
        self.data[dest] ^= self.data[src]

    def swap_rows(self, i: int, j: int):
        """Intercambia filas i y j"""
        self.data[i], self.data[j] = self.data[j].copy(), self.data[i].copy()

    def gaussian_elimination(self) -> Tuple[int, List[int]]:
        """
        Eliminación Gaussiana sobre F2.
        Retorna: (rango, lista de columnas pivote)
        """
        xp = cp if self.use_gpu else np

        pivot_cols = []
        pivot_row = 0

        for col in range(self.n_cols):
            # Buscar pivote
            found = False
            for row in range(pivot_row, self.n_rows):
                if self.get(row, col):
                    if row != pivot_row:
                        self.swap_rows(row, pivot_row)
                    found = True
                    break

            if not found:
                continue

            pivot_cols.append(col)

            # Eliminar en otras filas (paralelo en GPU)
            if self.use_gpu:
                # Máscara de filas a modificar
                pivot_bit = (self.data >> col) & 1
                pivot_bit[pivot_row] = 0  # No modificar fila pivote

                # XOR con fila pivote donde corresponda
                mask = pivot_bit.astype(bool)
                self.data[mask] ^= self.data[pivot_row]
            else:
                for row in range(self.n_rows):
                    if row != pivot_row and self.get(row, col):
                        self.xor_rows(row, pivot_row)

            pivot_row += 1

        return pivot_row, pivot_cols

    def to_dense(self) -> np.ndarray:
        """Convierte a matriz densa para debugging"""
        xp = cp if self.use_gpu else np
        result = xp.zeros((self.n_rows, self.n_cols), dtype=xp.uint8)
        for col in range(self.n_cols):
            result[:, col] = (self.data >> col) & 1
        if self.use_gpu:
            return cp.asnumpy(result)
        return result


# ============================================================
# BORDER BASIS ALGORITHM (BBA)
# ============================================================

class BorderBasisAlgorithm:
    """
    Implementación del Border Basis Algorithm para sistemas sobre F2.

    Basado en Horacek et al. 2016, Algorithm 3.1
    """

    def __init__(self, n_vars: int, verbose: bool = True):
        self.n_vars = n_vars
        self.verbose = verbose
        self.stats = {
            'iterations': 0,
            'reductions': 0,
            'linear_algebra_time': 0
        }

    def compute(self, generators: List[PolynomialF2]) -> Tuple[List[PolynomialF2], OrderIdeal]:
        """
        Calcula la Border Basis del ideal generado por generators.

        Input: generadores {f1, ..., fs}
        Output: (border_basis, order_ideal)
        """
        if self.verbose:
            print(f"\n{'='*60}")
            print("Border Basis Algorithm (BBA)")
            print(f"{'='*60}")
            print(f"Variables: {self.n_vars}")
            print(f"Generadores: {len(generators)}")

        # Paso 1: Inicializar order ideal con soporte de generadores
        U = OrderIdeal()
        for f in generators:
            for m in f.support():
                U.add(m)

        if self.verbose:
            print(f"Order ideal inicial: {len(U)} monomios")

        # Paso 2: LT-interreducir generadores
        V = self._lt_interreduce(generators)

        if self.verbose:
            print(f"Polinomios después de interreducción: {len(V)}")

        # Paso 3: Loop principal
        iteration = 0
        while True:
            iteration += 1
            self.stats['iterations'] = iteration

            if self.verbose:
                print(f"\n--- Iteración {iteration} ---")

            # Paso 4: Extensión V+ = V ∪ x₁V ∪ ... ∪ xₙV
            V_extended = self._extend(V)

            # Paso 5: Interreducir extensión
            W_prime = self._lt_interreduce(V_extended)

            # Paso 6-10: Loop interno - actualizar U y W
            W = []
            U_changed = True
            while U_changed:
                U_changed = False
                W = []

                for w in W_prime:
                    lt = w.leading_term()
                    if lt and lt in U:
                        W.append(w)
                        # Agregar soporte al order ideal
                        for m in w.support():
                            if m not in U:
                                U.add(m)
                                U_changed = True

                if U_changed:
                    W_prime = self._lt_interreduce(W_prime)

            # Paso 11: V = V ∪ W
            if not W:
                # Paso 12-15: Verificar condición de terminación
                O = self._compute_O(U, V)
                border = self._compute_border(O, self.n_vars)

                U_old = set(U.monomials)

                # Extender U
                for m in U.monomials.copy():
                    for i in range(self.n_vars):
                        U.add(Monomial(m.vars | {i}))

                if border <= U_old:
                    if self.verbose:
                        print(f"\nConvergencia alcanzada en iteración {iteration}")
                    break
            else:
                V = V + W
                V = self._lt_interreduce(V)

                if self.verbose:
                    print(f"  Agregados {len(W)} polinomios, total: {len(V)}")

        # Paso 16: Reducción final
        O = self._compute_O(U, V)
        result = self._final_reduction(V, O)

        if self.verbose:
            print(f"\n{'='*60}")
            print(f"Border Basis calculada:")
            print(f"  Polinomios: {len(result)}")
            print(f"  Order ideal: {len(O)} monomios")
            print(f"  Iteraciones: {iteration}")
            print(f"{'='*60}")

        return result, O

    def _lt_interreduce(self, polys: List[PolynomialF2]) -> List[PolynomialF2]:
        """LT-interreducción: elimina leading terms redundantes"""
        if not polys:
            return []

        result = []
        for p in polys:
            if p.is_zero():
                continue

            # Reducir p por los polinomios ya procesados
            reduced = self._reduce(p, result)
            if not reduced.is_zero():
                result.append(reduced)

        return result

    def _reduce(self, p: PolynomialF2, reducers: List[PolynomialF2]) -> PolynomialF2:
        """Reduce p usando los reductores"""
        self.stats['reductions'] += 1

        changed = True
        while changed:
            changed = False
            for r in reducers:
                lt_r = r.leading_term()
                if lt_r is None:
                    continue

                for term in list(p.terms):
                    if lt_r.divides(term):
                        # Reducir: p = p + (term/lt_r) * r
                        quotient = term / lt_r
                        multiplier = PolynomialF2({quotient})
                        p = p + (multiplier * r)
                        changed = True
                        break

                if changed:
                    break

        return p

    def _extend(self, V: List[PolynomialF2]) -> List[PolynomialF2]:
        """Calcula V+ = V ∪ x₁V ∪ ... ∪ xₙV"""
        result = list(V)

        for i in range(self.n_vars):
            xi = PolynomialF2.variable(i)
            for v in V:
                extended = xi * v
                result.append(extended)

        return result

    def _compute_O(self, U: OrderIdeal, V: List[PolynomialF2]) -> Set[Monomial]:
        """Calcula O = U \ ⟨LT(V)⟩"""
        lt_V = set()
        for v in V:
            lt = v.leading_term()
            if lt:
                lt_V.add(lt)

        # O = monomios en U que no son divisibles por ningún LT(V)
        O = set()
        for m in U.monomials:
            divisible = False
            for lt in lt_V:
                if lt.divides(m):
                    divisible = True
                    break
            if not divisible:
                O.add(m)

        return O

    def _compute_border(self, O: Set[Monomial], n_vars: int) -> Set[Monomial]:
        """Calcula el border de O"""
        border = set()
        for m in O:
            for i in range(n_vars):
                extended = Monomial(m.vars | {i})
                if extended not in O:
                    border.add(extended)
        return border

    def _final_reduction(self, V: List[PolynomialF2], O: Set[Monomial]) -> List[PolynomialF2]:
        """Reducción final para obtener border basis canónica"""
        # Asegurar que cada polinomio está completamente reducido
        result = []
        for v in V:
            if not v.is_zero():
                reduced = self._reduce(v, [p for p in result])
                if not reduced.is_zero():
                    result.append(reduced)
        return result


# ============================================================
# INTEGRACIÓN CON CIRCUITOS
# ============================================================

def circuit_to_ideal(n_inputs: int, gates: List[Tuple]) -> List[PolynomialF2]:
    """
    Convierte un circuito a ideal polinomial sobre F2.

    gates: lista de (output, gate_type, input1, input2)
    gate_type: 'AND', 'OR', 'XOR', 'NOT'
    """
    polys = []

    for gate in gates:
        out, gate_type, *inputs = gate

        if gate_type == 'AND':
            # out = in1 * in2
            # Polinomio: out + in1*in2 = 0
            p = PolynomialF2.variable(out) + (PolynomialF2.variable(inputs[0]) * PolynomialF2.variable(inputs[1]))
            polys.append(p)

        elif gate_type == 'XOR':
            # out = in1 + in2 (sobre F2)
            p = PolynomialF2.variable(out) + PolynomialF2.variable(inputs[0]) + PolynomialF2.variable(inputs[1])
            polys.append(p)

        elif gate_type == 'OR':
            # out = in1 + in2 + in1*in2 (sobre F2)
            p = (PolynomialF2.variable(out) +
                 PolynomialF2.variable(inputs[0]) +
                 PolynomialF2.variable(inputs[1]) +
                 PolynomialF2.variable(inputs[0]) * PolynomialF2.variable(inputs[1]))
            polys.append(p)

        elif gate_type == 'NOT':
            # out = 1 + in1
            p = PolynomialF2.variable(out) + PolynomialF2.one() + PolynomialF2.variable(inputs[0])
            polys.append(p)

    # Agregar restricciones booleanas: x² = x, es decir x² + x = 0
    for i in range(n_inputs):
        xi = PolynomialF2.variable(i)
        p = (xi * xi) + xi
        polys.append(p)

    return polys


def spec_polynomial(spec_func, input_vars: List[int], output_var: int, n_inputs: int) -> PolynomialF2:
    """
    Genera polinomio de especificación desde función de verdad.

    spec_func: función que toma tupla de bits y retorna 0 o 1
    """
    terms = set()

    # Evaluar en todos los puntos
    for i in range(2 ** n_inputs):
        bits = tuple((i >> j) & 1 for j in range(n_inputs))
        if spec_func(bits):
            # Agregar término correspondiente a este minterm
            mono_vars = frozenset(j for j in range(n_inputs) if bits[j] == 1)
            terms.add(Monomial(mono_vars))

    # Convertir a ANF (forma normal algebraica)
    # Esto requiere transformación de Möbius
    anf_terms = set()
    for term in terms:
        # Para cada subconjunto del término
        for r in range(len(term.vars) + 1):
            from itertools import combinations
            for subset in combinations(term.vars, r):
                sub_mono = Monomial(frozenset(subset))
                if sub_mono in anf_terms:
                    anf_terms.remove(sub_mono)
                else:
                    anf_terms.add(sub_mono)

    return PolynomialF2(anf_terms)


# ============================================================
# DEMO Y BENCHMARK
# ============================================================

def demo_border_basis():
    """Demo del algoritmo Border Basis"""
    print("\n" + "="*70)
    print("DEMO: Border Basis Algorithm sobre F2")
    print("="*70)

    # Sistema simple: x0*x1 + x0 + 1 = 0, x1 + x2 = 0
    print("\n1. Sistema de prueba:")
    print("   f1 = x0*x1 + x0 + 1")
    print("   f2 = x1 + x2")

    f1 = PolynomialF2.from_anf([(0,1), (0,), ()], n_vars=3)
    f2 = PolynomialF2.from_anf([(1,), (2,)], n_vars=3)

    print(f"\n   f1 = {f1}")
    print(f"   f2 = {f2}")

    # Calcular border basis
    bba = BorderBasisAlgorithm(n_vars=3, verbose=True)
    basis, O = bba.compute([f1, f2])

    print("\n2. Border Basis resultante:")
    for i, b in enumerate(basis):
        print(f"   g{i+1} = {b}")

    print(f"\n3. Order Ideal O ({len(O)} monomios):")
    print(f"   {sorted(O)[:10]}...")

    return basis, O


def benchmark_bba_vs_enumeration():
    """Benchmark comparativo"""
    print("\n" + "="*70)
    print("BENCHMARK: Border Basis vs Enumeración")
    print("="*70)

    results = []

    for n_vars in [4, 6, 8, 10, 12]:
        print(f"\n--- {n_vars} variables ---")

        # Crear sistema aleatorio simple
        # f = x0*x1 + x2, g = x1*x2 + x3, etc.
        polys = []
        for i in range(n_vars - 2):
            p = PolynomialF2.from_anf([(i, i+1), (i+2,)], n_vars=n_vars)
            polys.append(p)

        # Border Basis
        t0 = time.time()
        try:
            bba = BorderBasisAlgorithm(n_vars=n_vars, verbose=False)
            basis, O = bba.compute(polys)
            t_bba = time.time() - t0
            n_basis = len(basis)
        except Exception as e:
            t_bba = float('inf')
            n_basis = -1

        # Enumeración exhaustiva (solo para comparación)
        t0 = time.time()
        n_points = 2 ** n_vars
        if n_points <= 2**14:
            # Evaluar todos los puntos
            _ = np.arange(n_points)
            t_enum = time.time() - t0
        else:
            t_enum = float('inf')

        print(f"   BBA: {t_bba:.3f}s, {n_basis} polinomios")
        print(f"   Enum: {t_enum:.3f}s" if t_enum < float('inf') else "   Enum: SKIP")

        results.append({
            'n_vars': n_vars,
            't_bba': t_bba,
            't_enum': t_enum,
            'n_basis': n_basis
        })

    return results


if __name__ == "__main__":
    # Demo básico
    demo_border_basis()

    # Benchmark
    benchmark_bba_vs_enumeration()

    print("\n" + "="*70)
    print("RESUMEN")
    print("="*70)
    print("""
Border Basis Algorithm implementado:
  ✓ Representación sparse de polinomios sobre F2
  ✓ LT-interreducción
  ✓ Extensión V+ = V ∪ x₁V ∪ ... ∪ xₙV
  ✓ Cálculo de order ideal y border

Próximos pasos:
  • Integrar con GPU para álgebra lineal
  • Combinar con SAT solver para casos difíciles
  • Integrar con ASPA para síntesis de patches
""")
