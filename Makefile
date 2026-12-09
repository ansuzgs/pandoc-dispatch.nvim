# pandoc-dispatch.nvim — development tasks
#
#   make dev     opens an isolated Neovim with the plugin and the sample document
#   make test    runs the tests; make test T=argv filters by file name
#   make integration  the same against the real pandoc (PANDOC=/path/pandoc)
#   make check   static analysis with lua-language-server
#   make clean   deletes the development state and the sample outputs

NVIM ?= nvim
LUALS ?= lua-language-server
DOC ?= dev/ejemplo.md

# Path of Neovim's runtime, so that LuaLS knows the vim.* types
VIMRUNTIME := $(shell $(NVIM) --clean --headless -c 'lua io.write(vim.env.VIMRUNTIME)' -c q 2>/dev/null)

# Neovim state and cache isolated in .dev/ so yours are not touched
# (log, :trust, etc.). XDG_DATA_HOME is NOT changed on purpose: pandoc looks
# there for its defaults and templates (~/.local/share/pandoc) and we want yours.
DEV_ENV = XDG_STATE_HOME=$(CURDIR)/.dev/state XDG_CACHE_HOME=$(CURDIR)/.dev/cache

PANDOC ?= pandoc

.PHONY: dev test integration check clean

dev:
	@mkdir -p .dev/state .dev/cache
	$(DEV_ENV) $(NVIM) --clean -u dev/init.lua $(DOC)

# Neovim's messages (nvim_echo, vim.notify) go to stderr without a final
# newline and would stick to the runner's output: they are saved to a log.
TEST_LOG = .dev/test-stderr.log

test:
	@if [ ! -f tests/run.lua ]; then \
		echo "tests/run.lua does not exist yet (phase 2)"; exit 0; \
	fi; \
	mkdir -p .dev; \
	$(DEV_ENV) $(NVIM) --clean --headless -l tests/run.lua $(T) 2> $(TEST_LOG); \
	status=$$?; \
	if [ -s $(TEST_LOG) ]; then \
		echo "(Neovim messages in $(TEST_LOG))"; \
	fi; \
	exit $$status

# Real pandoc: the suites in tests/integration check what the plugin assumes
# about pandoc's output. PD_PANDOC tells them which binary to run.
integration:
	@mkdir -p .dev; \
	$(DEV_ENV) PD_TEST_DIR=integration PD_PANDOC=$(PANDOC) \
		$(NVIM) --clean --headless -l tests/run.lua $(T) 2> $(TEST_LOG); \
	status=$$?; \
	if [ -s $(TEST_LOG) ]; then \
		echo "(Neovim messages in $(TEST_LOG))"; \
	fi; \
	exit $$status

check:
	VIMRUNTIME=$(VIMRUNTIME) $(LUALS) --check=. --checklevel=Warning --logpath=$(CURDIR)/.dev/luals

clean:
	rm -rf .dev
	rm -f dev/*.html dev/*.pdf dev/*.docx dev/*.tex dev/*.odt dev/*.json
