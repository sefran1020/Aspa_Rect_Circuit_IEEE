#!/usr/bin/env python3
"""
Análisis Estadístico Completo — Benchmarks ASPA
Genera tablas LaTeX y figuras PDF para paper de investigación.

Uso: python analysis_estadistico_completo.py
"""

import warnings
warnings.filterwarnings('ignore', category=FutureWarning)

import pandas as pd
import numpy as np
from scipy import stats
from scipy.optimize import curve_fit
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import seaborn as sns

# ============================================================
# CONFIGURACIÓN
# ============================================================

RESULTS_DIR = Path(__file__).parent / "results_estadisticos"
OUTPUT_DIR = Path(__file__).parent / "analysis_output"
TABLES_DIR = OUTPUT_DIR / "tables"
FIGURES_DIR = OUTPUT_DIR / "figures"

ALPHA = 0.05
CATEGORY_COLORS = {
    'mult': '#2196F3',
    'adder': '#4CAF50',
    'iscas85': '#FF9800',
    'iscas89': '#E91E63',
    'gf': '#9C27B0'
}
CATEGORY_LABELS = {
    'mult': 'Multipliers',
    'adder': 'Adders',
    'iscas85': "ISCAS'85",
    'iscas89': "ISCAS'89",
    'gf': 'Galois Field'
}

# Matplotlib para publicación
plt.rcParams.update({
    'font.family': 'serif',
    'font.size': 10,
    'axes.labelsize': 10,
    'axes.titlesize': 11,
    'xtick.labelsize': 8,
    'ytick.labelsize': 8,
    'legend.fontsize': 9,
    'figure.dpi': 300,
    'savefig.dpi': 300,
    'savefig.bbox': 'tight',
    'savefig.pad_inches': 0.05,
})
sns.set_style("whitegrid")

# ============================================================
# SECCIÓN 1: CARGA Y CONSOLIDACIÓN DE DATOS
# ============================================================

def load_and_consolidate():
    """Carga todos los CSV raw y consolida en un DataFrame único."""
    # Archivos definitivos (30 corridas, timestamps más recientes)
    target_files = {
        'mult': sorted(RESULTS_DIR.glob("raw_mult_20260327_18*.csv")) +
                sorted(RESULTS_DIR.glob("raw_mult_20260327_19*.csv")),
        'adder': [RESULTS_DIR / "raw_adder_20260327_195233.csv"],
        'iscas85': [RESULTS_DIR / "raw_iscas85_20260327_195251.csv"],
        'iscas89': [RESULTS_DIR / "raw_iscas89_20260327_195412.csv"],
        'gf': [RESULTS_DIR / "raw_gf_20260327_212647.csv"],
    }

    frames = []
    for cat, files in target_files.items():
        for f in files:
            if not f.exists():
                print(f"  WARN: {f.name} no encontrado, omitiendo")
                continue
            df = pd.read_csv(f)
            if 'mem_mb' not in df.columns:
                df['mem_mb'] = np.nan
            # Solo archivos con 30 corridas por circuito
            counts = df.groupby('circuit').size()
            df = df[df['circuit'].isin(counts[counts == 30].index)]
            if len(df) > 0:
                frames.append(df)

    df = pd.concat(frames, ignore_index=True)
    df['success'] = df['success'].astype(str).str.lower() == 'true'
    df['n_bits'] = df['n_bits'].astype(int)

    # Deduplicar: si un circuito aparece múltiple veces, quedarse con el último
    df = df.drop_duplicates(subset=['circuit', 'run'], keep='last')

    print(f"  Datos consolidados: {len(df)} filas, {df['circuit'].nunique()} circuitos, "
          f"{df['category'].nunique()} categorías")
    return df


def compute_circuit_stats(df):
    """Estadísticas por circuito."""
    t_crit = stats.t.ppf(1 - ALPHA/2, df=29)
    rows = []
    for circuit, g in df.groupby('circuit'):
        n = len(g)
        t_crit_n = stats.t.ppf(1 - ALPHA/2, df=n-1)
        for var in ['t_total', 't_verify', 't_synthesis']:
            m, s = g[var].mean(), g[var].std(ddof=1)
            ci = t_crit_n * s / np.sqrt(n)
            rows.append({
                'circuit': circuit,
                'category': g['category'].iloc[0],
                'n_bits': g['n_bits'].iloc[0],
                'variable': var,
                'mean': m, 'std': s, 'median': g[var].median(),
                'min': g[var].min(), 'max': g[var].max(),
                'ci95': ci, 'cv_pct': 100*s/m if m > 0 else np.nan,
                'n': n,
            })
    stats_df = pd.DataFrame(rows)

    # Agregar métricas generales por circuito
    summary = df.groupby('circuit').agg(
        category=('category', 'first'),
        n_bits=('n_bits', 'first'),
        search_space=('search_space', 'first'),
        mean_total=('t_total', 'mean'),
        std_total=('t_total', 'std'),
        mean_verify=('t_verify', 'mean'),
        mean_synth=('t_synthesis', 'mean'),
        mean_error_rate=('error_rate', 'mean'),
        mean_terms=('n_terms', 'mean'),
        mean_mem=('mem_mb', 'mean'),
        max_mem=('mem_mb', 'max'),
        n_success=('success', 'sum'),
        n_runs=('success', 'count'),
    ).reset_index()
    summary['ci95_total'] = t_crit * summary['std_total'] / np.sqrt(summary['n_runs'])
    summary['cv_total'] = 100 * summary['std_total'] / summary['mean_total']

    return stats_df, summary


# ============================================================
# SECCIÓN 2: TEST DE NORMALIDAD (Shapiro-Wilk)
# ============================================================

