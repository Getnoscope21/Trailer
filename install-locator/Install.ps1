param([switch]$Uninstall)

# Registers Install Locator to start with Windows and adds a right-click entry on
# .exe / .msi files. Per-user only (no admin needed). Use -Uninstall to remove.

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

$sh = New-Object -ComObject WScript.Shell
$lnk = $sh.CreateShortcut($startup)
$lnk.TargetPath = $ps
$lnk.Arguments = "$base -Mode Tray"
$lnk.WindowStyle = 7
$lnk.Save()

foreach ($v in $verbs) {
    New-Item $v -Force | Out-Null
    Set-ItemProperty $v -Name '(default)' -Value 'Find where this installs'
    New-Item "$v\command" -Force | Out-Null
    Set-ItemProperty "$v\command" -Name '(default)' -Value "`"$ps`" $base -Mode Find -Arg `"%1`""
}

Start-Process $ps -ArgumentList "$base -Mode Tray" -WindowStyle Hidden
Write-Host 'Installed. Look for the tray icon; right-click any .exe/.msi for "Find where this installs".'
