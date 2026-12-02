using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;

[assembly: AssemblyTitle("Trailer")]
[assembly: AssemblyDescription("Trailer")]
[assembly: AssemblyCompany("Trailer")]
[assembly: AssemblyProduct("Trailer")]
[assembly: AssemblyVersion("0.3.0.0")]
[assembly: AssemblyFileVersion("0.3.0.0")]

// Trailer.exe: a tiny launcher. Windows' Startup tab (Task Manager) shows the
// name and icon of the program a startup entry points at, so Trailer points at
// this instead of powershell.exe. It starts the hidden tray app and exits.
static class Launcher
{
    static void Main()
    {
        string script = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "InstallLocator.ps1");
        if (!File.Exists(script)) return;
        ProcessStartInfo psi = new ProcessStartInfo(
            Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\" -Mode Tray");
        psi.CreateNoWindow = true;
        psi.UseShellExecute = false;
        Process.Start(psi);
    }
}
