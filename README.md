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

Requires Windows 10 or later. No admin rights are needed, and it only changes
your own user account.

1. Download **Trailer-Setup.exe** from the [latest release](../../releases/latest).
2. Double-click it and choose whether to start Trailer with Windows.

That's it. The installer copies Trailer to `%LOCALAPPDATA%\Programs\Trailer`,
adds the right-click entry, lists Trailer under Settings > Apps, and starts the
tray app.

Windows SmartScreen may warn that the file is from an unknown publisher, because
the exe isn't code-signed. Choose "More info", then "Run anyway".

To remove it: Settings > Apps > Trailer > Uninstall.

For scripted installs there are no-dialog switches: `Trailer-Setup.exe /quiet`
(add `/noautostart` to skip starting with Windows) and
`Trailer-Setup.exe /uninstall /quiet`.

### Safety

Trailer only changes your own user account (no admin needed) and only removes
what it created. It never writes into a `Recent Installs` folder that already
holds your own files (it uses `Trailer Recent Installs` instead), only deletes
shortcuts it made itself, and only stops its own tray process. It makes no
network connections.

### Without the installer

```powershell
powershell -ExecutionPolicy Bypass -File install-locator\Install.ps1
powershell -ExecutionPolicy Bypass -File install-locator\Install.ps1 -Uninstall
```

### Building the installer

```powershell
powershell -ExecutionPolicy Bypass -File installer\build.ps1
```

This compiles `installer\dist\Trailer-Setup.exe` with the C# compiler that ships
with Windows, embedding the two scripts and the icon from `install-locator\`.

The icon (a pixel-art wagon carrying a folder) is drawn by
`installer\make-icon.ps1`, which writes `install-locator\trailer.ico`.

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

## License

[MIT](LICENSE). You're free to use, copy and modify it.

## Known limitations

- Apps that don't register with Windows (portable apps, some games) aren't
  detected.
- The Library only shows in the sidebar if "Show libraries" is on in File
  Explorer (View > Navigation pane > Show libraries).
- The tool is still called "Install Locator" in the tray tooltip and search
  window.
