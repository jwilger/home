# Why the agent update jobs kept failing

Analysed 2026-12-04 from the GitHub Actions history of this repository.

## Summary

| Workflow | Runs | Failed |
| --- | --- | --- |
| Update ChatGPT desktop | 67 | 38 |
| Update Codex CLI | 62 | 2 |

Claude Desktop had no updater and was bumped by hand. Claude Code was installed
outside Nix by the claude.ai installer and updated itself.

Every ChatGPT failure after the first was the same defect: the package patches
OpenAI's minified JavaScript, and the patches were written as exact text of one
release. Minified text changes with nearly every release. Each failure was
"fixed" by re-spelling the pattern for the new release, which lasted until the
next one. The job was correct to fail (it must not ship an unpatched app), but
nothing made the patches survive ordinary upstream churn or made a failure quick
to repair.

## ChatGPT desktop failures

| Dates (2026) | Failed runs | Error | Cause |
| --- | --- | --- | --- |
| 10-04 | 37210854178 | `function 'anonymous lambda' called without required argument 'config'` | The workflow built the module with a hand-written expression that fell out of step with the module's arguments. |
| 10-09 to 10-15 | 37958426660, 38063696493, 38152816001, 38295695902, 38435124141, 38581669383, 38749510808 | `pattern await v.default.cp(e,t,{recursive:!0,verbatimSymlinks:!0});return doesn't match anything in file 'app/.vite/build/main-*.js'` | The plugin-copy patch named the minifier's alias for the `fs` module. |
| 10-21, 10-22 | 39617665524, 39796740589 | same, with `k.default.cp` | The alias changed from `v` to `k`. |
| 10-30 to 11-02 | 41033728253, 41188674664, 41293116381, 41420891257 | watcher pattern with backtick-quoted `Starting git repo watcher` not found in `worker.js` | The minifier switched quote style. |
| 11-06 to 11-14 | 42195053029, 42359704003, 42467128443, 42593622994, 42790743010, 42995150538, 43191512110, 43401317059, 43580499457 | `Expected exactly one executor plugin copy, found 0` | The executor patch's expression no longer matched. |
| 11-20 to 12-04 | 44710797608, 44889523180, 45007502357, 45147603555, 45365445360, 45585692038, 45792164502, 45973861046, 46130433985, 46247366681, 46391196331, 46617749128, 46852279525, 47077288876, 47306919976 | `pattern async start(){if(this.disposed)return;if(this.logger.info("Starting git repo watcher"), doesn't match anything in file 'app/.vite/build/worker.js'` | Upstream gave the method a default parameter: `async start(e=!0){`. |

Two further defects were found while investigating:

- The pin used the `latest/chatgpt_amd64.deb` alias. OpenAI replaces that file
  on every release, so every earlier commit became unbuildable from source.
- Recent releases ship V8 code caches for the bundles
  (`*.js.owl-cjs-cache`, listed in `.owl-cjs-cache.json`). A cache compiled from
  the unpatched source must not be offered for a patched bundle.

## Codex CLI failures

| Date (2026) | Run | Error |
| --- | --- | --- |
| 11-08 | 42467068441 | `curl: (22) The requested URL returned error: 504` |
| 12-03 | 47077256015 | `curl: (22) The requested URL returned error: 403` |

Both were single unauthenticated requests to
`api.github.com/repos/openai/codex/releases/latest`. Anonymous API calls from a
hosted runner share a small per-address quota with other tenants (the 403), and
there was no retry for a transient gateway error (the 504).

## Measures

- **Patches anchor on behaviour, not spelling.** `scripts/patch-chatgpt-app`
  holds all three patches. Each tolerates the variations seen so far (minifier
  aliases, quote style, parameter lists, operand order) and must match exactly
  once. `tests/test_chatgpt_app_patch.py` runs every historical shape.
- **A stale patch is cheap to repair.** All patches are attempted and reported
  together, and the error prints the upstream source around the anchor, so the
  fix can be written from the job log.
- **A patch is never skipped.** The build still fails when a patch cannot be
  applied; the updater then commits nothing and the last good release stays.
- **Code caches of patched bundles are removed** along with their manifest
  entries.
- **Pins use immutable downloads.** ChatGPT and Claude Desktop are read from the
  vendors' APT indexes (version, pool path and SHA-256); Claude Code from its
  versioned release manifest.
- **Network calls retry** five times, and the GitHub API call is authenticated
  with the workflow token.
- **One workflow, four callers.** `.github/workflows/update-pin.yml` updates,
  builds the package the machines install (`nix build .#<name>`), then commits.
  The hand-written build expression that broke on 10-04 is gone.
- **Updaters do not cancel each other.** The first trial of the shared
  workflow (runs 47380764199, 47380770552) showed that a concurrency group
  shared by all four cancels every waiting run but the newest. Each package now
  has its own group, and a push that loses a race is rebased and retried.
- **Claude Desktop and Claude Code have updaters**, and Claude Code is a pinned
  Nix package instead of a self-updating install.
- **Machines apply the result themselves** through the `home-auto-apply` timer.

## What can still fail

A change that removes the patched behaviour itself (for example the watcher's
log message) still fails the ChatGPT job until someone updates the pattern.
That is intended: the alternative is shipping an app without the patch. Such a
failure no longer blocks the other three applications, and GitHub's failure
email is the signal.
