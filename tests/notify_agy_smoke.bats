#!/usr/bin/env bats
# Smoke tests for the Antigravity CLI (agy) lifecycle hook integration.

load 'test_helper'

setup() {
    setup_temp_dir
    unset TMUX TMUX_PANE TMUX_NOTIFY_TMUX_SOCKET
    unset AGY_HOOKS_PATH AGY_NOTIFY_EVENTS AGY_NOTIFY_EXCLUDE_EVENTS
    unset AGY_NOTIFY_FOCUS_ONLY_FALLBACK AGY_NOTIFY_FALLBACK_TARGET
    unset AGY_NOTIFY_UI AGY_NOTIFY_UI_BY_EVENT
    unset AGY_NOTIFY_TIMEOUT_MS AGY_NOTIFY_TIMEOUT_MS_BY_EVENT
    unset AGY_NOTIFY_BELL AGY_NOTIFY_TERMINAL_METHOD
    unset AGY_NOTIFY_CLI_ONLY AGY_NOTIFY_DEBUG AGY_NOTIFY_DEBUG_LOG
    unset AGY_NOTIFY_STOP_REQUIRE_IDLE
    export HOME="$TEST_TEMP_DIR/home" TMUX_NOTIFY_CONFIG="$TEST_TEMP_DIR/absent-env"
    export TMUX_NOTIFY_FOCUS_ONLY_FALLBACK=1
    export TMUX_NOTIFY_FALLBACK_TARGET=0
    export AGY_NOTIFY_SHOW_EVENT_TYPE=1
    fake_bin="$TEST_TEMP_DIR/bin"
    mkdir -p "$fake_bin"
    export PATH="$fake_bin:$PATH"

    cat >"$fake_bin/tmux-notify-jump" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$CAPTURE_FILE"
printf 'should not leak to hook stdout\n'
exit 0
FAKE
    cat >"$fake_bin/tmux" <<'FAKE'
#!/usr/bin/env bash
exit 1
FAKE
    chmod +x "$fake_bin/tmux-notify-jump" "$fake_bin/tmux"
    export CAPTURE_FILE="$TEST_TEMP_DIR/captured_args"
    export TMUX_NOTIFY_JUMP_SH="$fake_bin/tmux-notify-jump"
}

teardown() {
    teardown_temp_dir
}

require_jq() {
    command -v jq >/dev/null || skip 'jq is not installed'
}

run_agy_hook() {
    local payload="$1"
    run "$PROJECT_ROOT/notify-agy.sh" <<<"$payload"
}

captured_args() {
    [ -f "$CAPTURE_FILE" ] || return 1
    cat "$CAPTURE_FILE"
}

@test "notify-agy.sh: Stop notifies on completion and outputs valid JSON" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","fullyIdle":true,"lastUserInput":"Fix the failing unit test","transcriptPath":"/home/user/.gemini/antigravity-cli/brain/abc/.system_generated/logs/transcript.jsonl"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *"--focus-only"* ]]
    [[ "$captured" == *"--detach"* ]]
    [[ "$captured" == *$'--notify-kind\ncomplete'* ]]
    [[ "$captured" == *$'--notify-source\nAgy'* ]]
    [[ "$captured" == *"Agy [Stop]: Response Complete"* ]]
    [[ "$captured" == *"Fix the failing unit test"* ]]
}

@test "notify-agy.sh: Stop without lastUserInput uses default click prompt" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *"Agy [Stop]: Response Complete"* ]]
    [[ "$captured" == *"Click to focus terminal"* ]]
}

@test "notify-agy.sh: Stop error and limit reasons use attention priority" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"ERROR","error":"Model request failed"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *$'--notify-kind\nattention'* ]]
    [[ "$captured" == *"Agy [Stop]: Turn Failed"* ]]
    [[ "$captured" == *"Model request failed"* ]]

    rm -f "$CAPTURE_FILE"
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"MAX_INVOCATIONS","lastUserInput":"Refactor module"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *$'--notify-kind\nattention'* ]]
    [[ "$captured" == *"Agy [Stop]: Turn Stopped (MAX_INVOCATIONS)"* ]]
    [[ "$captured" == *"Refactor module"* ]]
}

