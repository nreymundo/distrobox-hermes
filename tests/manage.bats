setup() {
  manage=$BATS_TEST_DIRNAME/../manage
  export HOME=$BATS_TEST_TMPDIR/home HERMES_BOX_HOME=$BATS_TEST_TMPDIR/box
  export PATH=$BATS_TEST_TMPDIR:$PATH LOG=$BATS_TEST_TMPDIR/log
  launcher=$HOME/.local/bin/hermes
  mkdir -p "${launcher%/*}"
  cat >"$BATS_TEST_TMPDIR/distrobox" <<'EOF'
#!/bin/bash
echo "$HERMES_BOX_HOME $*" >> "$LOG"
case $* in
  *' bash '*/bootstrap)
    mkdir -p "$HERMES_BOX_HOME/.hermes"
    touch "$HERMES_BOX_HOME/.hermes/config.yaml"
    exit "${BOOT_STATUS:-0}" ;;
  *'config set model.default '*) exit "${SET_STATUS:-0}" ;;
  *'qdrant-memory init'*) exit "${INIT_STATUS:-0}" ;;
  *'--argjson dimensions '*) [[ -z ${JQ_STATUS:-} ]] || exit "$JQ_STATUS"; shift 4; exec "$@" ;;
  'enter --name hermes -- jq '*) shift 4; exec "$@" ;;
esac
EOF
  chmod +x "$BATS_TEST_TMPDIR/distrobox"
}

@test "rejects relative, root and host home aliases before calling distrobox" {
  ln -s "$HOME" "$BATS_TEST_TMPDIR/link"
  for path in relative / // /tmp/.. "$HOME" "$HOME/" "$HOME/." "$HOME/sub/.." "$BATS_TEST_TMPDIR/link" "$BATS_TEST_DIRNAME/../box"; do
    run env HERMES_BOX_HOME="$path" "$manage" plan
    [ "$status" -eq 2 ]
  done
  [ ! -e "$LOG" ]
}

@test "plan exports a canonical container path without creating it" {
  ln -s "$HOME" "$BATS_TEST_TMPDIR/link"
  HERMES_BOX_HOME=$BATS_TEST_TMPDIR/link/new/./ "$manage" plan
  grep -Fx "$HOME/new assemble create --file hermes.ini --dry-run" "$LOG"
  [ ! -e "$HOME/new" ]
}

@test "invalid commands and extra arguments return usage errors" {
  for args in unknown 'sync extra' 'check --bad' desktop 'desktop bad' 'desktop install extra' 'configure extra'; do
    read -ra argv <<<"$args"
    run "$manage" "${argv[@]}"
    [ "$status" -eq 2 ]
  done
  [ ! -e "$LOG" ]
}

@test "refuses conflicting launchers before assembling or bootstrapping" {
  echo unrelated >"$launcher"
  run "$manage" create
  [ "$status" -eq 1 ]
  [ "$(cat "$launcher")" = unrelated ]
  ln -sf missing "$launcher"
  run "$manage" rebuild
  [ "$status" -eq 1 ]
  [ ! -e "$LOG" ]
}

@test "sync retries interrupted bootstrap and partial configuration then preserves settings" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  run env BOOT_STATUS=7 "$manage" create
  [ "$status" -eq 7 ]
  run env SET_STATUS=8 "$manage" sync
  [ "$status" -eq 8 ]
  INFERENCE_MODEL=chosen "$manage" sync
  grep -F 'config set model.default chosen' "$LOG"
  grep -F 'config set image_gen.provider openai' "$LOG"
  grep -F 'config set memory.provider qdrant-memory' "$LOG"
  local entry json
  for entry in long:qwen4-long ds:deepseek41 mistral:mistral5 muse:muse15; do
    json="{\"model\":\"${entry#*:}\",\"provider\":\"custom\",\"base_url\":\"http://127.0.0.1:8080/v1\"}"
    grep -F "config set --force model_aliases.${entry%%:*} $json" "$LOG"
  done
  jq -e '.llm.mode == "inherit" and .embedding.provider == "openai-compatible" and .embedding.model == "embed" and .embedding.dimensions == 384 and .qdrant.mode == "embedded" and .schema_version == 1' \
    "$HERMES_BOX_HOME/.hermes/qdrant-memory.json"
  [ "$launcher" -ef "$BATS_TEST_DIRNAME/../hermes" ]
  : >"$LOG"
  "$manage" sync
  "$manage" rebuild
  grep -F 'assemble create --file hermes.ini --replace' "$LOG"
  run grep 'config set' "$LOG"
  [ "$status" -eq 1 ]
}

