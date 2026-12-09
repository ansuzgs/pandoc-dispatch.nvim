-- targets.lua — the default catalog of toggles and targets.
-- Data only: no functions, no vim, no require. The test runner loads it in
-- an isolated environment, so any global here breaks the tests.
local M = {}

-- The order of the array is the order of the menu and of the flags in argv
---@type pd.Toggle[]
M.toggles = {
  { id = 'standalone', key = 's', label = 'Standalone', flag = '--standalone' },
  { id = 'toc', key = 't', label = 'Table of contents', flag = '--toc', needs_standalone = true },
  {
    id = 'number_sections', key = 'n', label = 'Number sections', flag = '--number-sections',
    applies_to = { 'html', 'pdf', 'docx' }, -- writers, not target ids: gfm is left out
  },
  { id = 'citeproc', key = 'c', label = 'Citations (citeproc)', flag = '--citeproc' },
  -- Images and CSS inside the html: it no longer depends on where it is
  -- (output_dir) or on the files next to it.
  {
    id = 'embed_resources', key = 'e', label = 'Embed images and CSS', flag = '--embed-resources',
    needs_standalone = true, applies_to = { 'html' },
  },
}

---@type pd.Target[]
M.targets = {
  {
    id = 'html', key = 'h', label = 'HTML',
    writer = 'html', ext = 'html',
    binary = false, implicit_standalone = false,
  },
  {
    id = 'pdf', key = 'p', label = 'PDF',
    writer = 'pdf', ext = 'pdf',
    binary = true, implicit_standalone = true,
  },
  {
    id = 'docx', key = 'd', label = 'Word (docx)',
    writer = 'docx', ext = 'docx',
    binary = true, implicit_standalone = true,
  },
  {
    -- ext 'gfm.md', not 'md': with 'md', exporting ejemplo.md would overwrite the input
    id = 'md', key = 'm', label = 'Markdown (GFM)',
    writer = 'gfm', ext = 'gfm.md',
    binary = false, implicit_standalone = false,
  },
  {
    -- To debug LaTeX errors: the .tex that pandoc compiles for the PDF.
    -- ext 'latex.tex', not 'tex', for the same reason as 'gfm.md'.
    -- standalone: without a preamble the .tex does not compile, so it is
    -- useless for debugging.
    id = 'latex', key = 'l', label = 'LaTeX (.tex)',
    writer = 'latex', ext = 'latex.tex',
    binary = false, implicit_standalone = false, standalone = true,
  },
}

-- Neovim filetype -> pandoc reader (--from). A filetype that is not here
-- exports without --from and pandoc guesses from the extension (argv, R4).
---@type table<string, string>
M.readers = {
  markdown = 'markdown',
  org = 'org',
  rst = 'rst',
  tex = 'latex', -- Neovim's filetype is 'tex'; pandoc's reader, 'latex'
}

return M