@test "notify-agy.sh: completion waits for fullyIdle unless disabled" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","fullyIdle":false}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]

    run_agy_hook '{"hookEventName":"Stop","terminationReason":"ERROR","error":"boom","fullyIdle":false}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [[ "$(captured_args)" == *"Agy [Stop]: Turn Failed"* ]]

    rm -f "$CAPTURE_FILE"
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"MAX_INVOCATIONS","fullyIdle":false}'

    [ "$status" -eq 0 ]
    [[ "$(captured_args)" == *"Agy [Stop]: Turn Stopped (MAX_INVOCATIONS)"* ]]

    rm -f "$CAPTURE_FILE"
    export AGY_NOTIFY_STOP_REQUIRE_IDLE=0
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","fullyIdle":false}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [[ "$(captured_args)" == *"Agy [Stop]: Response Complete"* ]]
}

@test "notify-agy.sh: Stop USER_CANCELED is skipped while emitting JSON" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"USER_CANCELED"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]
}

@test "notify-agy.sh: PreToolUse ask_question needs attention and returns allow" {
    require_jq
    run_agy_hook '{"hookEventName":"PreToolUse","toolCall":{"id":"toolu_01","name":"ask_question","args":{"questions":[{"question":"Which database should we use?","options":["Postgres","SQLite"]}]}}}'

    [ "$status" -eq 0 ]
    [ "$output" = '{"decision":"allow"}' ]
    captured="$(captured_args)"
    [[ "$captured" == *$'--notify-kind\nattention'* ]]
    [[ "$captured" == *"Agy [ask_question]: Input Needed"* ]]
    [[ "$captured" == *"Which database should we use?"* ]]
}

@test "notify-agy.sh: excluded PreToolUse still returns allow decision" {
    require_jq
    export AGY_NOTIFY_EXCLUDE_EVENTS='*'
    run_agy_hook '{"hookEventName":"PreToolUse","toolCall":{"id":"toolu_01","name":"ask_question","args":{}}}'

    [ "$status" -eq 0 ]
    [ "$output" = '{"decision":"allow"}' ]
    [ ! -f "$CAPTURE_FILE" ]
}

@test "notify-agy.sh: PreToolUse for other tools neither notifies nor approves" {
    require_jq
    run_agy_hook '{"hookEventName":"PreToolUse","toolCall":{"id":"toolu_02","name":"run_command","args":{"CommandLine":"rm -rf build"}}}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]

    run_agy_hook '{"hookEventName":"PreToolUse"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]
}

@test "notify-agy.sh: PostToolUse notifies only on error" {
    require_jq
    run_agy_hook '{"hookEventName":"PostToolUse","toolCall":{"name":"run_command"}}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]

    run_agy_hook '{"hookEventName":"PostToolUse","toolCall":{"name":"run_command"},"error":"exit status 1"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *$'--notify-kind\nattention'* ]]
    [[ "$captured" == *"Agy [PostToolUse]: run_command failed"* ]]
    [[ "$captured" == *"exit status 1"* ]]
}

