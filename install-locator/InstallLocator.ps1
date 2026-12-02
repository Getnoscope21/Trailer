param(
    [ValidateSet('Tray', 'Search', 'Find', 'List', 'Setup')]
    [string]$Mode = 'Tray',
    [string]$Arg = ''
)

# Install Locator: sits in the system tray, starts with Windows, tells you where
# newly installed apps went, and lets you search installed apps by name.

$ErrorActionPreference = 'SilentlyContinue'

function Get-ExistingDir([string]$p) {
    if (-not $p) { return $null }
    $p = $p.Trim().Trim('"')
    if (Test-Path -LiteralPath $p -PathType Container) { return $p }
    if (Test-Path -LiteralPath $p -PathType Leaf) { return [IO.Path]::GetDirectoryName($p) }
    return $null
}

function Resolve-Location($p) {
    $d = Get-ExistingDir $p.InstallLocation
    if ($d) { return $d }
    if ($p.DisplayIcon) {
        $icon = ($p.DisplayIcon -replace ',-?\d+$', '').Trim().Trim('"')
        $d = Get-ExistingDir $icon
        if ($d) { return $d }
    }
    if ($p.UninstallString) {
        $u = $p.UninstallString.Trim()
        if ($u -match '^"([^"]+)"') { $d = Get-ExistingDir $Matches[1] }
        elseif ($u -match '^(.+?\.exe)') { $d = Get-ExistingDir $Matches[1] }
        if ($d) { return $d }
    }
    return $null
}

function Get-InstalledApps([switch]$Quick) {
    # -Quick reads only the registry (cheap enough to run on a timer).
    $keys ='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = @{}
    foreach ($p in (Get-ItemProperty $keys)) {
        if (-not $p.DisplayName) { continue }
        $apps[$p.DisplayName] = [pscustomobject]@{ Name = $p.DisplayName; Location = (Resolve-Location $p) }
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
    if ($loc) { Start-Process explorer.exe -ArgumentList "`"$loc`"" }
}

function Get-SearchTermFromInstaller([string]$path) {
    $vi = (Get-Item -LiteralPath $path).VersionInfo
    $term = $vi.ProductName
    if (-not $term) { $term = $vi.FileDescription }
    if (-not $term) { $term = [IO.Path]::GetFileNameWithoutExtension($path) }
    $term = $term -replace '(?i)\b(setup|installer|install|x64|x86|win\d*|\d+(\.\d+)*)\b', ''
    ($term -replace '[-_.]+', ' ').Trim()
}

$ShortcutPrefix = 'Install folder of '
$MarkerName = '.trailer'

# True if the folder is empty or holds nothing but shortcuts Trailer made.
function Test-OurShortcutsOnly([string]$dir) {
    $items = @(Get-ChildItem -LiteralPath $dir -Force)
    if ($items.Count -eq 0) { return $true }
    $sh = New-Object -ComObject WScript.Shell
    foreach ($i in $items) {
        if ($i.Name -eq $MarkerName) { continue }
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

$StartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'Install Locator.lnk'

function Get-AutoStart { Test-Path -LiteralPath $StartupLink }

function Set-AutoStart([bool]$on) {
    if (-not $on) { Remove-Item -LiteralPath $StartupLink -Force; return }
    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut($StartupLink)
    $lnk.TargetPath = $ps
    $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Mode Tray"
    $lnk.WindowStyle = 7
    $lnk.Save()
}

function Add-RecentShortcut($app) {
    if (-not $app.Location) { return }
    $name = ($app.Name -replace '[\\/:*?"<>|]', '_').Trim()
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut((Join-Path $RecentDir "$name.lnk"))
    $lnk.TargetPath = $app.Location
    $lnk.Description = "$ShortcutPrefix$($app.Name)"
    $lnk.Save()
    # Keep only the newest 25 of OUR shortcuts; never touch anything else.
    Get-ChildItem -LiteralPath $RecentDir -Filter *.lnk |
        Where-Object { $sh.CreateShortcut($_.FullName).Description.StartsWith($ShortcutPrefix) } |
        Sort-Object LastWriteTime -Descending | Select-Object -Skip 25 | Remove-Item -Force
}

if ($Mode -eq 'Setup') {
    Initialize-RecentFolder
    if ($Arg) { Get-InstalledApps | Where-Object { $_.Name -like "*$Arg*" } | ForEach-Object { Add-RecentShortcut $_ } }
    Get-ChildItem $RecentDir | Select-Object Name | Out-String
    return
}

if ($Mode -eq 'List') {
    Get-InstalledApps | Where-Object { $_.Name -like "*$Arg*" } | Format-Table -AutoSize -Wrap
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

function Show-SearchForm([string]$initial = '') {
    $all = @(Get-InstalledApps)
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Install Locator - where did it install?'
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
    $hint = New-Object System.Windows.Forms.Label
    $hint.Dock = 'Bottom'
    $hint.Text = 'Double-click (or Enter) to open the folder. Apps with no known folder are listed as "(unknown)".'
    $form.Controls.Add($list); $form.Controls.Add($box); $form.Controls.Add($hint)
    $script:shown = @()
    $refresh = {
        $q = $box.Text.Trim()
        $script:shown = @($all | Where-Object { -not $q -or $_.Name -like "*$q*" -or $_.Location -like "*$q*" })
        $list.Items.Clear()
        foreach ($a in $script:shown) {
            $loc = if ($a.Location) { $a.Location } else { '(unknown)' }
            [void]$list.Items.Add("$($a.Name)   -   $loc")
        }
    }
    $open = {
        if ($list.SelectedIndex -ge 0) { Open-Location $script:shown[$list.SelectedIndex].Location }
    }
    $box.Add_TextChanged($refresh)
    $list.Add_DoubleClick($open)
    $list.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { & $open } })
    $box.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { if ($list.Items.Count -gt 0 -and $list.SelectedIndex -lt 0) { $list.SelectedIndex = 0 }; & $open } })
    $box.Text = $initial
    & $refresh
    $form.Add_Shown({ $box.Focus() })
    [void]$form.ShowDialog()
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
$notify.Text = 'Install Locator'
$notify.Visible = $true

Initialize-RecentFolder
$script:recent = New-Object System.Collections.ArrayList
$script:lastLoc = $null
$script:known = @{}
foreach ($a in (Get-InstalledApps -Quick)) { $script:known[$a.Name] = $true }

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

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 10000
$timer.Add_Tick({
    foreach ($a in (Get-InstalledApps -Quick)) {
        if ($script:known.ContainsKey($a.Name)) { continue }
        $script:known[$a.Name] = $true
        $script:lastLoc = $a.Location
        $loc = if ($a.Location) { $a.Location } else { 'location unknown - use Search' }
        $notify.BalloonTipTitle = "Installed: $($a.Name)"
        $notify.BalloonTipText = "$loc`nClick to open the folder."
        $notify.ShowBalloonTip(10000)
        Add-RecentShortcut $a
        [void]$script:recent.Insert(0, $a)
        $miRecent.DropDownItems.Clear()
        foreach ($r in ($script:recent | Select-Object -First 10)) {
            $item = $miRecent.DropDownItems.Add("$($r.Name)")
            $item.Tag = $r.Location
            $item.Add_Click({ param($s, $e) Open-Location $s.Tag })
        }
    }
})
$timer.Start()

[System.Windows.Forms.Application]::Run()
$mutex.ReleaseMutex()
