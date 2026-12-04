# Changelog

Notable changes to tmux-notify-jump are documented in this file.

## [Unreleased]

## [1.8.0] - 2026-12-04

### Added

- Antigravity CLI (`agy`) lifecycle hook integration (`notify-agy.sh`) for
  `Stop` (completion once fully idle via `AGY_NOTIFY_STOP_REQUIRE_IDLE`,
  errors, and limits) and `PreToolUse` (`ask_question` prompts), plus optional
  `PostToolUse` error reporting. Tool permission prompts are not notified.
  Install, update, or remove the `"tmux-notify-jump"` entry in
  `~/.gemini/config/hooks.json` with `--configure-agy` (requires `jq`),
  preserving other named hooks and custom fields such as `enabled` or
  `PostToolUse`.
- Antigravity wrapper and `hooks.json` checks in `--doctor`.

### Fixed

- Avoid pathname glob expansion when looking up event keys in `*_BY_EVENT` and
  `*_BY_TYPE` settings by consolidating `lookup_kv_map` and `is_valid_ui` in
  `tmux-notify-jump-lib.sh`.

## [1.7.2] - 2026-11-27

### Fixed

- Jump from OpenCode 2.x shared server notifications to the tmux pane
  displaying the session in the full TUI. When a session has no unique
  live pane, the notification focuses the terminal.
- Switch an existing symlink installation to `--copy` on Ubuntu 26.04
  and copy both OpenCode plugins when switching modes.

### OpenCode upgrades

- Rerun `./install.sh --symlink --configure-opencode` (or use `--copy` for
  a copied installation) to install the TUI plugin. Reopen the TUI and
  restart an already-running shared service to load the updated plugins.
- In OpenCode 2.4.2, Mini uses the focus-only fallback on a shared service
  when no full TUI has the session open. Use `opencode mini --standalone` to
  jump to Mini's pane. To make private servers the default, run
  `opencode service set disabled true`.

## [1.7.1] - 2026-11-27

### Fixed

- Restore OpenCode notifications with the 2.x server plugin API, tested with
  OpenCode 2.4.2. The plugin also supports OpenCode 1.18.29 and later 1.x
  releases. Existing event names and filters continue to work.
- Show readable OpenCode 1.x error messages, keep the event subscription
  running when a failure event has no usable message, and allow standalone
  OpenCode commands to exit while notifications finish in the background.

### OpenCode upgrades

- Reinstall a copied plugin with `./install.sh --copy --configure-opencode`.
  A symlink already points to the updated source. If the OpenCode 2.x
  background service loaded the old plugin, restart it with
  `opencode service restart` after active sessions finish. Check that
  `opencode plugin list` shows `tmux-notify-jump` in the ID column.

## [1.7.0] - 2026-11-24

### Added

- GitHub Copilot CLI notifications at `agentStop` and for permission and input
  prompts. Install user hooks with `--configure-copilot`. Hook
  setup requires `jq`, and Copilot CLI introduced the `notification` event in
  version 1.0.18. The generated hooks were tested with Copilot CLI 1.0.114.
- Copilot wrapper and hook file checks in `--doctor`.

### Changed

- Added a Simplified Chinese README and moved detailed options and integration
  setup into dedicated guides. Existing English README anchors remain available.
- The Copilot installer reports the new wrapper path when a hook file already
  exists with different contents. The update guide covers moving a generated
  file and updating a customized one.

### Fixed

- The installer resolves relative checkout and Copilot wrapper paths without
  consulting `CDPATH`. It follows checkout symlinks before applying `..` so
  both install modes use the source of the invoked script.

## [1.6.0] - 2026-11-13

### Added

- Optional OSC 777 notifications through the target session's ordinary client
  terminals, with `--terminal-method`, global and per-agent settings. SSH users
  can request local terminal toasts while retaining the Inbox. Delivery handles
  hidden panes, redirected output, detachment, deduplication and bounded UTF-8
  fields without requiring passthrough through the current tmux server.
- Codex native `PermissionRequest` and `Stop` stdin payload support alongside
  legacy completion notifications. Opt-in `--configure-codex-hooks` installs
  only the approval hook to avoid duplicating legacy completion events.