def test_normality(df):
    """Aplica Shapiro-Wilk a t_total de cada circuito."""
    print("\n" + "="*70)
    print("SECCIÓN 2: Test de Normalidad (Shapiro-Wilk)")
    print("="*70)

    rows = []
    for circuit, g in df.groupby('circuit'):
        for var in ['t_total', 't_verify', 't_synthesis']:
            data = g[var].values
            if data.std() < 1e-15:
                W, p = np.nan, np.nan
            else:
                W, p = stats.shapiro(data)
            rows.append({
                'circuit': circuit,
                'category': g['category'].iloc[0],
                'n_bits': g['n_bits'].iloc[0],
                'variable': var,
                'W': W, 'p_value': p,
                'normal': p >= ALPHA if not np.isnan(p) else None,
            })

    norm_df = pd.DataFrame(rows)

    # Resumen
    total_tests = norm_df[norm_df['variable'] == 't_total']
    n_normal = total_tests['normal'].sum()
    n_total = len(total_tests)
    print(f"  t_total: {n_normal}/{n_total} circuitos pasan normalidad (α={ALPHA})")

    synth_tests = norm_df[norm_df['variable'] == 't_synthesis']
    n_normal_s = synth_tests['normal'].sum()
    print(f"  t_synthesis: {n_normal_s}/{len(synth_tests)} pasan normalidad")

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n\\caption{Test de normalidad Shapiro-Wilk ($\\alpha=0.05$)}\n"
    tex += "\\label{tab:normality}\n\\small\n"
    tex += "\\begin{tabular}{llrrrl}\n\\toprule\n"
    tex += "Circuito & Cat. & $W_{total}$ & $p_{total}$ & $W_{synth}$ & Normal \\\\\n\\midrule\n"
    for circuit in total_tests.sort_values(['category', 'n_bits'])['circuit']:
        row_t = total_tests[total_tests['circuit'] == circuit].iloc[0]
        row_s = synth_tests[synth_tests['circuit'] == circuit].iloc[0]
        cat = CATEGORY_LABELS.get(row_t['category'], row_t['category'])[:6]
        normal_str = "Sí" if row_t['normal'] else "No"
        if np.isnan(row_t['W']):
            tex += f"{circuit} & {cat} & --- & --- & --- & Deg. \\\\\n"
        else:
            tex += f"{circuit} & {cat} & {row_t['W']:.4f} & {row_t['p_value']:.4f} & {row_s['W']:.4f} & {normal_str} \\\\\n"
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_normality.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_normality.tex'}")

    return norm_df


# ============================================================
# SECCIÓN 3: ANÁLISIS DE ESCALABILIDAD (Regresión)
# ============================================================

def analyze_scalability(df, summary):
    """Regresión de t_total vs n_bits para multiplicadores."""
    print("\n" + "="*70)
    print("SECCIÓN 3: Análisis de Escalabilidad")
    print("="*70)

    mult = summary[summary['category'] == 'mult'].sort_values('n_bits').copy()
    x = mult['n_bits'].values.astype(float)
    y = mult['mean_total'].values
    y_err = mult['ci95_total'].values

    # Modelo 1: Lineal
    slope, intercept, r_lin, p_lin, se_lin = stats.linregress(x, y)
    y_pred_lin = slope * x + intercept
    r2_lin = r_lin**2
    aic_lin = len(x) * np.log(np.mean((y - y_pred_lin)**2)) + 2*2

    # Modelo 2: Power law (log-log)
    log_x = np.log(x)
    log_y = np.log(y)
    alpha_pw, beta_pw, r_pw, p_pw, se_pw = stats.linregress(log_x, log_y)
    y_pred_pw = np.exp(beta_pw) * x**alpha_pw
    r2_pw = 1 - np.sum((y - y_pred_pw)**2) / np.sum((y - np.mean(y))**2)
    aic_pw = len(x) * np.log(np.mean((y - y_pred_pw)**2)) + 2*2

    # CI del exponente (power law)
    n_pts = len(x)
    se_alpha = se_pw
    ci_alpha = stats.t.ppf(1 - ALPHA/2, df=n_pts-2) * se_alpha

    # Modelo 3: Cuadrático
    coeffs_quad = np.polyfit(x, y, 2)
    y_pred_quad = np.polyval(coeffs_quad, x)
    r2_quad = 1 - np.sum((y - y_pred_quad)**2) / np.sum((y - np.mean(y))**2)
    aic_quad = len(x) * np.log(np.mean((y - y_pred_quad)**2)) + 2*3

    print(f"  Lineal:     R²={r2_lin:.6f}, AIC={aic_lin:.2f}")
    print(f"  Power law:  α={alpha_pw:.4f} ± {ci_alpha:.4f}, R²={r2_pw:.6f}, AIC={aic_pw:.2f}")
    print(f"  Cuadrático: R²={r2_quad:.6f}, AIC={aic_quad:.2f}")
    print(f"  → Mejor modelo: Power law t ∝ n^{alpha_pw:.4f}")

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Comparación de modelos de escalabilidad (multiplicadores)}\n"
    tex += "\\label{tab:scalability_regression}\n"
    tex += "\\begin{tabular}{lcccc}\n\\toprule\n"
    tex += "Modelo & Parámetros & $R^2$ & AIC & Mejor \\\\\n\\midrule\n"
    tex += f"Lineal & $t = {slope:.4f}n + {intercept:.2f}$ & {r2_lin:.4f} & {aic_lin:.1f} & \\\\\n"
    tex += f"Power law & $t \\propto n^{{{alpha_pw:.4f} \\pm {ci_alpha:.4f}}}$ & {r2_pw:.4f} & {aic_pw:.1f} & "
    best = min([(aic_lin, 'lin'), (aic_pw, 'pw'), (aic_quad, 'quad')])[1]
    tex += ("$\\checkmark$" if best == 'pw' else "") + " \\\\\n"
    tex += f"Cuadrático & $t = {coeffs_quad[0]:.2e}n^2 + \\ldots$ & {r2_quad:.4f} & {aic_quad:.1f} & "
    tex += ("$\\checkmark$" if best == 'quad' else "") + " \\\\\n"
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_scalability_regression.tex").write_text(tex)

    # Figura: log-log con regresión
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10, 4))

    # Panel izquierdo: escala lineal
    ax1.errorbar(x, y, yerr=y_err, fmt='o', color=CATEGORY_COLORS['mult'],
                 markersize=5, capsize=3, label='Data')
    x_smooth = np.linspace(x.min(), x.max(), 200)
    ax1.plot(x_smooth, np.exp(beta_pw) * x_smooth**alpha_pw, '--',
             color='#E91E63', label=f'$t \\propto n^{{{alpha_pw:.3f}}}$')
    ax1.set_xlabel('Circuit size (bits)')
    ax1.set_ylabel('Total time (s)')
    ax1.set_title('Time scalability')
    ax1.legend()

    # Panel derecho: log-log
    ax2.errorbar(np.log10(x), np.log10(y), yerr=y_err/(y*np.log(10)),
                 fmt='o', color=CATEGORY_COLORS['mult'], markersize=5, capsize=3)
    x_log = np.linspace(np.log10(x.min()), np.log10(x.max()), 200)
    ax2.plot(x_log, alpha_pw * x_log + beta_pw/np.log(10),
             '--', color='#E91E63', label=f'Slope = {alpha_pw:.3f}')
    ax2.set_xlabel('$\\log_{10}$(bits)')
    ax2.set_ylabel('$\\log_{10}$(tiempo)')
    ax2.set_title('Scalability (log-log)')
    ax2.legend()

    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_scalability_regression.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_scalability_regression.pdf'}")

    return {'alpha': alpha_pw, 'ci_alpha': ci_alpha, 'r2': r2_pw, 'best_model': best}


