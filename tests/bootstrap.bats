setup() {
  export HOME=$BATS_TEST_TMPDIR/home CONTAINER_ID=hermes
  export HERMES_BOX_HOME=$HOME LOG=$BATS_TEST_TMPDIR/log
  export PATH=$BATS_TEST_TMPDIR:$PATH
  bootstrap=$BATS_TEST_TMPDIR/bootstrap
  sed 's|/\.dockerenv|$HOME/dockerenv|' "$BATS_TEST_DIRNAME/../bootstrap" >"$bootstrap"
  cp "$BATS_TEST_DIRNAME/../packages.txt" "$BATS_TEST_TMPDIR/"
  mkdir -p "$HOME/.local/bin"
  touch "$HOME/dockerenv"
  cat >"$BATS_TEST_TMPDIR/mock" <<'EOF'
#!/bin/bash
echo "${0##*/} $*" >> "$LOG"
case ${0##*/} in
  node) echo "${NODE_VERSION:-v24.0}" ;;
  git) exit "${GIT_STATUS:-0}" ;;
  sudo) if [[ $1 == mktemp ]]; then echo /mock/cache; fi ;;
  hermes) if [[ $1 == plugins && $2 == list ]]; then echo "${PLUGINS_LIST:-}"; fi ;;
esac
EOF
  chmod +x "$BATS_TEST_TMPDIR/mock"
  for tool in sudo node git uv curl; do
    ln -s mock "$BATS_TEST_TMPDIR/$tool"
  done
  ln -s "$BATS_TEST_TMPDIR/mock" "$HOME/.local/bin/hermes"
}

@test "bootstrap requires the intended container and home" {
  run env CONTAINER_ID=other bash "$bootstrap"
  [ "$status" -eq 1 ]
  run env HERMES_BOX_HOME=/other bash "$bootstrap"
  [ "$status" -eq 1 ]
  rm "$HOME/dockerenv"
  run bash "$bootstrap"
  [ "$status" -eq 1 ]
  [ ! -e "$LOG" ]
}

@test "bootstrap skips repository hooks and finishes installing Chromium" {
  bash "$bootstrap"
  grep -Fx 'git lfs install --skip-repo' "$LOG"
  grep -Fx 'hermes pm install chromium' "$LOG"
  grep -Fx 'sudo rm -rf -- /mock/cache' "$LOG"
}

@test "Git failure stops installation and cleans the apt cache" {
  run env GIT_STATUS=9 bash "$bootstrap"
  [ "$status" -eq 9 ]
  grep -Fx 'sudo rm -rf -- /mock/cache' "$LOG"
  run grep '^hermes ' "$LOG"
  [ "$status" -eq 1 ]
}

@test "fails when Node remains incompatible after setup" {
  run env NODE_VERSION=v18.0 bash "$bootstrap"
  [ "$status" -eq 1 ]
  [[ $output == *'Expected Node.js 24'* ]]
}

@test "enables a listed qdrant-memory plugin without installing it" {
  PLUGINS_LIST='enabled          catalog:community@62cf418f 0.7.3    qdrant-memory' bash "$bootstrap"
  grep -Fx 'hermes plugins enable qdrant-memory' "$LOG"
  run grep '^hermes plugins install' "$LOG"
  [ "$status" -eq 1 ]
}

@test "installs a missing qdrant-memory plugin even when another name contains it" {
  PLUGINS_LIST=$'enabled          bundled  1.0.0    browser-browser-use\nenabled          user     0.1.0    qdrant-memory-extra' \
    bash "$bootstrap"
  grep -Fx 'hermes plugins install --no-enable qdrant-memory' "$LOG"
  grep -Fx 'hermes plugins enable qdrant-memory' "$LOG"
}
