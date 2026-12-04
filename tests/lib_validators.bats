#!/usr/bin/env bats
# Tests for validation functions: is_integer, is_truthy, is_pane_id

load 'test_helper'

setup() {
    setup_temp_dir
}

teardown() {
    teardown_temp_dir
}

@test "require_tool: logs a missing dependency in debug mode" {
    export TMUX_NOTIFY_DEBUG=1
    export TMUX_NOTIFY_DEBUG_LOG="$TEST_TEMP_DIR/debug.log"

    run require_tool "tmux-notify-jump-missing-test-tool"

    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing dependency: tmux-notify-jump-missing-test-tool"* ]]
    run rg -F 'Missing dependency: tmux-notify-jump-missing-test-tool' \
        "$TMUX_NOTIFY_DEBUG_LOG"
    [ "$status" -eq 0 ]
}

# =============================================================================
# is_integer() tests
# =============================================================================

@test "is_integer: positive integer returns success" {
    run is_integer "123"
    [ "$status" -eq 0 ]
}

@test "is_integer: zero returns success" {
    run is_integer "0"
    [ "$status" -eq 0 ]
}

@test "is_integer: empty string returns failure" {
    run is_integer ""
    [ "$status" -ne 0 ]
}

@test "is_integer: negative number returns failure (no minus sign support)" {
    run is_integer "-5"
    [ "$status" -ne 0 ]
}

@test "is_integer: leading zeros returns success" {
    run is_integer "007"
    [ "$status" -eq 0 ]
}

@test "is_integer: non-digit characters return failure" {
    run is_integer "12abc"
    [ "$status" -ne 0 ]
}

@test "is_integer: float returns failure" {
    run is_integer "3.14"
    [ "$status" -ne 0 ]
}

@test "is_integer: whitespace returns failure" {
    run is_integer " 42 "
    [ "$status" -ne 0 ]
}

@test "is_integer: unset variable returns failure" {
    unset MY_VAR
    run is_integer "${MY_VAR:-}"
    [ "$status" -ne 0 ]
}

# =============================================================================
# is_truthy() tests
# =============================================================================

@test "is_truthy: '1' returns success" {
    run is_truthy "1"
    [ "$status" -eq 0 ]
}

@test "is_truthy: 'true' returns success" {
    run is_truthy "true"
    [ "$status" -eq 0 ]
}

@test "is_truthy: 'TRUE' returns success" {
    run is_truthy "TRUE"
    [ "$status" -eq 0 ]
}

@test "is_truthy: 'yes' returns success" {
    run is_truthy "yes"
    [ "$status" -eq 0 ]
}

@test "is_truthy: 'YES' returns success" {
    run is_truthy "YES"
    [ "$status" -eq 0 ]
}

@test "is_truthy: 'on' returns success" {
    run is_truthy "on"
    [ "$status" -eq 0 ]
}

@test "is_truthy: 'ON' returns success" {
    run is_truthy "ON"
    [ "$status" -eq 0 ]
}

@test "is_truthy: '0' returns failure" {
    run is_truthy "0"
    [ "$status" -ne 0 ]
}

@test "is_truthy: 'false' returns failure" {
    run is_truthy "false"
    [ "$status" -ne 0 ]
}

@test "is_truthy: 'FALSE' returns failure" {
    run is_truthy "FALSE"
    [ "$status" -ne 0 ]
}

@test "is_truthy: empty string returns failure" {
    run is_truthy ""
    [ "$status" -ne 0 ]
}

@test "is_truthy: 'True' (mixed case) returns failure" {
    run is_truthy "True"
    [ "$status" -ne 0 ]
}

@test "is_truthy: random string returns failure" {
    run is_truthy "maybe"
    [ "$status" -ne 0 ]
}

# =============================================================================
# is_pane_id() tests
# =============================================================================

@test "is_pane_id: '%0' returns success" {
    run is_pane_id "%0"
    [ "$status" -eq 0 ]
}

@test "is_pane_id: '%1' returns success" {
    run is_pane_id "%1"
    [ "$status" -eq 0 ]
}