# ============================================================
# SECCIÓN 4: DESCOMPOSICIÓN TEMPORAL
# ============================================================

def analyze_time_decomposition(df, summary):
    """Proporciones de verificación vs síntesis vs overhead."""
    print("\n" + "="*70)
    print("SECCIÓN 4: Descomposición Temporal")
    print("="*70)

    summary = summary.copy()
    summary['pct_verify'] = 100 * summary['mean_verify'] / summary['mean_total']
    summary['pct_synth'] = 100 * summary['mean_synth'] / summary['mean_total']
    summary['pct_overhead'] = 100 - summary['pct_verify'] - summary['pct_synth']

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Descomposición temporal por circuito}\n"
    tex += "\\label{tab:time_decomposition}\n\\small\n"
    tex += "\\begin{tabular}{llrrrr}\n\\toprule\n"
    tex += "Circuito & Cat. & Total (s) & Verif. (\\%) & Sínt. (\\%) & Overhead (\\%) \\\\\n\\midrule\n"
    prev_cat = None
    for _, row in summary.sort_values(['category', 'n_bits']).iterrows():
        if prev_cat and prev_cat != row['category']:
            tex += "\\midrule\n"
        prev_cat = row['category']
        cat = CATEGORY_LABELS.get(row['category'], row['category'])[:6]
        tex += (f"{row['circuit']} & {cat} & {row['mean_total']:.4f} & "
                f"{row['pct_verify']:.1f} & {row['pct_synth']:.1f} & {row['pct_overhead']:.1f} \\\\\n")
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_time_decomposition.tex").write_text(tex)

    # Resumen por categoría
    cat_summary = summary.groupby('category').agg(
        pct_verify=('pct_verify', 'mean'),
        pct_synth=('pct_synth', 'mean'),
        pct_overhead=('pct_overhead', 'mean'),
    )
    print("  Promedios por categoría:")
    for cat, row in cat_summary.iterrows():
        print(f"    {CATEGORY_LABELS.get(cat, cat):20s}: "
              f"Verif={row['pct_verify']:.1f}% Sínt={row['pct_synth']:.1f}% Over={row['pct_overhead']:.1f}%")

    # Figura: stacked bars
    fig, ax = plt.subplots(figsize=(12, 5))
    s = summary.sort_values(['category', 'n_bits'])
    circuits = s['circuit'].values
    x_pos = np.arange(len(circuits))

    colors_cats = [CATEGORY_COLORS[c] for c in s['category']]
    ax.bar(x_pos, s['pct_verify'], label='Verification', color='#42A5F5', alpha=0.85)
    ax.bar(x_pos, s['pct_synth'], bottom=s['pct_verify'], label='Synthesis', color='#EF5350', alpha=0.85)
    ax.bar(x_pos, s['pct_overhead'],
           bottom=s['pct_verify'].values + s['pct_synth'].values,
           label='Overhead', color='#BDBDBD', alpha=0.85)

    ax.set_xticks(x_pos)
    ax.set_xticklabels(circuits, rotation=45, ha='right', fontsize=7)
    ax.set_ylabel('Percentage of total time')
    ax.set_title('Time decomposition by circuit')
    ax.legend(loc='upper right')
    ax.set_ylim(0, 105)

    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_time_decomposition.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_time_decomposition.pdf'}")

    return summary


# ============================================================
# SECCIÓN 5: TAMAÑO DE EFECTO (Cohen's d)
# ============================================================

