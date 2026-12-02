param(
    [switch]$Uninstall,
    [switch]$AutoStart,
    [switch]$NoAutoStart
)

# Registers the right-click entry on .exe / .msi files and starts the tray app.
# Asks whether to start with Windows (you can change it later from the tray menu).
# Per-user only (no admin needed). Use -Uninstall to remove everything.

$script = Join-Path $PSScriptRoot 'InstallLocator.ps1'
$startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'Install Locator.lnk'
$verbs = 'HKCU:\Software\Classes\exefile\shell\FindInstall',
         'HKCU:\Software\Classes\Msi.Package\shell\FindInstall'

if ($Uninstall) {
    Remove-Item $startup -ErrorAction SilentlyContinue
    foreach ($v in $verbs) { Remove-Item $v -Recurse -ErrorAction SilentlyContinue }
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.CommandLine -like '*InstallLocator.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    Write-Host 'Install Locator removed.'
    return
}

$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$base = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""

# Autostart: explicit switch wins, otherwise ask (default yes).
$wantAuto = $true
if ($NoAutoStart) { $wantAuto = $false }
elseif (-not $AutoStart) {
    try {
        $answer = Read-Host 'Start Install Locator automatically when Windows starts? [Y/n]'
        if ($answer -match '^\s*n') { $wantAuto = $false }
    } catch { }
}

if ($wantAuto) {
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut($startup)
    $lnk.TargetPath = $ps
    $lnk.Arguments = "$base -Mode Tray"
    $lnk.WindowStyle = 7
    $lnk.Save()
} else {
    Remove-Item $startup -ErrorAction SilentlyContinue
}

foreach ($v in $verbs) {
    New-Item $v -Force | Out-Null
    Set-ItemProperty $v -Name '(default)' -Value 'Find where this installs'
    New-Item "$v\command" -Force | Out-Null
    Set-ItemProperty "$v\command" -Name '(default)' -Value "`"$ps`" $base -Mode Find -Arg `"%1`""
}

Start-Process $ps -ArgumentList "$base -Mode Tray" -WindowStyle Hidden
$state = if ($wantAuto) { 'on' } else { 'off' }
Write-Host "Installed. Start with Windows is $state (toggle it from the tray icon's right-click menu)."
Write-Host 'Right-click any .exe/.msi for "Find where this installs".'