@test "notify-agy.sh: skips non-CLI Antigravity surfaces unless AGY_NOTIFY_CLI_ONLY=0" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","transcriptPath":"/home/user/.gemini/antigravity/brain/id/.system_generated/logs/transcript.jsonl"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]

    run_agy_hook '{"hookEventName":"PreToolUse","toolCall":{"name":"ask_question"},"artifactDirectoryPath":"/home/user/.gemini/antigravity-ide/brain/id"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{"decision":"allow"}' ]
    [ ! -f "$CAPTURE_FILE" ]

    # Directories merely named antigravity outside .gemini are not App/IDE state.
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","transcriptPath":"/srv/antigravity/home/.gemini/antigravity-cli/brain/id/.system_generated/logs/transcript.jsonl","artifactDirectoryPath":"/work/antigravity-ide/artifacts"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ -f "$CAPTURE_FILE" ]
    rm -f "$CAPTURE_FILE"

    export AGY_NOTIFY_CLI_ONLY=0
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","transcriptPath":"/home/user/.gemini/antigravity/brain/id/.system_generated/logs/transcript.jsonl"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ -f "$CAPTURE_FILE" ]
}

@test "notify-agy.sh: forwards bell, terminal method, UI, and timeout overrides" {
    require_jq
    export AGY_NOTIFY_BELL=1
    export AGY_NOTIFY_TERMINAL_METHOD=osc777
    export AGY_NOTIFY_UI_BY_EVENT='ask_question:dialog,Stop:notification'
    export AGY_NOTIFY_TIMEOUT_MS_BY_EVENT='ask_question:5000,Stop:9000'

    run_agy_hook '{"hookEventName":"PreToolUse","toolCall":{"name":"ask_question","args":{"questions":[{"question":"Proceed?"}]}}}'

    [ "$status" -eq 0 ]
    [ "$output" = '{"decision":"allow"}' ]
    rg -qx -- '--bell' "$CAPTURE_FILE"
    rg -A1 -x -- '--terminal-method' "$CAPTURE_FILE" | rg -qx 'osc777'
    rg -A1 -x -- '--ui' "$CAPTURE_FILE" | rg -qx 'dialog'
    rg -A1 -x -- '--timeout' "$CAPTURE_FILE" | rg -qx '5000'
}

@test "notify-agy.sh: preserves multiline text and handles mistyped nested fields" {
    require_jq
    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL","toolCall":"not-an-object","lastUserInput":"Line 1\n  Line 2 \\path"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *$'Line 1\n  Line 2 \\path'* ]]

    rm -f "$CAPTURE_FILE"
    run_agy_hook '{"hookEventName":"PreToolUse","toolCall":{"name":"ask_question","args":{"questions":"not-an-array"}}}'
    [ "$status" -eq 0 ]
    [ "$output" = '{"decision":"allow"}' ]
    [[ "$(captured_args)" == *"Awaiting your answer"* ]]

    rm -f "$CAPTURE_FILE"
    export AGY_NOTIFY_EVENTS='SessionStart'
    run_agy_hook '{"hookEventName":"SessionStart","cwd":123,"conversationId":"conv-42"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [[ "$(captured_args)" == *"conv-42"* ]]
}

@test "notify-agy.sh: malformed, empty, and missing jq fail open with JSON" {
    require_jq
    run_agy_hook 'invalid JSON'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]

    run "$PROJECT_ROOT/notify-agy.sh" </dev/null
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]

    command() {
        if [ "$1" = -v ] && [ "$2" = jq ]; then
            return 1
        fi
        builtin command "$@"
    }
    export -f command
    run_agy_hook '{"hookEventName":"Stop"}'
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [ ! -f "$CAPTURE_FILE" ]
}

@test "notify-agy.sh: routes to originating tmux pane and socket" {
    require_jq
    export TMUX="$TEST_TEMP_DIR/tmux.sock,1234,0" TMUX_PANE='%15'
    cat >"$fake_bin/tmux" <<'FAKE'
#!/usr/bin/env bash
printf '%s|%s\n' "${TMUX_NOTIFY_TMUX_SOCKET:-}" "$*" >"$TMUX_CAPTURE_FILE"
[ "$1" = list-sessions ]
FAKE
    chmod +x "$fake_bin/tmux"
    export TMUX_CAPTURE_FILE="$TEST_TEMP_DIR/tmux-captured"

    run_agy_hook '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL"}'

    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    captured="$(captured_args)"
    [[ "$captured" == *$'--target\n%15'* ]]
    [[ "$captured" == *"Click to jump to tmux pane"* ]]
    [[ "$(cat "$TMUX_CAPTURE_FILE")" == "$TEST_TEMP_DIR/tmux.sock|list-sessions" ]]
}

