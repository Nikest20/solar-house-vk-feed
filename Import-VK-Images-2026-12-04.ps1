# Solar House VK — pre-stage four owner-approved December 4–10 images.
# Does NOT publish to the community wall. Idempotent image import, no unsafe reupload.
param(
    [string]$Archive = (Join-Path $env:USERPROFILE 'Downloads\Solar_House_VK_04-10_Dec_2026_images.zip')
)
$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$originExpected = 'https://github.com/Nikest20/solar-house-vk-feed.git'
$origin = (& git -C $repo remote get-url origin).Trim()
if ($LASTEXITCODE -ne 0 -or $origin -ne $originExpected) {
    throw "Wrong Git origin: $origin"
}
if (-not (Test-Path -LiteralPath $Archive -PathType Leaf)) {
    throw "Archive not found: $Archive. Download the ZIP from ChatGPT into your Downloads folder."
}
$pending = @(& git -C $repo status --porcelain)
if ($LASTEXITCODE -ne 0 -or $pending.Count -gt 0) {
    throw 'Git checkout has local uncommitted changes. Review them before importing.'
}
$head = (& git -C $repo rev-parse HEAD).Trim()
$remote = (& git -C $repo rev-parse refs/remotes/origin/main).Trim()
if ($head -ne $remote) { throw 'Local HEAD is not origin/main. Run git pull --ff-only origin main first.' }

$configFile = Join-Path $repo 'publisher.local.json'
if (-not (Test-Path -LiteralPath $configFile)) { throw 'publisher.local.json is missing. Run Setup-VK-Staging.ps1 first.' }
$config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
if ([string]$config.group_id -ne '211038294' -or $config.staging_enabled -ne $true) {
    throw 'Photo staging is not enabled. Run Enable-VK-Staging.ps1 for the signed-in user.'
}

$entries = @(
    @{ name='2026-12-04-window-installation.jpg'; hash='15e97bf419c0228aaedbbf5c052c4dadf2d2241b8405c47141673ceb365f7195'; id='solar-house-window-installation-20261204' },
    @{ name='2026-12-06-technical-room.jpg'; hash='40156956614eeb5c109e5ef648f1894e514a023a43e0ba5e99199420801bbfcd'; id='solar-house-technical-room-20261206' },
    @{ name='2026-12-08-electrical-planning.jpg'; hash='dead74d75ac13ce2bd66ea1ce8f2ec9daed540937595b0a21bd6dc9dddb2fbe2'; id='solar-house-sockets-furniture-20261208' },
    @{ name='2026-12-10-hidden-works.jpg'; hash='ad8ae555822c7014eb61ac36d6fb73912e230b2b70835b730973c8707ccc4dbc'; id='solar-house-hidden-work-inspection-20261210' }
)

$tmp = Join-Path $env:TEMP ('SolarHouseVK-December-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
try {
    Expand-Archive -LiteralPath $Archive -DestinationPath $tmp -Force
    # Verify everything before copying, committing, or uploading.
    foreach ($entry in $entries) {
        $source = Join-Path $tmp $entry.name
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
            throw "Image missing from ZIP: $($entry.name)"
        }
        $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne $entry.hash) {
            throw "Wrong SHA256 for $($entry.name). ZIP not approved; do not upload."
        }
        $destination = Join-Path (Join-Path $repo 'media') $entry.name
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            $existing = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($existing -ne $entry.hash) {
                throw "A DIFFERENT image is already in media/: $($entry.name). Review before overwriting."
            }
        }
        $matches = Get-ChildItem (Join-Path $repo 'queue') -Filter '*.json' -File |
            Where-Object { (Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).id -eq $entry.id }
        if (@($matches).Count -ne 1) { throw "Expected one queue entry: $($entry.id)" }
        $post = Get-Content -LiteralPath $matches[0].FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($post.status -ne 'approved' -or $post.image -ne $entry.name -or
            $post.approved_image_sha256 -ne $entry.hash) {
            throw "Queue metadata mismatch for $($entry.id)."
        }
    }

    foreach ($entry in $entries) {
        Copy-Item -LiteralPath (Join-Path $tmp $entry.name) -Destination (Join-Path (Join-Path $repo 'media') $entry.name)
        & git -C $repo add -- ('media/' + $entry.name)
        if ($LASTEXITCODE -ne 0) { throw "Git add failed: $($entry.name)" }
    }
    $staged = @(& git -C $repo diff --cached --name-only)
    if ($LASTEXITCODE -ne 0) { throw 'Git diff failed.' }
    if ($staged.Count -gt 0) {
        & git -C $repo commit -m 'VK: install four approved December 4–10 illustrations'
        if ($LASTEXITCODE -ne 0) { throw 'Git commit failed.' }
        Write-Host 'Four images are committed locally. Pushing to GitHub...'
    } else {
        Write-Host 'Approved images were already present. No duplicate Git commit.'
    }
    & git -C $repo push origin main
    if ($LASTEXITCODE -ne 0) {
        throw 'Git push failed. Do NOT reupload photos; retry git push when network works.'
    }
    Write-Host 'All four illustrations are verified and available in GitHub.'

    # Stage ONLY the four selected posts, avoiding any unrelated interrupted upload.
    foreach ($entry in $entries) {
        Write-Host ""
        Write-Host "Preparing existing VK album attachment for $($entry.id)"
        $cmd = Join-Path $repo 'src\offline-stage.mjs'
        & node $cmd --mode stage --git-push --limit 1 --post-id $entry.id
        if ($LASTEXITCODE -ne 0) {
            throw "Pre-staging stopped for $($entry.id). Read diagnostic logs. Never restart an uncertain upload."
        }
    }
    Write-Host ""
    Write-Host 'COMPLETE: 4 approved posts have prepared community photos in the GitHub queue.'
    Write-Host 'No VK wall post was sent. The cloud scheduler will use the approved Moscow dates.'
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
}