def analyze_effect_sizes(df, summary):
    """Cohen's d entre categorías usando log(t_total) normalizado."""
    print("\n" + "="*70)
    print("SECCIÓN 5: Tamaño de Efecto (Cohen's d)")
    print("="*70)

    # Usar CV% por circuito como métrica comparable entre categorías
    cats = sorted(df['category'].unique())
    # Calcular log(t_total) medio por circuito y comparar entre categorías
    circuit_means = df.groupby(['circuit', 'category'])['t_total'].mean().reset_index()
    circuit_means['log_t'] = np.log(circuit_means['t_total'])

    n_cats = len(cats)
    d_matrix = pd.DataFrame(np.zeros((n_cats, n_cats)), index=cats, columns=cats)

    for i, c1 in enumerate(cats):
        for j, c2 in enumerate(cats):
            if i >= j:
                continue
            g1 = circuit_means[circuit_means['category'] == c1]['log_t'].values
            g2 = circuit_means[circuit_means['category'] == c2]['log_t'].values
            if len(g1) < 2 or len(g2) < 2:
                d_matrix.loc[c1, c2] = np.nan
                d_matrix.loc[c2, c1] = np.nan
                continue
            pooled_std = np.sqrt((g1.var(ddof=1) + g2.var(ddof=1)) / 2)
            if pooled_std > 0:
                d = (g1.mean() - g2.mean()) / pooled_std
            else:
                d = 0
            d_matrix.loc[c1, c2] = d
            d_matrix.loc[c2, c1] = -d

    print("  Matriz de Cohen's d (log t_total):")
    print(d_matrix.round(2).to_string())

    # Interpretación
    def interpret_d(d):
        d = abs(d)
        if d < 0.2: return "insignificante"
        elif d < 0.5: return "pequeño"
        elif d < 0.8: return "mediano"
        else: return "grande"

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Tamaño de efecto (Cohen's $d$) entre categorías sobre $\\log(t_{total})$}\n"
    tex += "\\label{tab:effect_sizes}\n"
    tex += "\\begin{tabular}{l" + "r" * n_cats + "}\n\\toprule\n"
    tex += " & " + " & ".join([CATEGORY_LABELS.get(c, c)[:6] for c in cats]) + " \\\\\n\\midrule\n"
    for c1 in cats:
        tex += CATEGORY_LABELS.get(c1, c1)[:6]
        for c2 in cats:
            v = d_matrix.loc[c1, c2]
            if c1 == c2:
                tex += " & ---"
            elif np.isnan(v):
                tex += " & n/a"
            else:
                tex += f" & {v:.2f}"
        tex += " \\\\\n"
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_effect_sizes.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_effect_sizes.tex'}")

    # Heatmap
    fig, ax = plt.subplots(figsize=(6, 5))
    mask = np.eye(n_cats, dtype=bool)
    labels = [CATEGORY_LABELS.get(c, c) for c in cats]
    d_plot = d_matrix.copy()
    d_plot.index = labels
    d_plot.columns = labels
    sns.heatmap(d_plot.astype(float), annot=True, fmt=".2f", cmap='RdBu_r',
                center=0, mask=mask, ax=ax, square=True, vmin=-3, vmax=3,
                cbar_kws={'label': "Cohen's d"})
    ax.set_title("Effect size between categories")
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_effect_sizes_heatmap.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_effect_sizes_heatmap.pdf'}")

    return d_matrix


# ============================================================
# SECCIÓN 6: ANÁLISIS DE CORRELACIÓN
# ============================================================

def analyze_correlations(df, summary):
    """Correlación Spearman entre variables clave."""
    print("\n" + "="*70)
    print("SECCIÓN 6: Análisis de Correlación")
    print("="*70)

    vars_of_interest = ['n_bits', 'mean_total', 'mean_synth', 'mean_verify',
                        'mean_terms', 'mean_error_rate', 'mean_mem']
    var_labels = {
        'n_bits': '$n_{bits}$',
        'mean_total': '$\\bar{t}_{total}$',
        'mean_synth': '$\\bar{t}_{synth}$',
        'mean_verify': '$\\bar{t}_{verify}$',
        'mean_terms': '$\\bar{n}_{terms}$',
        'mean_error_rate': '$\\bar{\\epsilon}$',
        'mean_mem': '$\\bar{M}_{MB}$',
    }

    data = summary[vars_of_interest].dropna()
    n_vars = len(vars_of_interest)
    n_circuits = len(data)

    # Spearman
    rho_matrix = np.zeros((n_vars, n_vars))
    p_matrix = np.zeros((n_vars, n_vars))
    for i in range(n_vars):
        for j in range(n_vars):
            if i == j:
                rho_matrix[i, j] = 1.0
                p_matrix[i, j] = 0.0
            else:
                rho, p = stats.spearmanr(data.iloc[:, i], data.iloc[:, j])
                rho_matrix[i, j] = rho
                p_matrix[i, j] = p

    # Bonferroni
    n_comparisons = n_vars * (n_vars - 1) // 2
    p_bonf = np.minimum(p_matrix * n_comparisons, 1.0)

    labels_short = ['bits', 't_tot', 't_syn', 't_ver', 'terms', 'err', 'mem']

    print(f"  Correlaciones Spearman ({n_circuits} circuitos):")
    print(f"  Correcciones: Bonferroni ({n_comparisons} comparaciones)")

    # Correlaciones clave
    key_pairs = [
        ('n_bits', 'mean_total', 'bits vs t_total'),
        ('n_bits', 'mean_mem', 'bits vs memoria'),
        ('mean_error_rate', 'mean_terms', 'error_rate vs n_terms'),
        ('mean_total', 'mean_mem', 't_total vs memoria'),
    ]
    for v1, v2, label in key_pairs:
        i, j = vars_of_interest.index(v1), vars_of_interest.index(v2)
        sig = "*" if p_bonf[i, j] < 0.05 else ""
        sig += "*" if p_bonf[i, j] < 0.01 else ""
        sig += "*" if p_bonf[i, j] < 0.001 else ""
        print(f"    {label:25s}: ρ={rho_matrix[i,j]:+.3f} (p_bonf={p_bonf[i,j]:.4f}) {sig}")

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Matriz de correlación Spearman (Bonferroni corregida)}\n"
    tex += "\\label{tab:correlations}\n\\small\n"
    tex += "\\begin{tabular}{l" + "r" * n_vars + "}\n\\toprule\n"
    tex += " & " + " & ".join(labels_short) + " \\\\\n\\midrule\n"
    for i in range(n_vars):
        tex += labels_short[i]
        for j in range(n_vars):
            if i == j:
                tex += " & 1.00"
            else:
                sig = ""
                if p_bonf[i, j] < 0.001: sig = "^{***}"
                elif p_bonf[i, j] < 0.01: sig = "^{**}"
                elif p_bonf[i, j] < 0.05: sig = "^{*}"
                tex += f" & ${rho_matrix[i,j]:.2f}{sig}$"
        tex += " \\\\\n"
    tex += "\\bottomrule\n\\end{tabular}\n"
    tex += "\\\\[2pt]\\footnotesize $^{*}p<0.05$, $^{**}p<0.01$, $^{***}p<0.001$ (Bonferroni)\n"
    tex += "\\end{table}\n"
    (TABLES_DIR / "tab_correlations.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_correlations.tex'}")

    # Heatmap
    fig, ax = plt.subplots(figsize=(7, 6))
    rho_df = pd.DataFrame(rho_matrix, index=labels_short, columns=labels_short)

    # Anotaciones con significancia
    annot = np.empty_like(rho_matrix, dtype=object)
    for i in range(n_vars):
        for j in range(n_vars):
            if i == j:
                annot[i, j] = ""
            else:
                sig = ""
                if p_bonf[i, j] < 0.001: sig = "***"
                elif p_bonf[i, j] < 0.01: sig = "**"
                elif p_bonf[i, j] < 0.05: sig = "*"
                annot[i, j] = f"{rho_matrix[i,j]:.2f}{sig}"

    mask = np.triu(np.ones_like(rho_matrix, dtype=bool))
    sns.heatmap(rho_df, annot=annot, fmt='', cmap='RdBu_r', center=0,
                mask=mask, ax=ax, square=True, vmin=-1, vmax=1,
                cbar_kws={'label': 'Spearman ρ'})
    ax.set_title('Spearman correlations between variables')
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_correlation_heatmap.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_correlation_heatmap.pdf'}")

    return rho_matrix, p_bonf


# ============================================================
# SECCIÓN 7: DETECCIÓN DE OUTLIERS
# ============================================================

