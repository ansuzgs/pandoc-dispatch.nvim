---@class pd.Toggle                   -- a toggle of the menu
---@field id string                   -- 'toc' (stable key, used by the state)
---@field key string                  -- 't' (key after the '-' prefix)
---@field label string                -- 'Table of contents'
---@field flag string                 -- '--toc'
---@field applies_to? string[]        -- writers it applies to; nil = all
---@field needs_standalone? boolean

---@class pd.Target                   -- an export target
---@field id string                   -- 'html'
---@field key string                  -- 'h'
---@field label string
---@field writer string               -- value of --to: 'html', 'pdf', 'docx', 'gfm'
---@field ext string                  -- 'html', 'pdf', 'docx', 'gfm.md'
---@field binary boolean              -- cannot be sent to a buffer
---@field implicit_standalone boolean -- pandoc already implies -s (pdf, docx)
---@field standalone? boolean        -- argv always adds -s (latex: a .tex without preamble does not compile)
---@field defaults? string           -- pandoc defaults file (-d), 7.1
---@field viewer? string[]           -- command that opens the result, C10

---@class pd.Request                  -- what the user asks for
---@field path string                 -- absolute path of the input file
---@field filetype string             -- 'markdown', 'org', ...
---@field target_id string
---@field mode 'file'|'buffer'
---@field toggles table<string, boolean>  -- { toc = true }
---@field pdf_engine string           -- 'xelatex'
---@field readers table<string, string>  -- filetype -> pandoc reader
---@field log? string                -- path of the JSON log (--log=), 6.1
---@field range? integer[]           -- { first, last }: a selection read from stdin, R16
---@field section? string           -- the id of the section of that range: names the output, R18
---@field output_dir? string        -- absolute directory for the output, R19
---@field provides? table<string, boolean> -- toggles the defaults file already enables, 7.1

---@class pd.Command                  -- what build returns
---@field cmd string[]                -- full argv, starting with 'pandoc'
---@field cwd string                  -- directory of the file
---@field output? string              -- absolute output path; nil in buffer mode

---@class pd.QfItem                   -- quickfix entry, still without the absolute file
---@field type 'E'|'W'|'I'|''          -- I: something the user can do (6.2)
---@field text string
---@field source? string             -- file as pandoc names it, relative to its cwd (6.1)
---@field lnum? integer
---@field col? integer

---@class pd.Diagnosis                -- what diagnose.parse returns
---@field ok boolean                  -- code == 0 and no signal
---@field summary string              -- 'ok', '2 warnings', 'LaTeX error', ...
---@field items pd.QfItem[]
---@field cancelled boolean           -- cancelled by the user (signal without timeout)


---@class pd.MenuState                -- state of the menu (fsm.lua)
---@field screen 'root'|'toggles'|'group'|'help'|'closed'
---@field target? string              -- target id; only in 'group'
---@field toggles table<string, boolean>

---@class pd.MenuAction               -- what the UI must do after a key
---@field kind 'none'|'close'|'run'|'repeat'|'warn'|'other'
---@field target? string              -- run
---@field mode? 'file'|'open'|'buffer' -- run
---@field toggles? table<string, boolean> -- run and other (a copy)
---@field msg? string                 -- warn

---@class pd.MenuOpts                 -- argument of ui.open
---@field catalog { targets: pd.Target[], toggles: pd.Toggle[] }
---@field applies fun(toggle: pd.Toggle, writer: string, target?: pd.Target): boolean
---@field toggles? table<string, boolean>
---@field title? string                -- U10: default ' pandoc '
---@field on_action fun(action: pd.MenuAction)

---@class pd.Menu                     -- what ui.open returns
---@field buf integer
---@field win integer
---@field state fun(): pd.MenuState
---@field close fun()

---@class pd.Config                   -- config.resolve / config.get
---@field cmd string
---@field pdf_engine string
---@field timeout integer
---@field open boolean
---@field diagnostics boolean      -- Q4
---@field output_dir? string       -- C11: as the user gave it (OD1 resolves it)
---@field readers table<string, string>
---@field targets pd.Target[]
---@field toggles pd.Toggle[]

return {}
