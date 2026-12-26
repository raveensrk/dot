# AGENTS.md

## Goal

The goal for this repo is to hold all my dotfiles and configs.

## Layout

TODO: Fix this

- Docs live with the code they describe: a header comment in the config, or the script's docstring. Notes not tied to code (the tool list, guides) live in `~/repos/agent1`.
- Scripts live in `script/` (not `scripts/`); it is on `PATH` via `config/bashrc`. Machine-local scripts and secrets live in `~/dot_local/script/` (also on `PATH`), replacing the old `~/script/`.
- Tests are `unittest` suites in `tests/`, run with
  `timeout 120 python3 -m unittest discover tests`. A test that imports
  an extensionless script from `script/` uses
  `importlib.machinery.SourceFileLoader`, because `spec_from_file_location`
  returns None for a path with no `.py` suffix.
- `install.sh` and `uninstall.sh` at the root are the only entry points: dry run by default, `--apply` to write. Each step lives in `lib/` (off `PATH`, not a command) and the root scripts call it; a new step goes there, not into `script/` or another top-level runner.
- Per-tool install scripts live in `packages/`.
- Config for AI agent harnesses (pi, Claude Code, Codex) and for tools that
  only agents run does not live here: it is in `~/repos/agent1/config/`,
  installed by `~/repos/agent1/install.py`.
- A question about a tool's config starts in this repo: read `config/<tool>/` (the source) before searching `~/.config`. `~/.config` also holds app bundles, so a broad search buries the answer in their noise.