def detect_outliers(df):
    """Detección de outliers por IQR y análisis de warmup."""
    print("\n" + "="*70)
    print("SECCIÓN 7: Detección de Outliers")
    print("="*70)

    rows = []
    warmup_outliers = 0
    total_outliers = 0

    for circuit, g in df.groupby('circuit'):
        data = g['t_total'].values
        runs = g['run'].values
        Q1, Q3 = np.percentile(data, [25, 75])
        IQR = Q3 - Q1
        lo, hi = Q1 - 1.5*IQR, Q3 + 1.5*IQR
        outlier_mask = (data < lo) | (data > hi)
        n_out = outlier_mask.sum()
        total_outliers += n_out

        mean_with = data.mean()
        mean_without = data[~outlier_mask].mean() if (~outlier_mask).any() else mean_with
        pct_change = 100 * (mean_with - mean_without) / mean_without if mean_without > 0 else 0

        # ¿Run 1 es outlier?
        run1_is_outlier = False
        if 1 in runs:
            idx1 = np.where(runs == 1)[0][0]
            run1_is_outlier = outlier_mask[idx1]
            if run1_is_outlier:
                warmup_outliers += 1

        rows.append({
            'circuit': circuit,
            'category': g['category'].iloc[0],
            'n_bits': g['n_bits'].iloc[0],
            'n_outliers': n_out,
            'mean_with': mean_with,
            'mean_without': mean_without,
            'pct_change': pct_change,
            'run1_outlier': run1_is_outlier,
            'IQR': IQR,
        })

    out_df = pd.DataFrame(rows)
    n_circuits = len(out_df)

    print(f"  Total outliers: {total_outliers} en {n_circuits} circuitos")
    print(f"  Circuitos con outliers: {(out_df['n_outliers'] > 0).sum()}")
    print(f"  Run 1 como outlier: {warmup_outliers}/{n_circuits} circuitos (efecto JIT/warmup)")
    if total_outliers > 0:
        print(f"  Impacto máximo en media: {out_df['pct_change'].abs().max():.2f}%")

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Detección de outliers (método IQR, 1.5×IQR)}\n"
    tex += "\\label{tab:outliers}\n\\small\n"
    tex += "\\begin{tabular}{llrrrl}\n\\toprule\n"
    tex += "Circuito & Cat. & Outliers & $\\Delta\\bar{x}$ (\\%) & IQR (s) & Run 1 \\\\\n\\midrule\n"
    for _, row in out_df.sort_values(['category', 'n_bits']).iterrows():
        cat = CATEGORY_LABELS.get(row['category'], row['category'])[:6]
        r1 = "outlier" if row['run1_outlier'] else "---"
        tex += (f"{row['circuit']} & {cat} & {row['n_outliers']} & "
                f"{row['pct_change']:.2f} & {row['IQR']:.6f} & {r1} \\\\\n")
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_outliers.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_outliers.tex'}")

    # Box plots
    fig, ax = plt.subplots(figsize=(12, 5))
    order = df.groupby('circuit')['n_bits'].first().sort_values().index
    categories = df.set_index('circuit')['category'].to_dict()
    palette = {c: CATEGORY_COLORS[categories.get(c, 'mult')] for c in order}

    sns.boxplot(data=df, x='circuit', y='t_total', order=order, palette=palette,
                ax=ax, fliersize=3, linewidth=0.8)
    ax.set_yscale('log')
    ax.set_xticklabels(ax.get_xticklabels(), rotation=45, ha='right', fontsize=7)
    ax.set_ylabel('$t_{total}$ (s, log scale)')
    ax.set_title('Timing distribution by circuit')
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_boxplot_all.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_boxplot_all.pdf'}")

    return out_df


# ============================================================
# SECCIÓN 8: MÉTRICAS DE REPRODUCIBILIDAD
# ============================================================

def analyze_reproducibility(df, summary):
    """CV%, ancho de CI, índice de estabilidad."""
    print("\n" + "="*70)
    print("SECCIÓN 8: Métricas de Reproducibilidad")
    print("="*70)

    summary = summary.copy()
    summary['ci_rel_pct'] = 100 * 2 * summary['ci95_total'] / summary['mean_total']
    summary['stability'] = summary.apply(
        lambda r: df[df['circuit'] == r['circuit']]['t_total'].max() /
                  df[df['circuit'] == r['circuit']]['t_total'].min(), axis=1)

    # Clasificación
    excellent = (summary['cv_total'] < 10).sum()
    acceptable = ((summary['cv_total'] >= 10) & (summary['cv_total'] < 30)).sum()
    poor = (summary['cv_total'] >= 30).sum()
    median_cv = summary['cv_total'].median()

    print(f"  CV% mediana: {median_cv:.1f}%")
    print(f"  Clasificación: {excellent} excelente (<10%), "
          f"{acceptable} aceptable (10-30%), {poor} deficiente (>30%)")
    print(f"  Ancho CI relativo mediana: {summary['ci_rel_pct'].median():.1f}%")

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Métricas de reproducibilidad ($n=30$ corridas)}\n"
    tex += "\\label{tab:reproducibility}\n\\small\n"
    tex += "\\begin{tabular}{llrrrrr}\n\\toprule\n"
    tex += "Circuito & Cat. & $\\bar{t}$ (s) & CV (\\%) & CI$_{95}$ rel. (\\%) & $\\frac{max}{min}$ & Clase \\\\\n\\midrule\n"
    prev_cat = None
    for _, row in summary.sort_values(['category', 'n_bits']).iterrows():
        if prev_cat and prev_cat != row['category']:
            tex += "\\midrule\n"
        prev_cat = row['category']
        cat = CATEGORY_LABELS.get(row['category'], row['category'])[:6]
        if row['cv_total'] < 10:
            cls = "A"
        elif row['cv_total'] < 30:
            cls = "B"
        else:
            cls = "C"
        # Marcar circuitos cercanos a resolución temporal
        resolution_flag = "$^\\dagger$" if row['mean_total'] < 0.001 else ""
        tex += (f"{row['circuit']}{resolution_flag} & {cat} & {row['mean_total']:.4f} & "
                f"{row['cv_total']:.1f} & {row['ci_rel_pct']:.1f} & "
                f"{row['stability']:.2f} & {cls} \\\\\n")
    tex += "\\bottomrule\n\\end{tabular}\n"
    tex += "\\\\[2pt]\\footnotesize A: CV$<$10\\%, B: 10--30\\%, C: $>$30\\%. "
    tex += "$^\\dagger$Cercano a resolución temporal.\n"
    tex += "\\end{table}\n"
    (TABLES_DIR / "tab_reproducibility.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_reproducibility.tex'}")

    # Figura: CV% por circuito
    fig, ax = plt.subplots(figsize=(12, 4))
    s = summary.sort_values(['category', 'n_bits'])
    colors = [CATEGORY_COLORS[c] for c in s['category']]
    bars = ax.bar(range(len(s)), s['cv_total'], color=colors, alpha=0.85)
    ax.axhline(y=10, color='green', linestyle='--', alpha=0.5, label='10% (excellent)')
    ax.axhline(y=30, color='red', linestyle='--', alpha=0.5, label='30% (threshold)')
    ax.set_xticks(range(len(s)))
    ax.set_xticklabels(s['circuit'], rotation=45, ha='right', fontsize=7)
    ax.set_ylabel('Coefficient of variation (%)')
    ax.set_title('Reproducibility by circuit')
    ax.legend()
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_cv_by_circuit.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_cv_by_circuit.pdf'}")

    return summary


