#!/usr/bin/env bash
set -euo pipefail

MODE="symlink" # symlink|copy
PREFIX="${PREFIX:-$HOME/.local}"
BINDIR="${BINDIR:-}"
UNINSTALL=0
CONFIGURE_CODEX=0
CONFIGURE_CODEX_HOOKS=0
CONFIGURE_CLAUDE=0
CONFIGURE_KIMI=0
CONFIGURE_GROK=0
CONFIGURE_COPILOT=0
CONFIGURE_AGY=0
CONFIGURE_OPENCODE=0
CONFIGURE_PI=0
CONFIGURE_STEP=0
CONFIGURE_OMP=0
CONFIGURE_TMUX=0
CODEX_CONFIG_PATH="${CODEX_CONFIG_PATH:-}"
CODEX_HOOKS_PATH="${CODEX_HOOKS_PATH:-}"
CLAUDE_CONFIG_PATH="${CLAUDE_CONFIG_PATH:-}"
KIMI_CONFIG_PATH="${KIMI_CONFIG_PATH:-}"
GROK_HOOKS_PATH="${GROK_HOOKS_PATH:-}"
COPILOT_HOOKS_PATH="${COPILOT_HOOKS_PATH:-}"
AGY_HOOKS_PATH="${AGY_HOOKS_PATH:-}"
OPENCODE_PLUGIN_PATH="${OPENCODE_PLUGIN_PATH:-}"
PI_EXTENSION_PATH="${PI_EXTENSION_PATH:-}"
STEP_EXTENSION_PATH="${STEP_EXTENSION_PATH:-}"
OMP_EXTENSION_PATH="${OMP_EXTENSION_PATH:-}"
TMUX_CONFIG_PATH="${TMUX_CONFIG_PATH:-$HOME/.tmux.conf}"
TMUX_KEY="${TMUX_KEY:-N}"
TMUX_SOCKET_PATH="${TMUX_SOCKET_PATH:-}"

usage() {
    cat <<EOF
Usage: $0 [options]

Options:
  --prefix <dir>    Install prefix (default: \$HOME/.local)
  --bindir <dir>    Install directory for scripts (default: <prefix>/bin)
  --symlink         Install via symlinks (default)
  --copy            Install via copies
  --configure-codex Configure Codex notify hook (opt-in)
  --configure-codex-hooks Configure Codex PermissionRequest hook (opt-in)
  --configure-claude Configure Claude hooks (opt-in)
  --configure-kimi  Configure Kimi Code CLI hooks (opt-in)
  --configure-grok  Configure Grok Build hooks (opt-in)
  --configure-copilot Configure GitHub Copilot CLI hooks (opt-in)
  --configure-agy   Configure Antigravity CLI (agy) hooks (opt-in)
  --configure-opencode Configure OpenCode plugin (opt-in)
  --configure-pi    Configure Pi coding agent extension (opt-in)
  --configure-step  Configure Step Code (step) extension (opt-in)
  --configure-omp   Configure omp coding agent extension (opt-in)
  --configure-tmux  Configure tmux status, hooks, and prefix key (opt-in)
  --codex-config <path>  Codex config.toml path (default: \$CODEX_HOME/config.toml,
                        or ~/.codex/config.toml when CODEX_HOME is unset/empty)
  --codex-hooks-path <path> Hook output path (default: hooks.json beside Codex config)
                           Does not register a Codex config folder; use hooks.json
                           in an active folder or link it there, then check /hooks
  --claude-config <path> Claude settings.json path (default: ~/.claude/settings.json)
  --kimi-config <path>   Kimi config.toml path (default: ~/.kimi-code/config.toml)
  --grok-hooks-path <path> Grok hooks dir (default: \$GROK_HOME/hooks or ~/.grok/hooks)
  --copilot-hooks-path <path> Copilot hooks dir (default: \$COPILOT_HOME/hooks or ~/.copilot/hooks)
  --agy-hooks-path <path> Antigravity hooks.json path (default: ~/.gemini/config/hooks.json)
  --opencode-plugin-path <path> OpenCode plugins dir (default: ~/.config/opencode/plugins)
  --pi-extension-path <path> Pi extensions dir (default: ~/.pi/agent/extensions)
  --step-extension-path <path> Step Code extensions dir (default: derived from
                    STEP_CODING_AGENT_DIR, STEPCODE_CONFIG_DIR; usually
                    ~/.stepcode/agent/extensions)
  --omp-extension-path <path> omp extensions dir (default: derived from
                    OMP_PROFILE/PI_PROFILE, PI_CODING_AGENT_DIR (absolute
                    path required), PI_CONFIG_DIR; usually ~/.omp/agent/extensions)
  --tmux-config <path> tmux config path (default: ~/.tmux.conf)
  --tmux-key <key>  Prefix key for Inbox next (default: N)
  --tmux-socket <path> tmux server socket cleaned by --uninstall (default: the
                    server \$TMUX points at, otherwise the default socket)
  --uninstall       Remove installed files
  -h, --help        Show help

Examples:
  $0 --prefix "\$HOME/.local" --symlink
  $0 --bindir "\$HOME/bin" --copy
  $0 --prefix "\$HOME/.local" --symlink --configure-codex
  $0 --prefix "\$HOME/.local" --symlink --configure-claude
  $0 --prefix "\$HOME/.local" --symlink --configure-kimi
  $0 --prefix "\$HOME/.local" --symlink --configure-grok
  $0 --prefix "\$HOME/.local" --symlink --configure-copilot
  $0 --prefix "\$HOME/.local" --symlink --configure-agy
  $0 --prefix "\$HOME/.local" --symlink --configure-opencode
  $0 --prefix "\$HOME/.local" --symlink --configure-pi
  $0 --prefix "\$HOME/.local" --symlink --configure-step
  $0 --prefix "\$HOME/.local" --symlink --configure-omp
EOF
}

die() {
    echo "Error: $*" >&2
    exit 1
}

timestamp() {
    date +"%Y%m%d%H%M%S" 2>/dev/null || date
}

backup_file() {
    local path="$1"
    [ -f "$path" ] || return 0
    local ts
    ts="$(timestamp)"
    cp -p "$path" "$path.bak.$ts"
}