@test "install.sh: configure-agy creates hooks.json, preserves other hooks, and is idempotent" {
    require_jq
    install_dir="$TEST_TEMP_DIR/install dir/bin"
    hooks_file="$HOME/.gemini/config/hooks.json"
    mkdir -p "$(dirname "$hooks_file")"
    printf '{"lint-checker":{"PostToolUse":[{"matcher":"run_command","hooks":[{"type":"command","command":"./lint.sh"}]}]}}\n' >"$hooks_file"

    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir" --copy --configure-agy

    [ "$status" -eq 0 ]
    [ -x "$install_dir/notify-agy.sh" ]
    [ -f "$hooks_file" ]
    wrapper_path="$(cd -P -- "$install_dir" && pwd -P)/notify-agy.sh"
    run jq -e --arg cmd "$wrapper_path" '
        ("exec " + ([$cmd] | @sh)) as $expected |
        has("lint-checker") and
        (.["tmux-notify-jump"].Stop | length) == 1 and
        .["tmux-notify-jump"].Stop[0].type == "command" and
        .["tmux-notify-jump"].Stop[0].command == $expected and
        .["tmux-notify-jump"].Stop[0].timeout == 10 and
        (.["tmux-notify-jump"].PreToolUse | length) == 1 and
        .["tmux-notify-jump"].PreToolUse[0].matcher == "ask_question" and
        .["tmux-notify-jump"].PreToolUse[0].hooks[0].command == $expected
    ' "$hooks_file"
    [ "$status" -eq 0 ]

    generated_cmd="$(jq -r '.["tmux-notify-jump"].Stop[0].command' "$hooks_file")"
    run sh -c 'printf "%s" "$1" | sh -c "$2"' _ \
        '{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL"}' "$generated_cmd"
    [ "$status" -eq 0 ]
    [ "$output" = '{}' ]
    [[ "$(captured_args)" == *"Agy [Stop]: Response Complete"* ]]

    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir" --copy --configure-agy
    [ "$status" -eq 0 ]
    [[ "$output" == *"already configured"* ]]
}

@test "install.sh: configure-agy resolves relative bindir despite CDPATH and supports uninstall" {
    require_jq
    work_dir="$TEST_TEMP_DIR/work dir"
    search_dir="$TEST_TEMP_DIR/search"
    hooks_file="$TEST_TEMP_DIR/custom/hooks.json"
    mkdir -p "$work_dir" "$search_dir/bin" "$(dirname "$hooks_file")"
    printf '{"other-hook":{"Stop":[{"type":"command","command":"true"}]}}\n' >"$hooks_file"
    cd "$work_dir"

    run env CDPATH="$search_dir" "$PROJECT_ROOT/install.sh" --bindir bin --copy \
        --configure-agy --agy-hooks-path "$hooks_file"

    [ "$status" -eq 0 ]
    [ -x "$work_dir/bin/notify-agy.sh" ]
    generated_cmd="$(jq -r '.["tmux-notify-jump"].PreToolUse[0].hooks[0].command' "$hooks_file")"
    cd "$TEST_TEMP_DIR"
    run sh -c "$generated_cmd" <<<'{"hookEventName":"PreToolUse","toolCall":{"name":"ask_question"}}'
    [ "$status" -eq 0 ]
    [ "$output" = '{"decision":"allow"}' ]
    [[ "$(captured_args)" == *"Agy [ask_question]: Input Needed"* ]]

    run "$PROJECT_ROOT/install.sh" --bindir "$work_dir/bin" --uninstall \
        --configure-agy --agy-hooks-path "$hooks_file"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Removed Antigravity CLI hooks"* ]]
    [ ! -e "$work_dir/bin/notify-agy.sh" ]
    run jq -e 'has("other-hook") and (has("tmux-notify-jump") | not)' "$hooks_file"
    [ "$status" -eq 0 ]
}

