<img src="assets/icon.svg" width="64" height="64" alt="">

# Trailer

A small Windows tray tool that answers "where did that app install?"

Installers often drop apps in places you don't expect, such as
`%LOCALAPPDATA%\Programs`, and never tell you. Trailer watches for new installs
and shows you the folder.

## Features

- **Tray app:** runs in the background and starts with Windows.
- **New-install popups:** when an app is installed, a popup shows its name and
  install folder. Click it to open the folder in File Explorer.
- **Search installed apps:** double-click the tray icon to search every
  installed app by name and open its folder.
- **Right-click on installers:** adds "Find where this installs" to `.exe` and
  `.msi` files. It opens the search window pre-filled with the installer's
  product name.
- **Recent Installs folder and Library:** creates `C:\Users\<you>\Recent Installs`,
  with a shortcut to the install folder of each new app (newest 25 kept), and
  adds it as a Library in the Explorer sidebar.
- **Start with Windows:** setup asks whether to start Trailer at sign-in. You can
  switch it on or off any time from the tray icon's right-click menu.

## Install

Requires Windows 10 or later with Windows PowerShell 5.1 (included). No admin
rights are needed, and it only changes your own user account.

```powershell
powershell -ExecutionPolicy Bypass -File install-locator\Install.ps1
```

This adds a Startup shortcut, adds the right-click entry and starts the tray app.

To remove it:

```powershell
powershell -ExecutionPolicy Bypass -File install-locator\Install.ps1 -Uninstall
```

## Command line

`install-locator\InstallLocator.ps1` takes a `-Mode` and an optional `-Arg`:

| Mode | What it does |
|---|---|
| `Tray` (default) | Runs the tray app. |
| `Search` | Opens the search window, pre-filled with `-Arg`. |
| `Find` | Opens the search window using the product name of the installer at `-Arg`. |
| `List` | Prints installed apps matching `-Arg` to the console. |
| `Setup` | Creates the Recent Installs folder, and adds shortcuts for apps matching `-Arg`. |

## How it works

Trailer reads the Windows uninstall registry keys (HKLM, WOW6432Node and HKCU)
and falls back to Start Menu shortcuts. It finds each app's folder from
`InstallLocation`, `DisplayIcon` or `UninstallString`, and checks every few
seconds for new entries.

## Known limitations

- Apps that don't register with Windows (portable apps, some games) aren't
  detected.
- The Library only shows in the sidebar if "Show libraries" is on in File
  Explorer (View > Navigation pane > Show libraries).
- The tool is still called "Install Locator" in the tray tooltip and search
  window.
