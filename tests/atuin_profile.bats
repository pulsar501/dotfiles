#!/usr/bin/env bats

setup() {
  export TEST_TMPDIR="$BATS_TEST_TMPDIR"
  export REPO_ROOT="$BATS_TEST_DIRNAME/.."
  export XDG_CONFIG_HOME="$REPO_ROOT/.config"
  export HOME="$TEST_TMPDIR/home"
  export XDG_DATA_HOME="$TEST_TMPDIR/data"
  export XDG_STATE_HOME="$TEST_TMPDIR/state"
  export XDG_CACHE_HOME="$TEST_TMPDIR/cache"
  export PATH="$TEST_TMPDIR/bin:$PATH"
  mkdir -p "$TEST_TMPDIR/bin" "$HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"

  cat >"$TEST_TMPDIR/bin/profile-command" <<'EOF'
#!/bin/sh
case "${0##*/}" in
  uname) printf '%s\n' "${UNAME_RESULT:-Linux}" ;;
  ifconfig) [ "${1:-}" = "-L" ] && [ "${2:-}" = "utun100" ] && [ "${IFCONFIG_UTUN100:-0}" = "1" ] ;;
  atuin) [ "${1:-}" = "init" ] && [ "${2:-}" = "zsh" ] ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$TEST_TMPDIR/bin/profile-command"

  for command in atuin brew flux ifconfig mise op starship uname zoxide; do
    ln -s profile-command "$TEST_TMPDIR/bin/$command"
  done
}

@test "autoload uses the default atuin profile" {
  run env UNAME_RESULT=Linux IFCONFIG_UTUN100=0 zsh -f -c "source '$REPO_ROOT/.config/zsh/.zshrc'; print -r -- \"\$__PROFILE|\$ATUIN_CONFIG_DIR|\$ATUIN_HOME\""

  [ "$status" -eq 0 ]
  [ "$output" = "0x6a6c70|$REPO_ROOT/.config/atuin/0x6a6c70|$XDG_DATA_HOME/atuin/0x6a6c70" ]
}

@test "autoload uses the VPN atuin profile" {
  run env UNAME_RESULT=Darwin IFCONFIG_UTUN100=1 zsh -f -c "source '$REPO_ROOT/.config/zsh/.zshrc'; print -r -- \"\$__PROFILE|\$ATUIN_CONFIG_DIR|\$ATUIN_HOME\""

  [ "$status" -eq 0 ]
  [ "$output" = "ottonova|$REPO_ROOT/.config/atuin/ottonova|$XDG_DATA_HOME/atuin/ottonova" ]
}

@test "autoload returns to the default atuin profile after VPN drop" {
  run env UNAME_RESULT=Darwin IFCONFIG_UTUN100=1 zsh -f -c "source '$REPO_ROOT/.config/zsh/.zshrc'; export IFCONFIG_UTUN100=0; _autoload_profile; print -r -- \"\$__PROFILE|\$ATUIN_CONFIG_DIR|\$ATUIN_HOME\""

  [ "$status" -eq 0 ]
  [ "$output" = "0x6a6c70|$REPO_ROOT/.config/atuin/0x6a6c70|$XDG_DATA_HOME/atuin/0x6a6c70" ]
}

@test "atuin profile stores are disjoint" {
  run bash -c "
    set -e
    private_home=\$(source '$XDG_CONFIG_HOME/private.env'; printf '%s' \"\$ATUIN_HOME\")
    work_home=\$(source '$XDG_CONFIG_HOME/work.env'; printf '%s' \"\$ATUIN_HOME\")
    private_conf=\$(source '$XDG_CONFIG_HOME/private.env'; printf '%s' \"\$ATUIN_CONFIG_DIR\")
    work_conf=\$(source '$XDG_CONFIG_HOME/work.env'; printf '%s' \"\$ATUIN_CONFIG_DIR\")
    [ -n \"\$private_home\" ] && [ -n \"\$work_home\" ] && [ -n \"\$private_conf\" ] && [ -n \"\$work_conf\" ]
    [ \"\$private_home\" != \"\$work_home\" ]
    [ \"\$private_conf\" != \"\$work_conf\" ]
    case \"\$private_home\" in \"\$work_home\"/*) exit 1;; esac
    case \"\$work_home\" in \"\$private_home\"/*) exit 1;; esac
  "

  [ "$status" -eq 0 ]
}

@test "work atuin profile never syncs" {
  run python3 -c 'import sys, tomllib; from pathlib import Path; base = Path(sys.argv[1]); work = tomllib.loads((base / "ottonova" / "config.toml").read_text()); private = tomllib.loads((base / "0x6a6c70" / "config.toml").read_text()); assert "sync_address" not in work; assert work.get("auto_sync") is False; assert private.get("sync_address")' "$REPO_ROOT/.config/atuin"

  [ "$status" -eq 0 ]
}

@test "atuin initializes after profile autoload registration" {
  zshrc="$REPO_ROOT/.config/zsh/.zshrc"
  autoload_line="$(grep -n '^[[:space:]]*_autoload_profile$' "$zshrc" | cut -d: -f1)"
  precmd_line="$(grep -nF 'precmd_functions+=(_fix_cursor _autoload_profile)' "$zshrc" | cut -d: -f1)"
  atuin_line="$(grep -nF 'eval "$(atuin init zsh)"' "$zshrc" | cut -d: -f1)"

  [ "$autoload_line" -lt "$atuin_line" ]
  [ "$precmd_line" -lt "$atuin_line" ]
}