@test "install.sh: configure-agy preserves custom entry fields and rejects non-object entry" {
    require_jq
    install_dir_1="$TEST_TEMP_DIR/install1/bin"
    install_dir_2="$TEST_TEMP_DIR/install2/bin"
    hooks_file="$TEST_TEMP_DIR/agy/hooks.json"

    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir_1" --copy \
        --configure-agy --agy-hooks-path "$hooks_file"
    [ "$status" -eq 0 ]

    # User disables the hook and adds PostToolUse manually inside tmux-notify-jump.
    tmp_cfg="$TEST_TEMP_DIR/hooks.edited.json"
    jq '.["tmux-notify-jump"] += {"enabled": false, "PostToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "true"}]}]}' \
        "$hooks_file" >"$tmp_cfg"
    mv -f "$tmp_cfg" "$hooks_file"

    # Re-running with the same bindir is idempotent and keeps custom fields.
    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir_1" --copy \
        --configure-agy --agy-hooks-path "$hooks_file"
    [ "$status" -eq 0 ]
    [[ "$output" == *"already configured"* ]]

    # Re-running with a new bindir updates Stop/PreToolUse while preserving custom fields.
    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir_2" --copy \
        --configure-agy --agy-hooks-path "$hooks_file"
    [ "$status" -eq 0 ]
    wrapper_2="$(cd -P -- "$install_dir_2" && pwd -P)/notify-agy.sh"
    run jq -e --arg cmd "$wrapper_2" '
        ("exec " + ([$cmd] | @sh)) as $expected |
        .["tmux-notify-jump"].enabled == false and
        (.["tmux-notify-jump"].PostToolUse | length) == 1 and
        .["tmux-notify-jump"].Stop[0].command == $expected and
        .["tmux-notify-jump"].PreToolUse[0].hooks[0].command == $expected
    ' "$hooks_file"
    [ "$status" -eq 0 ]

    # Non-object tmux-notify-jump entry fails clearly without overwriting.
    printf '{"tmux-notify-jump":"unexpected"}\n' >"$hooks_file"
    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir_2" --copy \
        --configure-agy --agy-hooks-path "$hooks_file"
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not a JSON object"* ]]
    [ "$(cat "$hooks_file")" = '{"tmux-notify-jump":"unexpected"}' ]
}

@test "install.sh: configure-agy fails clearly on missing jq or invalid JSON" {
    minimal_bin="$TEST_TEMP_DIR/minimal-bin"
    install_dir="$TEST_TEMP_DIR/install/bin"
    hooks_file="$TEST_TEMP_DIR/agy/hooks.json"
    mkdir -p "$minimal_bin"
    ln -s "$(command -v bash)" "$minimal_bin/bash"
    ln -s "$(command -v dirname)" "$minimal_bin/dirname"

    run env PATH="$minimal_bin" "$PROJECT_ROOT/install.sh" --bindir "$install_dir" \
        --copy --configure-agy --agy-hooks-path "$hooks_file"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Install jq before using --configure-agy"* ]]
    [ ! -e "$install_dir" ]
    [ ! -e "$hooks_file" ]

    require_jq
    mkdir -p "$(dirname "$hooks_file")"
    printf 'not json\n' >"$hooks_file"
    run "$PROJECT_ROOT/install.sh" --bindir "$install_dir" --copy \
        --configure-agy --agy-hooks-path "$hooks_file"
    [ "$status" -eq 1 ]
    [[ "$output" == *"invalid JSON or non-object root"* ]]
    [ "$(cat "$hooks_file")" = 'not json' ]
}
