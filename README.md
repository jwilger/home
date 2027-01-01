# Shared Home Manager configuration

Public, reusable Home Manager configuration for John Wilger's Linux workstations.

The flake exports `homeModules.jwilger`, `homeModules.default`, and standalone
configuration for `jwilger@jwilger-t14`. Consumers must
set `jwilger.hostProfile` and should pin this flake to an immutable commit.

```nix
home-manager.users.jwilger = {
  imports = [ inputs.jwilger-home.homeModules.jwilger ];
  jwilger.hostProfile = "jwilger-t14";
};
```

Run `just check`, or build the standalone profile with `just build`.

Noctalia starts from a repository-owned immutable baseline that activation
copies into writable user configuration. After intentional UI changes, run
`just capture-noctalia`; it copies only the reviewed allowlist back to the
repository and leaves the Git diff uncommitted for inspection. Generated state
and plugin data are never captured.

## OBS podcast recording (T14)

Open **OBS Podcast Studio** or run `obs-podcast` for editable 1080p30 solo,
screen, interview and panel presets using the OBSBOT camera and Blue USB mic.
Run `obs-podcast-setup links` for private VDO.Ninja guest/cohost invitations;
guests need only a browser. Recording includes a full audio mix plus isolated
host, guest and selected computer-audio tracks. Select your screen once through
the Wayland portal and route clip applications to **Podcast-Program** in
`pavucontrol`; leave the director browser on your real headphones.

See [the podcast runbook](docs/obs-podcast.md) for first-use setup, guest-local
recording for best quality, avoiding doubled audio, Zoom/Meet fallback, and a
preflight checklist. No recording, streaming or guest invitation starts at login.

## OBSBOT camera controls

