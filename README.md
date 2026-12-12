# Codex Pets

One-command custom pet installer for the Codex desktop app.

## Pets

### Zoro

A fan-made chibi swordsman pet for Codex, with sword idle, dash, omni-direction movement, jump-combo, lost-direction, review, and failed animations.

![Zoro contact sheet](previews/zoro-contact-sheet.png)

Included files:

- `pets/zoro/pet.json`
- `pets/zoro/spritesheet.webp`

## Fast Install

### Windows PowerShell

Run this in PowerShell:

```powershell
irm https://raw.githubusercontent.com/anisayari/codex-pets/main/install.ps1 | iex
```

List available pets:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/anisayari/codex-pets/main/install.ps1))) -List
```

Install a specific pet:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/anisayari/codex-pets/main/install.ps1))) -Pet zoro
```

### macOS / Linux

The Bash installer uses curl and either jq or Python 3 to read the registry. Run this in a terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/anisayari/codex-pets/main/install.sh | bash
```

List available pets:

```bash
curl -fsSL https://raw.githubusercontent.com/anisayari/codex-pets/main/install.sh | bash -s -- --list
```

Install a specific pet:

```bash
curl -fsSL https://raw.githubusercontent.com/anisayari/codex-pets/main/install.sh | bash -s -- zoro
```

## How It Works

No localhost server or package manager is required. The installer:

1. Reads `pets.json` from this repo.
2. Downloads only the selected pet files.
3. Checks that the metadata matches the chosen id and that the WebP header
   and declared size match the download. This does not decode the image or
   verify the publisher.
4. Copies them into your local Codex pets folder:

   - Windows: `%USERPROFILE%\.codex\pets\<pet-id>`
   - macOS/Linux: `~/.codex/pets/<pet-id>`

5. You reload Codex and select the pet.

If replacing a file fails, the installer tries to restore the previous pair
and leaves unrelated files alone. If restoration fails too, it reports where
it kept the backups. Each pet is updated separately, so a failed update
during an all-pets install does not undo earlier successful updates.

## Add Another Pet

1. Add the pet package:

   - `pets/<pet-id>/pet.json`
   - `pets/<pet-id>/spritesheet.webp`

2. Add a registry entry. Use a unique id starting with a letter or digit,
   followed by up to 63 letters, digits, hyphens or underscores (ASCII).
   Avoid reserved Windows device names such as CON. Both installers use the
   two standard filenames under the matching pet folder. They download both
   before replacing an installed version and reject symlink destinations.
3. Push to `main`.

The same install commands will then be able to list and install the new pet.

## Manual Install

1. Create this folder:

   - Windows: `%USERPROFILE%\.codex\pets\zoro`
   - macOS/Linux: `~/.codex/pets/zoro`

2. Copy these files into that folder:

   - `pets/zoro/pet.json`
   - `pets/zoro/spritesheet.webp`

3. In Codex, reload pets:

   - `Ctrl+K` -> `Force Reload Skills`
   - or restart Codex

4. Open `Settings` -> `Appearance` -> `Pets`, then select `Zoro`.

## Notes

- This is an unofficial fan-made pet.
- It is not affiliated with or endorsed by OpenAI, Codex, One Piece, Shueisha, Toei Animation, or Eiichiro Oda.
- The installer only writes to your local Codex pets folder.

## Test the installer offline

Run `bash tests/install.sh` or `pwsh -NoProfile -File tests/install.ps1` from a checkout.
The tests use a temporary home and a local fixture registry. To install from
a checkout instead of downloading
from GitHub, run `BASE_URL="file://$PWD" bash install.sh --all`.