@test "is_pane_id: '%123' returns success" {
    run is_pane_id "%123"
    [ "$status" -eq 0 ]
}

@test "is_pane_id: '1' (without %) returns failure" {
    run is_pane_id "1"
    [ "$status" -ne 0 ]
}

@test "is_pane_id: empty string returns failure" {
    run is_pane_id ""
    [ "$status" -ne 0 ]
}

@test "is_pane_id: '%' alone returns failure" {
    run is_pane_id "%"
    [ "$status" -ne 0 ]
}

@test "is_pane_id: '%abc' returns failure" {
    run is_pane_id "%abc"
    [ "$status" -ne 0 ]
}

@test "is_pane_id: 'session:window.pane' format returns failure" {
    run is_pane_id "main:0.1"
    [ "$status" -ne 0 ]
}

# =============================================================================
# tmux_notify_tmux_key_is_valid() tests
# =============================================================================

@test "tmux_notify_tmux_key_is_valid: single letter returns success" {
    run tmux_notify_tmux_key_is_valid u
    [ "$status" -eq 0 ]
    run tmux_notify_tmux_key_is_valid N
    [ "$status" -eq 0 ]
}

@test "tmux_notify_tmux_key_is_valid: single digit returns success" {
    run tmux_notify_tmux_key_is_valid 5
    [ "$status" -eq 0 ]
}

@test "tmux_notify_tmux_key_is_valid: empty string returns failure" {
    run tmux_notify_tmux_key_is_valid ""
    [ "$status" -ne 0 ]
}

@test "tmux_notify_tmux_key_is_valid: no argument returns failure" {
    run tmux_notify_tmux_key_is_valid
    [ "$status" -ne 0 ]
}

@test "tmux_notify_tmux_key_is_valid: multiple characters return failure" {
    run tmux_notify_tmux_key_is_valid un
    [ "$status" -ne 0 ]
}

@test "tmux_notify_tmux_key_is_valid: modified key names return failure" {
    # Widening the accepted syntax is deliberate; until then these must fail
    # rather than bind a key name tmux cannot match in the prefix table.
    for key in C-n M-n F1 Space Enter; do
        run tmux_notify_tmux_key_is_valid "$key"
        [ "$status" -ne 0 ]
    done
}

@test "tmux_notify_tmux_key_is_valid: punctuation returns failure" {
    run tmux_notify_tmux_key_is_valid "-"
    [ "$status" -ne 0 ]
    run tmux_notify_tmux_key_is_valid "/"
    [ "$status" -ne 0 ]
}

# =============================================================================
# is_valid_ui() and lookup_kv_map() tests
# =============================================================================

@test "is_valid_ui: accepts notification and dialog only" {
    run is_valid_ui "notification"
    [ "$status" -eq 0 ]
    run is_valid_ui "dialog"
    [ "$status" -eq 0 ]
    run is_valid_ui ""
    [ "$status" -ne 0 ]
    run is_valid_ui "toast"
    [ "$status" -ne 0 ]
}

@test "lookup_kv_map: trims entries, ignores malformed items, and preserves colons in values" {
    run lookup_kv_map "ask_question" " , malformed , Stop : notification , ask_question : dialog , "
    [ "$status" -eq 0 ]
    [ "$output" = "dialog" ]

    run lookup_kv_map "url" "url:http://example.com:8080"
    [ "$status" -eq 0 ]
    [ "$output" = "http://example.com:8080" ]

    run lookup_kv_map "missing" "Stop:notification"
    [ "$status" -ne 0 ]
    [ -z "$output" ]
}

@test "lookup_kv_map: does not expand glob characters against files in cwd" {
    mkdir -p "$TEST_TEMP_DIR/globdir"
    touch "$TEST_TEMP_DIR/globdir/a:notification"
    cd "$TEST_TEMP_DIR/globdir"

    run lookup_kv_map "a" "*:notification,Stop:dialog"
    [ "$status" -ne 0 ]

    run lookup_kv_map "*" "*:notification,Stop:dialog"
    [ "$status" -eq 0 ]
    [ "$output" = "notification" ]
}
