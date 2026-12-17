// Q6-Setup.exe: installs or updates Q6. A Windows app of its own (no PowerShell): it asks where Q6
// goes (a Q6 folder is made inside the folder you pick), copies Q6's files straight out of the setup
// into it, offers the shortcuts and starts Q6. Nothing goes anywhere else: its log is
// <Q6 folder>\LOGS\install.log. Updating keeps q6.json, builds, saves, cache and backups.
//   Q6-Setup.exe /quiet [/path "D:\Games"] [/desktop] [/startmenu] [/nolaunch]   (no window)
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        var a = args.Select(x => x.ToLowerInvariant()).ToList();
        if (a.Contains("/quiet"))
        {
            int i = a.IndexOf("/path");
            string parent = i >= 0 && i + 1 < args.Length ? args[i + 1] : Installer.DefaultParent();
            try
            {
                var inst = new Installer();
                string dir = inst.Install(parent, a.Contains("/desktop"), a.Contains("/startmenu"), m => Console.WriteLine(m), p => { });
                if (!a.Contains("/nolaunch")) Installer.StartQ6(dir);
                return 0;
            }
            catch (Exception e) { Console.Error.WriteLine("Couldn't install Q6: " + e.Message); return 1; }
        }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.ThreadException += (s, e) => MessageBox.Show(e.Exception.Message, "Q6 setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
        try { Application.Run(new SetupForm()); }
        catch (Exception e) { MessageBox.Show("Q6 setup stopped:\r\n\r\n" + e.Message, "Q6 setup", MessageBoxButtons.OK, MessageBoxIcon.Error); return 1; }
        return 0;
    }
}

class Installer
{
    public static readonly string Version = ReadVersion();
    string log;

    static ZipArchive OpenPayload()
    {
        var s = typeof(Program).Assembly.GetManifestResourceStream("payload.zip");
        if (s == null) throw new InvalidOperationException("This setup has no Q6 files inside it. Download it again.");
        return new ZipArchive(s, ZipArchiveMode.Read);
    }
    static string ReadVersion()
    {
        try
        {
            using (var z = OpenPayload())
            {
                var e = z.GetEntry("app/version.txt");
                using (var r = new StreamReader(e.Open())) return r.ReadLine().Trim();
            }
        }
        catch { return "?"; }
    }
    public static Image Logo()
    {
        try
        {
            using (var z = OpenPayload())
            using (var s = z.GetEntry("assets/q6-256.png").Open())
            {
                var ms = new MemoryStream(); s.CopyTo(ms); ms.Position = 0;
                return Image.FromStream(ms);
            }
        }
        catch { return null; }
    }

    // --- where ---------------------------------------------------------------------------------------
    public static string DefaultParent()
    {
        // an earlier install wins (from its shortcut), then a drive's top folder that has Ignition, or the game one folder down
        foreach (var lnk in ShortcutPaths())
        {
            try
            {
                if (!File.Exists(lnk)) continue;
                dynamic sh = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
                string w = sh.CreateShortcut(lnk).WorkingDirectory;
                if (string.IsNullOrEmpty(w)) continue;
                w = w.TrimEnd('\\');
                if (Path.GetFileName(w).Equals("LAUNCHER", StringComparison.OrdinalIgnoreCase)) w = Path.GetDirectoryName(w);
                if (IsInstall(w)) return Path.GetDirectoryName(w);
            }
            catch { }
        }
        var drives = DriveInfo.GetDrives().Where(d => d.DriveType == DriveType.Fixed && SafeReady(d)).ToList();
        foreach (var d in drives)
        {
            foreach (string g in SafeDirs(d.RootDirectory.FullName))
            {
                if (Directory.Exists(Path.Combine(g, "Ignition"))) return g;
                foreach (string s in SafeDirs(g).Take(200))
                    if (File.Exists(Path.Combine(s, "game_scarlett_master.exe"))) return g;
            }
        }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs");
    }
    static bool SafeReady(DriveInfo d) { try { return d.IsReady; } catch { return false; } }
    static string[] SafeDirs(string p) { try { return Directory.GetDirectories(p); } catch { return new string[0]; } }
    static string[] SafeDirs(string p) { try { return Directory.GetDirectories(p); } catch { return new string[0]; } }
    static IEnumerable<string> ShortcutPaths()
    {
        yield return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Q6.lnk");
        yield return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Q6.lnk");
    }
    public static string InstallDir(string parent)
    {
        // the Q6 folder inside the folder you picked (or that folder itself when it already is a Q6 install)
        parent = Environment.ExpandEnvironmentVariables((parent ?? "").Trim().Trim('"')).TrimEnd('\\');
        if (parent.Length == 0) return "";
        if (parent.Length == 2 && parent[1] == ':') parent += "\\";
        try
        {
            if (!Path.IsPathRooted(parent)) return "";
            if (IsInstall(parent)) return parent;
            if (Path.GetFileName(parent).Equals("LAUNCHER", StringComparison.OrdinalIgnoreCase) && IsInstall(Path.GetDirectoryName(parent))) return Path.GetDirectoryName(parent);
            return Path.Combine(parent, "Q6");
        }
        catch { return ""; }
    }
    // a Q6 install: LAUNCHER\app\Q6.ps1 (0.4 and later) or app\Q6.ps1 at the top (0.3 and older)
    public static bool IsInstall(string dir) { try { return dir.Length > 0 && (File.Exists(Path.Combine(dir, "LAUNCHER", "app", "Q6.ps1")) || File.Exists(Path.Combine(dir, "app", "Q6.ps1"))); } catch { return false; } }
    public static string LauncherDir(string dir) { return Path.Combine(dir, "LAUNCHER"); }