# ============================================================
# SECCIÓN 9: COMPARACIÓN ENTRE CATEGORÍAS (Kruskal-Wallis)
# ============================================================

def analyze_cross_category(df, summary):
    """Kruskal-Wallis + post-hoc Mann-Whitney."""
    print("\n" + "="*70)
    print("SECCIÓN 9: Comparación entre Categorías (Kruskal-Wallis)")
    print("="*70)

    # Test sobre CV% (métrica comparable)
    cats = sorted(summary['category'].unique())
    groups_cv = [summary[summary['category'] == c]['cv_total'].values for c in cats]
    groups_log_t = [np.log(summary[summary['category'] == c]['mean_total'].values) for c in cats]

    # Kruskal-Wallis sobre log(t_total) medio
    groups_valid = [g for g in groups_log_t if len(g) >= 2]
    if len(groups_valid) >= 2:
        H, p_kw = stats.kruskal(*groups_valid)
        print(f"  Kruskal-Wallis (log t_total): H={H:.4f}, p={p_kw:.6f}")
        print(f"  {'Significativo' if p_kw < ALPHA else 'No significativo'} (α={ALPHA})")
    else:
        H, p_kw = np.nan, np.nan
        print("  Kruskal-Wallis: insuficientes grupos con n≥2")

    # Post-hoc: Mann-Whitney pairwise con Bonferroni
    n_pairs = len(cats) * (len(cats) - 1) // 2
    posthoc_rows = []
    for i, c1 in enumerate(cats):
        for j, c2 in enumerate(cats):
            if i >= j:
                continue
            g1 = np.log(summary[summary['category'] == c1]['mean_total'].values)
            g2 = np.log(summary[summary['category'] == c2]['mean_total'].values)
            if len(g1) < 2 or len(g2) < 2:
                posthoc_rows.append({
                    'cat1': c1, 'cat2': c2,
                    'U': np.nan, 'p_raw': np.nan, 'p_bonf': np.nan, 'sig': 'n/a'
                })
                continue
            U, p = stats.mannwhitneyu(g1, g2, alternative='two-sided')
            p_bonf = min(p * n_pairs, 1.0)
            posthoc_rows.append({
                'cat1': c1, 'cat2': c2,
                'U': U, 'p_raw': p, 'p_bonf': p_bonf,
                'sig': '*' if p_bonf < 0.05 else 'ns'
            })

    posthoc = pd.DataFrame(posthoc_rows)

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Comparación entre categorías (Kruskal-Wallis con post-hoc Mann-Whitney)}\n"
    tex += "\\label{tab:kruskal_wallis}\n\\small\n"
    tex += "\\begin{tabular}{llrrrl}\n\\toprule\n"
    tex += f"\\multicolumn{{5}}{{l}}{{Kruskal-Wallis: $H={H:.2f}$, $p={p_kw:.4f}$}} \\\\\n\\midrule\n"
    tex += "Categoría 1 & Categoría 2 & $U$ & $p_{raw}$ & $p_{Bonf}$ & Sig. \\\\\n\\midrule\n"
    for _, row in posthoc.iterrows():
        l1 = CATEGORY_LABELS.get(row['cat1'], row['cat1'])
        l2 = CATEGORY_LABELS.get(row['cat2'], row['cat2'])
        if np.isnan(row['U']):
            tex += f"{l1} & {l2} & --- & --- & --- & n/a \\\\\n"
        else:
            tex += (f"{l1} & {l2} & {row['U']:.0f} & "
                    f"{row['p_raw']:.4f} & {row['p_bonf']:.4f} & {row['sig']} \\\\\n")
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_kruskal_wallis.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_kruskal_wallis.tex'}")

    # Box plot por categoría
    fig, ax = plt.subplots(figsize=(8, 5))
    cat_order = ['iscas85', 'adder', 'gf', 'iscas89', 'mult']
    palette = {c: CATEGORY_COLORS[c] for c in cat_order}
    cat_labels_map = {c: CATEGORY_LABELS[c] for c in cat_order}

    plot_df = df.copy()
    plot_df['cat_label'] = plot_df['category'].map(cat_labels_map)
    label_order = [CATEGORY_LABELS[c] for c in cat_order]

    sns.boxplot(data=plot_df, x='cat_label', y='t_total', order=label_order,
                palette=[CATEGORY_COLORS[c] for c in cat_order],
                ax=ax, fliersize=3, linewidth=0.8)
    ax.set_yscale('log')
    ax.set_xlabel('Category')
    ax.set_ylabel('$t_{total}$ (s, log scale)')
    ax.set_title('Timing distribution by category')
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_boxplot_by_category.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_boxplot_by_category.pdf'}")

    return posthoc


# ============================================================
# SECCIÓN 10: ANÁLISIS DE MEMORIA
# ============================================================

