# Shortcuts for various tasks (UNIX only).
# Everything runs from .venv, so run `make venv` first (requires uv).
# To use a specific Python version:
# 	$ make venv PYTHON=python3.13
# To run a specific test:
# 	$ make test ARGS="-v -s tests/test_functional.py::TestIPv6MixedEnvironment::test_port_v4"

# Configurable
VENV ?= $(CURDIR)/.venv
PYTHON = $(if $(filter $(OS),Windows_NT),python,python3)
ARGS =

GROUP = dev
STAGED =
PYTHON_ENV_VARS = PYTHONWARNINGS=always PYTHONUNBUFFERED=1 PYTEST_DISABLE_PLUGIN_AUTOLOAD=1

# put the venv first in PATH
ifeq ($(OS),Windows_NT)
export PATH := $(VENV)/Scripts;$(PATH)
else
export PATH := $(VENV)/bin:$(PATH)
endif

# Require .venv, else we'd silently use the system python3. (.DEFAULT is
# what bash completion runs.)
ifeq ($(shell test -d "$(VENV)" && echo 1),)
ifneq ($(filter-out .DEFAULT venv clean help,$(MAKECMDGOALS)),)
$(error $(VENV) is missing, run `make venv` first)
endif
endif

# if make is invoked with no arg, default to `make help`
.DEFAULT_GOAL := help
.PHONY: clean test venv

# install git hook (skipped in worktrees, where .git is a file, and on
# Windows, where ln makes a copy)
ifneq ($(OS),Windows_NT)
_ := $(shell test -d .git && mkdir -p .git/hooks/ && ln -sf ../../scripts/internal/git_pre_commit.sh .git/hooks/pre-commit && chmod +x .git/hooks/pre-commit)
endif

# ===================================================================
# Install
# ===================================================================

clean:  ## Remove build and temp files.
	@# generic
	@rm -rfv -- \
		*.egg-info \
		.coverage \
		.pytest_cache \
		.ruff_cache/ \
		build/ \
		dist/ \
		docs/_build/ \
		htmlcov/ \
		pytest-cache-files* \
		wheelhouse
	@find . -path './.*' -prune -o \( \
		-type d -name __pycache__ \
		-o -type f \( \
			-name '*.bak' \
			-o -name '*.orig' \
			-o -name '*.pyd' \
			-o -name '*.rej' \
			-o -name '*.so' \
			-o -name '*~' \
		\) \
	\) -prune -exec rm -rfv -- {} +
	@# pyftpdlib specific
	@find . -path './.*' -prune -o -name 'pyftpd-tmp-*' -prune -exec rm -rfv -- {} +

venv:  ## Create .venv if missing, install all deps (or GROUP=docs|lint|test).
	test -d "$(VENV)" || uv venv --python $(PYTHON) --no-managed-python "$(VENV)"
	$(PYTHON_ENV_VARS) uv pip install --python "$(VENV)" --upgrade --group $(GROUP) --editable .

# ===================================================================
# Tests
# ===================================================================

test:  ## Run all tests. To run a specific test: do "make test ARGS=tests/test_functional.py::TestFtpStoreData"
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS)

test-parallel:  ## Run all tests in parallel.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest -n auto --dist loadgroup $(ARGS)

test-functional:  ## Run functional FTP tests.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_functional.py

test-functional-ssl:  ## Run functional FTPS tests.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_functional_ssl.py

test-servers:  ## Run tests for FTPServer and its subclasses.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_servers.py

test-authorizers:  ## Run tests for authorizers.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_authorizers.py

test-filesystems:  ## Run filesystem tests.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_filesystems.py

test-ioloop:  ## Run IOLoop tests.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_ioloop.py

test-cli:  ## Run miscellaneous tests.
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest $(ARGS) tests/test_cli.py

test-last-failed:  ## Run previously failed tests
	$(PYTHON_ENV_VARS) $(PYTHON) -m pytest --last-failed $(ARGS)

coverage:  ## Run test coverage.
	rm -rf .coverage htmlcov
	$(PYTHON_ENV_VARS) $(PYTHON) -m coverage run -m pytest $(ARGS)
	$(PYTHON) -m coverage report
	@echo "writing results to htmlcov/index.html"
	$(PYTHON) -m coverage html
	$(PYTHON) -m webbrowser -t htmlcov/index.html

# ===================================================================
# Linters
# ===================================================================

# Usage: $(call _ls,'*.c' '*.h'). List the tracked files matching the
# given glob(s), quoted for xargs. With STAGED=1 (set by the git hook)
# list only the staged ones, minus deletions.
_git_files = git $(if $(STAGED),diff --cached --name-only --diff-filter=d,ls-files)
_ls = $(_git_files) -- $(1) | sed 's/.*/"&"/'

black:  ## Python files linting (via black)
	@$(call _ls,'*.py') | xargs -r $(PYTHON) -m black --check --safe

ruff:  ## Run ruff linter.
	@$(call _ls,'*.py') | xargs -r $(PYTHON) -m ruff check --output-format=concise

pylint:  ## Python pylint (not mandatory, just run it from time to time)
	@$(call _ls,'*.py') | xargs -r $(PYTHON) -m pylint --rcfile=pyproject.toml --jobs=0 $(ARGS)

lint-rst:  ## Run RsT linter.
	@$(call _ls,'*.rst') | xargs -r $(PYTHON) scripts/internal/rst_unused_targets.py
	@$(call _ls,'*.rst') | xargs -r sphinx-lint --enable all --disable line-too-long