@test "existing configuration survives migration of a copied launcher" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  echo custom >"$HERMES_BOX_HOME/.hermes/config.yaml"
  cp "$BATS_TEST_DIRNAME/../hermes" "$launcher"
  "$manage" sync
  [ -L "$launcher" ]
  run grep 'config set' "$LOG"
  [ "$status" -eq 1 ]
  [ "$(cat "$HERMES_BOX_HOME/.hermes/config.yaml")" = custom ]
}

@test "configure reapplies the local setup without duplicating the embedding key" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  "$manage" configure
  "$manage" configure
  grep -F 'config set model.default qwen4' "$LOG"
  grep -F 'config set memory.provider qdrant-memory' "$LOG"
  [ "$(grep -c '^EMBEDDING_API_KEY=local$' "$HERMES_BOX_HOME/.hermes/.env")" = 1 ]
  [ "$(stat -c %a "$HERMES_BOX_HOME/.hermes/.env")" = 600 ]
}

@test "configure rejects a malformed embedding dimension before touching the memory wiring" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  MEMORY_EMBED_DIM=512 "$manage" configure
  cp "$HERMES_BOX_HOME/.hermes/qdrant-memory.json" "$BATS_TEST_TMPDIR/previous.json"
  : >"$LOG"
  run env MEMORY_EMBED_DIM=oops "$manage" configure
  [ "$status" -eq 2 ]
  [[ $output == *'MEMORY_EMBED_DIM must be a positive integer'* ]]
  cmp "$BATS_TEST_TMPDIR/previous.json" "$HERMES_BOX_HOME/.hermes/qdrant-memory.json"
  run grep -e 'config set memory.provider' -e 'qdrant-memory init' "$LOG"
  [ "$status" -eq 1 ]
}

@test "configure keeps the previous memory config when generating the new one fails" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  "$manage" configure
  cp "$HERMES_BOX_HOME/.hermes/qdrant-memory.json" "$BATS_TEST_TMPDIR/previous.json"
  run env JQ_STATUS=9 "$manage" configure
  [ "$status" -eq 9 ]
  cmp "$BATS_TEST_TMPDIR/previous.json" "$HERMES_BOX_HOME/.hermes/qdrant-memory.json"
  [[ $(ls -A "$HERMES_BOX_HOME/.hermes") != *'.qdrant-memory.'* ]]
}

@test "sync finishes a setup whose memory init failed and clears the pending marker" {
  pending=$HERMES_BOX_HOME/.hermes-config-pending
  run env INIT_STATUS=3 "$manage" sync
  [ "$status" -eq 3 ]
  [ -f "$pending" ]
  "$manage" sync
  [ ! -e "$pending" ]
}

@test "configure keeps a user-set embedding key and an unterminated last line" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  key=user-set
  printf 'export %s=%s\nOTHER_SETTING=keep' EMBEDDING_API_KEY "$key" >"$HERMES_BOX_HOME/.hermes/.env"
  "$manage" configure
  [ "$(grep -c 'EMBEDDING_API_KEY=' "$HERMES_BOX_HOME/.hermes/.env")" = 1 ]
  grep -Fx "export EMBEDDING_API_KEY=$key" "$HERMES_BOX_HOME/.hermes/.env"
  [ "$(tail -n1 "$HERMES_BOX_HOME/.hermes/.env")" = OTHER_SETTING=keep ]
}

@test "configure starts the embedding key on its own line after an unterminated last line" {
  mkdir -p "$HERMES_BOX_HOME/.hermes"
  printf 'OTHER_SETTING=keep' >"$HERMES_BOX_HOME/.hermes/.env"
  "$manage" configure
  grep -Fx 'OTHER_SETTING=keep' "$HERMES_BOX_HOME/.hermes/.env"
  grep -Fx 'EMBEDDING_API_KEY=local' "$HERMES_BOX_HOME/.hermes/.env"
}
