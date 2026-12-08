# pandoc-dispatch.nvim — tareas de desarrollo
#
#   make dev     abre Neovim aislado con el plugin y el documento de ejemplo
#   make test    ejecuta los tests; make test T=argv filtra por nombre de fichero
#   make check   análisis estático con lua-language-server
#   make clean   borra el estado de desarrollo y las salidas de ejemplo

NVIM ?= nvim
LUALS ?= lua-language-server
DOC ?= dev/ejemplo.md

# Ruta del runtime de Neovim, para que LuaLS conozca los tipos de vim.*
VIMRUNTIME := $(shell $(NVIM) --clean --headless -c 'lua io.write(vim.env.VIMRUNTIME)' -c q 2>/dev/null)

# Estado y caché de Neovim aislados en .dev/ para no tocar los tuyos
# (log, :trust, etc.). XDG_DATA_HOME NO se cambia a propósito: pandoc busca
# ahí sus defaults y plantillas (~/.local/share/pandoc) y queremos los tuyos.
DEV_ENV = XDG_STATE_HOME=$(CURDIR)/.dev/state XDG_CACHE_HOME=$(CURDIR)/.dev/cache

.PHONY: dev test check clean

dev:
	@mkdir -p .dev/state .dev/cache
	$(DEV_ENV) $(NVIM) --clean -u dev/init.lua $(DOC)

# Los mensajes de Neovim (nvim_echo, vim.notify) van a stderr sin salto de
# línea final y se pegarían a la salida del runner: se guardan en un log.
TEST_LOG = .dev/test-stderr.log

test:
	@if [ ! -f tests/run.lua ]; then \
		echo "tests/run.lua no existe todavía (fase 2)"; exit 0; \
	fi; \
	mkdir -p .dev; \
	$(DEV_ENV) $(NVIM) --clean --headless -l tests/run.lua $(T) 2> $(TEST_LOG); \
	status=$$?; \
	if [ -s $(TEST_LOG) ]; then \
		echo "(mensajes de Neovim en $(TEST_LOG))"; \
	fi; \
	exit $$status

check:
	VIMRUNTIME=$(VIMRUNTIME) $(LUALS) --check=. --checklevel=Warning --logpath=$(CURDIR)/.dev/luals

clean:
	rm -rf .dev
	rm -f dev/*.html dev/*.pdf dev/*.docx dev/*.tex dev/*.odt dev/*.json
