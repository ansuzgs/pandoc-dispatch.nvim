# pandoc-dispatch.nvim

Menú de exportación con pandoc para Neovim, inspirado en `org-export-dispatch`
(`C-c C-e`) de Emacs. Sin dependencias: solo Neovim ≥ 0.12 y `pandoc` ≥ 3.0.

**Estado:** en desarrollo, sin funcionalidad todavía.

## Desarrollo

```sh
make dev     # Neovim aislado (--clean) con el plugin y dev/ejemplo.md
make test    # tests con nvim -l (a partir de la fase 2)
make check   # análisis estático con lua-language-server
make clean   # borra .dev/ y las salidas de los ejemplos
```

En `make dev`:

| Tecla | Acción |
|---|---|
| `<leader>r` | `:restart`, recarga el plugin tras un cambio |
| `<leader>h` | `:checkhealth pandoc_dispatch` |
| `<leader>m` | `:messages` |
| `<leader>q` | `:copen` |
| `<leader>x` / `<leader>X` | menú / repetir (cuando existan) |

Para probar otro documento: `make dev DOC=dev/ejemplo.org`.