def analyze_memory(df, summary):
    """Escalamiento de memoria con tamaño de circuito."""
    print("\n" + "="*70)
    print("SECCIÓN 10: Análisis de Memoria")
    print("="*70)

    mem_data = summary[summary['mean_mem'].notna()].copy()

    # Multiplicadores: regresión de memoria
    mult_mem = mem_data[mem_data['category'] == 'mult'].sort_values('n_bits')
    if len(mult_mem) >= 3:
        x = mult_mem['n_bits'].values.astype(float)
        y = mult_mem['mean_mem'].values

        slope, intercept, r, p, se = stats.linregress(x, y)
        print(f"  Memoria (mult): lineal R²={r**2:.4f}, pendiente={slope:.4f} MB/bit")

        # Power law
        log_x, log_y = np.log(x), np.log(y)
        a_pw, b_pw, r_pw, p_pw, se_pw = stats.linregress(log_x, log_y)
        print(f"  Memoria (mult): power law α={a_pw:.4f}, R²={r_pw**2:.4f}")

    # Tabla LaTeX
    tex = "\\begin{table}[t]\n\\centering\n"
    tex += "\\caption{Uso de memoria por circuito}\n"
    tex += "\\label{tab:memory}\n\\small\n"
    tex += "\\begin{tabular}{llrrr}\n\\toprule\n"
    tex += "Circuito & Cat. & Bits & $\\bar{M}$ (MB) & $M_{max}$ (MB) \\\\\n\\midrule\n"
    prev_cat = None
    for _, row in mem_data.sort_values(['category', 'n_bits']).iterrows():
        if prev_cat and prev_cat != row['category']:
            tex += "\\midrule\n"
        prev_cat = row['category']
        cat = CATEGORY_LABELS.get(row['category'], row['category'])[:6]
        tex += (f"{row['circuit']} & {cat} & {row['n_bits']} & "
                f"{row['mean_mem']:.1f} & {row['max_mem']:.1f} \\\\\n")
    tex += "\\bottomrule\n\\end{tabular}\n\\end{table}\n"
    (TABLES_DIR / "tab_memory.tex").write_text(tex)

    # Figura
    fig, ax = plt.subplots(figsize=(7, 4.5))
    for cat in mem_data['category'].unique():
        d = mem_data[mem_data['category'] == cat].sort_values('n_bits')
        ax.scatter(d['n_bits'], d['mean_mem'], color=CATEGORY_COLORS[cat],
                   label=CATEGORY_LABELS[cat], s=40, zorder=3)

    if len(mult_mem) >= 3:
        x_smooth = np.linspace(mult_mem['n_bits'].min(), mult_mem['n_bits'].max(), 200)
        ax.plot(x_smooth, slope * x_smooth + intercept, '--',
                color=CATEGORY_COLORS['mult'], alpha=0.5,
                label=f'Lineal: {slope:.2f} MB/bit')

    ax.set_xlabel('Circuit size (bits)')
    ax.set_ylabel('RSS Memory (MB)')
    ax.set_title('Memory scaling')
    ax.legend()
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_memory_scaling.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_memory_scaling.pdf'}")

    return mem_data


# ============================================================
# SECCIÓN 11: TABLA CONSOLIDADA MAESTRA
# ============================================================

def generate_master_table(df, summary):
    """Tabla consolidada para el paper (reemplaza tabla de resultados actual)."""
    print("\n" + "="*70)
    print("SECCIÓN 11: Tabla Consolidada Maestra")
    print("="*70)

    tex = "\\begin{table*}[t]\n\\centering\n"
    tex += "\\caption{Resultados experimentales consolidados ($n=30$ corridas por circuito)}\n"
    tex += "\\label{tab:consolidated_results}\n\\small\n"
    tex += "\\begin{tabular}{llrrrrrrrr}\n\\toprule\n"
    tex += ("Circuito & Espacio & $\\bar{t}_{total}$ (s) & CI$_{95}$ & CV (\\%) & "
            "$\\bar{t}_{verif}$ & $\\bar{t}_{sint}$ & Err (\\%) & Términos & Mem (MB) \\\\\n\\midrule\n")

    prev_cat = None
    for _, row in summary.sort_values(['category', 'n_bits']).iterrows():
        if prev_cat and prev_cat != row['category']:
            tex += "\\midrule\n"
        prev_cat = row['category']

        tex += (f"{row['circuit']} & ${row['search_space']}$ & "
                f"{row['mean_total']:.4f} & $\\pm${row['ci95_total']:.4f} & "
                f"{row['cv_total']:.1f} & {row['mean_verify']:.4f} & "
                f"{row['mean_synth']:.4f} & {row['mean_error_rate']*100:.1f} & "
                f"{row['mean_terms']:.0f} & ")

        if np.isnan(row['mean_mem']):
            tex += "--- \\\\\n"
        else:
            tex += f"{row['mean_mem']:.0f} \\\\\n"

    tex += "\\bottomrule\n\\end{tabular}\n\\end{table*}\n"
    (TABLES_DIR / "tab_consolidated_results.tex").write_text(tex)
    print(f"  → {TABLES_DIR / 'tab_consolidated_results.tex'}")


# ============================================================
# SECCIÓN 12: FIGURAS ADICIONALES
# ============================================================

def generate_additional_figures(df, summary):
    """Violin plots y Q-Q plots."""
    print("\n" + "="*70)
    print("SECCIÓN 12: Figuras Adicionales")
    print("="*70)

    # Violin plots para multiplicadores grandes
    mult_df = df[df['category'] == 'mult'].copy()
    large_mult = mult_df[mult_df['n_bits'] >= 64].copy()
    if len(large_mult) > 0:
        fig, ax = plt.subplots(figsize=(10, 4))
        order = sorted(large_mult['circuit'].unique(),
                       key=lambda c: large_mult[large_mult['circuit']==c]['n_bits'].iloc[0])
        sns.violinplot(data=large_mult, x='circuit', y='t_total', order=order,
                       color=CATEGORY_COLORS['mult'], ax=ax, inner='box', linewidth=0.8)
        ax.set_xticklabels(ax.get_xticklabels(), rotation=30, ha='right')
        ax.set_ylabel('$t_{total}$ (s)')
        ax.set_title('Timing distribution — large multipliers')
        plt.tight_layout()
        fig.savefig(FIGURES_DIR / "fig_violin_mult_large.pdf")
        plt.close(fig)
        print(f"  → {FIGURES_DIR / 'fig_violin_mult_large.pdf'}")

    # Q-Q plots (grid)
    circuits = sorted(df['circuit'].unique(),
                      key=lambda c: (df[df['circuit']==c]['category'].iloc[0],
                                     df[df['circuit']==c]['n_bits'].iloc[0]))
    n_circ = len(circuits)
    ncols = 6
    nrows = int(np.ceil(n_circ / ncols))
    fig, axes = plt.subplots(nrows, ncols, figsize=(14, 2.5*nrows))
    axes_flat = axes.flatten() if n_circ > ncols else (axes if n_circ > 1 else [axes])

    for i, circuit in enumerate(circuits):
        ax = axes_flat[i]
        data = df[df['circuit'] == circuit]['t_total'].values
        stats.probplot(data, dist="norm", plot=ax)
        ax.set_title(circuit, fontsize=7)
        ax.set_xlabel('')
        ax.set_ylabel('')

    # Ocultar ejes sobrantes
    for i in range(n_circ, len(axes_flat)):
        axes_flat[i].set_visible(False)

    fig.suptitle('Q-Q normality plots ($t_{total}$)', fontsize=11)
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_qq_plots.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_qq_plots.pdf'}")

    # Scatter: terms vs error_rate (por categoría)
    fig, ax = plt.subplots(figsize=(7, 5))
    for cat in summary['category'].unique():
        d = summary[summary['category'] == cat]
        ax.scatter(d['mean_error_rate']*100, d['mean_terms'],
                   color=CATEGORY_COLORS[cat], label=CATEGORY_LABELS[cat],
                   s=50, zorder=3)
        for _, row in d.iterrows():
            ax.annotate(row['circuit'], (row['mean_error_rate']*100, row['mean_terms']),
                        fontsize=5, alpha=0.7, textcoords="offset points", xytext=(3, 3))
    ax.set_xlabel('Error rate (%)')
    ax.set_ylabel('Patch terms')
    ax.set_title('Patch complexity vs error rate')
    ax.legend()
    plt.tight_layout()
    fig.savefig(FIGURES_DIR / "fig_terms_vs_error.pdf")
    plt.close(fig)
    print(f"  → {FIGURES_DIR / 'fig_terms_vs_error.pdf'}")


