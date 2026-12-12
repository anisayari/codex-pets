#!/usr/bin/env bash
set -euo pipefail

PET="${PET:-}"
OWNER="${OWNER:-anisayari}"
REPO="${REPO:-codex-pets}"
BRANCH="${BRANCH:-main}"
BASE_URL="${BASE_URL:-https://raw.githubusercontent.com/$OWNER/$REPO/$BRANCH}"
LIST=0
ALL=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --list|-l)
      LIST=1
      ;;
    --all|-a)
      ALL=1
      ;;
    --pet)
      [[ "$#" -gt 1 && -n "$2" ]] || { echo "Missing pet id" >&2; exit 2; }
      shift
      PET="${1:-}"
      ;;
    --pet=*)
      PET="${1#*=}"
      [[ -n "$PET" ]] || { echo "Missing pet id" >&2; exit 2; }
      ;;
    --base-url=*)
      BASE_URL="${1#*=}"
      ;;
    -*)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
    *)
      PET="$1"
      ;;
  esac
  shift
done

BASE_URL="${BASE_URL%/}"
CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

REGISTRY="$TMP_DIR/pets.json"
download() {
  curl -fsSL --connect-timeout 10 --max-time 120 -o "$2" -- "$1"
}

download "$BASE_URL/pets.json" "$REGISTRY"

# Validate ids before passing them to a line-based shell loop.
if command -v jq >/dev/null 2>&1; then
  PET_IDS="$(jq -er '
    .pets | if type == "array" then . else error("Invalid pets list") end
    | map(.id | if type == "string" and test("^[A-Za-z0-9][A-Za-z0-9_-]{0,63}\\z")
                then . else error("Invalid pet id") end)
    | if length == (unique_by(ascii_downcase) | length)
      then .[] else error("Duplicate pet id") end
  ' "$REGISTRY")"
elif command -v python3 >/dev/null 2>&1; then
  PET_IDS="$(python3 - "$REGISTRY" <<'PYTHON'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    pets = json.load(source)["pets"]
if not isinstance(pets, list):
    sys.exit("Invalid pets list")
seen = set()
for pet in pets:
    identifier = pet["id"]
    if not isinstance(identifier, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}", identifier):
        sys.exit("Invalid pet id")
    if identifier.lower() in seen:
        sys.exit("Duplicate pet id")
    seen.add(identifier.lower())
    print(identifier)
PYTHON
)"
else
  echo "Install jq or Python 3 to read the pet registry." >&2
  exit 1
fi

if [[ -z "$PET_IDS" ]]; then
  echo "No pets found in registry: $BASE_URL/pets.json" >&2
  exit 1
fi

show_pets() {
  echo "Available Codex pets:"
  while IFS= read -r pet_id; do
    [[ -n "$pet_id" ]] && echo "  - $pet_id"
  done <<< "$PET_IDS"
}

choose_pet() {
  local count first choice index current i
  count="$(printf '%s\n' "$PET_IDS" | sed '/^$/d' | wc -l | tr -d ' ')"
  first="$(printf '%s\n' "$PET_IDS" | sed '/^$/d' | sed -n '1p')"

  if [[ "$count" == "1" ]]; then
    printf '%s\n' "$first"
    return
  fi

  show_pets >&2
  printf 'Choose a pet number or id: ' >&2
  if ! read -r choice </dev/tty; then
    echo "Use --pet <id> or --all for non-interactive installs." >&2
    exit 2
  fi

  if [[ "$choice" =~ ^[0-9]+$ ]]; then
    index=1
    while IFS= read -r current; do
      if [[ "$index" == "$choice" ]]; then
        printf '%s\n' "$current"
        return
      fi
      index=$((index + 1))
    done <<< "$PET_IDS"
  fi

  while IFS= read -r current; do
    if [[ "$current" == "$choice" ]]; then
      printf '%s\n' "$current"
      return
    fi
  done <<< "$PET_IDS"

  echo "Invalid pet: $choice" >&2
  exit 1
}

valid_metadata() {
  local file="$1" id="$2"
  if command -v jq >/dev/null 2>&1; then
    jq -es --arg id "$id" '
      length == 1 and (.[0] | type == "object" and .id == $id
        and (has("spritesheetPath") == false or .spritesheetPath == "spritesheet.webp"))
    ' "$file" >/dev/null 2>&1
  else
    python3 - "$file" "$id" <<'PYTHON'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8-sig") as source:
        pet = json.load(source)
except (OSError, ValueError):
    sys.exit(1)
sys.exit(not (
    isinstance(pet, dict) and pet.get("id") == sys.argv[2]
    and pet.get("spritesheetPath", "spritesheet.webp") == "spritesheet.webp"
))
PYTHON
  fi
}