    // --- install ---------------------------------------------------------------------------------------
    void Log(string m)
    {
        if (log == null) return;
        try { File.AppendAllText(log, "[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "] " + m + "\r\n", Encoding.UTF8); } catch { }
    }
    public string Install(string parent, bool desktop, bool startMenu, Action<string> say, Action<int> pct)
    {
        string dir = InstallDir(parent);
        if (dir.Length == 0) throw new InvalidOperationException("Pick a full folder path, for example D:\\Games. Q6 makes its own Q6 folder inside it.");
        if (File.Exists(dir)) throw new InvalidOperationException(dir + " is a file, not a folder.");
        Directory.CreateDirectory(dir);
        Directory.CreateDirectory(Path.Combine(dir, "LOGS"));
        log = Path.Combine(dir, "LOGS", "install.log");
        bool update = IsInstall(dir);
        Log("Q6 " + Version + (update ? " update" : " install") + " into " + dir);
        try
        {
            say("Closing Q6 if it is open ...");
            CloseQ6(LauncherDir(dir)); CloseQ6(dir);
            pct(10);
            string L = LauncherDir(dir);
            Directory.CreateDirectory(L);
            MoveOldLayout(dir, L);
            say(update ? "Updating the program files ..." : "Copying the program files ...");
            using (var z = OpenPayload())
            {
                // program folders are replaced whole (old files go); your folders and q6.json are never touched
                foreach (var sub in new[] { "app", "ui", "assets" })
                {
                    string d = Path.Combine(L, sub);
                    if (Directory.Exists(d)) DeleteDir(d);
                }
                var entries = z.Entries.Where(e => e.Name.Length > 0).ToList();
                int n = 0;
                foreach (var e in entries)
                {
                    string dst = Path.GetFullPath(Path.Combine(L, e.FullName.Replace('/', '\\')));
                    if (!dst.StartsWith(L.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) continue;
                    Directory.CreateDirectory(Path.GetDirectoryName(dst));
                    for (int t = 0; ; t++)
                    {
                        try { e.ExtractToFile(dst, true); break; }
                        catch (IOException) when (t < 5) { System.Threading.Thread.Sleep(400); }
                    }
                    n++; pct(10 + 75 * n / entries.Count);
                }
                Log("copied " + n + " files");
            }
            say("Saving your choices ...");
            WriteConfig(L);
            // the folders Q6 keeps (an older install's lowercase ones are moved into them when Q6 starts)
            foreach (var pair in new[] { new[] { "BUILDS", "builds" }, new[] { "SAVES", "data" }, new[] { "BACKUPS", "backups" } })
                if (!Directory.Exists(Path.Combine(dir, pair[1]))) Directory.CreateDirectory(Path.Combine(dir, pair[0]));
            pct(90);
            say("Making shortcuts ...");
            try { MakeShortcut(dir, Path.Combine(dir, "Q6.lnk")); } catch { }
            if (desktop) MakeShortcut(dir, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Q6.lnk"));
            if (startMenu) MakeShortcut(dir, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Q6.lnk"));
            pct(100);
            Log("done");
            return dir;
        }
        catch (Exception e) { Log("FAILED: " + e); throw; }
    }
    void CloseQ6(string dir)
    {
        // a running Q6 holds its files: its server writes its process id in .run\server.json
        try
        {
            string sj = Path.Combine(dir, ".run", "server.json");
            if (!File.Exists(sj)) return;
            var o = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(sj));
            if (o == null || !o.ContainsKey("pid")) return;
            var p = Process.GetProcessById(Convert.ToInt32(o["pid"]));
            if (p.ProcessName.StartsWith("powershell", StringComparison.OrdinalIgnoreCase) || p.ProcessName.StartsWith("pwsh", StringComparison.OrdinalIgnoreCase))
            {
                p.Kill(); p.WaitForExit(3000); Log("closed the running Q6 (" + p.Id + ")");
            }
        }
        catch { }
        // any other Q6 running from this folder (an older or stuck one) also holds files and Q6's lock
        try
        {
            string q = "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pwsh.exe'";
            using (var mos = new System.Management.ManagementObjectSearcher(q))
                foreach (System.Management.ManagementObject o in mos.Get())
                {
                    string cl = o["CommandLine"] as string;
                    if (cl == null || cl.IndexOf(dir, StringComparison.OrdinalIgnoreCase) < 0 || cl.IndexOf("Q6.ps1", StringComparison.OrdinalIgnoreCase) < 0) continue;
                    try { var p = Process.GetProcessById(Convert.ToInt32(o["ProcessId"])); p.Kill(); p.WaitForExit(3000); Log("closed Q6 (" + p.Id + "): " + cl); } catch { }
                }
        }
        catch (Exception e) { Log("couldn't look for a running Q6: " + e.Message); }
    }
    static void DeleteDir(string d)
    {
        for (int t = 0; ; t++)
        {
            try
            {
                foreach (var f in Directory.GetFiles(d, "*", SearchOption.AllDirectories)) File.SetAttributes(f, FileAttributes.Normal);
                Directory.Delete(d, true); return;
            }
            catch (Exception) when (t < 5) { System.Threading.Thread.Sleep(500); }
        }
    }
    void WriteConfig(string dir)
    {
        // remember that the shortcut question was asked here, so Q6 doesn't ask again
        string f = Path.Combine(dir, "q6.json");
        var js = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        Dictionary<string, object> cfg = null;
        if (File.Exists(f)) { try { cfg = js.Deserialize<Dictionary<string, object>>(File.ReadAllText(f)); } catch { Log("q6.json couldn't be read: left as it is"); return; } }
        if (cfg == null) cfg = new Dictionary<string, object>();
        var app = cfg.ContainsKey("app") ? cfg["app"] as Dictionary<string, object> : null;
        if (app == null) { app = new Dictionary<string, object>(); cfg["app"] = app; }
        app["shortcutAsked"] = true;
        app["installedVersion"] = Version;
        File.WriteAllText(f, js.Serialize(cfg), new UTF8Encoding(false));
    }
    void MakeShortcut(string dir, string lnk)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(lnk));
            dynamic sh = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
            dynamic s = sh.CreateShortcut(lnk);
            string L = LauncherDir(dir);
            s.TargetPath = Path.Combine(L, "Q6.exe");
            s.WorkingDirectory = L;
            s.IconLocation = Path.Combine(L, "assets", "q6.ico") + ",0";
            s.Description = "Q6: play with vodka or Larp More Better, your mods and settings";
            s.Save();
            Log("shortcut: " + lnk);
        }
        catch (Exception e) { Log("shortcut " + lnk + " failed: " + e.Message); throw new InvalidOperationException("Couldn't make the shortcut " + lnk + ": " + e.Message); }
    }
    public static void StartQ6(string dir)
    {
        string L = LauncherDir(dir);
        Process.Start(new ProcessStartInfo(Path.Combine(L, "Q6.exe")) { WorkingDirectory = L, UseShellExecute = true });
    }
    void MoveOldLayout(string dir, string L)
    {
        // Q6 0.3 and older kept its program files at the top of the install folder: they go, and q6.json
        // (your choices) moves into LAUNCHER. Builds, saves, backups and logs are moved by Q6 when it starts.
        string oldCfg = Path.Combine(dir, "q6.json"), newCfg = Path.Combine(L, "q6.json");
        try { if (File.Exists(oldCfg) && !File.Exists(newCfg)) { File.Move(oldCfg, newCfg); Log("moved q6.json into LAUNCHER"); } } catch (Exception e) { Log("q6.json not moved: " + e.Message); }
        foreach (var sub in new[] { "app", "ui", "assets", ".run" })
        {
            string d = Path.Combine(dir, sub);
            try { if (Directory.Exists(d)) { DeleteDir(d); Log("removed the old " + sub + " folder"); } } catch (Exception e) { Log("old " + sub + " not removed: " + e.Message); }
        }
        foreach (var f in new[] { "Q6.exe", "Q6.exe.config", "Q6.vbs", "Q6 (with console).bat", "README.txt", "Install Q6.bat" })
        {
            string p = Path.Combine(dir, f);
            try { if (File.Exists(p)) File.Delete(p); } catch (Exception e) { Log("old " + f + " not removed: " + e.Message); }
        }
    }
}

