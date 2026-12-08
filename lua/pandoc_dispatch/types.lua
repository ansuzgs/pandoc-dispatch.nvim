---@class pd.Toggle                   -- un conmutador del menu
---@field id string                   -- 'toc' (clave estable, la usa el estado)
---@field key string                  -- 't' (tecla tras el prefijo '-')
---@field label string                -- 'Tabla de contenidos'
---@field flag string                 -- '--toc'
---@field applies_to? string[]        -- writers a los que aplica; nil = todos
---@field needs_standalone? boolean

---@class pd.Target                   -- un destino
---@field id string                   -- 'html'
---@field key string                  -- 'h'
---@field label string
---@field writer string               -- valor de --to: 'html', 'pdf', 'docx', 'gfm'
---@field ext string                  -- 'html', 'pdf', 'docx', 'gfm.md'
---@field binary boolean              -- no se puede mandar a un buffer
---@field implicit_standalone boolean -- pandoc ya pone -s (pdf, docx)
---@field standalone? boolean        -- argv pone siempre -s (latex: un .tex sin preámbulo no compila)
---@field defaults? string           -- defaults file de pandoc (-d), 7.1

---@class pd.Request                  -- lo que pide el usuario
---@field path string                 -- ruta absoluta del fichero de entrada
---@field filetype string             -- 'markdown', 'org', ...
---@field target_id string
---@field mode 'file'|'buffer'
---@field toggles table<string, boolean>  -- { toc = true }
---@field pdf_engine string           -- 'xelatex'
---@field readers table<string, string>  -- filetype -> reader de pandoc
---@field log? string                -- ruta del log JSON (--log=), 6.1
---@field provides? table<string, boolean> -- conmutadores que trae el defaults file, 7.1

---@class pd.Command                  -- lo que devuelve build
---@field cmd string[]                -- argv completo, empezando por 'pandoc'
---@field cwd string                  -- directorio del fichero
---@field output? string              -- ruta absoluta de salida; nil en modo buffer

---@class pd.QfItem                   -- entrada de quickfix, aún sin el fichero absoluto
---@field type 'E'|'W'|'I'|''          -- I: una acción para el usuario (6.2)
---@field text string
---@field source? string             -- fichero según pandoc, relativo a su cwd (6.1)
---@field lnum? integer
---@field col? integer

---@class pd.Diagnosis                -- lo que devuelve diagnose.parse
---@field ok boolean                  -- code == 0 y sin señal
---@field summary string              -- 'ok', '2 avisos', 'error de LaTeX', ...
---@field items pd.QfItem[]
---@field cancelled boolean           -- lo canceló el usuario (señal sin timeout)


---@class pd.MenuState                -- estado del menú (fsm.lua)
---@field screen 'root'|'toggles'|'group'|'help'|'closed'
---@field target? string              -- id del destino; solo en 'group'
---@field toggles table<string, boolean>

---@class pd.MenuAction               -- lo que la UI debe hacer tras una tecla
---@field kind 'none'|'close'|'run'|'repeat'|'warn'|'other'
---@field target? string              -- run
---@field mode? 'file'|'open'|'buffer' -- run
---@field toggles? table<string, boolean> -- run y other (copia)
---@field msg? string                 -- warn

---@class pd.MenuOpts                 -- argumento de ui.open
---@field catalog { targets: pd.Target[], toggles: pd.Toggle[] }
---@field applies fun(toggle: pd.Toggle, writer: string, target?: pd.Target): boolean
---@field toggles? table<string, boolean>
---@field on_action fun(action: pd.MenuAction)

---@class pd.Menu                     -- lo que devuelve ui.open
---@field buf integer
---@field win integer
---@field state fun(): pd.MenuState
---@field close fun()

---@class pd.Config                   -- config.resolve / config.get
---@field cmd string
---@field pdf_engine string
---@field timeout integer
---@field open boolean
---@field readers table<string, string>
---@field targets pd.Target[]
---@field toggles pd.Toggle[]

return {}
