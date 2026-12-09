---
title: Componentes pasivos de microondas
subtitle: Una tesis de ejemplo para los tests
author: Nombre Apellido
date: 2026-12-09
lang: es
bibliography: referencias.bib
link-citations: true
---

Este preámbulo va antes del primer encabezado: no pertenece a ninguna
sección. Cita a @knuth1984 y usa una nota[^pre].

# Introducción {#intro}

Los filtros de microondas se diseñan hoy con herramientas como
[pandoc][pandoc-web] para la documentación[^motiv] y con TeX para la
tipografía [@knuth1984; @lamport1994, p. 12].

[^antes]: Esta nota se define antes de usarse, en otro capítulo.

## Motivación

- Un `[^falsa]` dentro de código en línea no es una nota.
- Los enlaces de [referencia][PANDOC-WEB] no distinguen mayúsculas.
- Un #hashtag de Obsidian no es un encabezado.

## Objetivos

1. Medir las pérdidas[^obj].
2. Comparar con la simulación.

Estado del arte
===============

| Método        | Banda   | Pérdidas |
|:--------------|:-------:|---------:|
| Guía de onda  | X       | 0,1 dB   |
| Microstrip    | Ku      | 0,8 dB   |

: Comparación de tecnologías {#tbl:tecnologias}

Véase el [logotipo][logo] de pandoc.

Herramientas: C# y F#
---------------------

Texto sobre herramientas, con un [enlace en línea](https://example.org)
que no necesita definición, y otro de [atajo] que sí.

# Métodos

El código siguiente tiene líneas que empiezan por `#`:

```sh
# compilar la tesis
pandoc tesis.md -o tesis.pdf
[^dentro]: esto no es una definición
```

La ecuación de onda:

$$
\nabla^2 E = \mu \epsilon \partial_t^2 E
$$

::: {.aviso}
Un bloque div con una nota[^div] dentro.
:::

## Resumen

Primer resumen del capítulo de métodos.

## Montaje sin número {-}

El montaje se describe en el anexo[^antes].

# Resultados

Los datos están en el [repositorio][datos][^res].

![Medida de las pérdidas](figura.png){#fig:medida width=30%}

## Resumen

Segundo resumen: su id es `resumen-1`.

# Conclusiones

Ninguna nota aquí: la sección no necesita definiciones.

# Referencias {.unnumbered}

::: {#refs}
:::

[^pre]: Nota del preámbulo.

[^motiv]: La motivación tiene dos párrafos.

    Este es el segundo, sangrado, con una lista:

    - uno
    - dos

[^obj]: Objetivo con continuación
perezosa en la línea siguiente.
[^div]: Nota usada dentro del div.

[^res]: Los resultados citan a @macfarlane2022 y enlazan a los [datos].

[pandoc-web]: https://pandoc.org
    "Pandoc, el conversor universal"
[logo]: https://pandoc.org/diagram.svg
[atajo]: https://example.org/atajo
[datos]: https://example.org/datos 'Datos de medida'
[sin-usar]: https://example.org/nadie
