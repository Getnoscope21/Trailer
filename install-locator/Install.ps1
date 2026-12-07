param(
    [switch]$Uninstall,
    [switch]$AutoStart,
    [switch]$NoAutoStart
)

# Registers the right-click entry on .exe / .msi files and starts the tray app.
# Asks whether to start with Windows (you can change it later from the tray menu).
# Per-user only (no admin needed). Use -Uninstall to remove everything.
# Exits with a non-zero code if something fails.

$ErrorActionPreference = 'Stop'

try {
    $script = Join-Path $PSScriptRoot 'InstallLocator.ps1'
    $startDir = [Environment]::GetFolderPath('Startup')
    # If Windows has no Startup folder, skip anything that needs it instead of failing.
    $startup = if ($startDir) { Join-Path $startDir 'Trailer.lnk' } else { $null }
    $legacyStartup = if ($startDir) { Join-Path $startDir 'Install Locator.lnk' } else { $null }
    $launcher = Join-Path $PSScriptRoot 'Trailer.exe'
    $verbName = 'TrailerFindInstall'
    $verbs = "HKCU:\Software\Classes\exefile\shell\$verbName",
             "HKCU:\Software\Classes\Msi.Package\shell\$verbName"
    # Older versions used a generic name. Remove those only if they are ours.
    $legacy = 'HKCU:\Software\Classes\exefile\shell\FindInstall',
              'HKCU:\Software\Classes\Msi.Package\shell\FindInstall'

    function Remove-LegacyVerbs {
        foreach ($k in $legacy) {
            if (-not (Test-Path "$k\command")) { continue }
            $cmd = (Get-ItemProperty "$k\command").'(default)'
            if ($cmd -and $cmd.IndexOf('InstallLocator.ps1', [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                Remove-Item $k -Recurse -ErrorAction SilentlyContinue
            }
        }
    }

    # The old startup shortcut name from earlier versions: remove it only if it is ours.
    function Remove-LegacyStartup {
        if (-not $legacyStartup -or -not (Test-Path -LiteralPath $legacyStartup)) { return }
        $args0 = (New-Object -ComObject WScript.Shell).CreateShortcut($legacyStartup).Arguments
        if ($args0 -like '*InstallLocator.ps1*') { Remove-Item -LiteralPath $legacyStartup -Force }
    }

    if ($Uninstall) {
        if ($startup) { Remove-Item -LiteralPath $startup -ErrorAction SilentlyContinue }
        Remove-LegacyStartup
        foreach ($v in $verbs) { Remove-Item $v -Recurse -ErrorAction SilentlyContinue }
        Remove-LegacyVerbs
        # Stop only the tray app that runs THIS copy of the script.
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and
                           $_.CommandLine.IndexOf($script, [StringComparison]::OrdinalIgnoreCase) -ge 0 } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Write-Host 'Trailer removed.'
        return
    }

    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $base = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""

    # Autostart: explicit switch wins, otherwise ask (default yes).
    $wantAuto = $true
    if ($NoAutoStart) { $wantAuto = $false }
    elseif (-not $AutoStart) {
        try {
            $answer = Read-Host 'Start Trailer automatically when Windows starts? [Y/n]'
            if ($answer -match '^\s*n') { $wantAuto = $false }
        } catch { }
    }

    Remove-LegacyStartup
    if ($wantAuto -and $startup) {
        $sh = New-Object -ComObject WScript.Shell
        $lnk = $sh.CreateShortcut($startup)
        if (Test-Path -LiteralPath $launcher) {
            # Task Manager's Startup tab shows the program's own name, so point at Trailer.exe.
            $lnk.TargetPath = $launcher
            $lnk.Arguments = ''
        } else {
            $lnk.TargetPath = $ps
            $lnk.Arguments = "$base -Mode Tray"
        }
        $lnk.WindowStyle = 7
        $lnk.Save()
    } elseif ($startup) {
        Remove-Item -LiteralPath $startup -ErrorAction SilentlyContinue
    }

    Remove-LegacyVerbs
    foreach ($v in $verbs) {
        New-Item $v -Force | Out-Null
        Set-ItemProperty $v -Name '(default)' -Value 'Find where this installs'
        New-Item "$v\command" -Force | Out-Null
        # Prefer Trailer.exe: it starts PowerShell with no console window flashing.
        $verbCmd = if (Test-Path -LiteralPath $launcher) { "`"$launcher`" Find `"%1`"" } else { "`"$ps`" $base -Mode Find -Arg `"%1`"" }
        Set-ItemProperty "$v\command" -Name '(default)' -Value $verbCmd
    }

    Start-Process $ps -ArgumentList "$base -Mode Tray" -WindowStyle Hidden
    $state = if ($wantAuto) { 'on' } else { 'off' }
    Write-Host "Installed. Start with Windows is $state (toggle it from the tray icon's right-click menu)."
    Write-Host 'Right-click any .exe/.msi for "Find where this installs".'
}
catch {
    Write-Error "Trailer setup failed: $($_.Exception.Message)"
    exit 1
}
