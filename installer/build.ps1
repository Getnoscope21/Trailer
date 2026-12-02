# Builds dist\Trailer.exe (the startup launcher) and dist\Trailer-Setup.exe (the
# installer) using the C# compiler that ships with Windows.
$ErrorActionPreference = 'Stop'
$csc = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$src = Join-Path $PSScriptRoot '..\install-locator'
$out = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Force $out | Out-Null

# 1. The launcher that Windows' startup entry points at
& $csc /nologo /target:winexe "/out:$out\Trailer.exe" "/win32icon:$src\trailer.ico" "$PSScriptRoot\Launcher.cs"
if ($LASTEXITCODE -ne 0) { throw 'Launcher build failed.' }

# 2. The installer, with everything embedded
& $csc /nologo /target:winexe "/out:$out\Trailer-Setup.exe" `
    /reference:System.Windows.Forms.dll `
    "/win32icon:$src\trailer.ico" `
    "/resource:$src\InstallLocator.ps1,InstallLocator.ps1" `
    "/resource:$src\Install.ps1,Install.ps1" `
    "/resource:$src\trailer.ico,trailer.ico" `
    "/resource:$out\Trailer.exe,Trailer.exe" `
    "$PSScriptRoot\Setup.cs"
if ($LASTEXITCODE -ne 0) { throw 'Setup build failed.' }
Write-Host "Built $out\Trailer-Setup.exe"
