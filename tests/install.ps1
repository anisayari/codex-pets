$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'install.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
$previousHome = $env:CODEX_HOME
$env:CODEX_HOME = Join-Path $root 'test home'
$dest = Join-Path (Join-Path $env:CODEX_HOME 'pets') 'one'
$sheet = Join-Path $dest 'spritesheet.webp'
$metadata = Join-Path $dest 'pet.json'
$fixture = @{failPublish = $false; failed = $false}

function Invoke-RestMethod {
  param([switch]$UseBasicParsing, $Uri)
  if ($Uri -cne 'offline://test/pets.json') { throw 'Unexpected registry request.' }
  return @{pets = @(@{id = 'one'})}
}

function Invoke-WebRequest {
  param([switch]$UseBasicParsing, $Uri, $OutFile, $TimeoutSec)
  switch ($Uri) {
    'offline://test/pets/one/spritesheet.webp' { [IO.File]::WriteAllBytes($OutFile, $fixture.bytes) }
    'offline://test/pets/one/pet.json' { [IO.File]::WriteAllText($OutFile, $fixture.json) }
    default { throw 'Unexpected download.' }
  }
}

function Move-Item {
  param($LiteralPath, $Destination, [switch]$Force)
  if ($fixture.failPublish -and $Destination -eq $metadata -and -not $fixture.failed) {
    if ([IO.File]::ReadAllBytes($sheet).Length -ne $fixture.bytes.Length) { throw 'Unexpected order.' }
    $fixture.failed = $true
    throw 'Synthetic replacement failure.'
  }
  Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
}

function Test-Rejection {
  param([string]$Expected)
  $rejected = $false
  try { & $scriptPath -BaseUrl 'offline://test' -Pet one } catch {
    if ($_.Exception.Message -cne $Expected) { throw }
    $rejected = $true
  }
  if (-not $rejected) { throw 'Installer accepted a failed update.' }
  if ([IO.File]::ReadAllText($sheet) -cne 'old sheet' -or
      [IO.File]::ReadAllText($metadata) -cne 'old metadata') {
    throw 'Installer left an inconsistent pair.'
  }
}

try {
  [IO.Directory]::CreateDirectory($dest) | Out-Null
  [IO.File]::WriteAllText($sheet, 'old sheet')
  [IO.File]::WriteAllText($metadata, 'old metadata')
  $validSheet = [Text.Encoding]::ASCII.GetBytes("RIFF`0`0`0`0WEBPVP8L`0`0`0`0test")
  $validSheet[4] = 16
  $validSheet[16] = 4
  $fixture.bytes = $validSheet
  foreach ($invalid in '<html>error</html>', '{"id":"two"}', '{"id":"one","spritesheetPath":"bad"}', '[{"id":"one"}]') {
    $fixture.json = $invalid
    Test-Rejection 'Invalid pet metadata.'
  }
  $fixture.json = '{"id":"one","spritesheetPath":"spritesheet.webp"}'
  $fixture.bytes = [Text.Encoding]::ASCII.GetBytes('<html>error</html>')
  Test-Rejection 'Invalid WebP container.'
  $fixture.bytes = $validSheet[0..22]
  Test-Rejection 'Invalid WebP container.'
  $fixture.bytes = $validSheet
  $fixture.failPublish = $true
  Test-Rejection 'Synthetic replacement failure.'
  if (-not $fixture.failed) { throw 'Missing replacement failure.' }
  [IO.File]::Delete($sheet)
  [IO.File]::Delete($metadata)
  $fixture.failed = $false
  try { & $scriptPath -BaseUrl 'offline://test' -Pet one } catch {
    if ($_.Exception.Message -cne 'Synthetic replacement failure.') { throw }
  }
  if (-not $fixture.failed -or (Get-ChildItem -LiteralPath $dest -Force)) { throw 'Partial fresh install.' }
  $fixture.failPublish = $false
  & $scriptPath -BaseUrl 'offline://test' -Pet one
  if ([IO.File]::ReadAllText($metadata) -cne $fixture.json -or
      [Convert]::ToBase64String([IO.File]::ReadAllBytes($sheet)) -cne [Convert]::ToBase64String($validSheet)) {
    throw 'Retry failed.'
  }
  Write-Host 'PowerShell installer checks passed.'
} finally {
  $env:CODEX_HOME = $previousHome
  if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