# ============================================================
# SECCIÓN 13: REPORTE RESUMEN
# ============================================================

def generate_summary_report(df, summary, norm_df, scalability, outlier_df):
    """Genera reporte de texto con hallazgos clave."""
    lines = []
    lines.append("=" * 70)
    lines.append("REPORTE DE ANÁLISIS ESTADÍSTICO — ASPA Benchmarks")
    lines.append("=" * 70)
    lines.append("")

    n_circuits = df['circuit'].nunique()
    n_rows = len(df)
    lines.append(f"Dataset: {n_rows} observaciones, {n_circuits} circuitos, "
                 f"{df['category'].nunique()} categorías")
    lines.append(f"Corridas por circuito: {df.groupby('circuit').size().median():.0f}")
    lines.append(f"Tasa de éxito global: {df['success'].mean()*100:.1f}%")
    lines.append("")

    lines.append("HALLAZGOS CLAVE:")
    lines.append("-" * 40)

    # Normalidad
    total_tests = norm_df[norm_df['variable'] == 't_total']
    n_normal = total_tests['normal'].sum()
    lines.append(f"1. Normalidad: {n_normal}/{len(total_tests)} circuitos muestran distribución "
                 f"normal en t_total (Shapiro-Wilk, α=0.05)")

    # Escalabilidad
    if scalability:
        lines.append(f"2. Escalabilidad: t ∝ n^{scalability['alpha']:.4f} "
                     f"(IC95: ±{scalability['ci_alpha']:.4f}), R²={scalability['r2']:.4f}")

    # Reproducibilidad
    median_cv = summary['cv_total'].median()
    lines.append(f"3. Reproducibilidad: CV% mediana = {median_cv:.1f}%")
    lines.append(f"   {(summary['cv_total'] < 10).sum()} circuitos con CV < 10% (excelente)")

    # Outliers
    n_with_outliers = (outlier_df['n_outliers'] > 0).sum()
    lines.append(f"4. Outliers: {n_with_outliers}/{n_circuits} circuitos con outliers (IQR)")
    lines.append(f"   Run 1 como outlier: {outlier_df['run1_outlier'].sum()} circuitos (efecto JIT)")

    # Rango temporal
    lines.append(f"5. Rango temporal: {summary['mean_total'].min():.6f}s "
                 f"— {summary['mean_total'].max():.2f}s")

    lines.append("")
    lines.append("ARCHIVOS GENERADOS:")
    lines.append("-" * 40)
    for f in sorted(TABLES_DIR.glob("*.tex")):
        lines.append(f"  Tabla: {f.name}")
    for f in sorted(FIGURES_DIR.glob("*.pdf")):
        lines.append(f"  Figura: {f.name}")

    report = "\n".join(lines)
    (OUTPUT_DIR / "summary_report.txt").write_text(report)
    print(f"\n  → {OUTPUT_DIR / 'summary_report.txt'}")
    return report


# ============================================================
# MAIN
# ============================================================

def main():
    print("=" * 70)
    print("ANÁLISIS ESTADÍSTICO COMPLETO — ASPA Benchmarks")
    print("=" * 70)

    # Crear directorios
    TABLES_DIR.mkdir(parents=True, exist_ok=True)
    FIGURES_DIR.mkdir(parents=True, exist_ok=True)

    # 1. Cargar datos
    print("\nSección 1: Carga de datos")
    df = load_and_consolidate()
    stats_df, summary = compute_circuit_stats(df)

    # 2. Normalidad
    norm_df = test_normality(df)

    # 3. Escalabilidad
    scalability = analyze_scalability(df, summary)

    # 4. Descomposición temporal
    decomp = analyze_time_decomposition(df, summary)

    # 5. Tamaño de efecto
    effect_sizes = analyze_effect_sizes(df, summary)

    # 6. Correlación
    rho, p_bonf = analyze_correlations(df, summary)

    # 7. Outliers
    outlier_df = detect_outliers(df)

    # 8. Reproducibilidad
    repro = analyze_reproducibility(df, summary)

    # 9. Comparación entre categorías
    posthoc = analyze_cross_category(df, summary)

    # 10. Memoria
    mem = analyze_memory(df, summary)

    # 11. Tabla maestra
    generate_master_table(df, summary)

    # 12. Figuras adicionales
    generate_additional_figures(df, summary)

    # 13. Reporte
    report = generate_summary_report(df, summary, norm_df, scalability, outlier_df)

    print("\n" + "=" * 70)
    print("ANÁLISIS COMPLETADO")
    print("=" * 70)
    print(f"  Tablas: {len(list(TABLES_DIR.glob('*.tex')))} archivos .tex")
    print(f"  Figuras: {len(list(FIGURES_DIR.glob('*.pdf')))} archivos .pdf")
    print(f"  Reporte: {OUTPUT_DIR / 'summary_report.txt'}")


if __name__ == "__main__":
    main()
