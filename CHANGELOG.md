# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Until 1.0.0, a minor version may change the configuration in incompatible
ways; such changes are listed under **Changed** and explained.

## [Unreleased]

## [0.6.0] - 2026-12-09

### Added

- `output_dir` puts file exports in a directory, relative to each
  document (`'build'`) or absolute (`'~/exports'`), created when needed.
  pandoc still runs next to the document, so images and bibliographies
  are found as before (`:help pandoc-dispatch-output_dir`).
- An "Embed images and CSS" toggle (`e`, `--embed-resources`, html only):
  an html that does not depend on the files next to it, which is what an
  html in `output_dir` needs for its images.

## [0.5.0] - 2026-12-09

### Added

- A range or a section of a Markdown document carries the notes and link
  references it uses that are defined elsewhere, usually at the end, with
  those they use in turn. Before, pandoc printed them as text (`[^1]`)
  without a warning. The definitions inside the range that nothing uses
  are sent as blank lines, so pandoc does not warn about each one, and
  positions still point at the document (`:help
  pandoc-dispatch-footnotes`).
- The integration suite exports a long thesis (notes of several
  paragraphs, references with titles, citations inside notes) section by
  section, a LaTeX article, and a section to PDF when xelatex is
  installed; a test the machine cannot run is reported as `skip`.

## [0.4.0] - 2026-12-09

### Added

- `:PandocDispatch section [{target}]` and `<Plug>(PandocDispatchSection)`
  export the Markdown section at the cursor, with its subsections and the
  document's YAML block (`:help pandoc-dispatch-section`). The result is
  named after the heading's id (`thesis.introduction.pdf`), and `repeat`
  and `watch` find the section again by that id, so they follow the
  heading as you write. `PandocDispatchDone` carries `section`.
- The headings are those pandoc reads, ids included; the integration
  suite checks them against the real pandoc.

## [0.3.0] - 2026-12-09

### Added

- `:PandocDispatch watch [{target}]` exports the buffer on every write,
  until it is run again. Off by default and per buffer. Writes during an
  export coalesce into one more export; the result opens only through the
  target's `viewer`, and errors do not open the quickfix window
  (`:help pandoc-dispatch-watch`). From Lua: `watch()`, `unwatch()` and
  `watching()`. `PandocDispatchDone` carries `watch = true` for these
  exports.

## [0.2.1] - 2026-12-09

### Added

- `:checkhealth` warns when pandoc is older than 3.0.
- An integration suite against the real pandoc (`make integration`), and a
  CI matrix: Neovim 0.12.0, 0.12.7 and nightly; pandoc 3.0, 3.7 and 3.14;
  and macOS.

### Fixed

- With pandoc 3.14, a missing defaults file was reported as "pandoc exited
  with code 1" instead of "defaults file not found": pandoc changed the
  message.

## [0.2.0] - 2026-12-09

### Added

- `User PandocDispatchDone` autocommand at the end of every export that
  started, with the target, the output file or buffer, success,
  cancellation and the summary in `ev.data` (`:help pandoc-dispatch-events`).
- `viewer` field of a target: the command that opens its result. It is
  started once per output file and not again while it is running, since
  most PDF viewers reload the file themselves (`:help pandoc-dispatch-viewer`).
  `:checkhealth` checks it.
- Errors and warnings with a line in the document are also shown as
  `vim.diagnostic` in its buffer (source `pandoc`). On by default; turn it
  off with the `diagnostics` option.
- Export a range of lines: `:[range]PandocDispatch run {target}`, or the
  menu with `:'<,'>PandocDispatch` or `<Plug>(PandocDispatch)` in visual
  mode. The lines go through stdin and the result to
  `{file}.L{first}-{last}.{ext}`. The document's YAML block is sent along
  when the range does not include it, positions in the quickfix list and
  diagnostics point at the document, and `repeat` remembers the range
  (`:help pandoc-dispatch-range`).

### Changed

- With the new `diagnostics` option on by default, an export that finds
  positioned problems now marks the buffer too, not only the quickfix list.
- The interface is now in English: menu, notifications, progress
  messages, quickfix entries and `:checkhealth`. Target and toggle ids and
  keys are unchanged, so existing configurations keep working; only the
  default labels changed (for example "Tabla de contenidos" is now
  "Table of contents").

## [0.1.0] - 2026-12-09

First public version.

### Added

- Floating export menu, `:PandocDispatch` and `<Plug>(PandocDispatch)`:
  toggles (standalone, table of contents, numbered sections, citeproc),
  targets (HTML, PDF, docx, GFM, LaTeX) and modes (to a file, to a file and
  open it, to a buffer).
- `x` in the menu: any output format of the installed pandoc.
- `?` in the menu: a help screen with every key, flag, writer and extension.
- Background exports with progress messages, one per buffer, cancellable
  with `:PandocDispatch cancel`.
- `:PandocDispatch repeat`, `<Plug>(PandocDispatchRepeat)` and `.` in the
  menu: repeat the last export of the buffer.
- Errors and warnings in the quickfix list, with exact positions from
  pandoc's JSON log; foreign quickfix lists are never replaced.
- LaTeX diagnoses with actions: missing packages and babel languages, the
  `.tex` line of an undefined command, and the `latex` target to inspect
  the intermediate `.tex`.
- Configuration through `vim.g.pandoc_dispatch`, without `setup()`: user
  targets and toggles, readers per filetype, PDF engine, timeout.
- pandoc defaults files per target (`defaults`), with citeproc detection.
- `:checkhealth pandoc_dispatch`: pandoc, its output formats, the PDF engine
  and the configuration (unknown keys, duplicated and reserved keys).
- Vim help file `:help pandoc-dispatch`.

[Unreleased]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/ansuzgs/pandoc-dispatch.nvim/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/ansuzgs/pandoc-dispatch.nvim/releases/tag/v0.1.0
