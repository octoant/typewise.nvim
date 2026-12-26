# make test                 every spec
# make test FILTER=rust     the specs whose path contains "rust"

NVIM   ?= nvim
FILTER ?=
SOURCES = lua plugin tests

.PHONY: test

test:
	$(NVIM) --headless --clean -u NONE -l tests/run.lua $(FILTER)
