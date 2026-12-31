# Working on agents-cli

[README.md](README.md) says what the runner is and how it behaves; the docstring of
`agent_runner/__init__.py` lists the modules, one concern each.

## Design intent

- **A thin shim.** The runner starts, watches, steers and stops the vendor's harness, and leaves the
  rest to it. Build on what ACP gives every harness.
- **A new harness is an entry in the harnesses file** and as little code as possible, ideally none.
- **Never decide by a harness's name.** Where harnesses differ, go by what one advertises over ACP,
  or by a small option in the harnesses file with a plain default (`agent_runner/vendors.py`).
- **No fallbacks.** What can't work fails with its reason, and the user is told.
- **Formats are contracts:** the API, `agent`'s output that tools parse, the files under
  `AGENT_RUNNER_STATE`, the environment variables and the harnesses file. Running services and saved
  sessions depend on them.

## Checks

- Everything, as CI runs it: `nix flake check -L` (ruff, black, pyrefly in strict mode, the tests).
  Files git doesn't track aren't in it.
- While working, in `nix develop`: `pytest tests`, `pyrefly check`, `ruff check .`, `black .`.
- `tests/` has a module per source module, and end-to-end tests against `tests/fake_acp_agent.py`, a
  stand-in agent with no model. `tests/test_live.py` runs real harnesses and skips without their
  sign-in; its docstring says how to run it.

This repository is public: no secrets, personal data or machine-specific paths in files or commits.
