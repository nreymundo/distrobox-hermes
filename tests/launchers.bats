setup() {
  project=$BATS_TEST_DIRNAME/..
  export PATH=$BATS_TEST_TMPDIR:$PATH
  cat >"$BATS_TEST_TMPDIR/distrobox" <<'EOF'
#!/bin/sh
printf '<%s>\n' "$@"
exit 19
EOF
  chmod +x "$BATS_TEST_TMPDIR/distrobox"
  ln -s distrobox "$BATS_TEST_TMPDIR/distrobox-host-exec"
}

@test "Hermes forwards empty and spaced arguments and returns the container status" {
  run "$project/hermes" 'a b' '' '*'
  [ "$status" -eq 19 ]
  [ "$output" = $'<enter>\n<--name>\n<hermes>\n<-->\n</usr/local/bin/hermes>\n<a b>\n<>\n<*>' ]
}

@test "Docker forwards its arguments through host-exec" {
  sed 's|/usr/local/bin/host-exec|host-exec|' "$project/docker" >"$BATS_TEST_TMPDIR/docker"
  ln -s "$project/host-exec" "$BATS_TEST_TMPDIR/host-exec"
  cd "$BATS_TEST_TMPDIR"
  run sh ./docker run 'a b' ''
  [ "$status" -eq 19 ]
  [ "$output" = $'<docker>\n<run>\n<a b>\n<>' ]
}

@test "host-exec translates host mount paths and preserves command arguments" {
  sed 's|/run/host|$BATS_TEST_TMPDIR/host|g' "$project/host-exec" >"$BATS_TEST_TMPDIR/wrapper"
  export BATS_TEST_TMPDIR
  mkdir -p "$BATS_TEST_TMPDIR/host/tmp/a b"
  cd "$BATS_TEST_TMPDIR/host/tmp/a b"
  run sh "$BATS_TEST_TMPDIR/wrapper" echo 'x y'
  [ "$status" -eq 19 ]
  [[ $output == *$'<sh>\n</tmp/a b>\n<echo>\n<x y>' ]]
  cd "$BATS_TEST_TMPDIR/host"
  run sh "$BATS_TEST_TMPDIR/wrapper" pwd
  [ "$status" -eq 19 ]
  [[ $output == *$'<sh>\n</>\n<pwd>' ]]
}
