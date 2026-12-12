param(
  [string]$Pet = "",
  [switch]$All,
  [switch]$List,
  [string]$Owner = "anisayari",
  [string]$Repo = "codex-pets",
  [string]$Branch = "main",
  [string]$BaseUrl = ""
)

$ErrorActionPreference = "Stop"

function Get-CodexHome {
  if ($env:CODEX_HOME) {
    return $env:CODEX_HOME
  }

  if ($env:USERPROFILE) {
    return (Join-Path $env:USERPROFILE ".codex")
  }

  return (Join-Path $HOME ".codex")
}

function Get-RawBaseUrl {
  if (-not [string]::IsNullOrWhiteSpace($BaseUrl)) {
    return $BaseUrl.TrimEnd("/")
  }

  return "https://raw.githubusercontent.com/$Owner/$Repo/$Branch"
}

function Get-PetRegistry {
  param([string]$RawBaseUrl)

  $registryUrl = "$RawBaseUrl/pets.json"
  try {
    return Invoke-RestMethod -UseBasicParsing -Uri $registryUrl
  } catch {
    throw "Could not load pet registry from $registryUrl. $($_.Exception.Message)"
  }
}

function Get-Pets {
  param($Registry)

  if ($null -eq $Registry.pets) {
    throw "The registry does not contain a pets list."
  }

  if ($Registry.pets -isnot [array] -or $Registry.pets.Count -eq 0) {
    throw "Expected a non-empty pets list."
  }
  $seen = @{}
  foreach ($entry in $Registry.pets) {
    $id = $entry.id
    if ($id -isnot [string] -or $id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_-]{0,63}\z' -or
        $id -match '\A(CON|AUX|PRN|NUL|COM[1-9]|LPT[1-9])\z' -or $seen.ContainsKey($id)) {
      throw "Invalid or duplicate pet id."
    }
    $seen[$id] = $true
  }
  return @($Registry.pets)
}

function Show-Pets {
  param([object[]]$Pets)

  Write-Host "Available Codex pets:"
  for ($i = 0; $i -lt $Pets.Count; $i++) {
    $petInfo = $Pets[$i]
    Write-Host ("  {0}. {1} ({2})" -f ($i + 1), $petInfo.displayName, $petInfo.id)
    if ($petInfo.description) {
      Write-Host ("     {0}" -f $petInfo.description)
    }
  }
}

function Find-Pet {
  param(
    [object[]]$Pets,
    [string]$PetId
  )

  foreach ($petInfo in $Pets) {
    if ($petInfo.id -eq $PetId) {
      return $petInfo
    }
  }

  $available = ($Pets | ForEach-Object { $_.id }) -join ", "
  throw "Unknown pet '$PetId'. Available pets: $available"
}

function Select-PetId {
  param([object[]]$Pets)

  if ($Pets.Count -eq 1) {
    return $Pets[0].id
  }

  Show-Pets -Pets $Pets
  while ($true) {
    $choice = Read-Host "Choose a pet number or id"

    $number = 0
    if ([int]::TryParse($choice, [ref]$number)) {
      if ($number -ge 1 -and $number -le $Pets.Count) {
        return $Pets[$number - 1].id
      }
    }

    foreach ($petInfo in $Pets) {
      if ($petInfo.id -eq $choice) {
        return $petInfo.id
      }
    }

    Write-Host "Invalid choice. Try again."
  }
}

function Install-Pet {
  param(
    $PetInfo,
    [string]$RawBaseUrl,
    [string]$CodexHome
  )

  $petId = [string]$PetInfo.id
  $petsRoot = Join-Path $CodexHome "pets"
  $dest = Join-Path $petsRoot $petId
  $files = @("spritesheet.webp", "pet.json")
  foreach ($item in @($petsRoot, $dest, (Join-Path $dest $files[0]), (Join-Path $dest $files[1]))) {
    $existing = Get-Item -LiteralPath $item -Force -ErrorAction SilentlyContinue
    if ($existing -and ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
      throw "Refusing to install through a symbolic link or junction."
    }
  }

  # Both platforms install the same two known files. Registry fields cannot
  # override the output names or redirect a request to an arbitrary path.
  $stage = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString("N"))
  New-Item -ItemType Directory -Path $stage | Out-Null
  try {
    foreach ($file in $files) {
      if (Test-Path -LiteralPath (Join-Path $dest $file) -PathType Container) {
        throw "Expected a file at $dest\$file."
      }
      $outFile = Join-Path $stage $file
      Invoke-WebRequest -UseBasicParsing -Uri "$RawBaseUrl/pets/$petId/$file" -OutFile $outFile -TimeoutSec 120
      if ((Get-Item -LiteralPath $outFile).Length -eq 0) {
        throw "Empty file: $file"
      }
    }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    foreach ($file in $files) {
      Move-Item -LiteralPath (Join-Path $stage $file) -Destination (Join-Path $dest $file) -Force
    }
  } finally {
    Remove-Item -LiteralPath $stage -Recurse -Force
  }

  Write-Host "Installed Codex pet '$petId' to: $dest"
}

$rawBaseUrl = Get-RawBaseUrl
$registry = Get-PetRegistry -RawBaseUrl $rawBaseUrl
$pets = @(Get-Pets -Registry $registry)

if ($List) {
  Show-Pets -Pets $pets
  return
}

$codexHome = Get-CodexHome

if ($All) {
  foreach ($petInfo in $pets) {
    Install-Pet -PetInfo $petInfo -RawBaseUrl $rawBaseUrl -CodexHome $codexHome
  }
} else {
  if ([string]::IsNullOrWhiteSpace($Pet)) {
    $Pet = Select-PetId -Pets $pets
  }

  $selectedPet = Find-Pet -Pets $pets -PetId $Pet
  Install-Pet -PetInfo $selectedPet -RawBaseUrl $rawBaseUrl -CodexHome $codexHome
}

Write-Host ""
Write-Host "Reload Codex with Ctrl+K -> Force Reload Skills, or restart Codex."
Write-Host "Then select the pet in Settings -> Appearance -> Pets."