- Codex diagnostics for possible duplicate notification channels, hook trust
  review, native OSC passthrough and focus tracking. Structured TOML inspection
  uses optional Python 3.11+; notification delivery does not require it.

### Fixed

- Codex hook installation validates nested structures across every event before
  editing and preserves valid handlers, including empty strings and the
  `prompt` and `agent` variants that Codex currently skips at runtime.
- Codex installation, diagnostics and wrapper debug logs honor `CODEX_HOME`,
  with explicit file paths taking precedence.
- Codex duplicate-reminder diagnostics honor wrapper event filters and the
  global hooks switch, including its old alias. Disabled hooks retain trust
  reminders while legacy notifications are checked independently.
- Approval notification hooks run asynchronously. Reinstalling upgrades matching
  synchronous handlers in place and prompts for renewed Codex hook trust.
- Codex hook installation checks existing TOML with Python 3.11+ and refuses
  JSON edits when nonempty inline events exist, avoiding duplicate hook sources.
  Trust state and empty event arrays permit idempotent reinstalls and async
  upgrades. Invalid TOML or an unavailable parser leaves hooks untouched.
- Explicit Codex config and hook paths report that overrides do not register
  a config folder. Hooks must be discoverable as `hooks.json` in an active
  Codex config folder. Combined installations print this guidance once.
- Both Codex installers validate config files and symlink targets before reads
  or writes, including sibling TOML checked for inline hooks. Directories,
  FIFOs, devices and other special files are rejected without blocking or
  reporting a successful configuration.

### Dependencies and validation

- Existing TOML inspection for `--configure-codex-hooks` requires Python 3.11+.
  Structured Codex diagnostics also use Python 3.11+ when available. Notification
  delivery does not require Python; wrappers continue to use `jq`.
- Added protocol, PTY, wrapper, installer and diagnostics coverage. The suite
  contains 540 tests, including nested hook schemas, Codex home/path precedence,
  special-file targets, empty commands, trust-state reinstalls, discovery paths,
  notification filters, hook feature switches, mixed hook sources and
  asynchronous hook upgrades. Linux/X11 Jump and Dismiss were verified on a
  disposable tmux server, along with WezTerm OSC-to-desktop notification requests.
  Native macOS notification UI was not manually tested for this release.
- Codex path tests accept `timeout` or `gtimeout` for blocking regressions. If
  neither is installed, only those two tests skip; discovery and dangling-link
  tests still run.

## [1.5.1] - 2026-10-13

### Fixed

- Development tmux versions such as `next-3.9` now enable supported Inbox
  menus and popups and no longer trigger the old-version warning in `--doctor`.
- Automatic acknowledgement hook initialization now checks the running tmux
  server version, falling back to the client binary only when no server
  version answers. Its version parser is shared with Inbox UI checks, so
  different client and server builds no longer produce conflicting decisions.

### Tests

- Added coverage for development tmux version strings, mixed client and
  server versions, missing minor components, and the picker commands those
  builds now enable. The suite now contains 484 tests.

## [1.5.0] - 2026-10-13

### Added

- `--tmux-key <key>` is now accepted by `--tmux-init`, so a jump key that
  collides with an existing binding can be chosen without editing the
  installed configuration block. The flag already existed for the installer;
  the entry point rejected it. Passing it also records the key in
  `@tmux-notify-jump-key`, so the binding, the option and `--doctor` agree and
  a later `--tmux-init` keeps it instead of migrating the binding back. An
  inherited `TMUX_NOTIFY_TMUX_KEY` is left unrecorded, since it may be a
  one-shot override for a single command. The marker that tells an explicit
  flag from an inherited variable is private, unexported and cleared after the
  user configuration is sourced, so neither the environment nor a configuration
  file can forge it and have an inherited key recorded.

### Fixed

- Initialization and `--doctor` now resolve the jump key in the same order:
  `TMUX_NOTIFY_TMUX_KEY`, then `TMUX_NOTIFY_KEY`, then
  `@tmux-notify-jump-key`, then `N`. The doctor previously ignored
  `TMUX_NOTIFY_KEY`, so it could report a key initialization never bound.
