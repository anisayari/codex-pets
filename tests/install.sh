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
  printf 'RIFF\x10\0\0\0WEBPVP8L\x04\0\0\0%s!' "$pet" > "pets/$pet/spritesheet.webp"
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
dest="$CODEX_HOME/pets/one"
cp -R "$dest" original-one
printf 'local' > "$dest/notes"
check_unchanged() {
  cmp original-one/pet.json "$dest/pet.json"
  cmp original-one/spritesheet.webp "$dest/spritesheet.webp"
  [[ "$(cat "$dest/notes")" == local ]]
  ! compgen -G "$dest/.install-*" >/dev/null || exit 1
}

cp original-one/spritesheet.webp pets/one/spritesheet.webp
for invalid in '<html>error</html>' '{"id":"two"}' '{"id":"one","spritesheetPath":"bad"}' '[{"id":"one"}]'; do
  printf '%s' "$invalid" > pets/one/pet.json
  expect_failure --pet one
  check_unchanged
done
printf '{"id":"one","spritesheetPath":"spritesheet.webp"}' > pets/one/pet.json
for invalid in '<html>error</html>' 'RIFF\x10\0\0\0WEBPVP8L\x04\0\0\0xyz'; do
  printf '%b' "$invalid" > pets/one/spritesheet.webp
  expect_failure --pet one
  check_unchanged
done

# Fail exactly the second replacement, after the new sheet has been written.
cp pets/two/spritesheet.webp pets/one/spritesheet.webp
mkdir bin
export REAL_MV="$(command -v mv)"
cat > bin/mv <<'SH'
#!/usr/bin/env bash
if [[ "$* " == *"/one/pet.json " && ! -e failed-once ]]; then
  cmp "$CODEX_HOME/pets/one/spritesheet.webp" pets/one/spritesheet.webp || exit 99
  : > failed-once
  exit 1
fi
exec "$REAL_MV" "$@"
SH
chmod +x bin/mv
PATH="$root/bin:$PATH" expect_failure --pet one
[[ -e failed-once ]]
check_unchanged
rm -f failed-once "$dest/pet.json" "$dest/spritesheet.webp"
PATH="$root/bin:$PATH" expect_failure --pet one
[[ -e failed-once && ! -e "$dest/pet.json" && ! -e "$dest/spritesheet.webp" ]]
bash "$script" --pet one >/dev/null
cmp pets/one/pet.json "$dest/pet.json"
cmp pets/one/spritesheet.webp "$dest/spritesheet.webp"
[[ "$(cat "$dest/notes")" == local ]]
mv "$CODEX_HOME/pets/two" original
ln -s "$root/original" "$CODEX_HOME/pets/two"
expect_failure --pet=two
echo "Installer checks passed."