resolve_config_path() {
    local path="$1" original="$1" link="" depth=0
    while [ -L "$path" ]; do
        link="$(readlink "$path" 2>/dev/null)" \
            || die "Unable to read tmux config symlink: $path"
        if [[ "$link" == /* ]]; then
            path="$link"
        else
            path="$(dirname "$path")/$link"
        fi
        depth=$((depth + 1))
        if [ "$depth" -gt 40 ]; then
            die "configuration symlink chain is too long or cyclic: $original"
        fi
    done
    printf '%s' "$path"
}

file_mode() {
    local path="$1" mode=""
    mode="$(stat -c '%a' "$path" 2>/dev/null || true)"
    if [ -z "$mode" ]; then
        mode="$(stat -f '%Lp' "$path" 2>/dev/null || true)"
    fi
    printf '%s' "$mode"
}

write_tmux_config_block() {
    local notify_cmd="$1" key="$2" shell_cmd=""
    printf -v shell_cmd '%q --tmux-init' "$notify_cmd"
    shell_cmd="${shell_cmd//\\/\\\\}"
    shell_cmd="${shell_cmd//\"/\\\"}"
    shell_cmd="${shell_cmd//\$/\\$}"
    shell_cmd="${shell_cmd//\`/\\\`}"
    printf '%s\n' '# BEGIN tmux-notify-jump'
    printf 'set -g @tmux-notify-jump-key %s\n' "$key"
    printf 'run-shell -b "%s"\n' "$shell_cmd"
    printf '%s\n' '# END tmux-notify-jump'
}

configure_tmux() {
    local notify_cmd="$1"
    local cfg="$TMUX_CONFIG_PATH"
    if [ -L "$cfg" ] && [ ! -e "$cfg" ]; then
        die "tmux config symlink is dangling: $cfg"
    fi
    cfg="$(resolve_config_path "$cfg")"
    ensure_parent_dir "$cfg"
    if [ -f "$cfg" ]; then
        backup_file "$cfg"
    fi
    local tmp="" mode="" found=0 skip=0 line=""
    tmp="$(mktemp "${cfg}.tmp.XXXXXX")"
    if [ -f "$cfg" ]; then
        mode="$(file_mode "$cfg")"
        while IFS= read -r line || [ -n "$line" ]; do
            if [ "$line" = "# BEGIN tmux-notify-jump" ]; then
                if [ "$found" -eq 0 ]; then
                    write_tmux_config_block "$notify_cmd" "$TMUX_KEY" >>"$tmp"
                    found=1
                fi
                skip=1
                continue
            fi
            if [ "$line" = "# END tmux-notify-jump" ] && [ "$skip" -eq 1 ]; then
                skip=0
                continue
            fi
            [ "$skip" -eq 1 ] || printf '%s\n' "$line" >>"$tmp"
        done <"$cfg"
    fi
    if [ "$found" -eq 0 ]; then
        write_tmux_config_block "$notify_cmd" "$TMUX_KEY" >>"$tmp"
    fi
    [ -z "$mode" ] || chmod "$mode" "$tmp"
    mv -f "$tmp" "$cfg"
    echo "Configured tmux: $cfg (prefix+$TMUX_KEY)"
}

unconfigure_tmux() {
    local cfg="$TMUX_CONFIG_PATH"
    if [ -L "$cfg" ] && [ ! -e "$cfg" ]; then
        return 0
    fi
    cfg="$(resolve_config_path "$cfg")"
    [ -f "$cfg" ] || return 0
    backup_file "$cfg"
    local tmp="" mode="" skip=0 line=""
    tmp="$(mktemp "${cfg}.tmp.XXXXXX")"
    mode="$(file_mode "$cfg")"
    while IFS= read -r line || [ -n "$line" ]; do
        if [ "$line" = "# BEGIN tmux-notify-jump" ]; then
            skip=1
            continue
        fi
        if [ "$line" = "# END tmux-notify-jump" ] && [ "$skip" -eq 1 ]; then
            skip=0
            continue
        fi
        [ "$skip" -eq 1 ] || printf '%s\n' "$line" >>"$tmp"
    done <"$cfg"
    [ -z "$mode" ] || chmod "$mode" "$tmp"
    mv -f "$tmp" "$cfg"
    echo "Removed tmux configuration: $cfg"
}

ensure_parent_dir() {
    local path="$1"
    mkdir -p "$(dirname "$path")"
}

# Trim leading and trailing whitespace only, the way step normalizes its
# STEP_CODING_AGENT_DIR / STEPCODE_CONFIG_DIR values before using them.
trim_ws() {
    local value="${1:-}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

resolve_codex_file() {
    local path="$1" label="$2"
    if [ -L "$path" ] && [ ! -e "$path" ]; then
        die "$label symlink is dangling: $path"
    fi
    path="$(resolve_config_path "$path")" || return 1
    if [ -e "$path" ] && [ ! -f "$path" ]; then
        die "$label path exists but is not a regular file; not modifying: $path"
    fi
    printf '%s' "$path"
}

codex_discovery_notice() {
    if [ -n "$CODEX_CONFIG_PATH" ] || { [ "$CONFIGURE_CODEX_HOOKS" -eq 1 ] && [ -n "$CODEX_HOOKS_PATH" ]; }; then
        echo 'Codex discovery unverified: path overrides do not register a config folder; confirm that Codex loads the selected config folder.'
        if [ "$CONFIGURE_CODEX_HOOKS" -eq 1 ]; then
            echo 'hooks.json must be in an active Codex config folder. Check /hooks in Codex.'
        fi
    fi
}

configure_codex() {
    local notify_cmd="$1"
    local cfg="${CODEX_CONFIG_PATH:-${CODEX_HOME:-$HOME/.codex}/config.toml}"

    cfg="$(resolve_codex_file "$cfg" 'Codex config')" || return 1
    ensure_parent_dir "$cfg"

    toml_root_has_notify_key() {
        local path="$1"
        awk '
            BEGIN { in_root = 1 }
            {
                line = $0
                sub(/^[ \t]+/, "", line)
                if (line ~ /^#/) next
                sub(/[ \t]*#.*/, "", line)
                if (line ~ /^\[\[?[^]]+\]\]?/) { in_root = 0 }
                if (in_root && line ~ /^notify[ \t]*=/) { found = 1; exit }
            }
            END { exit(found ? 0 : 1) }
        ' "$path" >/dev/null 2>&1
    }

    toml_root_has_string() {
        local path="$1"
        local needle="$2"
        awk -v needle="$needle" '
            BEGIN { in_root = 1 }
            {
                line = $0
                sub(/^[ \t]+/, "", line)
                if (line ~ /^#/) next
                sub(/[ \t]*#.*/, "", line)
                if (line ~ /^\[\[?[^]]+\]\]?/) { in_root = 0 }
                if (in_root && index(line, needle) > 0) { found = 1; exit }
            }
            END { exit(found ? 0 : 1) }
        ' "$path" >/dev/null 2>&1
    }

    toml_any_has_notify_key() {
        local path="$1"
        awk '
            {
                line = $0
                sub(/^[ \t]+/, "", line)
                if (line ~ /^#/) next
                sub(/[ \t]*#.*/, "", line)
                if (line ~ /^notify[ \t]*=/) { found = 1; exit }
            }
            END { exit(found ? 0 : 1) }
        ' "$path" >/dev/null 2>&1
    }

    insert_root_notify_block() {
        local path="$1"
        local cmd="$2"
        local tmp
        tmp="$(mktemp)"
        awk -v cmd="$cmd" '
            function print_block(at_top) {
                if (!at_top) print ""
                print "# Added by tmux-notify-jump install.sh"
                printf("notify = [\"%s\"]\n", cmd)
                print ""
            }
            BEGIN { inserted = 0 }
            {
                if (!inserted && $0 ~ /^[ \t]*\[\[?[^]]+\]\]?[ \t]*(#.*)?$/) {
                    print_block(NR == 1)
                    inserted = 1
                }
                print $0
            }
            END {
                if (!inserted) print_block(NR == 0)
            }
        ' "$path" >"$tmp"
        mv -f "$tmp" "$path"
    }

    if [ -f "$cfg" ]; then
        if toml_root_has_string "$cfg" "notify-codex.sh"; then
            echo "Codex already configured: $cfg"
            return 0
        fi
        if toml_root_has_notify_key "$cfg"; then
            echo "Codex config already has a top-level notify=; not modifying: $cfg"
            echo "Set it manually to include: $notify_cmd"
            return 0
        fi
        backup_file "$cfg"
        if toml_any_has_notify_key "$cfg"; then
            echo "Note: $cfg already contains notify= under a table; adding top-level notify= anyway."
        fi
        insert_root_notify_block "$cfg" "$notify_cmd"
        echo "Configured Codex notify hook in: $cfg"
        return 0
    fi

    backup_file "$cfg"
    {
        echo "# Codex config (generated by tmux-notify-jump install.sh)"
        printf 'notify = ["%s"]\n' "$notify_cmd"
    } >"$cfg"
    echo "Created Codex config with notify hook: $cfg"
}

check_codex_inline_hooks() {
    local config="$1" source=""
    config="$(resolve_codex_file "$config" 'Codex config')" || return 1
    [ -f "$config" ] || return 0
    # A real TOML parser avoids confusing comments, quoted keys and multiline
    # strings with inline hooks. Refuse an unchecked source rather than create
    # a second representation that Codex would merge and potentially run twice.
    if ! source="$(python3 - "$config" 2>/dev/null <<'PY'
import sys
import tomllib

with open(sys.argv[1], 'rb') as handle:
    config = tomllib.load(handle)
hooks = config.get('hooks', {})
if not isinstance(hooks, dict):
    raise ValueError('hooks must be a table')
# Mirror HookEventsToml::is_empty, which counts matcher groups, not handlers.
# hooks.state stores trust/enabled metadata and is not an inline event source.
events = (
    'PreModelRequest', 'PostModelRequest', 'PreToolUse', 'PermissionRequest',
    'PostToolUse', 'PreCompact', 'PostCompact', 'SessionStart', 'SessionEnd',
    'UserPromptSubmit', 'SubagentStart', 'SubagentStop', 'Stop', 'Interrupt',
)
groups = [hooks.get(event, []) for event in events]
if any(not isinstance(value, list) for value in groups):
    raise ValueError('hook events must be arrays')
print('inline' if any(groups) else 'none')
PY
    )"; then
        die "Cannot check Codex config for inline hooks (need valid TOML and Python 3.11+); merge PermissionRequest manually: $config"
    fi
    if [ "$source" = inline ]; then
        die "Codex config contains inline hooks; not modifying hooks.json. Merge PermissionRequest manually into one hook source: $config"
    fi
}

configure_codex_hooks() {
    local notify_cmd="$1" cfg="" config="" cmd="" tmp="" input=/dev/null
    config="${CODEX_CONFIG_PATH:-${CODEX_HOME:-$HOME/.codex}/config.toml}"
    cfg="${CODEX_HOOKS_PATH:-$(dirname "$config")/hooks.json}"
    command -v jq >/dev/null 2>&1 || die 'jq is required to configure Codex hooks'
    check_codex_inline_hooks "$config"
    if [ "$(dirname "$cfg")" != "$(dirname "$config")" ]; then
        check_codex_inline_hooks "$(dirname "$cfg")/config.toml"
    fi
    # Check the discovery-facing name before following symlinks: a hooks.json
    # link in an active config folder can legitimately point to another name.
    if [ "${cfg##*/}" != hooks.json ]; then
        echo "Warning: file is not named hooks.json; Codex will not discover it directly: $cfg" >&2
        echo 'Place or symlink this file as hooks.json in an active Codex config folder, then check /hooks.' >&2
    fi
    cfg="$(resolve_codex_file "$cfg" 'Codex hooks')" || return 1
    if [ -f "$cfg" ]; then
        input="$cfg"
        # Validate the whole source before editing: a malformed unrelated
        # event also prevents Codex from loading our appended handler. Keep
        # this conservative against the v0.168.0 protocol/config hook types;
        # unfamiliar fields or handler variants require manual configuration.
        if ! jq -es '
            def only_keys($allowed): (keys - $allowed | length) == 0;
            def optional($key; rule):
                if has($key) then .[$key] | rule else true end;
            def nullable(rule): . == null or rule;
            # String fields may be empty; execution checks belong to Codex.
            def text: type == "string";
            def uint: type == "number" and . >= 0 and . <= 9007199254740991 and floor == .;
            def toml_value:
                if type == "object" then all(.[]; toml_value)
                elif type == "array" then all(.[]; toml_value)
                elif type == "number" then . >= -9007199254740991 and . <= 9007199254740991
                else . != null end;
            def handler:
                type == "object" and
                optional("timeout"; nullable(uint)) and
                optional("statusMessage"; nullable(type == "string")) and
                (if .type == "command" then
                    only_keys(["type", "command", "commandWindows", "command_windows",
                        "timeout", "async", "statusMessage", "additionalContextLimit"]) and
                    (.command | text) and
                    (has("commandWindows") and has("command_windows") | not) and
                    optional("commandWindows"; nullable(text)) and
                    optional("command_windows"; nullable(text)) and
                    optional("async"; type == "boolean") and
                    optional("additionalContextLimit"; nullable(uint))
                elif .type == "mcp_tool" then
                    only_keys(["type", "server", "tool", "input", "timeout", "statusMessage"]) and
                    (.server | text) and (.tool | text) and
                    optional("input"; type == "object" and toml_value)
                elif .type == "prompt" or .type == "agent" then
                    only_keys(["type"])
                else false end);
            def group:
                type == "object" and only_keys(["matcher", "hooks"]) and
                optional("matcher"; nullable(type == "string")) and
                optional("hooks"; type == "array" and all(.[]; handler));
            length == 1 and (.[0] | type == "object" and
                only_keys(["description", "hooks"]) and
                optional("description"; nullable(type == "string")) and
                optional("hooks"; type == "object" and
                    only_keys(["PreModelRequest", "PostModelRequest", "PreToolUse",
                        "PermissionRequest", "PostToolUse", "PreCompact", "PostCompact",
                        "SessionStart", "SessionEnd", "UserPromptSubmit", "SubagentStart",
                        "SubagentStop", "Stop", "Interrupt"]) and
                    all(.[]; type == "array" and all(.[]; group))))
        ' "$cfg" >/dev/null 2>&1; then
            die "Codex hooks has invalid JSON or incompatible schema; not modifying: $cfg"
        fi
    fi
    # Codex invokes this command through a shell. Quote installation paths,
    # including spaces and apostrophes, without permitting shell expansion.
    printf -v cmd '%q' "$notify_cmd"
    if [ "$input" != /dev/null ] && jq -e --arg cmd "$cmd" '
        any(.hooks.PermissionRequest[]?.hooks[]?;
            .type == "command" and .command == $cmd) and
        all(.hooks.PermissionRequest[]?.hooks[]? |
            select(.type == "command" and .command == $cmd); .async == true)' "$cfg" >/dev/null; then
        echo "Codex approval hook already configured: $cfg"
        echo 'Review and trust it with /hooks in Codex; registration is not verified.'
        return 0
    fi
    ensure_parent_dir "$cfg"
    tmp="$(mktemp "${cfg}.tmp.XXXXXX")"
    if ! jq -s --arg cmd "$cmd" '
        def ours: .type == "command" and .command == $cmd;
        (.[0] // {}) |
        if any(.hooks.PermissionRequest[]?.hooks[]?; ours) then
            .hooks.PermissionRequest |= map(
                if any(.hooks[]?; ours) then
                    .hooks |= map(if ours then .async = true else . end)
                else . end)
        else .hooks.PermissionRequest = ((.hooks.PermissionRequest // []) +
            [{hooks: [{type: "command", command: $cmd, async: true, timeout: 10}]}]) end' "$input" >"$tmp"; then
        rm -f "$tmp"
        die "Could not prepare Codex hooks: $cfg"
    fi
    backup_file "$cfg"
    mv -f "$tmp" "$cfg"
    echo "Configured Codex PermissionRequest hook in: $cfg"
    echo 'Review and trust the new definition with /hooks in Codex.'
    echo 'Completion still uses top-level notify; Stop is not registered to avoid duplicates.'
}

configure_claude() {
    local notify_cmd="$1"
    local cfg="${CLAUDE_CONFIG_PATH:-$HOME/.claude/settings.json}"

    ensure_parent_dir "$cfg"

    if ! command -v python3 >/dev/null 2>&1; then
        echo "python3 not found; cannot auto-configure Claude settings. Edit manually:"
        echo "  ~/.claude/settings.json -> hooks Stop/Notification -> command: $notify_cmd"
        return 0
    fi

    if [ -f "$cfg" ]; then
        backup_file "$cfg"
    fi

    python3 - "$cfg" "$notify_cmd" <<'PY'
import json
import os
import sys

path = sys.argv[1]
cmd = sys.argv[2]

def load():
    if not os.path.exists(path):
        return {}
    with open(path, "r", encoding="utf-8") as f:
        s = f.read().strip()
        if not s:
            return {}
        return json.loads(s)

def ensure_obj(x):
    return x if isinstance(x, dict) else {}

def ensure_list(x):
    return x if isinstance(x, list) else []

data = ensure_obj(load())
hooks = data.setdefault("hooks", {})
if not isinstance(hooks, dict):
    # Don't clobber unknown schema
    print(f"Claude settings has non-object hooks; not modifying: {path}")
    sys.exit(0)

def has_command(event_name):
    ev = hooks.get(event_name)
    if not isinstance(ev, list):
        return False
    for entry in ev:
        if not isinstance(entry, dict):
            continue
        hook_list = entry.get("hooks")
        if not isinstance(hook_list, list):
            continue
        for h in hook_list:
            if not isinstance(h, dict):
                continue
            if h.get("type") != "command":
                continue
            existing = h.get("command")
            if existing == cmd:
                return True
    return False

if not has_command("Stop"):
    stop_list = hooks.get("Stop")
    if stop_list is None:
        hooks["Stop"] = []
        stop_list = hooks["Stop"]
    if not isinstance(stop_list, list):
        print(f"Claude hooks.Stop is not a list; not modifying: {path}")
        sys.exit(0)
    stop_list.append({"hooks": [{"type": "command", "command": cmd}]})

if not has_command("Notification"):
    notif_list = hooks.get("Notification")
    if notif_list is None:
        hooks["Notification"] = []
        notif_list = hooks["Notification"]
    if not isinstance(notif_list, list):
        print(f"Claude hooks.Notification is not a list; not modifying: {path}")
        sys.exit(0)
    notif_list.append(
        {
            "matcher": "permission_prompt|idle_prompt",
            "hooks": [{"type": "command", "command": cmd}],
        }
    )

with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
    f.write("\n")

print(f"Configured Claude hooks in: {path}")
PY
}

configure_kimi() {
    local notify_cmd="$1"
    local cfg="${KIMI_CONFIG_PATH:-$HOME/.kimi-code/config.toml}"
    local escaped_cmd=""
    local cfg_empty=0

    ensure_parent_dir "$cfg"

    if [ -f "$cfg" ] && grep -F 'notify-kimi-code.sh' "$cfg" >/dev/null 2>&1; then
        echo "Kimi Code CLI already configured: $cfg"
        return 0
    fi

    if [ -f "$cfg" ] && awk '
        BEGIN { in_root = 1 }
        {
            line = $0
            sub(/^[ \t]+/, "", line)
            if (line ~ /^#/) next
            sub(/[ \t]*#.*/, "", line)
            if (line ~ /^\[\[?[^]]+\]\]?/) { in_root = 0 }
            if (in_root && line ~ /^hooks[ \t]*=/) { found = 1; exit }
        }
        END { exit(found ? 0 : 1) }
    ' "$cfg" >/dev/null 2>&1; then
        echo "Kimi config already has a top-level hooks= value; not modifying: $cfg"
        echo "Add Stop, PermissionRequest, StopFailure, and Notification hooks manually."
        echo "Hook command: $notify_cmd"
        return 0
    fi

    if [ -f "$cfg" ]; then
        backup_file "$cfg"
    fi

    escaped_cmd="${notify_cmd//\/\\}"
    escaped_cmd="${escaped_cmd//\"/\\\"}"
    [ -s "$cfg" ] || cfg_empty=1

    {
        if [ "$cfg_empty" -eq 1 ]; then
            echo "# Kimi Code CLI config (generated by tmux-notify-jump install.sh)"
        else
            echo ""
        fi
        echo "# Added by tmux-notify-jump install.sh"
        echo "[[hooks]]"
        echo 'event = "Stop"'
        printf 'command = "%s"\n' "$escaped_cmd"
        echo ""
        echo "[[hooks]]"
        echo 'event = "PermissionRequest"'
        printf 'command = "%s"\n' "$escaped_cmd"
        echo ""
        echo "[[hooks]]"
        echo 'event = "StopFailure"'
        printf 'command = "%s"\n' "$escaped_cmd"
        echo ""
        echo "[[hooks]]"
        echo 'event = "Notification"'
        printf 'command = "%s"\n' "$escaped_cmd"
    } >>"$cfg"

    echo "Configured Kimi Code CLI hooks in: $cfg"
}

configure_grok() {
    local notify_cmd="$1"
    local grok_home="${GROK_HOME:-$HOME/.grok}"
    local hooks_dir="${GROK_HOOKS_PATH:-$grok_home/hooks}"
    local cfg="$hooks_dir/tmux-notify-jump.json"

    mkdir -p "$hooks_dir"

    if ! command -v python3 >/dev/null 2>&1; then
        echo "python3 not found; cannot auto-configure Grok Build hooks. Edit manually:"
        echo "  $cfg -> hooks Stop/Notification/PostToolUseFailure -> command: $notify_cmd"
        return 0
    fi

    python3 - "$cfg" "$notify_cmd" <<'PY'
import json
import os
import shutil
import sys
import time

path = sys.argv[1]
cmd = sys.argv[2]

if os.path.exists(path):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            content = handle.read().strip()
            data = json.loads(content) if content else {}
    except (OSError, json.JSONDecodeError) as exc:
        print(f"Grok hook config is not valid JSON; not modifying: {path} ({exc})")
        sys.exit(0)
else:
    data = {}

if not isinstance(data, dict):
    print(f"Grok hook config root is not an object; not modifying: {path}")
    sys.exit(0)

hooks = data.setdefault("hooks", {})
if not isinstance(hooks, dict):
    print(f"Grok hook config has non-object hooks; not modifying: {path}")
    sys.exit(0)

def has_handler(event_name):
    event_hooks = hooks.get(event_name)
    if not isinstance(event_hooks, list):
        return False
    for entry in event_hooks:
        if not isinstance(entry, dict):
            continue
        handlers = entry.get("hooks")
        if not isinstance(handlers, list):
            continue
        for handler in handlers:
            if not isinstance(handler, dict):
                continue
            if handler.get("type") == "command" and handler.get("command") == cmd:
                return True
    return False

def add_handler(event_name, matcher=None):
    event_hooks = hooks.setdefault(event_name, [])
    if not isinstance(event_hooks, list):
        raise TypeError(f"hooks.{event_name} is not a list")

    entry = {"hooks": [{"type": "command", "command": cmd}]}
    if matcher is not None:
        entry["matcher"] = matcher
    event_hooks.append(entry)

required = [
    ("Stop", None),
    ("Notification", "permission_prompt|idle_prompt"),
    ("PostToolUseFailure", None),
]

try:
    missing = []
    for event_name, matcher in required:
        event_hooks = hooks.get(event_name)
        if event_hooks is not None and not isinstance(event_hooks, list):
            raise TypeError(f"hooks.{event_name} is not a list")
        if not has_handler(event_name):
            missing.append((event_name, matcher))
except TypeError as exc:
    print(f"Grok hook config has an incompatible schema; not modifying: {path} ({exc})")
    sys.exit(0)

if not missing:
    print(f"Grok Build already configured: {path}")
    sys.exit(0)

if os.path.exists(path):
    shutil.copy2(path, f"{path}.bak.{time.strftime('%Y%m%d%H%M%S')}")

for event_name, matcher in missing:
    add_handler(event_name, matcher)

with open(path, "w", encoding="utf-8") as handle:
    json.dump(data, handle, ensure_ascii=False, indent=2)
    handle.write("\n")

print(f"Configured Grok Build hooks in: {path}")
PY
}

configure_copilot() {
    local hooks_dir="${COPILOT_HOOKS_PATH:-${COPILOT_HOME:-$HOME/.copilot}/hooks}"
    local cfg="$hooks_dir/tmux-notify-jump.json"
    local notify_cmd config tmp_dir tmp

    # Hooks can run from any working directory and with a restricted PATH.
    notify_cmd="$(CDPATH='' cd -P -- "$BINDIR/." >/dev/null && pwd -P)/notify-copilot.sh"
    config="$(jq -n --arg cmd "$notify_cmd" '
        def hook($event): {type: "command", bash: ("exec " + ([$cmd, $event] | @sh)), timeoutSec: 5};
        {version: 1, hooks: {
            agentStop: [hook("agentStop")],
            notification: [hook("notification") + {matcher: "permission_prompt|elicitation_dialog"}]
        }}
    ')"

    if [ -e "$cfg" ] || [ -L "$cfg" ]; then
        if [ -f "$cfg" ] && [ ! -L "$cfg" ] \
            && jq -es --argjson expected "$config" '. == [$expected]' "$cfg" >/dev/null 2>&1; then
            echo "GitHub Copilot CLI already configured: $cfg"
            return 0
        fi
        die "Copilot CLI hook file already exists and differs from the generated configuration: $cfg
Move a previously generated file out of the hooks directory and rerun the same installer command.
For a customized file, update the wrapper path in its bash commands to $notify_cmd.
Restart Copilot CLI to load the updated hooks."
    fi

    mkdir -p "$hooks_dir"
    tmp_dir="$(mktemp -d "$hooks_dir/.tmux-notify-jump.XXXXXX")"
    tmp="$tmp_dir/tmux-notify-jump.json"
    # Link into the hooks directory so any existing destination is preserved.
    if ! printf '%s\n' "$config" >"$tmp" || ! ln "$tmp" "$hooks_dir"; then
        rm -f "$tmp"
        rmdir "$tmp_dir"
        die "Could not create Copilot CLI hooks: $cfg"
    fi
    rm -f "$tmp"
    rmdir "$tmp_dir"
    echo "Configured GitHub Copilot CLI hooks in: $cfg"
    echo 'Restart Copilot CLI to load the hooks.'
}

configure_agy() {
    local cfg="${AGY_HOOKS_PATH:-$HOME/.gemini/config/hooks.json}"
    local notify_cmd hook_entry tmp mode=""

    # Check the discovery-facing filename before following symlinks.
    if [ "${cfg##*/}" != hooks.json ]; then
        echo "Warning: file is not named hooks.json; Antigravity will not discover it directly: $cfg" >&2
        echo 'Place or symlink this file as ~/.gemini/config/hooks.json (or .agents/hooks.json), then check /hooks.' >&2
    fi

    if [ -L "$cfg" ] && [ ! -e "$cfg" ]; then
        die "Antigravity hooks symlink is dangling: $cfg"
    fi
    cfg="$(resolve_config_path "$cfg")"
    if [ -e "$cfg" ] && [ ! -f "$cfg" ]; then
        die "Antigravity hooks path exists but is not a regular file; not modifying: $cfg"
    fi

    # Hooks run via `sh -c` from the hooks.json directory and may have a restricted PATH.
    notify_cmd="$(CDPATH='' cd -P -- "$BINDIR/." >/dev/null && pwd -P)/notify-agy.sh"
    hook_entry="$(jq -n --arg cmd "$notify_cmd" '
        ("exec " + ([$cmd] | @sh)) as $shell_cmd |
        {
            Stop: [
                {type: "command", command: $shell_cmd, timeout: 10}
            ],
            PreToolUse: [
                {
                    matcher: "ask_question",
                    hooks: [
                        {type: "command", command: $shell_cmd, timeout: 10}
                    ]
                }
            ]
        }
    ')"

    if [ -f "$cfg" ]; then
        if ! jq -es 'length == 0 or (length == 1 and (.[0] | type == "object"))' "$cfg" >/dev/null 2>&1; then
            die "Antigravity hooks file has invalid JSON or non-object root; not modifying: $cfg"
        fi
        if jq -es 'length == 1 and (.[0] | has("tmux-notify-jump")) and (.[0]["tmux-notify-jump"] | type != "object")' "$cfg" >/dev/null 2>&1; then
            die "Antigravity hooks entry \"tmux-notify-jump\" is not a JSON object; not modifying: $cfg"
        fi
        if jq -es --argjson entry "$hook_entry" \
            'length == 1 and (.[0]["tmux-notify-jump"] | type == "object") and ((.[0]["tmux-notify-jump"] + $entry) == .[0]["tmux-notify-jump"])' "$cfg" >/dev/null 2>&1; then
            echo "Antigravity CLI already configured: $cfg"
            return 0
        fi
    fi

    ensure_parent_dir "$cfg"
    tmp="$(mktemp "${cfg}.tmp.XXXXXX")"
    if [ -f "$cfg" ]; then
        mode="$(file_mode "$cfg")"
        if ! jq -s --argjson entry "$hook_entry" \
            '(.[0] // {}) | .["tmux-notify-jump"] = ((.["tmux-notify-jump"] // {}) + $entry)' "$cfg" >"$tmp"; then
            rm -f "$tmp"
            die "Could not update Antigravity hooks: $cfg"
        fi
        backup_file "$cfg"
    else
        if ! jq -n --argjson entry "$hook_entry" '{"tmux-notify-jump": $entry}' >"$tmp"; then
            rm -f "$tmp"
            die "Could not create Antigravity hooks: $cfg"
        fi
    fi
    [ -z "$mode" ] || chmod "$mode" "$tmp"
    mv -f "$tmp" "$cfg"
    echo "Configured Antigravity CLI hooks in: $cfg"
    echo 'Start a new agy session (or check /hooks) to verify loaded hooks.'
}

unconfigure_agy() {
    local cfg="${AGY_HOOKS_PATH:-$HOME/.gemini/config/hooks.json}"
    local tmp="" mode=""

    if [ -L "$cfg" ] && [ ! -e "$cfg" ]; then
        return 0
    fi
    cfg="$(resolve_config_path "$cfg")"
    [ -f "$cfg" ] || return 0
    command -v jq >/dev/null 2>&1 || die "jq is required to remove Antigravity CLI hooks from: $cfg"
    if ! jq -es 'length == 0 or (length == 1 and (.[0] | type == "object"))' "$cfg" >/dev/null 2>&1; then
        die "Antigravity hooks file has invalid JSON or non-object root; not modifying: $cfg"
    fi
    if ! jq -es 'length == 1 and (.[0] | has("tmux-notify-jump"))' "$cfg" >/dev/null 2>&1; then
        return 0
    fi
    mode="$(file_mode "$cfg")"
    tmp="$(mktemp "${cfg}.tmp.XXXXXX")"
    if ! jq -s '(.[0] // {}) | del(.["tmux-notify-jump"])' "$cfg" >"$tmp"; then
        rm -f "$tmp"
        die "Could not update Antigravity hooks: $cfg"
    fi
    backup_file "$cfg"
    [ -z "$mode" ] || chmod "$mode" "$tmp"
    mv -f "$tmp" "$cfg"
    echo "Removed Antigravity CLI hooks from: $cfg"
}

configure_opencode() {
    local plugin_dir="${OPENCODE_PLUGIN_PATH:-$HOME/.config/opencode/plugins}"
    local client_src="$REPO_DIR/opencode-plugin/client"
    local client_dir="$plugin_dir/tmux-notify-jump-client"
    local plugin_src="$REPO_DIR/opencode-plugin/tmux-notify-jump.ts"
    local plugin_dst="$plugin_dir/tmux-notify-jump.ts"

    if [ ! -f "$plugin_src" ] || [ ! -f "$client_src/tui.ts" ]; then
        echo "Warning: OpenCode plugin sources not found in $REPO_DIR/opencode-plugin"
        return 0
    fi

    mkdir -p "$plugin_dir"
    if [ -L "$client_dir" ] && [ ! "$client_dir" -ef "$client_src" ]; then
        die "OpenCode TUI plugin path points elsewhere: $client_dir"
    fi
    if [ "$MODE" = copy ] && [ -L "$client_dir" ]; then
        rm "$client_dir"
    fi
    local client_dst="$client_dir/tui.ts"
    # OpenCode resolves the entry point inside its plugin directory.
    if [ "$MODE" = symlink ] && [ ! -e "$client_dir" ]; then
        ln -s "$client_src" "$client_dir"
    elif [ ! -L "$client_dir" ]; then
        mkdir -p "$client_dir"
        if [ -f "$client_dst" ] && ! cmp -s "$client_src/tui.ts" "$client_dst"; then
            backup_file "$client_dst"
        fi
        rm -f "$client_dst"
        cp -f "$client_src/tui.ts" "$client_dst"
    fi
    echo "Installed OpenCode TUI plugin: $client_dst"

    if [ -f "$plugin_dst" ] || [ -L "$plugin_dst" ]; then
        if [ -L "$plugin_dst" ] && [ "$plugin_dst" -ef "$plugin_src" ]; then
            if [ "$MODE" = symlink ]; then
                echo "OpenCode plugin already installed: $plugin_dst"
                return 0
            fi
        else
            backup_file "$plugin_dst"
        fi
    fi

    case "$MODE" in
        symlink)
            ln -sf "$plugin_src" "$plugin_dst"
            ;;
        copy)
            rm -f "$plugin_dst"
            cp -f "$plugin_src" "$plugin_dst"
            ;;
    esac

    echo "Installed OpenCode plugin: $plugin_dst"
    echo "Ensure notify-opencode.sh is on your PATH"
}

configure_pi() {
    local ext_dir="${PI_EXTENSION_PATH:-$HOME/.pi/agent/extensions}"
    local ext_src="$REPO_DIR/pi-extension/tmux-notify-jump.ts"
    local ext_dst="$ext_dir/tmux-notify-jump.ts"

    if [ ! -f "$ext_src" ]; then
        echo "Warning: Pi extension source not found: $ext_src"
        return 0
    fi

    mkdir -p "$ext_dir"

    if [ -f "$ext_dst" ] || [ -L "$ext_dst" ]; then
        local existing_target=""
        if [ -L "$ext_dst" ]; then
            # readlink -f is GNU-only; fall back to portable resolution
            existing_target="$(readlink -f "$ext_dst" 2>/dev/null \
                || python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ext_dst" 2>/dev/null \
                || true)"
        fi
        local canonical_src=""
        canonical_src="$(readlink -f "$ext_src" 2>/dev/null \
            || python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ext_src" 2>/dev/null \
            || true)"
        if [ -n "$existing_target" ] && [ -n "$canonical_src" ] \
            && [ "$existing_target" = "$canonical_src" ]; then
            echo "Pi extension already installed: $ext_dst"
            return 0
        fi
        backup_file "$ext_dst"
    fi

    case "$MODE" in
        symlink)
            ln -sf "$ext_src" "$ext_dst"
            ;;
        copy)
            rm -f "$ext_dst"
            cp -f "$ext_src" "$ext_dst"
            ;;
    esac

    echo "Installed Pi extension: $ext_dst"
    echo "Ensure notify-pi.sh is on your PATH"
}

