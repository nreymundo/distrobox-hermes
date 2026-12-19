setup() {
  export HOME=$BATS_TEST_TMPDIR/home DISTROBOX_HOST_HOME=$BATS_TEST_TMPDIR/host
  export HERMES_BOX_HOME=$HOME CONTAINER_ID=hermes XDG_RUNTIME_DIR=$BATS_TEST_TMPDIR
  export PATH=$BATS_TEST_TMPDIR:$PATH HERMES_HOME="$HOME/custom home"
  export IMAGE=$BATS_TEST_TMPDIR/image CLIENT=$BATS_TEST_TMPDIR/client
  root=$HOME/.local/share/hermes-conduit
  desktop=$DISTROBOX_HOST_HOME/.local/share/applications/hermes-conduit.desktop
  profile=$HOME/.config/hermes-conduit
  conduit=$BATS_TEST_TMPDIR/conduit
  sed 's|/usr/local/bin/hermes dashboard|mock-hermes dashboard|' "$BATS_TEST_DIRNAME/../conduit" >"$conduit"
  ln -s /bin/true "$BATS_TEST_TMPDIR/sudo"
  ln -s /bin/true "$BATS_TEST_TMPDIR/mock-hermes"
  cat >"$IMAGE" <<'EOF'
#!/bin/bash
mkdir squashfs-root
touch squashfs-root/conduit-desktop.png
cat > squashfs-root/conduit-desktop <<'APP'
#!/bin/bash
echo "$HERMES_HOME" > "$CLIENT"
if [[ ${START:-} ]]; then
  token=$HERMES_HOME/webapp/session-token
  [[ -s $token && $(stat -c %a "$token") == 600 ]] || exit 5
fi
exit "${CLIENT_STATUS:-0}"
APP
chmod +x squashfs-root/conduit-desktop
EOF
  cat >"$BATS_TEST_TMPDIR/curl" <<'EOF'
#!/bin/bash
case $* in
  *api.github.com*)
    sum=$(sha256sum "$IMAGE")
    printf '{"assets":[{"name":"Conduit-linux-x86_64.AppImage","browser_download_url":"image","digest":"sha256:%s"}]}\n' "${sum%% *}" ;;
  *'image -o '*) cp "$IMAGE" Conduit.AppImage ;;
  */api/status)
    if [[ ${START:-} && $* != *--retry* ]]; then exit 7; fi
    printf '{"hermes_home":"%s","auth_required":false}\n' "${SERVICE_HOME:-$HERMES_HOME}" ;;
  *) exit 2 ;;
esac
EOF
  printf '#!/bin/sh\necho x86_64\n' >"$BATS_TEST_TMPDIR/uname"
  chmod +x "$BATS_TEST_TMPDIR/"{curl,uname}
}

@test "rejects use outside the expected container" {
  run env CONTAINER_ID=other bash "$conduit" install
  [ "$status" -eq 1 ]
  [ ! -e "$root" ]
}

@test "install, update and removal preserve the desktop profile" {
  bash "$conduit" install
  [ -x "$root/launch" ]
  [ -f "$desktop" ]
  old=$(cat "$root/app/digest")
  echo '# new' >>"$IMAGE"
  bash "$conduit" update
  [ "$(cat "$root/app/digest")" != "$old" ]
  "$root/launch"
  [ "$(cat "$CLIENT")" = "$HERMES_HOME" ]
  bash "$conduit" remove
  [ ! -e "$desktop" ]
  [ ! -e "$root/launch" ]
  [ ! -e "$root/app" ]
  [ -f "$profile/connection.json" ]
}

@test "failed replacement rolls back and launch recovers an interrupted swap" {
  bash "$conduit" install
  old=$(cat "$root/app/digest")
  echo '# update' >>"$IMAGE"
  cat >"$BATS_TEST_TMPDIR/mv" <<'EOF'
#!/bin/bash
[[ $* != *squashfs-root* ]] || exit 4
exec /bin/mv "$@"
EOF
  chmod +x "$BATS_TEST_TMPDIR/mv"
  run bash "$conduit" update
  [ "$status" -eq 4 ]
  [ "$(cat "$root/app/digest")" = "$old" ]
  mv "$root/app" "$root/previous"
  "$root/launch"
  [ "$(cat "$CLIENT")" = "$HERMES_HOME" ]
}

@test "rejects a dashboard using a different Hermes home" {
  bash "$conduit" install
  run env SERVICE_HOME="$HOME/.hermes" bash "$conduit" launch
  [ "$status" -eq 1 ]
  [ ! -e "$CLIENT" ]
}

@test "temporary token is private and removed even when the client fails" {
  bash "$conduit" install
  run env START=yes CLIENT_STATUS=17 bash "$conduit" launch
  [ "$status" -eq 17 ]
  client_home=$(cat "$CLIENT")
  [[ $client_home == "$XDG_RUNTIME_DIR"/hermes-conduit.* ]]
  [ ! -e "$client_home" ]
}