class SetupForm : Form
{
    readonly Color bg = Color.FromArgb(14, 13, 20), panel = Color.FromArgb(28, 26, 40), text = Color.FromArgb(240, 238, 246), mute = Color.FromArgb(155, 151, 168);
    readonly Color accent = Color.FromArgb(217, 60, 230), line = Color.FromArgb(60, 58, 76);
    TextBox path; Label where, status; CheckBox desk, start, run; Button go, cancel, browse; ProgressBar bar;
    string done;

    public SetupForm()
    {
        AutoScaleDimensions = new SizeF(96F, 96F); AutoScaleMode = AutoScaleMode.Dpi;   // laid out at 100%, scaled to the screen
        Text = "Q6 setup " + Installer.Version;
        ClientSize = new Size(580, 460); StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false;
        BackColor = bg; ForeColor = text; Font = new Font("Segoe UI", 10f);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

        var logo = new PictureBox { Location = new Point(32, 28), Size = new Size(68, 68), SizeMode = PictureBoxSizeMode.Zoom, Image = Installer.Logo() };
        Controls.Add(logo);
        Controls.Add(new Label { Text = "Install Q6", Font = new Font("Segoe UI Semibold", 20f), AutoSize = false, Location = new Point(110, 24), Size = new Size(438, 44) });
        Controls.Add(new Label { Text = "One launcher for vodka and Larp More Better: your mods, settings and saves.", ForeColor = mute, AutoSize = false, Location = new Point(114, 68), Size = new Size(434, 44) });

        Controls.Add(new Label { Text = "Install location (a Q6 folder is made inside it)", AutoSize = false, Location = new Point(32, 122), Size = new Size(516, 22) });
        path = new TextBox { Location = new Point(32, 146), Size = new Size(404, 28), BackColor = panel, ForeColor = text, BorderStyle = BorderStyle.FixedSingle };
        Controls.Add(path);
        browse = Btn("Browse ...", new Point(446, 144), new Size(102, 30), false);
        browse.Click += (s, e) => Browse();
        where = new Label { ForeColor = Color.FromArgb(200, 160, 255), Location = new Point(32, 180), Size = new Size(516, 22), AutoEllipsis = true };
        Controls.Add(where);
        Controls.Add(new Label
        {
            Text = "The Q6 folder holds LAUNCHER (Q6 itself), BUILDS (vodka and LMB), SAVES, BACKUPS and LOGS, so pick a drive with room (10 GB or more).",
            ForeColor = mute, Location = new Point(32, 204), Size = new Size(516, 44)
        });
        desk = Tick("Make a desktop shortcut", 252); start = Tick("Add Q6 to the Start menu", 280); run = Tick("Open Q6 when done", 308);
        bar = new ProgressBar { Location = new Point(32, 344), Size = new Size(516, 6), Visible = false, Style = ProgressBarStyle.Continuous };
        Controls.Add(bar);
        status = new Label { ForeColor = mute, Location = new Point(32, 356), Size = new Size(516, 40) };
        Controls.Add(status);
        go = Btn("Install", new Point(408, 404), new Size(140, 38), true);
        go.Click += async (s, e) => await Go();
        cancel = Btn("Cancel", new Point(296, 404), new Size(100, 38), false);
        cancel.Click += (s, e) => Close();
        AcceptButton = go; CancelButton = cancel;

        path.TextChanged += (s, e) => UpdateWhere();
        Shown += async (s, e) =>
        {
            // finding the default folder looks at the drives: off the window's thread so it never hangs it
            path.Text = "Looking for your game folder ...";
            string def = await Task.Run(() => { try { return Installer.DefaultParent(); } catch { return @"C:\Games"; } });
            path.Text = def; path.SelectionStart = path.Text.Length;
        };
    }
    Button Btn(string t, Point p, Size sz, bool primary)
    {
        var b = new Button { Text = t, Location = p, Size = sz, FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand };
        if (primary) { b.BackColor = accent; b.ForeColor = Color.White; b.Font = new Font("Segoe UI Semibold", 10.5f); b.FlatAppearance.BorderSize = 0; }
        else { b.BackColor = panel; b.ForeColor = text; b.FlatAppearance.BorderColor = line; }
        Controls.Add(b); return b;
    }
    CheckBox Tick(string t, int y)
    {
        var c = new CheckBox { Text = t, Checked = true, AutoSize = true, Location = new Point(32, y), ForeColor = text };
        Controls.Add(c); return c;
    }
    void UpdateWhere()
    {
        string d = Installer.InstallDir(path.Text);
        if (d.Length == 0) { where.Text = ""; go.Text = "Install"; return; }
        bool upd = Installer.IsInstall(d);
        where.Text = "Q6 goes in:  " + d + (upd ? "   (an update: your builds, saves and settings stay)" : "");
        go.Text = upd ? "Update" : "Install";
    }
    void Browse()
    {
        using (var d = new FolderBrowserDialog { Description = "Where should Q6 go? A Q6 folder is made inside the folder you pick.", ShowNewFolderButton = true })
        {
            try { var cur = path.Text.Trim(); while (cur.Length > 0 && !Directory.Exists(cur)) cur = Path.GetDirectoryName(cur) ?? ""; if (cur.Length > 0) d.SelectedPath = cur; } catch { }
            if (d.ShowDialog(this) == DialogResult.OK) path.Text = d.SelectedPath;
        }
    }
    async Task Go()
    {
        if (done != null) { Close(); return; }
        go.Enabled = cancel.Enabled = browse.Enabled = path.Enabled = false; bar.Visible = true; bar.Value = 0;
        status.ForeColor = mute;
        string parent = path.Text; bool dk = desk.Checked, st = start.Checked;
        try
        {
            done = await Task.Run(() => new Installer().Install(parent, dk, st,
                m => BeginInvoke((Action)(() => status.Text = m)),
                p => BeginInvoke((Action)(() => bar.Value = Math.Max(0, Math.Min(100, p))))));
            status.ForeColor = Color.FromArgb(62, 230, 168);
            status.Text = "Q6 " + Installer.Version + " is in " + done + ".";
            if (run.Checked) { try { Installer.StartQ6(done); } catch (Exception e) { status.Text += " Couldn't open it: " + e.Message; } Close(); return; }
            go.Text = "Close";
        }
        catch (Exception e)
        {
            string d = Installer.InstallDir(parent);
            status.ForeColor = Color.FromArgb(255, 93, 108);
            status.Text = "Couldn't install: " + e.Message + (d.Length > 0 ? "  (details in " + Path.Combine(d, "LOGS", "install.log") + ")" : "");
            path.Enabled = browse.Enabled = cancel.Enabled = true; bar.Visible = false;
        }
        finally { go.Enabled = true; }
    }
}
