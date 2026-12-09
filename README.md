# pandoc-dispatch.nvim

An export menu for [pandoc](https://pandoc.org) in Neovim, in the style of
`org-export-dispatch` (`C-c C-e`) in Emacs: pick a few toggles, pick a
format, pick where the result goes.

- Exports run in the background; errors and warnings go to the quickfix
  list, with the exact line when pandoc knows it.
- LaTeX errors come with what to do about them: the missing package to
  install, the line of the `.tex` to look at.
- Your own targets and toggles, pandoc defaults files per target, and any
  other output format of your pandoc from the menu.
- Export only a range of lines (`:'<,'>PandocDispatch run pdf`) or the
  Markdown section at the cursor (`:PandocDispatch section pdf`), with the
  document's YAML metadata so citations still resolve, and with the notes
  and link references it uses even when they are defined at the end. A
  section is followed by its heading as you write, also when exporting on
  every write.
- Errors and warnings with a line also show up as diagnostics in the
  buffer, next to the text that caused them.
- A viewer per target that is opened once and reloads itself (zathura,
  sioyek…) instead of a new window on every export.
- Export on every write, per buffer and only when you turn it on
  (`:PandocDispatch watch`): with that viewer, a live preview.
- Exports next to the document or in a directory of your choice
  (`output_dir = 'build'`), with images embedded in the html if you want.
- A `PandocDispatchDone` event when an export ends, to hook your own
  steps: copy the PDF somewhere, chain another export.
- No dependencies: Neovim ≥ 0.12 and pandoc ≥ 3.0. CI tests Neovim 0.12.0
  to nightly and pandoc 3.0 to 3.14, on Linux and macOS.

## The menu

<!-- menu -->
```text
 Toggles  (-)
   s  [ ] Standalone
   t  [ ] Table of contents
   n  [ ] Number sections
   c  [ ] Citations (citeproc)
   e  [ ] Embed images and CSS

 Export
   h  HTML
   p  PDF
   d  Word (docx)
   m  Markdown (GFM)
   l  LaTeX (.tex)
   x  Other format…
```

`-` and a key switch a toggle (standalone, table of contents, numbered
sections, citations). A target key asks for the mode: `f` to a file, `o` to
a file and open it, `b` to a buffer. `x` offers every output format of your
pandoc, `.` repeats the last export, `?` shows what each key does.

## Installation

With `vim.pack` (Neovim 0.12):

```lua
vim.pack.add({ 'https://github.com/ansuzgs/pandoc-dispatch.nvim' })
```

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ 'ansuzgs/pandoc-dispatch.nvim' }
```

The plugin defines no key mappings. For example:

```lua
vim.keymap.set('n', '<leader>e', '<Plug>(PandocDispatch)')
vim.keymap.set('n', '<leader>E', '<Plug>(PandocDispatchRepeat)')
```

Then run `:checkhealth pandoc_dispatch`.

## Configuration

Optional. There is no `setup()`: set a global table with only what you want
to change.

```lua
vim.g.pandoc_dispatch = {
  pdf_engine = 'lualatex',
  targets = {
    pdf = { defaults = 'informe' },  -- a pandoc defaults file
    epub = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub',
             binary = true, implicit_standalone = true },
    docx = false,                    -- remove a target
  },
}
```

Commands, options, target and toggle fields, defaults files, the quickfix
list and the known limitations are in `:help pandoc-dispatch`.

## Development

```sh
make dev     # isolated Neovim (--clean) with the plugin and dev/ejemplo.md
make test    # the test suite, run with nvim -l; make test T=argv filters by file
make check   # static analysis with lua-language-server
make clean   # removes .dev/ and the outputs of the examples
```

In `make dev`:

| Key | Action |
|---|---|
| `<leader>r` | `:restart`, reloads the plugin after a change |
| `<leader>h` | `:checkhealth pandoc_dispatch` |
| `<leader>m` | `:messages` |
| `<leader>q` | `:copen` |
| `<leader>x` / `<leader>X` | menu / repeat |

To try another document: `make dev DOC=dev/ejemplo.org`.

The pure modules (`argv`, `targets`, `diagnose`, `fsm`, `render`,
`defaults`, `formats`) have no access to `vim` and are tested in isolation;
the rest (`job`, `ui`, `init`, `config`, `health`) is the shell around them.
[docs/](docs/README.md) explains how it all fits together.

## Contributing

Bug reports and pull requests are welcome. Read
[CONTRIBUTING.md](CONTRIBUTING.md) first; it links to the internals
documentation and the coding style. This project follows a
[Code of Conduct](CODE_OF_CONDUCT.md).

## License

[MIT](LICENSE)
