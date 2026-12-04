#!/usr/bin/env bash
set -euo pipefail

# Antigravity CLI (agy) lifecycle hook integration for tmux-notify-jump.
# Reads camelCase hook JSON from stdin and writes a JSON response on stdout.

# Antigravity parses hook stdout as JSON. Save stdout on fd 3, silence all
# other output so diagnostics never corrupt the protocol, and emit one valid
# JSON object on exit.
exec 3>&1 >/dev/null 2>&1
HOOK_RESPONSE='{}'
emit_hook_response() {
    printf '%s\n' "$HOOK_RESPONSE" >&3 2>/dev/null || true
}
trap emit_hook_response EXIT

# Hook runners may provide a restricted PATH, especially under tmux on macOS.
# Under `set -u`, `$PATH` may be unset, so avoid expanding it directly.
if [ -n "${PATH:-}" ]; then
    export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
else
    export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tmux-notify-jump-lib.sh
. "$SCRIPT_DIR/tmux-notify-jump-lib.sh"

payload="$(cat)" || exit 0
[ -n "$payload" ] || exit 0

load_user_config || exit 0
ensure_tmux_notify_socket_from_env

log_debug() {
    [ "${AGY_NOTIFY_DEBUG:-0}" = "1" ] || return 0
    local logfile="${AGY_NOTIFY_DEBUG_LOG:-}"
    if [ -z "$logfile" ]; then
        local home="${HOME:-}"
        # Fail open: hooks may run without HOME; skip logging instead of crashing.
        [ -n "$home" ] || return 0
        logfile="$home/.gemini/antigravity-cli/log/notify-agy.log"
    fi
    mkdir -p "$(dirname "$logfile")" 2>/dev/null || true
    printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$logfile" 2>/dev/null || true
}

is_valid_ui() {
    local ui="${1:-}"
    [ "$ui" = "notification" ] || [ "$ui" = "dialog" ]
}