- A configured jump key that is not a single alphanumeric character is now
  reported instead of being silently replaced with `N`. Previously a setting
  such as `C-n` left the configuration reading one key while the fallback key
  stayed bound, with no message explaining why nothing jumped.
- `--tmux-key` is no longer accepted and silently ignored by `--tmux-uninit`
  and the Inbox callbacks; it is scoped to `--tmux-init`. Key validation now
  goes through one shared predicate instead of three copies that could drift
  apart.

### Tests

- Added coverage for Inbox jump key resolution, the `--tmux-key` flag on
  `--tmux-init`, and the private marker that keeps an inherited key from being
  recorded. The suite now contains 472 tests.

## [1.4.1] - 2026-10-13

### Fixed

- Installing or removing the tmux integration and inserting the Codex notify
  setting through symlinked configuration files now update each destination
  file and preserve the symlinks.

### Tests

- Added installer coverage for symlinked tmux, Codex, Claude, Kimi, and Grok
  configuration destinations. The suite now contains 454 tests.

## [1.4.0] - 2026-10-13

### Added

- Searchable tmux Inbox via `--inbox-pick`: optional fzf popup, bounded pane
  preview, kind/source/session/recency filters and paginated menu fallback.
  The installed `prefix+N` quick-jump binding is retained.
- Read-only `--doctor` diagnostics for dependencies, tmux capabilities,
  configuration/socket paths, Inbox permissions, hooks, status and key binding.
- Pane target resolution through process ancestry when a wrapper lacks
  `TMUX_PANE`, using one pane inventory and one optional process inventory.
- `TMUX_NOTIFY_TARGET_ANCESTRY=0` disables ancestry targeting for shared
  services; inherited `TMUX_PANE` still takes priority and must be accurate.
- Doctor checks all eight wrapper executables, agent configuration text
  references and required fzf options. Repeat `--agent-config <agent=path>`
  for custom profile/project files; references do not prove hook registration.
  Invalid specifications fail before diagnostics; unreachable tmux servers
  are reported before optional tool and agent configuration checks.

### Changed

- Ambient/current-client pane fallback now requires an explicit
  `*_NOTIFY_FALLBACK_TARGET` setting; `TMUX` alone identifies a server.
- All Agent wrappers share priority normalization through the library.
- Inbox next skips the invoking client's current pane without consuming its
  notices. The picker marks that pane, limits menu labels and falls back to
  menus when fzf lacks required options.

### Fixed

- Inbox menu labels fit the invoking client's width, including wide Unicode
  text, shortcuts and borders, so older tmux can display them in narrow terminals.
  Non-ASCII codepoints always reserve two columns to cover libc, utf8proc and
  tmux width-table differences, including emoji and decomposed Hangul.
- Inbox menus fit the invoking client's height, including navigation rows;
  pagination uses entry offsets to avoid skipping items after a terminal resize.
- Inbox popups omit the unsupported title option on tmux 3.2 and fall back to
  the menu if popup creation fails.
- Inbox menu, popup and preview callbacks retain the explicitly selected tmux
  socket even when user configuration names another server.
- Inbox selection follows moved panes using live session/window IDs and refuses
  to redirect a detached sender's jump to another terminal. Outside tmux,
  ambiguous picker ownership requires an explicit sender TTY.
- Claude, Kimi and Grok focus-only default-message rewrites preserve source
  and priority metadata.
- Inbox selection verifies the receiving client's location before clearing
  both priorities for a pane, including without focus hooks. Failed navigation
  retains notices; completely missing targets clear both stale entries.
- Configuration loading, picker callbacks and doctor use one path resolver.
- Relative configuration paths stay absolute across popup/menu working
  directories. Explicitly empty configuration disables loading, so callbacks
  cannot adopt another HOME's defaults when the caller had no config path.
- Target metadata preserves session names containing pipe characters.
- Inbox selection retains notices when target inventory queries fail or are
  incomplete, and follows a closed pane's window across session moves/links.

### Tests

- Added focused coverage for Inbox configuration callbacks, target resolution,
  diagnostics, reporter metadata, popup/menu compatibility, and Unicode menu
  sizing. The suite now contains 451 tests.

## [1.3.0] - 2026-09-23

### Added

