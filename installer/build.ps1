# Builds dist\Trailer-Setup.exe using the C# compiler that ships with Windows.
$ErrorActionPreference = 'Stop'
$csc = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$src = Join-Path $PSScriptRoot '..\install-locator'
$out = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Force $out | Out-Null

& $csc /nologo /target:winexe "/out:$out\Trailer-Setup.exe" `
    /reference:System.Windows.Forms.dll `
    "/win32icon:$src\trailer.ico" `
    "/resource:$src\InstallLocator.ps1,InstallLocator.ps1" `
    "/resource:$src\Install.ps1,Install.ps1" `
    "/resource:$src\trailer.ico,trailer.ico" `
    "$PSScriptRoot\Setup.cs"
if ($LASTEXITCODE -ne 0) { throw 'Build failed.' }
Write-Host "Built $out\Trailer-Setup.exe"
