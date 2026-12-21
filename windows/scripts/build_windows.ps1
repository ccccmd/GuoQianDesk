$ErrorActionPreference = "Stop"

$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..\..")
Set-Location $RepoRoot

$VersionFile = Join-Path $RepoRoot "VERSION"
$Version = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { "2.3.0" }

$DistRoot = Join-Path $RepoRoot "dist"
$PublishDir = Join-Path $DistRoot "win-x64"
$SnapDir = Join-Path $DistRoot "win-snapshots"
$StageZipDir = Join-Path $DistRoot "GuoQianDesk-Windows-x64"
$ZipPath = Join-Path $DistRoot "GuoQianDesk-Windows-x64.zip"
$ShaPath = "$ZipPath.sha256"

if (Test-Path $PublishDir) { Remove-Item $PublishDir -Recurse -Force }
if (Test-Path $SnapDir) { Remove-Item $SnapDir -Recurse -Force }
if (Test-Path $StageZipDir) { Remove-Item $StageZipDir -Recurse -Force }
if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
if (Test-Path $ShaPath) { Remove-Item $ShaPath -Force }

New-Item -ItemType Directory -Force -Path $DistRoot | Out-Null

Write-Host "==> [1/5] Building GuoQianDesk Windows Solution (v$Version)..." -ForegroundColor Cyan
dotnet build "windows/GuoQianDesk.sln" -c Release -p:Version=$Version
if ($LASTEXITCODE -ne 0) { throw "dotnet build failed with exit code $LASTEXITCODE" }

Write-Host "==> [2/5] Running GuoQianDesk.Tests domain, SQLite WAL, DPAPI & Outbox sync test suite..." -ForegroundColor Cyan
dotnet run --project "windows/GuoQianDesk.Tests/GuoQianDesk.Tests.csproj" -c Release --no-build
if ($LASTEXITCODE -ne 0) { throw "GuoQianDesk.Tests failed with exit code $LASTEXITCODE" }

Write-Host "==> [3/5] Publishing self-contained single-file portable GuoQianDesk.exe (win-x64)..." -ForegroundColor Cyan
dotnet publish "windows/GuoQianDesk.Windows/GuoQianDesk.Windows.csproj" `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:EnableCompressionInSingleFile=true `
    -p:DebugType=none `
    -p:DebugSymbols=false `
    -p:Version=$Version `
    -o $PublishDir
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }

$ExePath = Join-Path $PublishDir "GuoQianDesk.exe"
if (-not (Test-Path $ExePath)) {
    throw "Published executable not found at $ExePath"
}

Write-Host "==> [4/5] Verifying WPF 4-stage window mechanics & rendering 2x Retina snapshots..." -ForegroundColor Cyan
$mechOut = Join-Path $DistRoot "mech-stdout.log"
$mechErr = Join-Path $DistRoot "mech-stderr.log"
$mechProc = Start-Process -FilePath $ExePath -ArgumentList "--verify-window-mechanics" -RedirectStandardOutput $mechOut -RedirectStandardError $mechErr -Wait -PassThru -NoNewWindow
if (Test-Path $mechOut) { Get-Content $mechOut | ForEach-Object { if ($_) { Write-Host "    $_" } } }
if ($mechProc.ExitCode -ne 0) {
    if (Test-Path $mechErr) { Get-Content $mechErr | ForEach-Object { Write-Host "    [ERR] $_" -ForegroundColor Red } }
    throw "Window mechanics verification failed with exit code $($mechProc.ExitCode)"
}

$snapOut = Join-Path $DistRoot "snap-stdout.log"
$snapErr = Join-Path $DistRoot "snap-stderr.log"
$snapProc = Start-Process -FilePath $ExePath -ArgumentList "`"--render-snapshots=$SnapDir`"" -RedirectStandardOutput $snapOut -RedirectStandardError $snapErr -Wait -PassThru -NoNewWindow
if (Test-Path $snapOut) { Get-Content $snapOut | ForEach-Object { if ($_) { Write-Host "    $_" } } }
if ($snapProc.ExitCode -ne 0) {
    if (Test-Path $snapErr) { Get-Content $snapErr | ForEach-Object { Write-Host "    [ERR] $_" -ForegroundColor Red } }
    throw "Headless WPF snapshot rendering failed with exit code $($snapProc.ExitCode)"
}
Remove-Item $mechOut, $mechErr, $snapOut, $snapErr -Force -ErrorAction SilentlyContinue

foreach ($name in @("win-compact-sticker.png", "win-expanded-folio.png", "win-ember-night.png", "win-incense-zen.png", "win-seal-cabinet.png", "win-ai-composer.png", "win-quadrant-countdown.png", "win-four-fruit-ateliers.png")) {
    $img = Join-Path $SnapDir $name
    if (-not (Test-Path $img)) { throw "Expected snapshot missing: $img" }
    $len = (Get-Item $img).Length
    if ($len -lt 10240) { throw "Snapshot $name appears suspiciously small ($len bytes)" }
    Write-Host "    Rendered $name ($([Math]::Round($len / 1KB, 1)) KB)" -ForegroundColor Green
}

Write-Host "==> [5/5] Packaging GuoQianDesk-Windows-x64.zip + SHA-256..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $StageZipDir | Out-Null
Copy-Item $ExePath -Destination (Join-Path $StageZipDir "GuoQianDesk.exe")
if (Test-Path "README.md") { Copy-Item "README.md" -Destination $StageZipDir }
if (Test-Path "LICENSE") { Copy-Item "LICENSE" -Destination $StageZipDir }

Compress-Archive -Path (Join-Path $StageZipDir "*") -DestinationPath $ZipPath -Force
$Hash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
"$Hash  GuoQianDesk-Windows-x64.zip" | Out-File -FilePath $ShaPath -Encoding ascii -NoNewline

$ZipMb = [Math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
Write-Host "==> Done! Packaged $ZipPath ($ZipMb MB) | SHA256: $Hash" -ForegroundColor Green