- Step Code integration: `step-extension/tmux-notify-jump.ts` extension bridge
  and `notify-step.sh` wrapper, plus `--configure-step` /
  `--step-extension-path` installer support. Step Code is built on the Pi
  coding agent and keeps its extension API, so the bridge forwards the same
  `agent_settled` / `agent_end` / `turn_end` events and the wrapper keeps Pi's
  policy, renamed into the `STEP_NOTIFY_*` namespace. The installer resolves the
  extension directory with step's own rules (`STEP_CODING_AGENT_DIR` with
  tilde expansion, then `~/.stepcode/agent/extensions`, with
  `STEPCODE_CONFIG_DIR` replacing `.stepcode`); step has no profiles, unlike
  Pi and omp.
- Step Code approval-prompt notifications: the bridge also forwards
  `ui_prompt_start` together with the prompt title, and `notify-step.sh` maps it
  to a "Waiting For You" notification with `--notify-kind attention`. Step's
  built-in `Approve <tool>` prompt is an extension dialog, so the extension
  runner broadcasts the event to every extension. The event stays opt-in via
  `STEP_NOTIFY_EVENTS` (`agent_settled,ui_prompt_start`) and only fires when a
  UI is available — print and JSON modes fail closed instead of prompting.

### Fixed

- `--uninstall --configure-step` now removes an extension installed with
  `--copy`. Removal previously required the installed file to resolve to the
  repository source, which a copy never does, so a copied extension survived
  uninstallation and kept loading. Ownership is now decided without assuming
  an install mode.
- Step Code extension-directory resolution no longer depends on GNU
  `readlink -f` or python3 for the direct symlink the installer creates: the
  raw link target is compared first, so a repository symlink is recognized on
  hosts that provide neither tool.
- A repeated `--configure-step` install recognizes the repository's direct
  symlink without optional path-resolution tools, avoiding unnecessary backup
  and recreation of an identical extension.
- `STEP_CODING_AGENT_DIR` and `STEPCODE_CONFIG_DIR` are trimmed before use,
  matching step. A whitespace-only value previously produced a path such as
  `/extensions` or `~//  /agent/extensions`; step ignores such values and falls
  back to its defaults.

### Tests

- New `tests/notify_step_smoke.bats`, `tests/step_bridge.bats`, and
  `tests/install_step.bats`, including `ui_prompt_start` coverage for the
  bridge payload and the wrapper's attention routing. The smoke tests isolate
  `HOME` and Step policy settings from the host, and the suite now contains
  368 tests.

## [1.2.2] - 2026-09-16

### Fixed

- The entry point no longer re-execs itself forever when
  `TMUX_NOTIFY_JUMP_SH` points back at `tmux-notify-jump` itself —
  directly, via a symlink or hardlink, or through a custom wrapper that
  calls the entrypoint again. Such overrides previously looped under the
  same PID at roughly 90 execs per second, burning a full core without
  ever reaching platform dispatch; an orphaned instance was observed
  holding ~85% CPU for over four days. Self-references now fall back to
  normal platform dispatch, custom overrides apply exactly once per
  chain, and arguments are forwarded unchanged. Fixes #1.
- New entry dispatch smoke tests cover path aliases, config-loaded
  overrides, indirect loops, argument forwarding, and failing overrides
  with bounded runtimes; the suite now contains 336 tests.

## [1.2.1] - 2026-09-14

### Fixed

- Linux WezTerm tab switching survives restarting WezTerm. The GUI IPC socket
  path embeds the GUI pid, so a tmux server started inside a previous GUI
  instance keeps exporting a dead `WEZTERM_UNIX_SOCKET` and `wezterm cli list`
  stayed unreachable. Jumping now probes candidate sockets in order —
  `WEZTERM_UNIX_SOCKET`, the `x11-$DISPLAY-org.wezfurlong.wezterm` symlink in
  `XDG_RUNTIME_DIR/wezterm`, then the newest `gui-sock-*` — skips socket files
  that no longer exist before invoking the CLI, and reuses the socket that
  answered for `activate-pane`.
- The wezterm goto smoke test runs against a fake socket under a private
  `XDG_RUNTIME_DIR`, keeping the automated suite independent of host GUI
  state; the suite now contains 324 tests.

## [1.2.0] - 2026-09-11

### Added

