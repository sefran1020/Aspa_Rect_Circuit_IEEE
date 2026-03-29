# Checkpoint - Artículo ASPA

**Fecha:** 2026-03-26
**Proyecto:** Artículo para revista de alto impacto sobre ASPA
**Ubicación:** `/home/francisco/algconmut/redaccion/`

---

## Estado Actual

### Archivos Completados (NO modificar)

| Archivo | Descripción | Estado |
|---------|-------------|--------|
| `main.tex` | Documento principal LaTeX | ✅ Completo |
| `figuras.tex` | Definiciones TikZ/pgfplots | ✅ Completo |
| `resultados.tex` | Sección de Resultados Experimentales | ✅ Completo |
| `introduccion.tex` | Sección de Introducción | ✅ Completo |
| `metodologia.tex` | Sección de Materiales y Métodos | ✅ Completo |
| `discusion.tex` | Sección de Discusión | ✅ Completo |
| `referencias.bib` | Bibliografía BibTeX (20 refs) | ✅ Completo |

### Archivos de Propuesta (con cadenas Scopus)

| Archivo | Descripción |
|---------|-------------|
| `propuestaIntroduccion.md` | Estructura + cadenas búsqueda Introducción |
| `propuestaMaterialesMetodos.md` | Estructura + cadenas búsqueda Métodos |
| `propuestaDiscusion.md` | Estructura + cadenas búsqueda Discusión |

---

## Estructura del Artículo

```
main.tex
├── Abstract (expandido)
├── \input{introduccion}
│   ├── 1.1 Contexto y Motivación
│   ├── 1.2 Problema de Investigación
│   ├── 1.3 Estado del Arte
│   ├── 1.4 Contribución (C1-C5)
│   └── 1.5 Estructura del Artículo
├── \input{metodologia}
│   ├── 2.1 Visión General Framework ASPA
│   ├── 2.2 Modelado Algebraico
│   ├── 2.3 Verificación Columnar
│   ├── 2.4 Síntesis de Parches
│   ├── 2.5 Extensión Campos de Galois
│   └── 2.6 Implementación
├── \input{resultados}
│   └── (sección completa preexistente)
├── \input{discusion}
│   ├── 3.1 Interpretación Resultados
│   ├── 3.2 Relación con Literatura
│   ├── 3.3 Implicaciones Prácticas
│   ├── 3.4 Limitaciones
│   └── 3.5 Trabajo Futuro
├── Conclusiones (en main.tex)
└── \printbibliography
```

---

## Comandos para Compilar

```bash
cd /home/francisco/algconmut/redaccion
pdflatex main.tex
biber main
pdflatex main.tex
pdflatex main.tex
```

---

## Próximos Pasos Sugeridos

1. **Búsqueda bibliográfica:** Usar cadenas Scopus de archivos `propuesta*.md`
2. **Expandir referencias:** Agregar citas encontradas a `referencias.bib`
3. **Revisar contenido:** Ajustar secciones según literatura encontrada
4. **Compilar y verificar:** Generar PDF y revisar formato
5. **Agregar autores:** Completar `\author{}` en main.tex

---

## Archivos Auxiliares (informativos)

| Archivo | Descripción |
|---------|-------------|
| `observaciones.txt` | Notas de revisión |
| `observaciones2.txt` | Notas adicionales |
| `observaciones3.txt` | Más observaciones |
| `README.md` | Descripción del proyecto |

---

## Notas Importantes

- Los archivos `.tex` ya están integrados en `main.tex`
- La bibliografía usa `biblatex` con backend `biber` y estilo `ieee`
- Las figuras usan TikZ/pgfplots (definidas en `figuras.tex`)
- El label `\label{sec:resultados}` fue agregado a resultados.tex
- El label `\label{sec:metodologia}` está en metodologia.tex
- El label `\label{sec:discusion}` está en discusion.tex

---

## Contribuciones Declaradas (C1-C5)

- **C1:** Framework integrado verificación-localización-síntesis
- **C2:** Técnica de verificación columnar con complejidad subcuadrática
- **C3:** Síntesis de parches mediante interpolación algebraica
- **C4:** Extensión a campos de Galois GF(2^k)
- **C5:** Evaluación sobre 18 circuitos incluyendo benchmarks estándar
