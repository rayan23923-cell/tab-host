# Windows version of build_web_ui.sh: builds the browser version of clinic-app and bundles it
# into the clinic-system server, which then serves it at http://<server-ip>:8080/.
# Run before building the server or the APK that carries it:
#   powershell -ExecutionPolicy Bypass -File clinic-app\tool\build_web_ui.ps1
$ErrorActionPreference = 'Stop'

$appDir = Resolve-Path (Join-Path $PSScriptRoot '..')
$dest = Join-Path $appDir '..\clinic-system\api\src\main\resources\webui'

Push-Location $appDir
try {
    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }
    # --no-web-resources-cdn: the page must load fully from the clinic server, with no internet.
    flutter build web --release --no-web-resources-cdn
    if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }

    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    Copy-Item -Recurse -Path (Join-Path $appDir 'build\web\*') -Destination $dest
    # Debug symbols and the renderers a default (JavaScript) build never loads: about half the size.
    Get-ChildItem -Path $dest -Recurse -Filter '*.symbols' | Remove-Item -Force
    Get-ChildItem -Path (Join-Path $dest 'canvaskit') -File |
        Where-Object { $_.Name -like 'skwasm*' -or $_.Name -like 'wimp*' } | Remove-Item -Force

    $size = (Get-ChildItem -Recurse $dest | Measure-Object -Property Length -Sum).Sum / 1MB
    Write-Host ("Web UI bundled into {0} ({1:N0} MB)" -f (Resolve-Path $dest), $size)
} finally {
    Pop-Location
}
