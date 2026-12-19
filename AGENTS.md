# AGENTS.md — Guide for Coding Agents

Guidance for AI coding agents (and humans) working on **joppy**, a Python interface
for the [Joplin data API](https://joplinapp.org/help/api/references/rest_api/) (desktop
client) and the Joplin server API.

## Project Overview

- Single small package `joppy` (pure Python, only runtime dependency: `requests`).
- Python >= 3.11 (CI tests 3.11 and 3.14), fully typed (`py.typed` shipped, strict mypy).
- Two API wrappers with deliberately similar interfaces:
  - **Client API** (`ClientApi`): wraps the documented Joplin data API of the desktop
    app (`http://localhost:41184`, token auth).
  - **Server API** (`ServerApi`): reverse-engineered Joplin server API
    (`http://localhost:22300`, email/password login + cookie session, sync locks).
    Experimental; supports sync target version 3 only.
- License: Mozilla Public License 2.0. Current version lives in `pyproject.toml` (1.0.4).

## Module Map

```
joppy/                  # the package (public API)
├── __init__.py         # empty
├── client_api.py       # ClientApi + per-endpoint mixins (client REST API)
├── server_api.py       # ServerApi + per-endpoint mixins (server REST API)
├── data_types.py       # dataclasses + enums for all Joplin entities, casting/validation
├── tools.py            # encode_base64(), _unpaginate() helper
└── py.typed

test/                   # unittest-based integration tests (need a live Joplin)
├── common.py           # Base test case: wipes all data in setUp; random id/string helpers
├── setup_joplin.py     # JoplinClient (AppImage + xvfb) and JoplinServer (docker) setup
├── test_client_api.py  # ~970 lines, per-endpoint test classes (Note, Tag, Search, ...)
├── test_server_api.py  # ~425 lines, server API tests incl. sync lock tests
└── grant_authorization_button.png

examples/               # standalone scripts using joppy (NOT in CI, excluded from mypy)
doc/                    # release.md (release workflow), update_requirements.md
.github/workflows/      # build.yml, lint.yml, tests.yml
lint.sh                 # ruff check + mypy .
pyproject.toml         # packaging (PEP 621) + tool config (mypy, coverage)
uv.lock                # locked dependency versions, managed by uv
```

### Core architecture (how the pieces fit)

- **`client_api.py`**
  - `ApiBase`: holds `url` + `token`, builds query strings, sends requests through a
    global `requests.Session`. Converts the kwargs key `id_` to `id` (because `id` is
    a reserved Python keyword). Pins response encoding to UTF-8.
  - One mixin class per REST endpoint: `Event`, `Note`, `Notebook`, `Ping`,
    `Resource`, `Revision`, `Search`, `Tag`.
  - `ClientApi(Event, Note, Notebook, Ping, Resource, Revision, Search, Tag)` is the
    only class users touch; adds convenience methods (`add_tag_to_note`,
    `add_resource_to_note`, `delete_all_*`, `get_all_*`, `search_all`).
  - Pagination: `get_<type>()` returns a paginated `DataList`; `get_all_<type>()`
    loops pages via `tools._unpaginate()`.
- **`server_api.py`**
  - Own `ApiBase`: logs in (`POST /login`, cookie kept in session), checks/creates
    sync target `info.json`, requires sync version 3.
  - `sync_lock()` context manager plus `_acquire_sync_lock`/`_delete_own_lock`
    internals; raises `LockError` when a foreign lock is active.
  - `deserialize()` parses Joplin's serialized item format (title/body + metadata
    block) back into the matching `*Data` dataclass.
  - Mixins mirror the client API but with server-specific differences (e.g. items
    stored as `root:/<path>:/content`; note bodies get a `.md` suffix when uploading).
- **`data_types.py`**
  - `BaseData.__post_init__` is the heart: casts raw API values (string timestamps →
    `datetime`, `"1"` → bool, lat/long → float with range checks, int enums), validates
    IDs (32-hex-char client IDs, 22-char server IDs) and raises
    `NotImplementedError` for encrypted items.
  - Dataclasses: `NoteData`, `NotebookData`, `ResourceData`, `RevisionData`,
    `TagData`, `NoteTagData`, `EventData`, `LockData`, `UserData`; generic
    `DataList[T]` for paginated responses.
  - When adding an API field: add it to the dataclass; the casting logic is
    name-driven (`*_time`, known bool names, `*_id` validation), so naming matters.
- **`tools.py`**: `encode_base64()` (public, used for image data URLs) and
  `_unpaginate()` (internal paging helper).

## Important Files

| File | Why it matters |
| --- | --- |
| `joppy/client_api.py` | Main public API; most changes happen here |
| `joppy/server_api.py` | Server API + sync lock logic; reverse-engineered, fragile |
| `joppy/data_types.py` | All data models, casting + validation rules |
| `joppy/tools.py` | Pagination helper (`_unpaginate`) |
| `test/common.py` | Test base class; wipes Joplin data before every test |
| `test/setup_joplin.py` | Starts/stops Joplin client (xvfb + AppImage) and server (docker) |
| `pyproject.toml` | Packaging metadata, dev dependency group, mypy + coverage config |
| `lint.sh` | The exact lint command used by CI |
| `.github/workflows/tests.yml` | How CI runs tests (deps, env vars, coverage) |
| `doc/release.md` | Release checklist (version bump → tag `vX.Y.Z` → PyPI) |