Both workstation profiles install [Tiny4Linux](https://github.com/OpenFoxes/Tiny4Linux)
2.2.1 with dashboard and widget launchers, its `t4l` command, and
[Camset](https://github.com/azeam/camset), the upstream recommendation for standard
camera controls. `v4l2-ctl` is also available for inspecting and adjusting controls.

Open Tiny4Linux from the application launcher, or use:

```sh
t4l wake
t4l tracking normal
t4l info
```

Keep a camera preview open and a person in view when checking AI tracking.
`t4l tracking close-up` requests close-up framing; `t4l tracking static` disables
tracking. Check the reported AI mode: a successful command alone, or a status of
`Static`, does not confirm that the camera has acquired a subject.

Normal tracking is restored automatically when a video application opens the
camera after an idle period. The helper preserves an already active framing mode
and lets you disable tracking during the current session. It does not open a
video stream or wake a sleeping camera. To stop automatic restoration, run
`systemctl --user stop obsbot-tracking-resume.service`.

For manual zoom, open **Camset**, select the OBSBOT capture device, and adjust
**Zoom, Absolute**. The connected Tiny 2 Lite exposes a 0–100 zoom range. To inspect
devices from the terminal, run `v4l2-ctl --list-devices`, then use the capture node
shown for the camera (replace `/dev/videoN` below):

```sh
v4l2-ctl --device /dev/videoN --get-ctrl zoom_absolute
v4l2-ctl --device /dev/videoN --set-ctrl zoom_absolute=25
```

Camera controls apply to other video applications too. Some gesture settings and
the creation of preset positions may require one-time setup in OBSBOT Center on
Windows or macOS, as described in the Tiny4Linux README.

## Hyprland workspaces and layouts

- **Super+1–9** selects the numbered workspace across both displays.
- **Super+Shift+1–9** moves the focused window to that workspace and follows
  it. Use this to transfer a window to a workspace on the other display.
- **Super+Ctrl+H/L or Left/Right:** focus the left/right monitor in every layout
- **Super+H/J/K/L or arrows** move focus within the focused window’s monitor,
  even with the pointer on another display. In Monocle, left/up selects the
  previous window and right/down selects the next.
- **Super+T** cycles the focused workspace through Scrolling → Dwindle →
  Master → Monocle → Scrolling, just like clicking the Noctalia layout switcher.
- **Super+Shift+H/J/K/L or arrows:** move windows within the current
  monitor. Scrolling swaps adjacent columns horizontally.
- **Super+C, Super+R, Super+Minus/Equal:** scrolling-only fit and column sizing;
  safely do nothing in other layouts or without a tiled window

Home Manager installs the pinned upstream **Hyprland Layout Switcher** plugin
(`maddingo/hypr-layout-switcher`, version 0.1.1) and enables it in both Noctalia
baselines. The top-left bar is workspaces → spacer → layout switcher → spacer →
active window title. The T14 uses the system Hyprland compositor.

The upstream widget follows the globally focused workspace, even when clicked
on the other monitor's bar. Layout changes apply to that physical workspace,
so each monitor can intentionally use a different layout. They are runtime choices:
reloading Hyprland restores this repository's scrolling defaults. Noctalia's
locally installed plugin takes precedence over a store-downloaded copy. If a
hand-copied plugin already occupies `~/.local/share/noctalia/plugins/hypr-layout-switcher`,
back up that directory before activating Home Manager; no existing plugin files
are forcibly deleted by this configuration.

Run the focused, hardware-free regression check with
`nix build .#checks.x86_64-linux.hyprland-desktop-controls`. It executes the real
controller against a stateful compositor double, loads the actual generated Lua
for the T14 profile, validates the pinned plugin plus Noctalia bar/settings, and
runs the actual pinned Hyprland's `--verify-config` parser without starting a session.
Run `just check` for the complete configuration. After a normal activation and a
fresh login, also verify both monitors, bar clicks, window transfers, docking,
and each layout in the live session; simulated tests cannot prove compositor
animation, actual monitor timing, or rendered bar geometry.

## T3 Code

Home Manager installs both the **T3 Code** application (`t3code-desktop`) and
its `t3` CLI from the pinned nixpkgs. Run `t3 --help` for CLI commands, or
`t3 app .` to open the current directory in T3 Code. Update through Nix rather
than the in-app updater or `t3 update`.

The `t3code.service` systemd user unit starts automatically. With lingering
already enabled on the T14, it starts at boot without a login. The backend
listens on `127.0.0.1:3773`; Tailscale Serve provides private HTTPS on port
8443 without changing the existing port 443 route or enabling Funnel.

To pair a phone, join the same tailnet on the phone and run
`t3 pair --tailscale --tailscale-serve-port 8443` on the T14. In the mobile
app, open **Settings → Environments → Add environment**. Scan the QR code,
or paste the T14's full Tailscale HTTPS address (including `:8443`) into
**Address** and the value from `Token:` into **Code**. Keep the one-time
pairing code private. The pinned nixpkgs build does not support T3 Connect.
The desktop app and the background service cannot both start a server using
`~/.t3`. Keep the desktop's **Local environment** off in **Settings →
Environments** and pair it with the background server instead. If **This T3
home is unavailable** prevents the app from opening, quit the app and set
`"localEnvironmentEnabled": false` in `~/.t3/userdata/desktop-settings.json`,
keeping the other settings. Reopen the app, run `t3 pair` on the same machine,
and open the printed desktop pairing link for `127.0.0.1:3773`. Confirm the
connection in the app to see the service's existing projects and threads.
Manage the service with `systemctl --user`, not `t3 service install`.

## Codex CLI and global agent tools

Home Manager installs the pinned official Codex CLI bundle on both profiles,
including its companion runtimes. The CLI and ChatGPT Desktop share the default
`~/.codex` configuration and login. The desktop launcher inherits `CODEX_HOME`
when explicitly supplied by a project environment. The former `~/.codex-chatgpt`
directory is left intact as an archive; its settings and credentials are not
merged over the default directory.

Claude Code uses its default `~/.claude` directory; neither Claude launcher sets
`CLAUDE_CONFIG_DIR`. Put project settings in `.claude/settings.json` (or
`.claude/settings.local.json` for private settings), and Codex project settings
in `.codex/config.toml`. Desktop app UI data remains in the apps' native
`~/.config/Claude` and `~/.config/ChatGPT` directories.

Shared additions are RTK, billion-context, and Hindsight. Apps, plugins, MCP
servers, skills, and native memory use their upstream defaults or user settings.
On the first activation of this configuration, a backed-up migration removes
the disabling overrides written by the former lean CLI baseline. Later global
choices are preserved. Put project-specific restrictions in project config.

Home Manager manages concise helper guidance in `~/.codex/AGENTS.md`.
Activation runs `reconcile-codex` to reapply writable defaults and compose hooks.
It preserves trusted projects, login/session state, and project configuration.
Changed files and the previous `~/.local/bin/codex` entry receive timestamped
`.home-manager-backup.*` backups. Invalid input is rejected before config writes.
Existing Serena data and shared skill directories are retained. Serena and
Context7 are no longer installed or started globally by this module. The obsolete
Herdr session hook is removed; standard Hindsight hooks remain.

RTK filters supported shell output through a native Codex hook. Use
`rtk proxy <command>` for raw output with tracking, or `RTK_DISABLED=1 <command>`
to bypass rewriting. `rtk gain` estimates shell-output savings, not total cost.
Billion-context continues to use the persistent proxy described below.

### Project configuration

Existing project configs remain unchanged; activation does not migrate global
integrations into repositories. Add optional tools explicitly to a trusted
project's `.codex/config.toml`. For example, replace the command below with an
executable supplied by the project's environment:

```toml
[mcp_servers.project_tool]
command = "/absolute/path/to/project-mcp"
enabled = true

[features]
plugins = true

[plugins."development-system@ai-plugins"]
enabled = true
```

Use the same project configuration to disable unwanted features, plugins, or
MCP servers with `enabled = false` where supported. Ensure tool runtimes are
available in the project shell. Add project-local skills in `.agents/skills`.
Untrusted project config is ignored.

Hindsight's Codex-only policy automatically searches up to three knowledge pages
and refreshes guidance every ten turns. Ten is this configuration's context
policy, not an upstream recommendation. Session capture, repository banks,
standard hooks, hourly page maintenance, and deliberate deeper reflection remain
available. Claude and shared server settings retain their existing behavior.

The `Update Codex CLI` Action runs nightly at 09:23 UTC or by manual dispatch.
It validates the latest stable official release, its bundle metadata and upstream
checksum, then updates the version/hash together and builds the package before
committing to the default branch. Unchanged releases produce no commit. See
[Agent application updates](#agent-application-updates) for the shared workflow.
The former first-login installer and weekly updater are retired.

Code mode uses Codex's upstream defaults. Activation removes the former
`code_mode` and `code_mode_only` overrides from the writable configuration
instead of forcing either value. Global instructions suggest code-mode
orchestration only when that capability is available.

Restart CLI sessions after activation to load the managed defaults and hooks.

### Billion Context with the shared Codex daemon

Home Manager runs a pinned Billion Context proxy as `bili.service` on
`127.0.0.1:8787`. Its Codex MCP companion exposes reversible conversation
compression, decompression, and context search. Continue using plain `codex`
and `codex agents` from any shell; no `bili codex` launcher is needed.

The managed `~/.codex/.env` routes Codex traffic through the persistent proxy
and trusts its combined public-root/local-CA bundle. ChatGPT Desktop shares
this Codex environment; other applications keep their own proxy settings.
The proxy's private CA and session history remain in the user's
data directory, outside the Nix store. The service uses a store configuration
and disables self-updates; change the package pin to update it.

After the first activation, check `systemctl --user status bili.service`, then
run `codex app-server daemon restart` to load the new environment. Restarting
interrupts attached sessions. A running daemon retains its previous environment
until restarted. Do not use `bili codex`: its launcher forces embedded mode.
The proxy must remain running while Codex uses it. Inspect its journal with
`journalctl --user -u bili.service`; its local UI is
`http://127.0.0.1:8787/__bili/`. Tool availability alone does not prove traffic
is compressed; verify the proxy's session activity and compression state.

## Agent application updates

Four scheduled GitHub Actions keep the agent applications current. Each runs
nightly (09:23-09:38 UTC) or from **Run workflow**, and all share one reusable
workflow, `.github/workflows/update-pin.yml`:

| Workflow | Source of truth | Local command |
| --- | --- | --- |
| Update Codex CLI | GitHub release and its checksum file | `python3 scripts/update-codex` |
| Update ChatGPT desktop | OpenAI's APT index | `python3 scripts/update-apt-pin chatgpt` |
| Update Claude Code | `latest` channel and release manifest | `python3 scripts/update-claude-code` |
| Update Claude Desktop | Anthropic's APT index | `python3 scripts/update-apt-pin claude-desktop` |

An updater rewrites the version and hash together, builds the exact package the
machines install (`nix build .#codex`, `.#chatgpt`, `.#claude-code`,
`.#claude-desktop`), and commits only after that build succeeds. A release that
no longer builds fails the run and commits nothing, so the default branch keeps
the last release that built. Every pin names an immutable versioned download,
so older commits stay buildable. Updaters never downgrade.

ChatGPT's bundled JavaScript is patched by `scripts/patch-chatgpt-app`. When
upstream changes the code a patch targets, the build fails and prints the
upstream source around the anchor; adjust the pattern there and add the new
shape to `tests/test_chatgpt_app_patch.py`. The history of these failures is in
[the root-cause analysis](docs/agent-update-failures.md).

Claude Code is a Nix package like the others. Its built-in updater is disabled,
and activation removes the launcher left in `~/.local/bin` by the retired
claude.ai installer.

## Rex Rune updates

Home Manager installs the Linux desktop app from the upstream
[`shuv1337/rex-rune` flake](https://github.com/shuv1337/rex-rune). The **Update Rex
Rune** workflow checks GitHub's latest stable release nightly at 09:43 UTC, or
on manual dispatch. It ignores drafts and prereleases and never follows
`master`. To check locally with an authenticated `gh` CLI, run
`python3 scripts/update-rex-rune`; a new release updates the tag in `flake.nix`
and refreshes its resolved inputs in `flake.lock`. CI builds `.#rex-rune` and
checks the executable and desktop entry before committing both files.

## Automatic application on each machine

The `home-auto-apply` user timer runs daily at 12:00 UTC (04:00 PST or 05:00 PDT),
after the scheduled CI updates, and three minutes after the user manager
starts. Systemd can delay either trigger by up to 30 minutes and catches up
after a missed daily run. The service fetches the default branch over HTTPS,
builds this machine's configuration at that commit, activates it, and then
fast-forwards `~/src/home`. It does nothing, and logs why, when the checkout is
missing, on another branch, has uncommitted or untracked files, or has commits
that are not on the default branch. A failed build leaves the machine and the
checkout unchanged and fails the unit.

```sh
systemctl --user list-timers home-auto-apply
journalctl --user -u home-auto-apply
systemctl --user start home-auto-apply   # check now
```

## Hyprland computer-control feasibility

See [the transport, security and verification plan](docs/hyprland-computer-control.md)
for voice-driven desktop control. The optional
`jwilger.computerControlProbe.enable` readiness probe is disabled by default.
It checks local prerequisites only; it does not grant assistant access or
provide screenshot/input control.

## Voice dictation

Voxtype replaces the old `voice-dictation` script. After activation, run
`voxtype setup --download` once to fetch the local `base.en` Whisper model.
Hyprland starts its user service on login. Press **Scroll Lock** to begin recording
and again to transcribe into the focused window; Noctalia shows start/stop
notifications and its microphone privacy indicator. Voxtype's built-in evdev
hotkey is disabled, so no `input` group membership is needed. Check
`systemctl --user status voxtype` if dictation does not start. New Lua
keybindings take effect after logging out and back in; `hyprctl reload`
does not re-register them. To start the daemon without logging out after a
Home Manager switch, run `systemctl --user start voxtype.service`.

## Hindsight memory

Home Manager configures a local Hindsight daemon and installs its Codex hooks,
MCP server, and agent skill.

- LLM operations: `qwen4-unbound` on the MacBook Pro M4's Splash server at
  `https://jwilger-mbp-m4.pintail-armadillo.ts.net/v1` over Tailscale.
- Embeddings: `qwen3-embedding:0.6b`, 1,024 dimensions, on a dedicated local CPU
  runner (`hindsight-embeddings.service`, `http://127.0.0.1:11435/v1`). The
  provider name `openai` describes the API protocol; requests do not go to OpenAI.
- Retrieval: hybrid knowledge-page search and RRF without a paid reranker.

There is no hosted fallback and no OpenAI credential is needed. Knowledge-page
search no longer depends on the Mac; LLM operations still do. The legacy
`~/.hindsight/openai.env` filename loads the SOPS bearer at daemon startup. See [the runbook](docs/hindsight-local-models.md) for rollout and the
migration procedure before switching an existing database to a different model.
Hindsight uses a Home Manager-managed PostgreSQL 18 instance with pgvector in
`~/.local/share/hindsight/postgres`, accessible only through a private Unix
socket. It does not use Hindsight's bundled PostgreSQL or the system NixOS
configuration.

The coding-agent runtime is pinned in `modules/home/hindsight.nix` and runs
from the immutable Nix store. Home Manager owns its updates; session auto-update
is disabled. Both harness installers and history imports share an installation
lock. Installer timers run at startup and weekly; the installers are not attached
to `default.target`, so NixOS user-manager reloads do not reinstall them.

The `hindsight-daemon-start` timer retries startup every five minutes. Once its
`/health` endpoint is ready, `hindsight-codex-history-import` imports existing
Codex transcripts by their recorded working directory and then records a
completion marker in `~/.local/state/hindsight/codex-history-imported-v2`. Its
timer retries hourly until the import succeeds. Start a new Codex session after
activation to load the new hooks and MCP server.
