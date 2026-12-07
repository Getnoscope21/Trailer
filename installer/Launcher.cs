using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;

[assembly: AssemblyTitle("Trailer")]
[assembly: AssemblyDescription("Trailer")]
[assembly: AssemblyCompany("Trailer")]
[assembly: AssemblyProduct("Trailer")]
[assembly: AssemblyVersion("0.3.1.0")]
[assembly: AssemblyFileVersion("0.3.1.0")]

// Trailer.exe: a tiny launcher. Windows' Startup tab (Task Manager) shows the
// name and icon of the program a startup entry points at, so Trailer points at
// this instead of powershell.exe. It starts the hidden tray app and exits.
//
//   Trailer.exe                 start the tray app
//   Trailer.exe Find "x.exe"    open the search window for an installer (right-click entry)
// Starting PowerShell from here (with no window) also stops a console from
// flashing when you use the right-click entry.
static class Launcher
{
    static void Main(string[] args)
    {
        try
        {
            string script = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "InstallLocator.ps1");
            if (!File.Exists(script)) return;
            string extra = "-Mode Tray";
            if (args.Length >= 2 && (args[0] == "Find" || args[0] == "Search"))
                extra = "-Mode " + args[0] + " -Arg \"" + args[1].Replace("\"", "") + "\"";
            ProcessStartInfo psi = new ProcessStartInfo(
                Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\" " + extra);
            psi.CreateNoWindow = true;
            psi.UseShellExecute = false;
            Process.Start(psi);
        }
        catch { }
    }
}