## Commands

```bash
# Install for development (Python >= 3.11; uv manages the venv and Python)
uv sync

# Lint (same as CI: ruff first, then mypy strict)
./lint.sh                 # == ruff check && mypy .

# Format (ruff is the linter; use ruff format for consistency)
ruff format .

# Run all tests (integration tests! see "Testing" below)
uv run python -m unittest

# Run one module / one test
uv run python -m unittest test.test_client_api
uv run python -m unittest test.test_client_api.TestClass.test_name

# Tests with coverage (as CI does)
uv run coverage run -m unittest
uv run coverage report

# Build the package
uv build
```

Packaging is PEP 621 metadata in `pyproject.toml` (setuptools backend); dependencies
and dev tools are managed with `uv` (`uv.lock` is committed).

## Testing (read before running)

Tests are **integration tests against a real Joplin** — they delete all content of
the connected Joplin instance in `common.Base.setUp()`. Never point them at your
personal profile.

- `test_client_api.py`:
  - `setUpModule` downloads the Joplin desktop AppImage (~`joplin.AppImage` in repo
    root, version hardcoded in `test/setup_joplin.py`) and runs it headless inside
    **xvfb**. Needs system packages: `xvfb`, `python3-tk`, `libfuse2`.
  - Reads the API token from the generated profile `test_profile/settings.json`.
  - If `API_TOKEN` env var is set, an already-running Joplin is used instead —
    **must be a throwaway profile**.
- `test_server_api.py`: starts the Joplin server via **docker** (`joplin/server:latest`,
  port 22300). Docker must be installed; startup can take minutes on first pull.
- Env vars: `SLOW_TESTS=1` enables slow tests (CI sets it); `API_TOKEN` to reuse a
  running client instance.
- Test style: stdlib `unittest` (NOT pytest),
  one class per endpoint, `parameterized`-free; randomness helpers in `common.py`.
- Logs go to `test_output/test.log`; coverage/pytest caches also write into
  `test_output/` and `test_profile/` (both gitignored).

## Conventions & Gotchas for Code Changes

- **Naming pattern** of API methods (keep it): `add_<type>()`, `get_<type>()`
  (paginated), `get_all_<type>()` (unpaginated), `modify_<type>()`,
  `delete_<type>()`, plus `search_all()`.
- **`id_` not `id`**: parameters are called `id_` because `id` shadows the builtin;
  `client_api.ApiBase._request` renames `id_` → `id` when sending.
- Every response is parsed into a `*Data` dataclass — don't return raw dicts.
  New client endpoints need: mixin method(s) + dataclass in `data_types.py` +
  `get_all_*` wrapper + tests. Mirror server endpoints in `server_api.py` where the
  server supports them.
- `BaseData.__post_init__` casts/validates automatically by field name — verify new
  fields don't accidentally match a casting rule (e.g. a `*_time` string field).
- Encrypted items are explicitly unsupported (`NotImplementedError`) — don't "fix"
  this without a plan.
- Both API modules keep a module-level global `requests.Session()` (performance);
  logging uses the `joppy` logger, never the root logger.
- Docstrings on public methods are required (mypy strict + project style); tests
  use `**query`/`**data` kwargs passthrough to the API.
- `examples/` is excluded from mypy and CI; keep examples importable but don't worry
  about strict typing there. Note: `examples` is in `.gitignore`, yet 9 scripts are
  force-tracked.
- `joplin.AppImage`, `dist/`, `test_output/`, `test_profile/` are local artifacts —
  never commit them.
- Version bumps happen in `pyproject.toml` only; releases are tags (`doc/release.md`).
- The README warns: **backup your data** — this applies to agents touching tests
  that create/delete notes.

## Onboarding Notes for Future Agents

1. Read `joppy/client_api.py` first; it defines the interface style everything else
   mirrors. Then `data_types.py` (casting rules), then `server_api.py`.
2. To verify changes you need a Joplin instance:
   - Fast loop: install `xvfbwrapper`, start a disposable Joplin (or docker server),
     set `API_TOKEN` / run the server module, then `uv run python -m unittest
     test.test_client_api.TestClass`.
   - Without any Joplin, only syntax-level checks (`./lint.sh`) are possible; say so
     in your summary instead of claiming tests pass.
3. CI parity: `ruff check`, `mypy .` (via `./lint.sh`), then `SLOW_TESTS=1 uv run python -m unittest` on
   Python 3.11/3.14 with the system deps listed above.
4. Upstream references: Joplin REST API docs
   (<https://joplinapp.org/help/api/references/rest_api/>) and, for the server API,
   Joplin's `packages/lib` source (sync spec, `BaseItem.ts` serialization).
5. Keep diffs minimal and focused; the codebase is small and consistently styled —
   match the surrounding style (double quotes, trailing commas, f-strings).