is_non_cli_surface() {
    # App and IDE keep state in .gemini/antigravity and .gemini/antigravity-ide;
    # the CLI uses .gemini/antigravity-cli. Anchor on .gemini so unrelated
    # directories named antigravity do not match.
    local path="${1:-}"
    case "$path" in
        */.gemini/antigravity/*|*/.gemini/antigravity-ide/*)
            return 0
            ;;
    esac
    return 1
}

lookup_kv_map() {
    # Lookup key in a comma-separated key:value map string.
    # Example: Stop:notification,ask_question:dialog
    local key="${1:-}"
    local map="${2:-}"
    [ -n "$key" ] || return 1
    [ -n "$map" ] || return 1

    local entry=""
    local k=""
    local v=""
    local IFS=","
    for entry in $map; do
        entry="$(trim_ws "$entry")"
        [ -n "$entry" ] || continue
        case "$entry" in
            *:*)
                k="${entry%%:*}"
                v="${entry#*:}"
                ;;
            *)
                continue
                ;;
        esac
        k="$(trim_ws "$k")"
        v="$(trim_ws "$v")"
        if [ "$k" = "$key" ]; then
            printf '%s' "$v"
            return 0
        fi
    done
    return 1
}

need() {
    if command -v "$1" >/dev/null 2>&1; then
        return 0
    fi
    log_debug "missing dependency: $1"
    exit 0
}

need jq

if ! jq -es 'length == 1 and (.[0] | type == "object")' >/dev/null 2>&1 <<<"$payload"; then
    log_debug "invalid JSON payload; ignoring"
    exit 0
fi

EVENT_NAME="$(jq -r '(.hookEventName // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
EVENT_NAME="$(trim_ws "$EVENT_NAME")"

# Antigravity treats PreToolUse "allow" as automatic approval. Only ask_question,
# which has no permission prompt, gets it; set it before any early exit so
# filtering never blocks the question. Other tools get no decision and no
# notification so a broad matcher cannot bypass permission prompts.
if [ "$EVENT_NAME" = "PreToolUse" ]; then
    TOOL_NAME="$(jq -r '(.toolCall.name // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
    TOOL_NAME="$(trim_ws "$TOOL_NAME")"
    if [ "$TOOL_NAME" != "ask_question" ]; then
        log_debug "ignoring unsupported PreToolUse tool: ${TOOL_NAME:-unknown}"
        exit 0
    fi
    HOOK_RESPONSE='{"decision":"allow"}'
fi

# ~/.gemini/config/hooks.json is shared across Antigravity CLI, App, and IDE.
# Skip non-CLI surfaces by default when payload paths identify App or IDE.
if is_truthy "${AGY_NOTIFY_CLI_ONLY:-1}"; then
    TRANSCRIPT_PATH="$(jq -r '(.transcriptPath // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
    ARTIFACT_PATH="$(jq -r '(.artifactDirectoryPath // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
    if is_non_cli_surface "$TRANSCRIPT_PATH" || is_non_cli_surface "$ARTIFACT_PATH"; then
        log_debug "ignoring non-CLI Antigravity surface"
        exit 0
    fi
fi

MAX_TITLE="$(normalize_int "${AGY_NOTIFY_MAX_TITLE:-${TMUX_NOTIFY_MAX_TITLE:-80}}" 80)"
MAX_BODY="$(normalize_int "${AGY_NOTIFY_MAX_BODY:-${TMUX_NOTIFY_MAX_BODY:-200}}" 200)"
TIMEOUT_MS_BASE="$(normalize_int "${AGY_NOTIFY_TIMEOUT_MS:-${TMUX_NOTIFY_TIMEOUT:-0}}" 0)"

AGY_EVENTS="${AGY_NOTIFY_EVENTS:-}"
AGY_EXCLUDE="${AGY_NOTIFY_EXCLUDE_EVENTS:-}"
AGY_DEFAULT_EVENTS="Stop,PreToolUse,PostToolUse"
AGY_SHOW_TYPE="${AGY_NOTIFY_SHOW_EVENT_TYPE:-1}"

if ! is_event_enabled "$EVENT_NAME" "$AGY_EVENTS" "$AGY_EXCLUDE" "$AGY_DEFAULT_EVENTS"; then
    log_debug "event not enabled: $EVENT_NAME"
    exit 0
fi

EVENT_LABEL="$EVENT_NAME"
EVENT_SUBTYPE=""
TITLE_MSG=""
MESSAGE=""

case "$EVENT_NAME" in
    Stop)
        TERM_REASON="$(jq -r '(.terminationReason // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        TERM_REASON="$(trim_ws "$TERM_REASON")"
        if [ "$TERM_REASON" = "USER_CANCELED" ]; then
            log_debug "ignoring user-canceled stop"
            exit 0
        fi
        ERROR_MSG="$(jq -r '(.error // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        LAST_INPUT="$(jq -r '(.lastUserInput // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        if [ "$TERM_REASON" = "ERROR" ] || [ -n "$ERROR_MSG" ]; then
            EVENT_SUBTYPE="ERROR"
            TITLE_MSG="Turn Failed"
            MESSAGE="${ERROR_MSG:-Execution terminated with an error}"
        else
            EVENT_SUBTYPE="$TERM_REASON"
            case "$TERM_REASON" in
                MAX_INVOCATIONS|MAX_FORCED_INVOCATIONS|MAX_TOKEN_BUDGET_EXCEEDED)
                    TITLE_MSG="Turn Stopped ($TERM_REASON)"
                    MESSAGE="$LAST_INPUT"
                    ;;
                *)
                    # The loop also stops while subagents or background tasks
                    # still run, then resumes when they report. Wait for the
                    # fully idle stop; a missing field is treated as idle.
                    if is_truthy "${AGY_NOTIFY_STOP_REQUIRE_IDLE:-1}" &&
                        jq -e '.fullyIdle == false' >/dev/null 2>&1 <<<"$payload"; then
                        log_debug "ignoring stop while background work is running: ${TERM_REASON:-unknown}"
                        exit 0
                    fi
                    TITLE_MSG="Response Complete"
                    MESSAGE="$LAST_INPUT"
                    ;;
            esac
        fi
        ;;
    PreToolUse)
        # Only ask_question reaches this point; see the early PreToolUse check.
        EVENT_SUBTYPE="ask_question"
        EVENT_LABEL="ask_question"
        TITLE_MSG="Input Needed"
        QUESTION="$(jq -r '(.toolCall.args.questions[0].question // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        MESSAGE="${QUESTION:-Awaiting your answer}"
        ;;
    PostToolUse)
        TOOL_NAME="$(jq -r '(.toolCall.name // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        TOOL_NAME="$(trim_ws "$TOOL_NAME")"
        TOOL_NAME="${TOOL_NAME:-Unknown}"
        ERROR_MSG="$(jq -r '(.error // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        if [ -z "$ERROR_MSG" ]; then
            log_debug "ignoring successful PostToolUse: $TOOL_NAME"
            exit 0
        fi
        EVENT_LABEL="PostToolUse"
        EVENT_SUBTYPE="error"
        TITLE_MSG="$TOOL_NAME failed"
        MESSAGE="$ERROR_MSG"
        ;;
    SessionStart)
        TITLE_MSG="Session Started"
        MESSAGE="$(jq -r '(.cwd // .conversationId // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        MESSAGE="${MESSAGE:-New session started}"
        ;;
    PreInvocation)
        TITLE_MSG="Model Invocation"
        MESSAGE="$(jq -r '(.lastUserInput // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        MESSAGE="${MESSAGE:-Starting model invocation}"
        ;;
    PostInvocation)
        TITLE_MSG="Invocation Complete"
        MESSAGE="$(jq -r '(.lastUserInput // empty) | select(type == "string")' <<<"$payload" 2>/dev/null || true)"
        MESSAGE="${MESSAGE:-Model invocation completed}"
        ;;
    *)
        TITLE_MSG="$EVENT_NAME"
        MESSAGE="$(jq -r 'tostring | .[:200]' <<<"$payload" 2>/dev/null || printf '%s' 'Event occurred')"
        ;;
esac

NOTIFY_KIND="$(tmux_notify_event_kind agy "$EVENT_NAME" "$EVENT_SUBTYPE")"
TITLE="$(format_notify_title "Agy" "$EVENT_LABEL" "$TITLE_MSG" "$AGY_SHOW_TYPE")"

ALLOW_FOCUS_FALLBACK="${AGY_NOTIFY_FOCUS_ONLY_FALLBACK:-${TMUX_NOTIFY_FOCUS_ONLY_FALLBACK:-1}}"
ALLOW_FALLBACK="${AGY_NOTIFY_FALLBACK_TARGET:-${TMUX_NOTIFY_FALLBACK_TARGET:-0}}"

TIMEOUT_MS="$TIMEOUT_MS_BASE"
TIMEOUT_MS_SOURCE="default"
if [ -n "${AGY_NOTIFY_TIMEOUT_MS_BY_EVENT:-}" ]; then
    TIMEOUT_MS_CANDIDATE=""
    TIMEOUT_MS_KEY=""
    if [ -n "$EVENT_LABEL" ]; then
        TIMEOUT_MS_CANDIDATE="$(lookup_kv_map "$EVENT_LABEL" "$AGY_NOTIFY_TIMEOUT_MS_BY_EVENT" 2>/dev/null || true)"
        [ -z "$TIMEOUT_MS_CANDIDATE" ] || TIMEOUT_MS_KEY="$EVENT_LABEL"
    fi
    if [ -z "$TIMEOUT_MS_CANDIDATE" ] && [ -n "$EVENT_NAME" ] && [ "$EVENT_NAME" != "$EVENT_LABEL" ]; then
        TIMEOUT_MS_CANDIDATE="$(lookup_kv_map "$EVENT_NAME" "$AGY_NOTIFY_TIMEOUT_MS_BY_EVENT" 2>/dev/null || true)"
        [ -z "$TIMEOUT_MS_CANDIDATE" ] || TIMEOUT_MS_KEY="$EVENT_NAME"
    fi
    if [ -n "$TIMEOUT_MS_CANDIDATE" ]; then
        if is_integer "$TIMEOUT_MS_CANDIDATE"; then
            TIMEOUT_MS="$TIMEOUT_MS_CANDIDATE"
            TIMEOUT_MS_SOURCE="event:$TIMEOUT_MS_KEY"
        else
            log_debug "invalid timeout for event '$TIMEOUT_MS_KEY': '$TIMEOUT_MS_CANDIDATE' (expected non-negative integer ms)"
        fi
    fi
fi

UI_OVERRIDE=""
UI_OVERRIDE_SOURCE="none"
if [ -n "${AGY_NOTIFY_UI_BY_EVENT:-}" ]; then
    UI_KEY=""
    if [ -n "$EVENT_LABEL" ]; then
        UI_OVERRIDE="$(lookup_kv_map "$EVENT_LABEL" "$AGY_NOTIFY_UI_BY_EVENT" 2>/dev/null || true)"
        [ -z "$UI_OVERRIDE" ] || UI_KEY="$EVENT_LABEL"
    fi
    if [ -z "$UI_OVERRIDE" ] && [ -n "$EVENT_NAME" ] && [ "$EVENT_NAME" != "$EVENT_LABEL" ]; then
        UI_OVERRIDE="$(lookup_kv_map "$EVENT_NAME" "$AGY_NOTIFY_UI_BY_EVENT" 2>/dev/null || true)"
        [ -z "$UI_OVERRIDE" ] || UI_KEY="$EVENT_NAME"
    fi
    if [ -n "$UI_OVERRIDE" ]; then
        if is_valid_ui "$UI_OVERRIDE"; then
            UI_OVERRIDE_SOURCE="event:$UI_KEY"
        else
            log_debug "invalid ui for event '$UI_KEY': '$UI_OVERRIDE' (expected notification|dialog)"
            UI_OVERRIDE=""
        fi
    fi
fi

if [ -z "$UI_OVERRIDE" ] && [ -n "${AGY_NOTIFY_UI:-}" ]; then
    if is_valid_ui "$AGY_NOTIFY_UI"; then
        UI_OVERRIDE="$AGY_NOTIFY_UI"
        UI_OVERRIDE_SOURCE="default"
    else
        log_debug "invalid AGY_NOTIFY_UI: '$AGY_NOTIFY_UI' (expected notification|dialog)"
    fi
fi

JUMP_SH="$(resolve_tmux_notify_jump_cmd "$SCRIPT_DIR")"
if ! is_executable_cmd "$JUMP_SH"; then
    log_debug "jump command not found/executable: $JUMP_SH"
    exit 0
fi

TARGET=""
if command -v tmux >/dev/null 2>&1; then
    if tmux_cmd list-sessions >/dev/null 2>&1; then
        TARGET="$(resolve_tmux_notify_target "$ALLOW_FALLBACK" "${PPID:-}" 2>/dev/null || true)"
    else
        log_debug "tmux server not running"
    fi
else
    log_debug "tmux not installed"
fi

if [ -n "$TARGET" ]; then
    args=(--target "$TARGET")
    MESSAGE="${MESSAGE:-Click to jump to tmux pane}"
elif is_truthy "$ALLOW_FOCUS_FALLBACK"; then
    args=(--focus-only)
    MESSAGE="${MESSAGE:-Click to focus terminal}"
else
    log_debug "no tmux target and focus-only fallback disabled"
    exit 0
fi

args+=(
    --title "$TITLE"
    --body "$MESSAGE"
    --detach
    --quiet
    --timeout "$TIMEOUT_MS"
    --max-title "$MAX_TITLE"
    --max-body "$MAX_BODY"
    --notify-kind "$NOTIFY_KIND"
    --notify-source "Agy"
)

if [ -n "$UI_OVERRIDE" ]; then
    args+=(--ui "$UI_OVERRIDE")
fi

if is_integer "${PPID:-}"; then
    args+=(--sender-pid "$PPID")
fi

bell_arg="$(tmux_notify_agent_bell_arg AGY)"
if [ -n "$bell_arg" ]; then
    args+=("$bell_arg")
fi

terminal_method="$(tmux_notify_agent_terminal_method AGY)"
if [ -n "$terminal_method" ]; then
    args+=(--terminal-method "$terminal_method")
fi

log_debug "jump_sh=$JUMP_SH event=$EVENT_NAME label=$EVENT_LABEL subtype=${EVENT_SUBTYPE:-} target=${TARGET:-} focus_only=$([ -z "$TARGET" ] && echo "1" || echo "0") timeout=$TIMEOUT_MS timeout_source=$TIMEOUT_MS_SOURCE ui_override=${UI_OVERRIDE:-} ui_source=$UI_OVERRIDE_SOURCE"
# Close fd 3 and stdin so detached notification processes never hold hook pipes open.
"$JUMP_SH" "${args[@]}" </dev/null 3>&- || log_debug "jump script exited non-zero"
