# Recover December 4-10 staging after a stale staging lock.
# No VK wall publication. Does not remove any upload state or retry uncertain uploads.
$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$expectedOrigin = 'https://github.com/Nikest20/solar-house-vk-feed.git'
$origin = (& git -C $repo remote get-url origin).Trim()
if ($LASTEXITCODE -ne 0 -or $origin -ne $expectedOrigin) {
    throw 'Wrong repository. Nothing changed.'
}
$changes = @(& git -C $repo status --porcelain)
if ($LASTEXITCODE -ne 0 -or $changes.Count -gt 0) {
    throw 'Local git changes found. Inspect them before staging; no VK upload attempted.'
}
$root = Join-Path $env:LOCALAPPDATA 'SolarHouseVkAuto'
$stateRoot = Join-Path $root 'photo-staging-state'
$lock = Join-Path $stateRoot '.stage-running.lock'
$items = @(
    @{ day='2026-12-04'; slug='window-installation'; id='solar-house-window-installation-20261204' },
    @{ day='2026-12-06'; slug='technical-room'; id='solar-house-technical-room-20261206' },
    @{ day='2026-12-08'; slug='electrical-planning'; id='solar-house-sockets-furniture-20261208' },
    @{ day='2026-12-10'; slug='hidden-works'; id='solar-house-hidden-work-inspection-20261210' }
)

function Get-ActiveStageProcesses {
    # Query the live OS process list. Do not equate any node.exe with the uploader.
    @(
        Get-CimInstance Win32_Process -ErrorAction Stop |
            Where-Object {
                ($_.Name -match '^(node|pwsh|powershell)(\\.exe)?$') -and
                ($_.CommandLine -match '(?i)(offline-stage|upload-vk-photo)\\.mjs|Sync-VK-Staging\\.ps1')
            }
    )
}

$active = @(Get-ActiveStageProcesses)
if ($active.Count -gt 0) {
    Write-Host 'An existing VK staging process is active:' -ForegroundColor Yellow
    $active | Select-Object ProcessId, Name, CommandLine | Format-List
    throw 'Do not delete the lock or start another upload until the running process exits.'
}

if (Test-Path -LiteralPath $lock -PathType Leaf) {
    $old = Get-Item -LiteralPath $lock
    $age = ((Get-Date).ToUniversalTime() - $old.LastWriteTimeUtc).TotalMinutes
    Write-Host ("Staging lock is {0:N1} minutes old." -f $age)
    if ($age -lt 15) {
        throw 'Lock is recent (less than 15 minutes). Leave it in place and inspect the running scheduled task.'
    }
    # Re-check immediately before cleanup, and refuse if the lock changed meanwhile.
    $activeAgain = @(Get-ActiveStageProcesses)
    if ($activeAgain.Count -gt 0) { throw 'A staging process started; keep the lock.' }
    $now = Get-Item -LiteralPath $lock -ErrorAction Stop
    if ($now.LastWriteTimeUtc -ne $old.LastWriteTimeUtc -or
        $now.Length -ne $old.Length) {
        throw 'Lock changed while checking; leave it in place.'
    }
    Remove-Item -LiteralPath $lock -Force -ErrorAction Stop
    Write-Host 'Removed old, inactive staging lock. Previous upload states were kept.'
} else {
    Write-Host 'No staging lock remains.'
}

foreach ($item in $items) {
    $queueFile = Join-Path (Join-Path $repo 'queue') ($item.day + '-' + $item.slug + '.json')
    $p = Get-Content -LiteralPath $queueFile -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
    if ($p.id -ne $item.id -or $p.status -ne 'approved') {
        throw "Unexpected or unapproved queue entry: $queueFile"
    }
    $imageFile = Join-Path (Join-Path $repo 'media') $p.image
    if (-not (Test-Path -LiteralPath $imageFile -PathType Leaf)) {
        throw "Image missing: $imageFile"
    }
    $actual = (Get-FileHash -LiteralPath $imageFile -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $p.approved_image_sha256) {
        throw "Approved image SHA256 mismatch: $imageFile"
    }
    $statePath = Join-Path $stateRoot ($item.id + '.json')
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        $state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
        if ($state.status -ne 'photo-uploaded') {
            # 'upload-attempted' means a prior upload may have reached VK.
            # Do NOT upload again; inspect album and recover its photo ID.
            throw "Existing upload has uncertain status '$($state.status)' for $($item.id); do NOT retry."
        }
    }
}

foreach ($item in $items) {
    Write-Host ""
    Write-Host "Preparing $($item.day): $($item.id)"
    & node (Join-Path $repo 'src\\offline-stage.mjs') --mode stage --git-push --limit 1 --post-id $item.id
    if ($LASTEXITCODE -ne 0) {
        throw "Staging stopped for $($item.id). Do not rerun without investigating its local state."
    }
}
Write-Host ""
Write-Host 'December 4-10 staging completed. No VK wall post sent.'
