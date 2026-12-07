using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Trailer Setup")]
[assembly: AssemblyDescription("Trailer Setup")]
[assembly: AssemblyCompany("Trailer")]
[assembly: AssemblyProduct("Trailer")]
[assembly: AssemblyVersion("0.3.1.0")]
[assembly: AssemblyFileVersion("0.3.1.0")]

// Trailer-Setup.exe: one-click installer. Copies the Trailer scripts to
// %LOCALAPPDATA%\Programs\Trailer, registers it under Settings > Apps, and
// starts the tray app.
//
//   Trailer-Setup.exe              install (asks about starting with Windows)
//   Trailer-Setup.exe /uninstall   remove Trailer
//   /quiet                         no dialogs (for scripts); add /noautostart to skip autostart
static class Setup
{
    const string Version = "0.3.1";
    const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Trailer";
    const string Title = "Trailer Setup";
    const string ShortcutPrefix = "Install folder of ";
    const string MarkerName = ".trailer";
    static readonly string[] AppFiles = { "InstallLocator.ps1", "Install.ps1", "trailer.ico", "Trailer.exe" };
    static bool quiet;

    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        string dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            @"Programs\Trailer");
        bool uninstall = false, noAutoStart = false;
        foreach (string a in args)
        {
            if (a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase)) uninstall = true;
            else if (a.Equals("/quiet", StringComparison.OrdinalIgnoreCase)) quiet = true;
            else if (a.Equals("/noautostart", StringComparison.OrdinalIgnoreCase)) noAutoStart = true;
        }
        try
        {
            return uninstall ? Uninstall(dir) : Install(dir, noAutoStart);
        }
        catch (Exception ex)
        {
            Show("Something went wrong:\n\n" + ex.Message, MessageBoxIcon.Error);
            return 1;
        }
    }

    static void Show(string text, MessageBoxIcon icon)
    {
        if (!quiet) MessageBox.Show(text, Title, MessageBoxButtons.OK, icon);
    }

    static int Install(string dir, bool noAutoStart)
    {
        bool autoStart = !noAutoStart;
        if (!quiet)
        {
            DialogResult choice = MessageBox.Show(
                "Install Trailer?\n\n" +
                "Trailer shows where newly installed apps went.\n\n" +
                "Start Trailer automatically when Windows starts?\n\n" +
                "Yes: install and start with Windows\n" +
                "No: install, but do not start with Windows\n" +
                "Cancel: quit",
                Title, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
            if (choice == DialogResult.Cancel) return 0;
            autoStart = choice == DialogResult.Yes;
        }

        // Reinstall: remove the old registration and stop the old tray first.
        if (File.Exists(Path.Combine(dir, "Install.ps1"))) RunPs(dir, "-Uninstall");

        Directory.CreateDirectory(dir);
        foreach (string f in AppFiles) Extract(f, dir);

        string self = Assembly.GetExecutingAssembly().Location;
        string target = Path.Combine(dir, "Trailer-Setup.exe");
        if (!string.Equals(Path.GetFullPath(self), Path.GetFullPath(target),
                StringComparison.OrdinalIgnoreCase))
        {
            // Stream copy (not File.Copy) so the "downloaded from the internet" mark
            // isn't carried over to the installed uninstaller.
            using (FileStream src = File.OpenRead(self))
            using (FileStream dst = File.Create(target)) src.CopyTo(dst);
        }

        Register(dir, target);
        int code = RunPs(dir, autoStart ? "-AutoStart" : "-NoAutoStart");
        if (code != 0)
        {
            Show("Trailer was copied, but setup could not finish (PowerShell exit code " + code +
                 "). Scripts may be blocked on this PC by a policy.\n\n" +
                 "You can remove it from Settings > Apps > Trailer.", MessageBoxIcon.Error);
            return 1;
        }

        Show(
            "Trailer is installed and running.\n\n" +
            "Look for its icon near the clock (click the ^ arrow if it is hidden). " +
            "Right-click it for options, or right-click any .exe file and choose " +
            "\"Find where this installs\".\n\n" +
            "To remove it later: Settings > Apps > Trailer.",
            MessageBoxIcon.Information);
        return 0;
    }

    static int Uninstall(string dir)
    {
        if (!quiet && MessageBox.Show("Remove Trailer from this PC?", Title,
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes)
            return 0;

        if (File.Exists(Path.Combine(dir, "Install.ps1"))) RunPs(dir, "-Uninstall");
        RemoveRecentInstalls();
        Registry.CurrentUser.DeleteSubKey(UninstallKey, false);

        // Delete only the files Trailer installed, then the folder if it is empty.
        bool selfDelete = dir.EndsWith(@"\Programs\Trailer", StringComparison.OrdinalIgnoreCase) &&
            Directory.Exists(dir);
        if (selfDelete)
        {
            foreach (string f in AppFiles)
            {
                try { File.Delete(Path.Combine(dir, f)); } catch { }
            }
        }

        // Tell the user first: the self-delete below is timed, and a dialog left
        // open would keep this exe locked past it.
        Show("Trailer has been removed.", MessageBoxIcon.Information);

        if (selfDelete)
        {
            // The running exe can't delete itself, so a short delayed command removes it
            // (retrying in case it is still shutting down).
            // "rmdir" without /s refuses to remove a folder that still has anything in it.
            string exe = Path.Combine(dir, "Trailer-Setup.exe");
            ProcessStartInfo psi = new ProcessStartInfo("cmd.exe",
                "/c ping 127.0.0.1 -n 3 >nul & del /f /q \"" + exe + "\" || (ping 127.0.0.1 -n 4 >nul & del /f /q \"" + exe + "\") & rmdir \"" + dir + "\"");
            psi.CreateNoWindow = true;
            psi.UseShellExecute = false;
            Process.Start(psi);
        }
        return 0;
    }

    // Removes only what Trailer created: a folder is ours only if it holds the
    // .trailer marker, and only shortcuts Trailer made are deleted. Anything
    // else in the folder is left alone (and then so is the folder).
    static void RemoveRecentInstalls()
    {
        string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        foreach (string name in new string[] { "Recent Installs", "Trailer Recent Installs" })
        {
            string folder = Path.Combine(profile, name);
            string marker = Path.Combine(folder, MarkerName);
            if (!File.Exists(marker)) continue;

            foreach (string f in Directory.GetFiles(folder, "*.lnk"))
            {
                if (ShortcutDescription(f).StartsWith(ShortcutPrefix))
                {
                    try { File.Delete(f); } catch { }
                }
            }
            // Explorer may have added a desktop.ini; it is not the user's data.
            try
            {
                string ini = Path.Combine(folder, "desktop.ini");
                if (File.Exists(ini)) { File.SetAttributes(ini, FileAttributes.Normal); File.Delete(ini); }
            }
            catch { }
            // Anything else left in the folder is the user's: leave it, the marker and the folder.
            try
            {
                string[] left = Directory.GetFileSystemEntries(folder);
                if (left.Length > 1 || (left.Length == 1 &&
                    !string.Equals(Path.GetFileName(left[0]), MarkerName, StringComparison.OrdinalIgnoreCase)))
                    continue;
                File.SetAttributes(marker, FileAttributes.Normal); File.Delete(marker);
                Directory.Delete(folder, false);
            }
            catch { continue; }
            try
            {
                string lib = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                    @"Microsoft\Windows\Libraries\Recent Installs.library-ms");
                // Only remove the Library if it points at the folder we just removed
                // (the file stores the path XML-escaped).
                if (File.Exists(lib))
                {
                    string xml = File.ReadAllText(lib);
                    if (xml.IndexOf(folder, StringComparison.OrdinalIgnoreCase) >= 0 ||
                        xml.IndexOf(System.Security.SecurityElement.Escape(folder), StringComparison.OrdinalIgnoreCase) >= 0)
                        File.Delete(lib);
                }
            }
            catch { }
        }
    }

    static string ShortcutDescription(string path)
    {
        try
        {
            Type t = Type.GetTypeFromProgID("WScript.Shell");
            object sh = Activator.CreateInstance(t);
            object lnk = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh,
                new object[] { path });
            return (string)lnk.GetType().InvokeMember("Description", BindingFlags.GetProperty,
                null, lnk, null) ?? "";
        }
        catch { return ""; }
    }

    static void Register(string dir, string exe)
    {
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(UninstallKey))
        {
            k.SetValue("DisplayName", "Trailer");
            k.SetValue("DisplayVersion", Version);
            k.SetValue("Publisher", "Trailer");
            k.SetValue("InstallLocation", dir);
            k.SetValue("DisplayIcon", exe);
            k.SetValue("UninstallString", "\"" + exe + "\" /uninstall");
            k.SetValue("NoModify", 1, RegistryValueKind.DWord);
            k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }
    }

    static void Extract(string name, string dir)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        {
            if (s == null) throw new InvalidOperationException("Missing installer resource: " + name);
            using (FileStream f = File.Create(Path.Combine(dir, name))) s.CopyTo(f);
        }
    }

    static int RunPs(string dir, string flag)
    {
        ProcessStartInfo psi = new ProcessStartInfo(
            Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" +
            Path.Combine(dir, "Install.ps1") + "\" " + flag);
        psi.CreateNoWindow = true;
        psi.UseShellExecute = false;
        using (Process p = Process.Start(psi))
        {
            p.WaitForExit();
            return p.ExitCode;
        }
    }
}
