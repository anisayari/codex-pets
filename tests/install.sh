#!/usr/bin/env bash
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/install.sh"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
cd "$root"
export CODEX_HOME="$root/test home" BASE_URL="file://$root" PET=""
mkdir -p pets/{one,two}

expect_failure() {
  if bash "$script" "$@" >/dev/null 2>&1; then
    echo "Expected failure: $*" >&2
    exit 1
  fi
}

for invalid in '../escape' 'with spaces' 'a\nb' '-leading' 'a/b'; do
  printf '{"pets":[{"id":"one"},{"id":"%s"}]}' "$invalid" > pets.json
  expect_failure --all
done
printf '{"pets":[{"id":"one"},{"id":"ONE"}]}' > pets.json
expect_failure --list
printf '{"pets":[{"id":"one"},{"id":"two"}]}' > pets.json
for pet in one two; do
  printf '{"id":"%s"}' "$pet" > "pets/$pet/pet.json"
  printf '%s-test' "$pet" > "pets/$pet/spritesheet.webp"
done

[[ "$(bash "$script" --list)" == $'Available Codex pets:\n  - one\n  - two' ]]
expect_failure --pet
expect_failure --pet=
expect_failure --pet unknown
expect_failure ../escape
[[ ! -e "$CODEX_HOME" ]]

bash "$script" --all >/dev/null
for pet in one two; do
  for file in pet.json spritesheet.webp; do
    cmp "pets/$pet/$file" "$CODEX_HOME/pets/$pet/$file"
  done
done
printf 'changed' > pets/one/pet.json
: > pets/one/spritesheet.webp
expect_failure --pet one
[[ "$(cat "$CODEX_HOME/pets/one/pet.json")" == '{"id":"one"}' ]]
[[ "$(cat "$CODEX_HOME/pets/one/spritesheet.webp")" == 'one-test' ]]
mv "$CODEX_HOME/pets/two" original
ln -s "$root/original" "$CODEX_HOME/pets/two"
expect_failure --pet=two
echo "Installer checks passed."
