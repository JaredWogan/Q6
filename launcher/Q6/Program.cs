// Q6.exe: starts Q6 (app\Q6.ps1 in Windows PowerShell) with no console window.
// Q6 itself is a small local server with its window in Edge; this is only its front door.
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Forms;

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        string root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        string script = Path.Combine(root, "app", "Q6.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("Q6's files are missing next to Q6.exe (app\\Q6.ps1).\r\n\r\nRun the Q6 setup again to repair it.", "Q6", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        bool console = args.Any(a => a.Equals("--console", StringComparison.OrdinalIgnoreCase));
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(ps)) ps = "powershell.exe";
        var psi = new ProcessStartInfo(ps)
        {
            Arguments = "-NoProfile -ExecutionPolicy Bypass " + (console ? "-NoExit " : "-WindowStyle Hidden ") + "-File \"" + script + "\"",
            WorkingDirectory = root,
            UseShellExecute = false,
            CreateNoWindow = !console,
        };
        try { Process.Start(psi); }
        catch (Exception e)
        {
            MessageBox.Show("Q6 couldn't start Windows PowerShell:\r\n\r\n" + e.Message, "Q6", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        return 0;
    }
}
