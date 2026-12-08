-- Catalogo por defecto de conmutadores y destinos
-- Solo datos: sin funciones, sin vim, sin require. Lo carga el runner en un
-- entorno aislado, asi que cualquier global aqui rompe los tests.
local M = {}

-- El orden del array es el orden del menu y el orden de los flags en el argv
---@type pd.Toggle[]
M.toggles = {
  { id = 'standalone', key = 's', label = 'Documento completo', flag = '--standalone' },
  { id = 'toc', key = 't', label = 'Tabla de contenidos', flag = '--toc', needs_standalone = true },
  {
    id = 'number_sections', key = 'n', label = 'Numerar secciones', flag = '--number-sections',
    applies_to = { 'html', 'pdf', 'docx' }, -- writers, no ids de destino: gfm queda fuera
  },
  { id = 'citeproc', key = 'c', label = 'Citas (citeproc)', flag = '--citeproc' },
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
    -- ext 'gfm.md' y no 'md': con 'md', exportar ejemplo.md sobrescribiría la entrada
    id = 'md', key = 'm', label = 'Markdown (GFM)',
    writer = 'gfm', ext = 'gfm.md',
    binary = false, implicit_standalone = false,
  },
  {
    -- Para depurar errores de LaTeX: el .tex que pandoc compila para el PDF.
    -- ext 'latex.tex' y no 'tex', por la misma razón que 'gfm.md'.
    -- standalone: sin preámbulo el .tex no compila y no sirve para depurar.
    id = 'latex', key = 'l', label = 'LaTeX (.tex)',
    writer = 'latex', ext = 'latex.tex',
    binary = false, implicit_standalone = false, standalone = true,
  },
}

-- filetype de Neovim -> reader de pandoc (--from). Un filetype que no esté
-- aquí exporta sin --from y pandoc lo deduce por la extensión (argv, R4).
---@type table<string, string>
M.readers = {
  markdown = 'markdown',
  org = 'org',
  rst = 'rst',
  tex = 'latex', -- el filetype de Neovim es 'tex'; el reader de pandoc, 'latex'
}

return M
