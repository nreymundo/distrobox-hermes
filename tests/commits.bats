#!/usr/bin/env bats

setup() {
  tool="$BATS_TEST_DIRNAME/../tools/commits"
  local name
  while read -r name; do unset "$name"; done < <(git rev-parse --local-env-vars)
  export HOME="$BATS_TEST_TMPDIR" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  git init -q "$HOME/repo"
  cd "$HOME/repo" || return 1
  git config user.name Tester
  git config user.email test@example.org
  zero=$(git hash-object --stdin </dev/null)
  zero=${zero//?/0}
}

signing() {
  ssh-keygen -q -t ed25519 -N '' -f "$HOME/key"
  printf 'test@example.org %s\n' "$(cat "$HOME/key.pub")" >"$HOME/allowed"
  git config gpg.format ssh
  git config user.signingkey "$HOME/key"
  git config gpg.ssh.allowedSignersFile "$HOME/allowed"
  git config commit.gpgsign true
}

@test "message accepts optional scopes, breaking changes and Git comments" {
  for subject in 'fix: handle retries' 'feat!: drop API' 'refactor(cli)!: rename flag'; do
    printf '%s\n\nBREAKING CHANGE: use new flag\n# comment\n' "$subject" >msg
    "$tool" message msg
  done
}

@test "message rejects malformed subjects, bodies and breaking changes" {
  for text in '' 'other: no' 'fix(): no' 'fix:   ' 'feat!!: no' 'docs:no' \
    $'fix: subject\nbody' $'fix: subject\n\nBREAKING CHANGE:'; do
    printf '%s\n' "$text" >msg
    run "$tool" message msg
    [ "$status" -ne 0 ]
  done
}

@test "verify checks SSH trust against the external signer file" {
  signing
  git commit -qm 'feat: initial' --allow-empty
  "$tool" verify
  : >"$HOME/allowed"
  run "$tool" verify
  [ "$status" -ne 0 ]
  git config --unset gpg.ssh.allowedSignersFile
  run "$tool" verify
  [ "$status" -ne 0 ]
}

@test "verify distinguishes a single revision from a range containing a signed invalid message" {
  signing
  git commit -qm 'feat: initial' --allow-empty
  git commit -qm 'oops' --allow-empty
  git commit -qm 'fix: latest' --allow-empty
  "$tool" verify HEAD
  "$tool" verify HEAD~1..HEAD
  run "$tool" verify HEAD~2..HEAD
  [ "$status" -ne 0 ]
  [[ $output == *"$(git rev-parse HEAD~1)"* ]]
  run "$tool" verify missing..HEAD
  [ "$status" -ne 0 ]
}

@test "push checks every ref, including the root on initial pushes, and skips deletions" {
  signing
  git commit -qm 'feat: initial' --allow-empty --no-gpg-sign
  root=$(git rev-parse HEAD)
  git commit -qm 'fix: latest' --allow-empty
  tip=$(git rev-parse HEAD)
  update="refs/heads/main $tip refs/heads/main $root"
  "$tool" push <<<"$update"
  "$tool" push <<<"(delete) $zero refs/heads/old $root"
  run "$tool" push <<EOF
$update
refs/heads/new $tip refs/heads/new $zero
EOF
  [ "$status" -ne 0 ]
  [[ $output == *"$root"* ]]
}
