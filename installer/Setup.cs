using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
using Microsoft.Win32;

// Trailer-Setup.exe: one-click installer. Copies the Trailer scripts to
// %LOCALAPPDATA%\Programs\Trailer, registers it under Settings > Apps, and
// starts the tray app. Run with /uninstall to remove it again.
static class Setup
{
    const string Version = "0.2.1";
    const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Trailer";
    const string Title = "Trailer Setup";

    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        string dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            @"Programs\Trailer");
        bool uninstall = false;
        foreach (string a in args)
            if (a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase)) uninstall = true;
        try
        {
            return uninstall ? Uninstall(dir) : Install(dir);
        }
        catch (Exception ex)
        {
            MessageBox.Show("Something went wrong:\n\n" + ex.Message, Title,
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    static int Install(string dir)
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

        // Reinstall: remove the old registration and stop the old tray first.
        if (File.Exists(Path.Combine(dir, "Install.ps1"))) RunPs(dir, "-Uninstall");

        Directory.CreateDirectory(dir);
        Extract("InstallLocator.ps1", dir);
        Extract("Install.ps1", dir);
        Extract("trailer.ico", dir);

        string self = Assembly.GetExecutingAssembly().Location;
        string target = Path.Combine(dir, "Trailer-Setup.exe");
        if (!string.Equals(Path.GetFullPath(self), Path.GetFullPath(target),
                StringComparison.OrdinalIgnoreCase))
            File.Copy(self, target, true);

        Register(dir, target);
        RunPs(dir, choice == DialogResult.Yes ? "-AutoStart" : "-NoAutoStart");

        MessageBox.Show(
            "Trailer is installed and running.\n\n" +
            "Look for its icon near the clock (click the ^ arrow if it is hidden). " +
            "Right-click it for options, or right-click any .exe file and choose " +
            "\"Find where this installs\".\n\n" +
            "To remove it later: Settings > Apps > Trailer.",
            Title, MessageBoxButtons.OK, MessageBoxIcon.Information);
        return 0;
    }

    static int Uninstall(string dir)
    {
        if (MessageBox.Show("Remove Trailer from this PC?", Title,
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes)
            return 0;

        if (File.Exists(Path.Combine(dir, "Install.ps1"))) RunPs(dir, "-Uninstall");
        RemoveRecentInstalls();
        Registry.CurrentUser.DeleteSubKey(UninstallKey, false);

        // Only ever delete the exact folder Trailer installs into.
        if (dir.EndsWith(@"\Programs\Trailer", StringComparison.OrdinalIgnoreCase) &&
            Directory.Exists(dir))
        {
            ProcessStartInfo psi = new ProcessStartInfo("cmd.exe",
                "/c ping 127.0.0.1 -n 3 >nul & rmdir /s /q \"" + dir + "\"");
            psi.CreateNoWindow = true;
            psi.UseShellExecute = false;
            Process.Start(psi);
        }

        MessageBox.Show("Trailer has been removed.", Title,
            MessageBoxButtons.OK, MessageBoxIcon.Information);
        return 0;
    }

    // Deletes the shortcuts Trailer made. The folder and its Library entry are
    // only removed if nothing else is in the folder.
    static void RemoveRecentInstalls()
    {
        string folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Recent Installs");
        if (!Directory.Exists(folder)) return;
        foreach (string f in Directory.GetFiles(folder, "*.lnk"))
        {
            try { File.Delete(f); } catch { }
        }
        try
        {
            Directory.Delete(folder, false); // throws if anything else is inside
            string lib = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                @"Microsoft\Windows\Libraries\Recent Installs.library-ms");
            if (File.Exists(lib)) File.Delete(lib);
        }
        catch { }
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
        using (FileStream f = File.Create(Path.Combine(dir, name)))
            s.CopyTo(f);
    }

    static void RunPs(string dir, string flag)
    {
        ProcessStartInfo psi = new ProcessStartInfo(
            Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" +
            Path.Combine(dir, "Install.ps1") + "\" " + flag);
        psi.CreateNoWindow = true;
        psi.UseShellExecute = false;
        using (Process p = Process.Start(psi)) { p.WaitForExit(); }
    }
}
