---
title: Documento de ejemplo para pandoc-dispatch
author: Pablo
date: 2026-12-07
lang: es
bibliography: refs.bib
---

# Introducción

Este documento sirve para probar el plugin a mano. Contiene a propósito
cosas que suelen dar problemas al exportar: una imagen con ruta relativa,
una cita, matemáticas, código y caracteres Unicode.

## Imagen con ruta relativa

La ruta es relativa a este fichero, no al directorio desde el que se lanza
Neovim. Si la exportación se ejecuta con otro `cwd`, el PDF y el docx fallan.

![Una figura de prueba](img/figura.png){width=40%}

## Cita bibliográfica

El algoritmo clásico está en el libro de Knuth [@knuth1997], y el estilo
literario de programar, en [@knuth1984]. Sin `--citeproc` las citas salen
tal cual.

## Matemáticas

La ecuación de onda en una guía, para que haya algo de física:

$$
\nabla^2 \mathbf{E} - \frac{1}{c^2}\frac{\partial^2 \mathbf{E}}{\partial t^2} = 0
$$

## Código

```c
static int sum(const int *v, size_t n)
{
	int s = 0;
	for (size_t i = 0; i < n; i++)
		s += v[i];
	return s;
}
```

## Tabla

| Destino | Motor    | Notas                  |
|---------|----------|------------------------|
| PDF     | xelatex  | Unicode sin problemas  |
| HTML    | —        | `--embed-resources`    |
| docx    | —        | `--reference-doc`      |

## Unicode

Eñes y tildes (año, canción), flechas → ⇒, desigualdades ≤ ≥ y un
símbolo poco común: ∮. Con pdflatex alguno de estos debería fallar;
con xelatex o lualatex, no.