valid_sheet() {
  # Check the RIFF size and first WebP chunk without decoding the image.
  local file="$1" size
  local -a header
  read -r -a header < <(LC_ALL=C od -An -N16 -tu1 "$file") || return 1
  [[ ${#header[@]} == 16 && ${header[*]:0:4} == "82 73 70 70" &&
     ${header[*]:8:7} == "87 69 66 80 86 80 56" && ${header[15]} =~ ^(32|76|88)$ ]] || return 1
  size="$(wc -c < "$file")"
  (( size >= 20 && size == 8 + header[4] + 256*header[5] + 65536*header[6] + 16777216*header[7] ))
}

# Keep staging and backups on the destination filesystem. Each move is a
# rename, even when the download directory is on another volume.
publish_pet() (
  local dest="$1" stage file ready=0
  mkdir -p -- "$dest"
  stage="$(mktemp -d "$dest/.install-XXXXXXXX")"
  cleanup_publish() {
    local status=$? failed=0
    trap - EXIT INT TERM HUP
    if ((ready)); then
      for file in spritesheet.webp pet.json; do
        [[ ! -e "$stage/$file" ]] || continue
        if [[ -f "$stage/old-$file" ]]; then
          mv -f -- "$stage/old-$file" "$dest/$file" || failed=1
        else
          rm -f -- "$dest/$file" || failed=1
        fi
      done
    fi
    if ((failed)); then
      echo "Restore failed. Recovery files kept in $stage" >&2
      exit 1
    fi
    rm -rf -- "$stage"
    exit "$status"
  }
  trap cleanup_publish EXIT
  trap 'exit 1' INT TERM HUP
  for file in spritesheet.webp pet.json; do
    cp -- "$TMP_DIR/$file" "$stage/$file"
    if [[ -f "$dest/$file" ]]; then
      cp -p -- "$dest/$file" "$stage/old-$file"
    fi
  done
  ready=1
  for file in spritesheet.webp pet.json; do
    mv -f -- "$stage/$file" "$dest/$file"
  done
  ready=0
)

install_pet() {
  local pet_id dest pet_url
  pet_id="$1"
  dest="$CODEX_DIR/pets/$pet_id"
  pet_url="$BASE_URL/pets/$pet_id"

  if [[ ! "$pet_id" =~ ^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$ ]] ||
     ! grep -Fxq -- "$pet_id" <<< "$PET_IDS"; then
    echo "Unknown pet id. Run with --list to see available pets." >&2
    exit 2
  fi
  if [[ -L "$CODEX_DIR/pets" || -L "$dest" ]]; then
    echo "Refusing to install through a symbolic link." >&2
    exit 1
  fi
  local file
  for file in pet.json spritesheet.webp; do
    if [[ -L "$dest/$file" || ( -e "$dest/$file" && ! -f "$dest/$file" ) ]]; then
      echo "Unsafe destination: $dest/$file" >&2
      exit 1
    fi
    download "$pet_url/$file" "$TMP_DIR/$file"
    [[ -s "$TMP_DIR/$file" ]] || { echo "Empty file: $file" >&2; exit 1; }
  done

  valid_metadata "$TMP_DIR/pet.json" "$pet_id" || { echo "Invalid pet metadata." >&2; exit 1; }
  valid_sheet "$TMP_DIR/spritesheet.webp" || { echo "Invalid WebP container." >&2; exit 1; }
  publish_pet "$dest"

  echo "Installed Codex pet '$pet_id' to: $dest"
}

if [[ "$LIST" == "1" ]]; then
  show_pets
  exit 0
fi

if [[ "$ALL" == "1" ]]; then
  while IFS= read -r pet_id; do
    [[ -n "$pet_id" ]] && install_pet "$pet_id"
  done <<< "$PET_IDS"
else
  if [[ -z "$PET" ]]; then
    PET="$(choose_pet)"
  fi

  install_pet "$PET"
fi

echo ""
echo "Reload Codex with Ctrl+K -> Force Reload Skills, or restart Codex."
echo "Then select the pet in Settings -> Appearance -> Pets."