- Optional terminal BEL notifications for every supported agent integration.
  Enable `TMUX_NOTIFY_BELL=1` or pass `--bell`; disable with `--no-bell`.
  Each ordinary terminal attached to the target tmux session receives one BEL,
  including SSH clients and clients viewing a different pane. Delivery works
  with redirected hook output and detached notifications, after event filtering
  and deduplication, without additional runtime or desktop dependencies.
- Per-agent bell overrides: `CODEX_NOTIFY_BELL`, `CLAUDE_NOTIFY_BELL`,
  `KIMI_NOTIFY_BELL`, `GROK_NOTIFY_BELL`, `OPENCODE_NOTIFY_BELL`,
  `PI_NOTIFY_BELL`, and `OMP_NOTIFY_BELL`. Set `OMP_NOTIFY_BELL=0` when keeping
  omp's built-in sound to avoid duplicate bells.
- Coverage for terminal byte delivery, detached execution, configuration
  precedence, agent overrides, and ordinary versus control-mode clients.
  The automated suite now contains 322 tests.

### Compatibility

- Bells are disabled by default and operate independently of Inbox and desktop
  routing, including `TMUX_NOTIFY_REMOTE_MODE=suppress`. They require a valid
  tmux target and an attached terminal; focus-only notifications do not ring.
- Direct client TTY delivery bypasses the server's `bell-action` and
  `visual-bell` settings without triggering another `alert-bell` hook. The
  terminal emulator controls the audible or visual effect. The `alert-bell`
  wrapper defaults to no additional bell unless explicitly given `--bell`.

[1.2.1]: https://github.com/hmgle/tmux-notify-jump/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/hmgle/tmux-notify-jump/compare/v1.1.0...v1.2.0

## [1.1.0] - 2026-08-24

### Added

- omp (oh-my-pi) integration: `omp-extension/tmux-notify-jump.ts` extension
  bridge and `notify-omp.sh` wrapper, plus `--configure-omp` /
  `--omp-extension-path` installer support with omp profile-aware extension
  directory resolution (`OMP_PROFILE`/`PI_PROFILE`, `PI_CODING_AGENT_DIR`,
  `PI_CONFIG_DIR`). Profile names are validated with omp's exact rules
  (edge-trimmed, charset, length, Windows-reserved aliases) and
  `PI_CODING_AGENT_DIR` must be absolute, matching omp runtime resolution.
  Bridge and wrapper coverage includes installer path tests and a Bun-based
  extension registration test.

### Fixed

- All agent wrappers now fail open when `HOME` is unset and debug logging is
  enabled: diagnostics are skipped instead of aborting with an unbound
  variable error.

[1.1.0]: https://github.com/hmgle/tmux-notify-jump/compare/v1.0.0...v1.1.0

## [1.0.0] - 2026-08-16

This is the first stable release of tmux-notify-jump.

### Highlights

- Send tmux-aware desktop notifications on Linux/X11 and macOS, then jump to
  the originating pane from the notification action.
- Keep focus-only notifications useful outside tmux and degrade gracefully
  when optional desktop or terminal-integration dependencies are unavailable.
- Route SSH and headless notifications through a persistent tmux Inbox with
  attention and completion counts, priority ordering, deduplication, TTL and
  size limits, and a configurable prefix key.
- Clear Inbox entries when their pane is visited, including normal window and
  pane selection, while preserving user-owned tmux hooks and key bindings.
- Support isolated tmux servers through explicit socket selection and pin each
  server to its resolved Inbox storage root.

### Integrations

- Provide hook adapters for Codex, Claude Code, Kimi Code, Grok Build,
  OpenCode, and Pi.
- Install integrations and tmux configuration through explicit, idempotent
  installer flags, with matching cleanup for tool-owned tmux state.

### Reliability

- Validate and lock Inbox state, keep cache data private to the current user,
  and avoid persisting notification bodies.
- Distinguish ordinary terminal clients from control-mode clients before
  switching panes, including compatibility fallbacks for older tmux releases.
- Cover shared behavior, wrappers, installer flows, and live tmux hook
  semantics with 272 automated tests.

[1.0.0]: https://github.com/hmgle/tmux-notify-jump/releases/tag/v1.0.0
