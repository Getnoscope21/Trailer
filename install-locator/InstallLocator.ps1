param(
    [ValidateSet('Tray', 'Search', 'Find', 'List', 'Setup', 'Installer', 'Watch')]
    [string]$Mode = 'Tray',
    [string]$Arg = ''
)

# Trailer: sits in the system tray, starts with Windows, tells you where newly
# installed apps went (and which installer file they came from), and lets you
# search installed apps by name.

$ErrorActionPreference = 'SilentlyContinue'

function Get-ExistingDir([string]$p) {
    if (-not $p) { return $null }
    $p = $p.Trim().Trim('"')
    # Normalise: forward slashes, trailing backslashes and relative paths all
    # break Explorer, so only accept a clean absolute path.
    try {
        if (-not [IO.Path]::IsPathRooted($p)) { return $null }
        $p = [IO.Path]::GetFullPath($p)
    } catch { return $null }
    if ($p.Length -gt 3) { $p = $p.TrimEnd('\') }
    if (Test-Path -LiteralPath $p -PathType Container) { return $p }
    if (Test-Path -LiteralPath $p -PathType Leaf) { return [IO.Path]::GetDirectoryName($p) }
    return $null
}

# Windows' own folders and installer caches are never "where the app is".
function Test-SystemDir([string]$d) {
    if (-not $d) { return $false }
    foreach ($root in $env:SystemRoot, (Join-Path $env:ProgramData 'Package Cache')) {
        if ($root -and ($d -ieq $root -or $d.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase))) { return $true }
    }
    return $false
}

function Resolve-Location($p) {
    $d = Get-ExistingDir $p.InstallLocation
    if ($d) { return $d }
    if ($p.DisplayIcon) {
        $icon = ($p.DisplayIcon -replace ',-?\d+$', '').Trim().Trim('"')
        $d = Get-ExistingDir $icon
        if ($d -and -not (Test-SystemDir $d)) { return $d }
    }
    if ($p.UninstallString) {
        $u = $p.UninstallString.Trim()
        $d = $null
        if ($u -match '^"([^"]+)"') { $d = Get-ExistingDir $Matches[1] }
        elseif ($u -match '^(.+?\.exe)') { $d = Get-ExistingDir $Matches[1] }
        if ($d -and -not (Test-SystemDir $d)) { return $d }
    }
    return $null
}

# Locations already worked out this session, so the 10-second timer doesn't
# hit the disk for every installed app each time.
$script:locCache = @{}

function Get-InstalledApps([switch]$Quick) {
    # -Quick reads only the registry (cheap enough to run on a timer).
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = @{}
    foreach ($p in (Get-ItemProperty $keys)) {
        if (-not $p.DisplayName -or $p.SystemComponent -eq 1) { continue }
        $loc = $null
        if ($Quick -and $script:locCache.ContainsKey($p.DisplayName) -and $script:locCache[$p.DisplayName]) {
            $loc = $script:locCache[$p.DisplayName]
        } else {
            $loc = Resolve-Location $p
            if ($Quick) { $script:locCache[$p.DisplayName] = $loc }
        }
        # Two entries with the same name: keep the one that has a folder.
        if ($apps.ContainsKey($p.DisplayName) -and $apps[$p.DisplayName].Location -and -not $loc) { continue }
        $apps[$p.DisplayName] = [pscustomobject]@{ Name = $p.DisplayName; Location = $loc }
    }
    if (-not $Quick) {
        # Fallback: apps that only have a Start Menu shortcut
        $shell = New-Object -ComObject WScript.Shell
        $menus = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs"
        foreach ($lnk in (Get-ChildItem $menus -Filter *.lnk -Recurse)) {
            $name = $lnk.BaseName
            if ($apps.ContainsKey($name)) { continue }
            $t = $shell.CreateShortcut($lnk.FullName).TargetPath
            $d = Get-ExistingDir $t
            if ($d) { $apps[$name] = [pscustomobject]@{ Name = $name; Location = $d } }
        }
    }
    $apps.Values | Sort-Object Name
}

function Open-Location($loc) {
    if (-not $loc -or -not (Test-Path -LiteralPath $loc)) { return }
    # A quoted drive root ("C:\") would swallow the closing quote, so leave it bare.
    if ($loc -match '^[A-Za-z]:\\$') { Start-Process explorer.exe -ArgumentList $loc }
    else { Start-Process explorer.exe -ArgumentList "`"$loc`"" }
}

function Get-SearchTermFromInstaller([string]$path) {
    $vi = (Get-Item -LiteralPath $path).VersionInfo
    $file = [IO.Path]::GetFileNameWithoutExtension($path)
    $term = $vi.ProductName
    if ([string]::IsNullOrWhiteSpace($term)) { $term = $vi.FileDescription }
    if ([string]::IsNullOrWhiteSpace($term)) { $term = $file }
    # Underscores count as word characters, so turn separators into spaces first.
    $clean = ($term -replace '[-_.]+', ' ')
    $clean = ($clean -replace '(?i)\b(setup|installer|install|x64|x86|amd64|arm64|64bit|32bit|win\d*|\d+(\.\d+)*)\b', '') -replace '\s+', ' '
    $clean = $clean.Trim()
    if (-not $clean) { $clean = ($file -replace '[-_.]+', ' ').Trim() }
    $clean
}

# ---- Finding the installer an app came from ----

# Folders where downloaded installers usually land: the Windows Downloads
# folder, the Desktop, and the download folder set in Chrome or Edge.
# (TRAILER_INSTALLER_DIRS overrides this; it exists for testing.)
function Get-InstallerDirs {
    if ($env:TRAILER_INSTALLER_DIRS) { return @($env:TRAILER_INSTALLER_DIRS -split ';' | Where-Object { $_ }) }
    $dirs = New-Object System.Collections.ArrayList
    $dl = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($dl) { [void]$dirs.Add([Environment]::ExpandEnvironmentVariables($dl)) }
    [void]$dirs.Add((Join-Path $env:USERPROFILE 'Downloads'))
    [void]$dirs.Add([Environment]::GetFolderPath('Desktop'))
    foreach ($prefs in "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Preferences",
                       "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Preferences") {
        try {
            if (-not (Test-Path -LiteralPath $prefs)) { continue }
            $fs = New-Object IO.FileStream($prefs, 'Open', 'Read', 'ReadWrite, Delete')
            try { $text = (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Close() }
            if ($text -match '"download"\s*:\s*\{[^{}]*?"default_directory"\s*:\s*"((?:[^"\\]|\\.)*)"') {
                [void]$dirs.Add([regex]::Unescape($Matches[1]))
            }
        } catch { }
    }
    @($dirs | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Sort-Object -Unique)
}

$StopWords = 'setup', 'installer', 'install', 'beta', 'alpha', 'preview', 'app', 'the', 'version', 'edition', 'x64', 'x86', 'win', 'windows', 'for', 'and'

function Get-NameTokens([string]$s) {
    @(($s.ToLower() -split '[^\p{L}\p{Nd}]+') | Where-Object { $_.Length -ge 2 -and $_ -notmatch '^\d+$' -and $StopWords -notcontains $_ })
}

# Returns the path of the recently downloaded installer that matches an app's
# name, or $null. A wrong answer is worse than none, so it needs a real match:
# the app's first word, or any longer word, must appear in the installer's name
# or its embedded product info.
function Find-Installer([string]$appName, [int]$Hours = 24) {
    $tokens = @(Get-NameTokens $appName)
    if ($tokens.Count -eq 0) { return $null }
    $since = (Get-Date).AddHours(-$Hours)
    $best = $null
    foreach ($dir in (Get-InstallerDirs)) {
        $files = Get-ChildItem -LiteralPath $dir -File -Force |
            Where-Object { $_.Extension -match '^\.(exe|msi|msix|msixbundle|appx)$' -and $_.LastWriteTime -ge $since }
        foreach ($f in $files) {
            # Skip OneDrive "online-only" placeholders: reading them would download the file.
            if ([int]$f.Attributes -band 0x400000) { continue }
            $vi = $f.VersionInfo
            # Whole words only (the company name is left out: "Microsoft" matches too much).
            $hay = (" $($f.BaseName) $($vi.ProductName) $($vi.FileDescription) ").ToLower() -replace '[^\p{L}\p{Nd}]+', ' '
            $hit = $false
            for ($i = 0; $i -lt $tokens.Count; $i++) {
                if ($hay.Contains(" $($tokens[$i]) ") -and ($i -eq 0 -or $tokens[$i].Length -ge 5)) { $hit = $true; break }
            }
            if ($hit -and (-not $best -or $f.LastWriteTime -gt $best.LastWriteTime)) { $best = $f }
        }
    }
    if ($best) { return $best.FullName }
    return $null
}

# ---- Watching for apps that never register with Windows ----

# Installers that skip the uninstall list (and portable apps unzipped into a
# program folder) still create a new folder in one of these places.
function Get-WatchDirs {
    if ($env:TRAILER_WATCH_DIRS) { return @($env:TRAILER_WATCH_DIRS -split ';' | Where-Object { $_ }) }
    @("$env:LOCALAPPDATA\Programs", $env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
}

$IgnoredFolders = '^(Common|Common Files|Windows .*|Microsoft.*|Internet Explorer|ModifiableWindowsApps|Reference Assemblies|dotnet|Uninstall Information|WindowsApps|WindowsPowerShell|MSBuild|Application Verifier.*)$'
$script:knownFolders = $null
$script:pendingFolders = @{}

function Get-FolderSnapshot {
    $h = @{}
    foreach ($d in (Get-WatchDirs)) {
        foreach ($c in (Get-ChildItem -LiteralPath $d -Directory -Force)) {
            if ($c.Name -notmatch $IgnoredFolders) { $h[$c.FullName] = $true }
        }
    }
    $h
}

# The first call records what is already there. After that, a new folder is
# announced only once it has settled (installers create folders early), is not
# empty, and does not belong to an app that registered with Windows.
function Invoke-FolderScan($apps, [double]$settleSeconds) {
    $snap = Get-FolderSnapshot
    if ($null -eq $script:knownFolders) { $script:knownFolders = $snap; return @() }
    # Forget folders that were deleted, so a reinstall to the same path is noticed.
    foreach ($path in @($script:knownFolders.Keys)) {
        if (-not $snap.ContainsKey($path)) { $script:knownFolders.Remove($path); $script:pendingFolders.Remove($path) }
    }
    foreach ($path in $snap.Keys) {
        if (-not $script:knownFolders.ContainsKey($path)) {
            $script:knownFolders[$path] = $true
            $script:pendingFolders[$path] = Get-Date
        }
    }
    $found = @()
    foreach ($path in @($script:pendingFolders.Keys)) {
        if (((Get-Date) - $script:pendingFolders[$path]).TotalSeconds -lt $settleSeconds) { continue }
        # A folder that is still empty stays pending: a slow installer may fill it later.
        if (-not (Get-ChildItem -LiteralPath $path -Force | Select-Object -First 1)) { continue }
        $script:pendingFolders.Remove($path)
        $covered = @($apps | Where-Object { $_.Location -and ($_.Location -ieq $path -or $_.Location.StartsWith($path + '\', [StringComparison]::OrdinalIgnoreCase)) })
        if ($covered.Count -gt 0) { continue }
        $found += [pscustomobject]@{ Name = (Split-Path -Leaf $path); Location = $path; Portable = $true }
    }
    return $found
}

# ---- Recent Installs folder, Library, autostart ----

$ShortcutPrefix = 'Install folder of '
$MarkerName = '.trailer'

# True if the folder is empty or holds nothing but shortcuts Trailer made.
function Test-OurShortcutsOnly([string]$dir) {
    $items = @(Get-ChildItem -LiteralPath $dir -Force)
    if ($items.Count -eq 0) { return $true }
    $sh = New-Object -ComObject WScript.Shell
    foreach ($i in $items) {
        if ($i.Name -eq $MarkerName -or $i.Name -eq 'desktop.ini') { continue }
        if ($i.Extension -ne '.lnk' -or -not $sh.CreateShortcut($i.FullName).Description.StartsWith($ShortcutPrefix)) { return $false }
    }
    return $true
}

# Never write into a folder that belongs to someone else: if "Recent Installs"
# already exists with other files in it, use "Trailer Recent Installs" instead.
function Get-RecentDir {
    $base = Join-Path $env:USERPROFILE 'Recent Installs'
    $alt = Join-Path $env:USERPROFILE 'Trailer Recent Installs'
    foreach ($d in $base, $alt) { if (Test-Path -LiteralPath (Join-Path $d $MarkerName)) { return $d } }
    if (-not (Test-Path -LiteralPath $base)) { return $base }
    if (Test-OurShortcutsOnly $base) { return $base }
    return $alt
}

$RecentDir = Get-RecentDir

function Initialize-RecentFolder {
    New-Item -ItemType Directory -Path $RecentDir -Force | Out-Null
    $marker = Join-Path $RecentDir $MarkerName
    if (-not (Test-Path -LiteralPath $marker)) {
        New-Item -ItemType File -Path $marker -Force | Out-Null
        (Get-Item -LiteralPath $marker -Force).Attributes = 'Hidden'
    }
    Initialize-RecentLibrary
}

function Initialize-RecentLibrary {
    # A Windows Library shows in the Explorer sidebar under "Libraries".
    $libDir = Join-Path $env:APPDATA 'Microsoft\Windows\Libraries'
    $lib = Join-Path $libDir 'Recent Installs.library-ms'
    if ((Test-Path -LiteralPath $lib) -or -not (Test-Path -LiteralPath $libDir)) { return }
    $url = [Security.SecurityElement]::Escape($RecentDir)
    $xml = @"
<?xml version="1.0" encoding="UTF-8"?>
<libraryDescription xmlns="http://schemas.microsoft.com/windows/2009/library">
  <name>Recent Installs</name>
  <version>6</version>
  <isLibraryPinned>true</isLibraryPinned>
  <iconReference>imageres.dll,-1002</iconReference>
  <templateInfo>
    <folderType>{7d49d726-3c21-4f05-99aa-fdc2c9474656}</folderType>
  </templateInfo>
  <searchConnectorDescriptionList>
    <searchConnectorDescription>
      <isDefaultSaveLocation>true</isDefaultSaveLocation>
      <isSupported>true</isSupported>
      <simpleLocation>
        <url>$url</url>
      </simpleLocation>
    </searchConnectorDescription>
  </searchConnectorDescriptionList>
</libraryDescription>
"@
    [IO.File]::WriteAllText($lib, $xml, (New-Object Text.UTF8Encoding $false))
}

$StartupDir = [Environment]::GetFolderPath('Startup')
$StartupLink = Join-Path $StartupDir 'Trailer.lnk'
$LegacyStartupLink = Join-Path $StartupDir 'Install Locator.lnk'

function Get-AutoStart { Test-Path -LiteralPath $StartupLink }

function Set-AutoStart([bool]$on) {
    $sh = New-Object -ComObject WScript.Shell
    # The old shortcut name from earlier versions: remove it only if it is ours.
    if ((Test-Path -LiteralPath $LegacyStartupLink) -and $sh.CreateShortcut($LegacyStartupLink).Arguments -like '*InstallLocator.ps1*') {
        Remove-Item -LiteralPath $LegacyStartupLink -Force
    }
    if (-not $on) { Remove-Item -LiteralPath $StartupLink -Force; return }
    $launcher = Join-Path $PSScriptRoot 'Trailer.exe'
    $lnk = $sh.CreateShortcut($StartupLink)
    if (Test-Path -LiteralPath $launcher) {
        # Task Manager's Startup tab shows the program's own name, so point at Trailer.exe.
        $lnk.TargetPath = $launcher
        $lnk.Arguments = ''
    } else {
        $lnk.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Mode Tray"
    }
    $lnk.WindowStyle = 7
    $lnk.Save()
}

function Add-RecentShortcut($app, [string]$installer) {
    if (-not $app.Location) { return }
    $name = ($app.Name -replace '[\\/:*?"<>|\x00-\x1f]', '_').Trim(' .')
    if ($name.Length -gt 100) { $name = $name.Substring(0, 100).Trim(' .') }
    if (-not $name) { $name = 'App' }
    if (-not (Test-Path -LiteralPath $RecentDir)) { Initialize-RecentFolder }
    $sh = New-Object -ComObject WScript.Shell
    $file = Join-Path $RecentDir "$name.lnk"
    # Never overwrite a shortcut that isn't ours.
    if ((Test-Path -LiteralPath $file) -and -not $sh.CreateShortcut($file).Description.StartsWith($ShortcutPrefix)) {
        $file = Join-Path $RecentDir "$name (Trailer).lnk"
    }
    $lnk = $sh.CreateShortcut($file)
    $lnk.TargetPath = $app.Location
    $desc = "$ShortcutPrefix$($app.Name)"
    if ($installer) { $desc += " | Installer: $installer" }
    $lnk.Description = $desc.Substring(0, [Math]::Min(250, $desc.Length))
    $lnk.Save()
    # Keep only the newest 25 of OUR shortcuts; never touch anything else.
    Get-ChildItem -LiteralPath $RecentDir -Filter *.lnk |
        Where-Object { $sh.CreateShortcut($_.FullName).Description.StartsWith($ShortcutPrefix) } |
        Sort-Object LastWriteTime -Descending | Select-Object -Skip 25 | Remove-Item -Force
}

if ($Mode -eq 'Setup') {
    Initialize-RecentFolder
    if ($Arg) { Get-InstalledApps | Where-Object { $_.Name.IndexOf($Arg, [StringComparison]::OrdinalIgnoreCase) -ge 0 } | ForEach-Object { Add-RecentShortcut $_ } }
    Get-ChildItem -LiteralPath $RecentDir | Select-Object Name | Out-String
    return
}

if ($Mode -eq 'List') {
    Get-InstalledApps | Where-Object { $_.Name.IndexOf($Arg, [StringComparison]::OrdinalIgnoreCase) -ge 0 } | Format-Table -AutoSize -Wrap
    return
}

if ($Mode -eq 'Installer') {
    # Print the installer file Trailer would match to an app name (looks back 30 days).
    $found = Find-Installer $Arg (24 * 30)
    if ($found) { $found } else { '(no matching installer found)' }
    return
}

if ($Mode -eq 'Watch') {
    # Headless run of the new-folder watcher, for testing: Watch <seconds>.
    $settle = if ($env:TRAILER_SETTLE_SECONDS) { [double]$env:TRAILER_SETTLE_SECONDS } else { 180 }
    $secs = 0; [void][int]::TryParse($Arg, [ref]$secs); if ($secs -le 0) { $secs = 15 }
    $end = (Get-Date).AddSeconds($secs)
    while ((Get-Date) -lt $end) {
        foreach ($f in (Invoke-FolderScan @(Get-InstalledApps -Quick) $settle)) { "DETECTED: $($f.Name) -> $($f.Location)" }
        Start-Sleep -Seconds 2
    }
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# Sample data for the README screenshot (TRAILER_DEMO=1). Never shows real apps.
function Get-DemoApps {
    @(
        @('7-Zip 24.08', 'C:\Program Files\7-Zip'),
        @('Discord', 'C:\Users\You\AppData\Local\Discord'),
        @('Git', 'C:\Program Files\Git'),
        @('Notepad++ (64-bit)', 'C:\Program Files\Notepad++'),
        @('OBS Studio', 'C:\Program Files\obs-studio'),
        @('Python 3.12.4', 'C:\Users\You\AppData\Local\Programs\Python\Python312'),
        @('Spotify', 'C:\Users\You\AppData\Roaming\Spotify'),
        @('Trailer', 'C:\Users\You\AppData\Local\Programs\Trailer'),
        @('VLC media player', 'C:\Program Files\VideoLAN\VLC'),
        @('Visual Studio Code', 'C:\Users\You\AppData\Local\Programs\Microsoft VS Code')
    ) | ForEach-Object { [pscustomobject]@{ Name = $_[0]; Location = $_[1] } }
}

$script:searchOpen = $false
function Show-SearchForm([string]$initial = '') {
    # One search window at a time (a second one would share and corrupt the result list).
    if ($script:searchOpen) { return }
    $script:searchOpen = $true
    try { Show-SearchFormCore $initial } finally { $script:searchOpen = $false }
}

function Show-SearchFormCore([string]$initial = '') {
    $all = if ($env:TRAILER_DEMO) { @(Get-DemoApps) } else { @(Get-InstalledApps) }
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Trailer - where did it install?'
    $form.Size = New-Object System.Drawing.Size(760, 520)
    $form.StartPosition = 'CenterScreen'
    $formIcon = Join-Path $PSScriptRoot 'trailer.ico'
    if (Test-Path -LiteralPath $formIcon) { $form.Icon = New-Object System.Drawing.Icon($formIcon) }
    $box = New-Object System.Windows.Forms.TextBox
    $box.Dock = 'Top'
    $box.Font = New-Object System.Drawing.Font('Segoe UI', 11)
    $list = New-Object System.Windows.Forms.ListBox
    $list.Dock = 'Fill'
    $list.Font = New-Object System.Drawing.Font('Segoe UI', 10)
    $list.HorizontalScrollbar = $true
    $form.KeyPreview = $true
    $form.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $form.Close() } })
    $hint = New-Object System.Windows.Forms.Label
    $hint.Dock = 'Bottom'
    $hint.Text = 'Double-click (or Enter) to open the folder. Apps with no known folder are listed as "(unknown)".'
    $form.Controls.Add($list); $form.Controls.Add($box); $form.Controls.Add($hint)
    $script:shown = @()
    $refresh = {
        $q = $box.Text.Trim()
        # Plain text match (not wildcards), so "[" or "?" in the box are just characters.
        $script:shown = @($all | Where-Object {
            -not $q -or $_.Name.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
            ($_.Location -and $_.Location.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) })
        $list.BeginUpdate()
        $list.Items.Clear()
        foreach ($a in $script:shown) {
            $loc = if ($a.Location) { $a.Location } else { '(unknown)' }
            [void]$list.Items.Add("$($a.Name)   -   $loc")
        }
        $list.EndUpdate()
    }
    $open = {
        if ($list.SelectedIndex -ge 0) { Open-Location $script:shown[$list.SelectedIndex].Location }
    }
    $box.Add_TextChanged($refresh)
    $list.Add_DoubleClick($open)
    $list.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { & $open } })
    $box.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { $_.SuppressKeyPress = $true; if ($list.Items.Count -gt 0 -and $list.SelectedIndex -lt 0) { $list.SelectedIndex = 0 }; & $open } })
    $box.Text = $initial
    & $refresh
    $form.Add_Shown({
        $box.Focus()
        if ($env:TRAILER_SCREENSHOT) {
            # Saves a picture of this window, then closes it (used to make the README screenshot).
            $list.SelectedIndex = 1
            [System.Windows.Forms.Application]::DoEvents()
            $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
            $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
            $bmp.Save($env:TRAILER_SCREENSHOT, [System.Drawing.Imaging.ImageFormat]::Png)
            $bmp.Dispose()
            $form.Close()
        }
    })
    [void]$form.ShowDialog()
    $form.Dispose()
}

if ($Mode -eq 'Search') { Show-SearchForm $Arg; return }
if ($Mode -eq 'Find') { Show-SearchForm (Get-SearchTermFromInstaller $Arg); return }

# ---- Tray mode ----
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\InstallLocatorTray', [ref]$created)
if (-not $created) { return }

$notify = New-Object System.Windows.Forms.NotifyIcon
$iconFile = Join-Path $PSScriptRoot 'trailer.ico'
$notify.Icon = if (Test-Path -LiteralPath $iconFile) { New-Object System.Drawing.Icon($iconFile) } else { [System.Drawing.SystemIcons]::Information }
$notify.Text = 'Trailer'
$notify.Visible = $true

Initialize-RecentFolder
$SettleSeconds = if ($env:TRAILER_SETTLE_SECONDS) { [double]$env:TRAILER_SETTLE_SECONDS } else { 180 }
$script:recent = New-Object System.Collections.ArrayList
$script:lastLoc = $null
$script:known = @{}
$script:waits = @{}
foreach ($a in (Get-InstalledApps -Quick)) { $script:known[$a.Name] = $true }
[void](Invoke-FolderScan @() $SettleSeconds)   # baseline: what is already installed

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miSearch = $menu.Items.Add('Search installed apps...')
$miRecent = New-Object System.Windows.Forms.ToolStripMenuItem('Recently installed')
[void]$menu.Items.Add($miRecent)
$miFolder = $menu.Items.Add('Open Recent Installs folder')
$miAuto = New-Object System.Windows.Forms.ToolStripMenuItem('Start with Windows')
$miAuto.Checked = Get-AutoStart
[void]$menu.Items.Add($miAuto)
$miExit = $menu.Items.Add('Exit')
$notify.ContextMenuStrip = $menu

$miFolder.Add_Click({ Open-Location $RecentDir })
$miAuto.Add_Click({ Set-AutoStart (-not (Get-AutoStart)); $miAuto.Checked = Get-AutoStart })
$menu.Add_Opening({ $miAuto.Checked = Get-AutoStart })
$miSearch.Add_Click({ Show-SearchForm '' })
$notify.Add_DoubleClick({ Show-SearchForm '' })
$miExit.Add_Click({ $notify.Visible = $false; [System.Windows.Forms.Application]::Exit() })
$notify.Add_BalloonTipClicked({ Open-Location $script:lastLoc })

function Show-Install($a) {
    if ($a.Location) { $script:lastLoc = $a.Location }
    $installer = Find-Installer $a.Name
    $loc = if ($a.Location) { $a.Location } else { 'location unknown - use Search' }
    $text = "$loc"
    if ($installer) { $text += "`nInstaller: $installer" }
    if ($a.Location) { $text += "`nClick to open the folder." }
    $notify.BalloonTipTitle = if ($a.Portable) { "New app folder: $($a.Name)" } else { "Installed: $($a.Name)" }
    $notify.BalloonTipText = $text.Substring(0, [Math]::Min(250, $text.Length))
    $notify.ShowBalloonTip(10000)
    Add-RecentShortcut $a $installer
    [void]$script:recent.Insert(0, @{ App = $a; Installer = $installer })
    $miRecent.DropDownItems.Clear()
    foreach ($r in ($script:recent | Select-Object -First 10)) {
        $item = $miRecent.DropDownItems.Add(("$($r.App.Name)" -replace '&', '&&'))
        $item.Tag = $r.App.Location
        if ($r.Installer) { $item.ToolTipText = "Installer: $($r.Installer)" }
        $item.Add_Click({ param($s, $e) Open-Location $s.Tag })
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 10000
$timer.Add_Tick({
    # An exception escaping a WinForms handler would close the tray, so catch everything.
    try {
        $apps = @(Get-InstalledApps -Quick)
        # Forget apps that were uninstalled, so reinstalling one is noticed again.
        if ($apps.Count -gt 0) {
            $names = @{}; foreach ($a in $apps) { $names[$a.Name] = $true }
            foreach ($n in @($script:known.Keys)) { if (-not $names.ContainsKey($n)) { $script:known.Remove($n); $script:locCache.Remove($n); $script:waits.Remove($n) } }
        }
        $new = @()
        foreach ($a in $apps) {
            if ($script:known.ContainsKey($a.Name)) { continue }
            # Installers often register the app before its files exist: give a
            # folder-less app a few ticks (~30 s) to show up before announcing it.
            if (-not $a.Location) {
                $script:waits[$a.Name] = 1 + [int]$script:waits[$a.Name]
                if ($script:waits[$a.Name] -lt 3) { continue }
            }
            $script:known[$a.Name] = $true
            $new += $a
        }
        $new += @(Invoke-FolderScan $apps $SettleSeconds)
        foreach ($a in $new) { Show-Install $a }
    } catch { }
})
$timer.Start()

[System.Windows.Forms.Application]::Run()
$mutex.ReleaseMutex()