lint-toml:  ## Linter for pyproject.toml
	@$(call _ls,'*.toml') | xargs -r toml-sort --check

lint-manifest:  ## Check that MANIFEST.in is up to date.
	@$(PYTHON) scripts/internal/generate_manifest.py | diff -q - MANIFEST.in > /dev/null || \
		{ echo "MANIFEST.in is outdated. Run 'make generate-manifest'."; exit 1; }

lint-all:  ## Run all linters in parallel
	$(MAKE) -j \
		black \
		ruff \
		lint-rst \
		lint-toml \
		lint-manifest

# ===================================================================
# Fixers
# ===================================================================

fix-black:  ## Reformat python code with black.
	@$(call _ls,'*.py') | xargs -r $(PYTHON) -m black

fix-ruff:  ## Fix ruff errors.
	@$(call _ls,'*.py') | xargs -r $(PYTHON) -m ruff check --fix --output-format=concise $(ARGS)

fix-toml:  ## Fix pyproject.toml
	@$(call _ls,'*.toml') | xargs -r toml-sort

fix-all:  ## Run all code fixers.
	$(MAKE) fix-ruff
	$(MAKE) fix-black
	$(MAKE) fix-toml

# ===================================================================
# CI jobs
# ===================================================================

ci-lint:  ## Run all linters on GitHub CI.
	$(MAKE) lint-all

ci-test:  ## Run tests on GitHub CI.
	$(MAKE) test

ci-check-dist:  ## Run all sanity checks re. to the package distribution.
	$(MAKE) create-dist
	$(MAKE) check-dist

# ===================================================================
# Distribution
# ===================================================================

# --- create

generate-manifest:  ## Generates MANIFEST.in file.
	$(PYTHON) scripts/internal/generate_manifest.py > MANIFEST.in

create-sdist:  ## Create tar.gz source distribution.
	$(MAKE) generate-manifest
	$(PYTHON_ENV_VARS) $(PYTHON) -m build . --sdist

create-wheels:  ## Create .whl distribution.
	$(MAKE) generate-manifest
	$(PYTHON_ENV_VARS) $(PYTHON) -m build . --wheel

create-dist:  ## Create .tar.gz + .whl distribution.
	$(MAKE) create-sdist
	$(MAKE) create-wheels

# --- check

check-manifest:  ## Check sanity of MANIFEST.in file.
	$(PYTHON) -m check_manifest -v

check-pyproject:  ## Check sanity of pyproject.toml file.
	$(PYTHON) -m validate_pyproject -v pyproject.toml

check-sdist:  ## Check sanity of source distribution.
	$(PYTHON_ENV_VARS) $(PYTHON) -m virtualenv --clear --no-wheel --quiet build/venv
	$(PYTHON_ENV_VARS) build/venv/bin/python -m pip install -v --isolated --quiet dist/*.tar.gz
	$(PYTHON_ENV_VARS) build/venv/bin/python -c "import os; os.chdir('build/venv'); import pyftpdlib"
	$(PYTHON) -m twine check --strict dist/*.tar.gz

check-wheels:  ## Check sanity of wheels.
	$(PYTHON) -m twine check --strict dist/*.whl

check-dist:  ## Run all sanity checks re. to the package distribution.
	$(MAKE) check-manifest
	$(MAKE) check-pyproject
	$(MAKE) check-sdist
	$(MAKE) check-wheels

# --- release

pre-release:  ## Check if we're ready to produce a new release.
	$(MAKE) clean
	$(MAKE) create-dist
	$(MAKE) check-dist
	@$(PYTHON) -c \
		"import requests, sys; \
		from packaging.version import parse; \
		from pyftpdlib import __ver__; \
		res = requests.get('https://pypi.org/pypi/pyftpdlib/json', timeout=5); \
		versions = sorted(res.json()['releases'], key=parse, reverse=True); \
		sys.exit('version %r already exists on PYPI' % __ver__) if __ver__ in versions else 0"
	@$(PYTHON) -c \
		"from pyftpdlib import __ver__ as ver; \
		history = open('HISTORY.rst').read(); \
		assert ver in history, '%r not found in HISTORY.rst' % ver; \
		assert 'IN DEVELOPMENT' not in history, 'IN DEVELOPMENT found in HISTORY.rst';"

release:  ## Upload a new release.
	$(PYTHON) -m twine upload $(if $(PYPIRC),--config-file "$(PYPIRC)") dist/*.tar.gz
	$(PYTHON) -m twine upload $(if $(PYPIRC),--config-file "$(PYPIRC)") dist/*.whl
	$(MAKE) git-tag-release

git-tag-release:  ## Git-tag a new release.
	git tag -a release-`$(PYTHON) -c "import pyftpdlib; print(pyftpdlib.__ver__)"` -m `git rev-list HEAD --count`:`git rev-parse --short HEAD`
	git push --follow-tags

print-announce:  ## Print announce of new release.
	@$(PYTHON) scripts/internal/print_announce.py

# ===================================================================
# Misc
# ===================================================================

grep-todos:  ## Look for TODOs in source files.
	git grep -EIn "TODO|FIXME|XXX"

check-broken-links:  ## Look for broken links in source files.
	git ls-files | xargs $(PYTHON) -Wa scripts/internal/check_broken_links.py

help: ## Display callable targets.
	@awk -F':.*?## ' '/^[a-zA-Z0-9_.-]+:.*?## / {printf "\033[36m%-24s\033[0m %s\n", $$1, $$2}' Makefile | sort