# Resolve the Step Code (step) user-level extensions directory using step's own
# rules (packages/coding-agent/src/config.ts and step/environment.ts): the
# canonical project directory is `.stepcode` and can be replaced wholesale by
# STEPCODE_CONFIG_DIR, while STEP_CODING_AGENT_DIR overrides the agent directory
# itself and is expanded with a leading `~` like step does. Unlike omp, step has
# no profiles.
# Both variables are trimmed first, exactly like step: a value that is empty
# after trimming falls back to the default rather than becoming a directory.
# Prints the directory on stdout.
resolve_step_extension_dir() {
    local config_dir=""
    config_dir="$(trim_ws "${STEPCODE_CONFIG_DIR:-}")"
    [ -n "$config_dir" ] || config_dir=".stepcode"

    local agent_dir=""
    agent_dir="$(trim_ws "${STEP_CODING_AGENT_DIR:-}")"
    if [ -n "$agent_dir" ]; then
        # step expands a leading tilde like the shell would (normalizePath).
        case "$agent_dir" in
            \~)
                agent_dir="${HOME:-}"
                ;;
            \~/*)
                agent_dir="${HOME:-}/${agent_dir#\~/}"
                ;;
        esac
        printf '%s\n' "$agent_dir/extensions"
        return 0
    fi

    printf '%s\n' "$HOME/$config_dir/agent/extensions"
}

configure_step() {
    local ext_dir=""
    if [ -n "$STEP_EXTENSION_PATH" ]; then
        ext_dir="$STEP_EXTENSION_PATH"
    else
        ext_dir="$(resolve_step_extension_dir)"
    fi
    local ext_src="$REPO_DIR/step-extension/tmux-notify-jump.ts"
    local ext_dst="$ext_dir/tmux-notify-jump.ts"

    if [ ! -f "$ext_src" ]; then
        echo "Warning: Step Code extension source not found: $ext_src"
        return 0
    fi

    mkdir -p "$ext_dir"

    if [ -f "$ext_dst" ] || [ -L "$ext_dst" ]; then
        if step_extension_is_ours "$ext_src" "$ext_dst"; then
            echo "Step Code extension already installed: $ext_dst"
            return 0
        fi
        local existing_target=""
        if [ -L "$ext_dst" ]; then
            # readlink -f is GNU-only; fall back to portable resolution
            existing_target="$(readlink -f "$ext_dst" 2>/dev/null \
                || python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ext_dst" 2>/dev/null \
                || true)"
        fi
        local canonical_src=""
        canonical_src="$(readlink -f "$ext_src" 2>/dev/null \
            || python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ext_src" 2>/dev/null \
            || true)"
        if [ -n "$existing_target" ] && [ -n "$canonical_src" ] \
            && [ "$existing_target" = "$canonical_src" ]; then
            echo "Step Code extension already installed: $ext_dst"
            return 0
        fi
        backup_file "$ext_dst"
    fi

    case "$MODE" in
        symlink)
            ln -sf "$ext_src" "$ext_dst"
            ;;
        copy)
            rm -f "$ext_dst"
            cp -f "$ext_src" "$ext_dst"
            ;;
    esac

    echo "Installed Step Code extension: $ext_dst"
    echo "Ensure notify-step.sh is on your PATH"
}

# Resolve a path for comparison. GNU `readlink -f` and python3 are both
# optional capabilities, so print nothing when neither is available.
resolve_path_portable() {
    local path="$1" resolved=""
    resolved="$(readlink -f "$path" 2>/dev/null || true)"
    if [ -n "$resolved" ]; then
        printf '%s\n' "$resolved"
        return 0
    fi
    resolved="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$path" 2>/dev/null || true)"
    if [ -n "$resolved" ]; then
        printf '%s\n' "$resolved"
        return 0
    fi
    return 1
}

# Decide whether an installed Step Code extension still belongs to this
# repository. The installer creates a direct symlink to $ext_src, so comparing
# the raw link target is checked first and needs no external tool; realpath
# resolution then covers indirect links, and a content comparison covers
# --copy installs, which are byte-identical regular files.
step_extension_is_ours() {
    local ext_src="$1" ext_dst="$2" link_target="" canonical_src="" canonical_dst=""

    link_target="$(readlink "$ext_dst" 2>/dev/null || true)"
    if [ -n "$link_target" ] && [ "$link_target" = "$ext_src" ]; then
        return 0
    fi

    canonical_src="$(resolve_path_portable "$ext_src" || true)"
    canonical_dst="$(resolve_path_portable "$ext_dst" || true)"
    if [ -n "$canonical_src" ] && [ -n "$canonical_dst" ] \
        && [ "$canonical_src" = "$canonical_dst" ]; then
        return 0
    fi

    if [ -f "$ext_dst" ] && [ ! -L "$ext_dst" ] \
        && cmp -s "$ext_src" "$ext_dst" 2>/dev/null; then
        return 0
    fi

    return 1
}

# Remove the Step Code extension installed by configure_step(). Only entries
# that still belong to this repository are deleted, so a file the user replaced
# with their own extension is left untouched. Removal is about ownership rather
# than about which install mode produced the file, so a --copy install (a
# byte-identical regular file) is recognized as well as a symlink.
unconfigure_step() {
    local ext_dir=""
    if [ -n "$STEP_EXTENSION_PATH" ]; then
        ext_dir="$STEP_EXTENSION_PATH"
    else
        ext_dir="$(resolve_step_extension_dir)"
    fi
    local ext_src="$REPO_DIR/step-extension/tmux-notify-jump.ts"
    local ext_dst="$ext_dir/tmux-notify-jump.ts"

    [ -e "$ext_dst" ] || [ -L "$ext_dst" ] || return 0

    # Without the source there is no way to prove ownership, so keep the file.
    if [ ! -f "$ext_src" ] || ! step_extension_is_ours "$ext_src" "$ext_dst"; then
        echo "Keeping unrelated Step Code extension: $ext_dst"
        return 0
    fi

    rm -f "$ext_dst"
    echo "Removed Step Code extension: $ext_dst"
}

# Resolve omp's user-level extensions directory using omp's own rules
# (pi-utils dirs.ts): a named profile (OMP_PROFILE, falling back to
# PI_PROFILE; edge-trimmed, empty or "default" selects the default profile)
# lives under ~/.omp/profiles/<name>/agent and ignores PI_CODING_AGENT_DIR;
# the default profile honors PI_CODING_AGENT_DIR (absolute path required:
# omp resolves relative values against each session's working directory);
# PI_CONFIG_DIR replaces ".omp". Profile names follow omp's
# normalizeProfileName(): lowercase alnum start, [a-z0-9._-] only, <=64
# chars, no trailing dot, no Windows-reserved device aliases.
# Prints the directory on stdout; fails with a message for invalid input.
resolve_omp_extension_dir() {
    local config_dir="${PI_CONFIG_DIR:-.omp}"
    local raw_profile=""
    if [ -n "${OMP_PROFILE+x}" ]; then
        # Explicitly set OMP_PROFILE wins even when empty; PI_PROFILE is ignored.
        raw_profile="$OMP_PROFILE"
    elif [ -n "${PI_PROFILE:-}" ]; then
        raw_profile="$PI_PROFILE"
    fi
    # omp trims leading/trailing whitespace only; interior whitespace is invalid.
    local profile="${raw_profile#"${raw_profile%%[![:space:]]*}"}"
    profile="${profile%"${profile##*[![:space:]]}"}"
    if [ "$profile" = "default" ]; then
        profile=""
    fi
    if [ -z "$profile" ]; then
        if [ -n "${PI_CODING_AGENT_DIR:-}" ]; then
            case "$PI_CODING_AGENT_DIR" in
                /*)
                    printf '%s\n' "$PI_CODING_AGENT_DIR/extensions"
                    ;;
                *)
                    echo "Error: PI_CODING_AGENT_DIR must be an absolute path (omp resolves it against each session's working directory): $PI_CODING_AGENT_DIR" >&2
                    return 1
                    ;;
            esac
            return 0
        fi
        printf '%s\n' "$HOME/$config_dir/agent/extensions"
        return 0
    fi
    if ! [[ "$profile" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]] || [[ "$profile" == *. ]]; then
        echo "Error: invalid omp profile name: $raw_profile" >&2
        return 1
    fi
    case "${profile%%.*}" in
        con|prn|aux|nul|com[0-9]|lpt[0-9])
            # Windows-reserved device alias (CON, PRN, ..., COM1-9, LPT0-9),
            # including dotted forms like "con.dev"; rejected by omp too.
            echo "Error: invalid omp profile name: $raw_profile" >&2
            return 1
            ;;
    esac
    printf '%s\n' "$HOME/$config_dir/profiles/$profile/agent/extensions"
}

configure_omp() {
    local ext_dir=""
    if [ -n "$OMP_EXTENSION_PATH" ]; then
        ext_dir="$OMP_EXTENSION_PATH"
    elif ! ext_dir="$(resolve_omp_extension_dir)"; then
        exit 1
    fi
    local ext_src="$REPO_DIR/omp-extension/tmux-notify-jump.ts"
    local ext_dst="$ext_dir/tmux-notify-jump.ts"

    if [ ! -f "$ext_src" ]; then
        echo "Warning: omp extension source not found: $ext_src"
        return 0
    fi

    mkdir -p "$ext_dir"

    if [ -f "$ext_dst" ] || [ -L "$ext_dst" ]; then
        local existing_target=""
        if [ -L "$ext_dst" ]; then
            # readlink -f is GNU-only; fall back to portable resolution
            existing_target="$(readlink -f "$ext_dst" 2>/dev/null \
                || python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ext_dst" 2>/dev/null \
                || true)"
        fi
        local canonical_src=""
        canonical_src="$(readlink -f "$ext_src" 2>/dev/null \
            || python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ext_src" 2>/dev/null \
            || true)"
        if [ -n "$existing_target" ] && [ -n "$canonical_src" ] \
            && [ "$existing_target" = "$canonical_src" ]; then
            echo "omp extension already installed: $ext_dst"
            return 0
        fi
        backup_file "$ext_dst"
    fi

    case "$MODE" in
        symlink)
            ln -sf "$ext_src" "$ext_dst"
            ;;
        copy)
            rm -f "$ext_dst"
            cp -f "$ext_src" "$ext_dst"
            ;;
    esac

    echo "Installed omp extension: $ext_dst"
    echo "Ensure notify-omp.sh is on your PATH"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix)
            shift
            [ $# -gt 0 ] || die "--prefix requires a directory"
            PREFIX="$1"
            ;;
        --bindir)
            shift
            [ $# -gt 0 ] || die "--bindir requires a directory"
            BINDIR="$1"
            ;;
        --symlink)
            MODE="symlink"
            ;;
        --copy)
            MODE="copy"
            ;;
        --configure-codex)
            CONFIGURE_CODEX=1
            ;;
        --configure-codex-hooks)
            CONFIGURE_CODEX_HOOKS=1
            ;;
        --configure-claude)
            CONFIGURE_CLAUDE=1
            ;;
        --configure-kimi)
            CONFIGURE_KIMI=1
            ;;
        --configure-grok)
            CONFIGURE_GROK=1
            ;;
        --configure-copilot)
            CONFIGURE_COPILOT=1
            ;;
        --configure-agy)
            CONFIGURE_AGY=1
            ;;
        --configure-opencode)
            CONFIGURE_OPENCODE=1
            ;;
        --configure-pi)
            CONFIGURE_PI=1
            ;;
        --configure-step)
            CONFIGURE_STEP=1
            ;;
        --configure-omp)
            CONFIGURE_OMP=1
            ;;
        --configure-tmux)
            CONFIGURE_TMUX=1
            ;;
        --codex-config)
            shift
            [ $# -gt 0 ] || die "--codex-config requires a path"
            CODEX_CONFIG_PATH="$1"
            ;;
        --codex-hooks-path)
            shift
            [ $# -gt 0 ] || die "--codex-hooks-path requires a path"
            CODEX_HOOKS_PATH="$1"
            ;;
        --claude-config)
            shift
            [ $# -gt 0 ] || die "--claude-config requires a path"
            CLAUDE_CONFIG_PATH="$1"
            ;;
        --kimi-config)
            shift
            [ $# -gt 0 ] || die "--kimi-config requires a path"
            KIMI_CONFIG_PATH="$1"
            ;;
        --grok-hooks-path)
            shift
            [ $# -gt 0 ] || die "--grok-hooks-path requires a path"
            GROK_HOOKS_PATH="$1"
            ;;
        --copilot-hooks-path)
            shift
            [ $# -gt 0 ] || die "--copilot-hooks-path requires a path"
            COPILOT_HOOKS_PATH="$1"
            ;;
        --agy-hooks-path)
            shift
            [ $# -gt 0 ] || die "--agy-hooks-path requires a path"
            AGY_HOOKS_PATH="$1"
            ;;
        --opencode-plugin-path)
            shift
            [ $# -gt 0 ] || die "--opencode-plugin-path requires a path"
            OPENCODE_PLUGIN_PATH="$1"
            ;;
        --pi-extension-path)
            shift
            [ $# -gt 0 ] || die "--pi-extension-path requires a path"
            PI_EXTENSION_PATH="$1"
            ;;
        --step-extension-path)
            shift
            [ $# -gt 0 ] || die "--step-extension-path requires a path"
            STEP_EXTENSION_PATH="$1"
            ;;
        --omp-extension-path)
            shift
            [ $# -gt 0 ] || die "--omp-extension-path requires a path"
            OMP_EXTENSION_PATH="$1"
            ;;
        --tmux-config)
            shift
            [ $# -gt 0 ] || die "--tmux-config requires a path"
            TMUX_CONFIG_PATH="$1"
            ;;
        --tmux-key)
            shift
            [ $# -gt 0 ] || die "--tmux-key requires a key"
            TMUX_KEY="$1"
            ;;
        --tmux-socket)
            shift
            [ $# -gt 0 ] || die "--tmux-socket requires a path"
            TMUX_SOCKET_PATH="$1"
            ;;
        --uninstall)
            UNINSTALL=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown option: $1"
            ;;
    esac
    shift
done

# Resolve symlinked directories before .., as when Bash opens this script.
REPO_DIR="$(CDPATH='' cd -P -- "$(dirname "${BASH_SOURCE[0]}")" >/dev/null && pwd -P)"

# Validate against the rule the shipped library enforces, so widening the
# accepted key syntax stays a one-line change there instead of drifting across
# three copies. The subshell keeps the library's definitions out of the
# installer's own namespace.
[ -f "$REPO_DIR/tmux-notify-jump-lib.sh" ] \
    || die "Missing source file: $REPO_DIR/tmux-notify-jump-lib.sh"
if ! ( # shellcheck source=tmux-notify-jump-lib.sh
    . "$REPO_DIR/tmux-notify-jump-lib.sh"
    tmux_notify_tmux_key_is_valid "$TMUX_KEY" ); then
    die "--tmux-key must be one alphanumeric character"
fi

if [ -z "$BINDIR" ]; then
    BINDIR="$PREFIX/bin"
fi

FILES=(
    tmux-notify-jump
    tmux-notify-jump-lib.sh
    tmux-notify-jump-linux.sh
    tmux-notify-jump-macos.sh
    tmux-notify-jump-hook.sh
    notify-codex.sh
    notify-claude-code.sh
    notify-kimi-code.sh
    notify-grok.sh
    notify-copilot.sh
    notify-agy.sh
    notify-opencode.sh
    notify-pi.sh
    notify-step.sh
    notify-omp.sh
)

if [ "$UNINSTALL" -eq 1 ]; then
    if [ "$CONFIGURE_TMUX" -eq 1 ] && [ -x "$BINDIR/tmux-notify-jump" ]; then
        tmux_uninit_cmd=("$BINDIR/tmux-notify-jump" --tmux-uninit)
        if [ -n "$TMUX_SOCKET_PATH" ]; then
            tmux_uninit_cmd+=(--tmux-socket "$TMUX_SOCKET_PATH")
        fi
        "${tmux_uninit_cmd[@]}" || \
            echo "Warning: could not remove state from the running tmux server" >&2
    fi
    for f in "${FILES[@]}"; do
        rm -f "$BINDIR/$f" 2>/dev/null || true
    done
    if [ "$CONFIGURE_TMUX" -eq 1 ]; then
        unconfigure_tmux
    fi
    if [ "$CONFIGURE_STEP" -eq 1 ]; then
        unconfigure_step
    fi
    if [ "$CONFIGURE_AGY" -eq 1 ]; then
        unconfigure_agy
    fi
    echo "Uninstalled from: $BINDIR"
    exit 0
fi

if [ "$CONFIGURE_COPILOT" -eq 1 ] && ! command -v jq >/dev/null 2>&1; then
    die "Install jq before using --configure-copilot. Copilot notifications also require jq."
fi

if [ "$CONFIGURE_AGY" -eq 1 ] && ! command -v jq >/dev/null 2>&1; then
    die "Install jq before using --configure-agy. Antigravity CLI notifications also require jq."
fi

mkdir -p "$BINDIR"

for f in "${FILES[@]}"; do
    src="$REPO_DIR/$f"
    dst="$BINDIR/$f"
    [ -f "$src" ] || die "Missing source file: $src"

    chmod +x "$src" 2>/dev/null || true

    case "$MODE" in
        symlink)
            ln -sf "$src" "$dst"
            ;;
        copy)
            # Replace a link from a previous install without following it.
            if [ -L "$dst" ]; then
                rm -f "$dst"
            fi
            if command -v install >/dev/null 2>&1; then
                install -m 755 "$src" "$dst"
            else
                cp -f "$src" "$dst"
                chmod 755 "$dst"
            fi
            ;;
        *)
            die "Invalid MODE: $MODE"
            ;;
    esac
done

echo "Installed to: $BINDIR"
echo "Ensure it's on your PATH, e.g.: export PATH=\"$BINDIR:\$PATH\""

if [ "$CONFIGURE_CODEX" -eq 1 ] || [ "$CONFIGURE_CODEX_HOOKS" -eq 1 ]; then
    codex_discovery_notice
fi

if [ "$CONFIGURE_CODEX" -eq 1 ]; then
    configure_codex "$BINDIR/notify-codex.sh"
fi

if [ "$CONFIGURE_CODEX_HOOKS" -eq 1 ]; then
    configure_codex_hooks "$BINDIR/notify-codex.sh"
fi

if [ "$CONFIGURE_CLAUDE" -eq 1 ]; then
    configure_claude "$BINDIR/notify-claude-code.sh"
fi

if [ "$CONFIGURE_KIMI" -eq 1 ]; then
    configure_kimi "$BINDIR/notify-kimi-code.sh"
fi

if [ "$CONFIGURE_GROK" -eq 1 ]; then
    configure_grok "$BINDIR/notify-grok.sh"
fi

if [ "$CONFIGURE_COPILOT" -eq 1 ]; then
    configure_copilot
fi

if [ "$CONFIGURE_AGY" -eq 1 ]; then
    configure_agy
fi

if [ "$CONFIGURE_OPENCODE" -eq 1 ]; then
    configure_opencode
fi

if [ "$CONFIGURE_PI" -eq 1 ]; then
    configure_pi
fi

if [ "$CONFIGURE_STEP" -eq 1 ]; then
    configure_step
fi

if [ "$CONFIGURE_OMP" -eq 1 ]; then
    configure_omp
fi

if [ "$CONFIGURE_TMUX" -eq 1 ]; then
    configure_tmux "$BINDIR/tmux-notify-jump"
fi
