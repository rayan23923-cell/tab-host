// Azo Clinic Host for Windows: the control panel that runs the clinic server (clinic-system,
// started through clinic-system/desktop-host in "managed" mode) on a Windows PC, like the
// "عيادة + سيرفر" Android app does on a tablet. One window in Arabic with a tray icon: start,
// stop and watch the server, its addresses on the network, the admin login, backups and
// settings. Modelled on FileNest's offline control panel (hakamiraqi/File-manager-,
// offline/windows/panel).
//
// Built with the .NET Framework compiler that ships with Windows (C# 5):
//   csc /target:winexe /codepage:65001 /win32icon:icon.ico /win32manifest:app.manifest
//       /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.IO.Compression.dll
//       /r:System.IO.Compression.FileSystem.dll AzoClinicHost.cs
//
// Package layout (next to this exe): jre\ (Java runtime), server\lib\*.jar (the server),
// version.txt. Data (database, uploads, logs, TLS certificates, settings) lives in
// %LOCALAPPDATA%\AzoClinicHost, so reinstalling or updating never touches it.
//
// Command line: --autostart (from the Windows Run key: start in the tray and start the server),
// --headless (no window; start the server and keep it running, used by CI), --stop (stop the
// server this panel started, then exit), --backup (make a backup now, then exit),
// --screenshots <dir> (CI: a picture of every page).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: System.Reflection.AssemblyTitle("Azo Clinic Host")]
[assembly: System.Reflection.AssemblyProduct("Azo Clinic Host for Windows")]
[assembly: System.Reflection.AssemblyVersion("1.0.0.0")]

namespace AzoClinicHost
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            string root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            var engine = new Engine(root);

            if (args.Contains("--stop"))
            {
                // Close other panels of this folder first, or their watchdog would start the
                // server again (used by the installer before it replaces files).
                engine.ClosePanels();
                engine.StopLeftovers();
                return 0;
            }
            if (args.Contains("--backup"))
            {
                string result;
                bool ok = engine.BackupNow("manual", out result);
                Console.WriteLine(result);
                return ok ? 0 : 1;
            }
            int upd = Array.IndexOf(args, "--update-now");
            if (upd >= 0)
            {
                // Check, download, back up and install without the window (the installer starts
                // the panel again in the tray). An optional feed URL may follow.
                if (upd + 1 < args.Length && !args[upd + 1].StartsWith("--")) engine.Config.Set("UPDATE_FEED", args[upd + 1]);
                var updater = new Updater(engine);
                try
                {
                    var info = updater.Check();
                    if (info == null) { Console.WriteLine("up to date: " + engine.Version); return 0; }
                    string msg;
                    // The server of a running panel stops through the installer's --stop.
                    if (updater.Install(info, false, out msg)) { Console.WriteLine("installing " + info.Version); return 0; }
                    Console.WriteLine(msg);
                    return 1;
                }
                catch (Exception ex) { Console.WriteLine(ex.Message); return 1; }
            }
            int shots = Array.IndexOf(args, "--screenshots");
            if (shots >= 0 && shots + 1 < args.Length)
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                var form = new MainForm(engine, false);
                form.ScreenshotDir = Path.GetFullPath(args[shots + 1]);
                Application.Run(form);
                return 0;
            }
            if (args.Contains("--headless"))
            {
                engine.Start();
                if (engine.CurrentState != State.Running) return 1;
                engine.StartAutoBackup();
                Thread.Sleep(Timeout.Infinite);
                return 0;
            }

            bool created;
            using (var mutex = new Mutex(true, "Local\\AzoClinicHostPanel", out created))
            {
                if (!created)
                {
                    // Already open: bring that window forward instead.
                    try { EventWaitHandle.OpenExisting("Local\\AzoClinicHostPanelShow").Set(); } catch { }
                    return 0;
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                // --updated=tray|show: started again by the installer after an update.
                string updated = args.FirstOrDefault(a => a.StartsWith("--updated")) ?? "";
                var main = new MainForm(engine, args.Contains("--autostart") || updated == "--updated=tray" || updated == "--updated");
                main.ForceStart = updated.Length > 0;
                Application.Run(main);
                GC.KeepAlive(mutex);
            }
            return 0;
        }
    }

    enum State { Stopped, Starting, Running, Stopping, Error }

    // Settings of this panel, as KEY=VALUE lines in the data folder (the install folder may be
    // read-only under Program Files).
    class Config
    {
        public readonly string File;
        readonly Dictionary<string, string> values = new Dictionary<string, string>();

        public static readonly string[][] Defaults =
        {
            new[] { "HTTP_PORT", "8080", "منفذ الخادم (HTTP). التطبيقات تتصل به." },
            new[] { "HTTPS_PORT", "8443", "منفذ الاتصال الآمن (HTTPS)." },
            new[] { "LOCAL_HTTPS", "1", "1 = اتصال آمن بشهادة محلية بدون إنترنت، مثل تطبيق الأندرويد." },
            new[] { "HOST_NAME", "azo-clinic", "اسم السيرفر على الشبكة: azo-clinic.local" },
            new[] { "AUTO_START_SERVER", "1", "1 = يبدأ الخادم عند فتح اللوحة." },
            new[] { "AUTO_BACKUP", "1", "1 = نسخة احتياطية تلقائية كل يوم." },
            new[] { "KEEP_BACKUPS", "14", "عدد النسخ الاحتياطية التلقائية التي تُحفظ." },
            new[] { "BACKUP_DIR", "", "مجلد النسخ الاحتياطية. فارغ = Documents\\AzoClinicBackups" },
            new[] { "JAVA_MEMORY_MB", "1024", "أقصى ذاكرة للخادم بالميغابايت." },
            new[] { "AUTO_UPDATE", "1", "1 = تحديث السيرفر تلقائياً عند صدور نسخة جديدة." },
            new[] { "UPDATE_HOUR", "3", "ساعة تثبيت التحديث التلقائي (0-23)، ليلاً حتى لا يتوقف العمل." },
            new[] { "UPDATE_AT_ONCE", "0", "1 = تثبيت التحديث فور تنزيله بدل انتظار ساعة التحديث." },
            new[] { "UPDATE_FEED", "", "رابط ملف التحديثات. فارغ = إصدارات GitHub." },
            new[] { "NTFY_ENABLED", "0", "1 = إرسال إشعارات العيادة إلى الهواتف عبر ntfy (يحتاج إنترنت)." },
            new[] { "NTFY_SERVER", "https://ntfy.sh", "سيرفر ntfy، أو عنوان سيرفر خاص بالعيادة." },
            new[] { "NTFY_TOPIC", "", "اسم قناة ntfy. سرّي: كل من يعرفه يقرأ الإشعارات. فارغ = يُولَّد اسم عشوائي." },
            new[] { "NTFY_TOKEN", "", "رمز الدخول إلى ntfy إذا كانت القناة محمية (اختياري)." },
            new[] { "NTFY_DETAILS", "0", "1 = إظهار أسماء المرضى في إشعارات ntfy." },
        };

        public Config(string file)
        {
            File = file;
            foreach (var d in Defaults) values[d[0]] = d[1];
            try
            {
                if (System.IO.File.Exists(file))
                {
                    foreach (var raw in System.IO.File.ReadAllLines(file, Encoding.UTF8))
                    {
                        var line = raw.Trim();
                        if (line.Length == 0 || line.StartsWith("#")) continue;
                        int eq = line.IndexOf('=');
                        if (eq > 0) values[line.Substring(0, eq).Trim()] = line.Substring(eq + 1).Trim();
                    }
                }
            }
            catch { }
            // An install from before ntfy gets its own random topic once.
            if (Exists && Get("NTFY_TOPIC").Length == 0) try { Save(); } catch { }
        }

        // Anyone who knows the topic can read it, so it must not be guessable (60 random bits).
        static string NewTopic()
        {
            const string letters = "abcdefghjkmnpqrstuvwxyz023456789";
            var bytes = new byte[12];
            using (var rng = System.Security.Cryptography.RandomNumberGenerator.Create()) rng.GetBytes(bytes);
            return "azo-" + new string(bytes.Select(b => letters[b % letters.Length]).ToArray());
        }

        public bool Exists { get { return System.IO.File.Exists(File); } }

        public string Get(string key) { string v; return values.TryGetValue(key, out v) ? v : ""; }
        public int GetInt(string key, int fallback) { int v; return int.TryParse(Get(key), out v) ? v : fallback; }
        public bool GetBool(string key) { return Get(key) == "1"; }
        public void Set(string key, string value) { values[key] = value ?? ""; }

        public void Save()
        {
            if (Get("NTFY_TOPIC").Length == 0) Set("NTFY_TOPIC", NewTopic());
            var sb = new StringBuilder();
            sb.AppendLine("# Azo Clinic Host settings. Edit from the panel's Settings page.");
            foreach (var d in Defaults)
            {
                sb.AppendLine("# " + d[2]);
                sb.AppendLine(d[0] + "=" + Get(d[0]));
            }
            Directory.CreateDirectory(Path.GetDirectoryName(File));
            System.IO.File.WriteAllText(File, sb.ToString(), new UTF8Encoding(false));
        }
    }

    class Engine
    {
        public readonly string Root, DataDir;
        public Config Config;
        public event Action<string> Logged;
        public event Action StateChanged;
        // Raised when the /server-admin web page changed settings (settings.request), so the window can reload them.
        public event Action ConfigChanged;
        public string LastError = "";

        Process server;
        volatile bool wanted;
        State state = State.Stopped;
        readonly object gate = new object();
        readonly List<DateTime> restarts = new List<DateTime>();
        Thread watchdog, autoBackup;
        readonly object backupGate = new object();

        public Engine(string root)
        {
            Root = root;
            string over = Environment.GetEnvironmentVariable("AZO_CLINIC_HOST_DATA");
            DataDir = !string.IsNullOrEmpty(over) ? over
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AzoClinicHost");
            Directory.CreateDirectory(DataDir);
            Directory.CreateDirectory(LogDir);
            Config = new Config(Path.Combine(DataDir, "panel-config.txt"));
        }

        public State CurrentState { get { return state; } }
        public string LogDir { get { return Path.Combine(DataDir, "logs"); } }
        public string DatabaseFile { get { return Path.Combine(DataDir, "clinicsystem.db"); } }
        public string UploadsDir { get { return Path.Combine(DataDir, "uploads"); } }
        public string PidFile { get { return Path.Combine(DataDir, "server.pid"); } }
        public int HttpPort { get { return Config.GetInt("HTTP_PORT", 8080); } }
        public int HttpsPort { get { return Config.GetInt("HTTPS_PORT", 8443); } }
        public bool LocalHttps { get { return Config.GetBool("LOCAL_HTTPS"); } }
        public string HostName
        {
            get
            {
                var h = Config.Get("HOST_NAME").Trim().ToLowerInvariant();
                if (h.EndsWith(".local")) h = h.Substring(0, h.Length - 6);
                return h.Length == 0 ? "azo-clinic" : h;
            }
        }
        public string BackupDir
        {
            get
            {
                var d = Config.Get("BACKUP_DIR").Trim();
                if (d.Length > 0) return d;
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "AzoClinicBackups");
            }
        }
        public string Version
        {
            get
            {
                try { return File.ReadAllText(Path.Combine(Root, "version.txt")).Trim(); } catch { return "dev"; }
            }
        }

        public string JavaExe
        {
            get
            {
                // javaw.exe: the GUI-subsystem build of the same JVM, so no console window can ever
                // appear (its output still reaches server-console.log through the pipes below).
                var bundled = Path.Combine(Root, @"jre\bin\javaw.exe");
                return File.Exists(bundled) ? bundled : "javaw.exe";
            }
        }

        // ---- log ----------------------------------------------------------------------------

        public void Log(string msg)
        {
            string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + msg;
            try
            {
                var file = Path.Combine(LogDir, "panel.log");
                var fi = new FileInfo(file);
                if (fi.Exists && fi.Length > 2 * 1024 * 1024) { File.Delete(file + ".old"); File.Move(file, file + ".old"); }
                File.AppendAllText(file, line + Environment.NewLine, Encoding.UTF8);
            }
            catch { }
            var h = Logged;
            if (h != null) h(line);
        }

        void SetState(State s)
        {
            state = s;
            var h = StateChanged;
            if (h != null) try { h(); } catch { }
        }

        // ---- network ------------------------------------------------------------------------

        public static List<string> LocalAddresses()
        {
            var list = new List<string>();
            try
            {
                foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (ni.OperationalStatus != OperationalStatus.Up) continue;
                    if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback || ni.NetworkInterfaceType == NetworkInterfaceType.Tunnel) continue;
                    string d = (ni.Description + " " + ni.Name).ToLowerInvariant();
                    if (d.Contains("virtual") || d.Contains("vmware") || d.Contains("hyper-v") || d.Contains("vethernet") || d.Contains("loopback") || d.Contains("bluetooth")) continue;
                    var props = ni.GetIPProperties();
                    bool gw = props.GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any));
                    foreach (var ua in props.UnicastAddresses)
                    {
                        if (ua.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                        var ip = ua.Address.ToString();
                        if (ip.StartsWith("169.254.") || ip.StartsWith("127.")) continue;
                        if (gw) list.Insert(0, ip); else list.Add(ip);
                    }
                }
            }
            catch { }
            return list.Distinct().ToList();
        }

        public string LanIp
        {
            get { var l = LocalAddresses(); return l.Count > 0 ? l[0] : "127.0.0.1"; }
        }

        public string LocalUrl { get { return "http://127.0.0.1:" + HttpPort + "/"; } }
        public string LanUrl { get { return "http://" + LanIp + ":" + HttpPort + "/"; } }
        public string SecureUrl { get { return "https://" + HostName + ".local:" + HttpsPort + "/"; } }
        public string HttpsSetupUrl { get { return "http://" + LanIp + ":" + HttpPort + "/https-setup"; } }

        public static bool TcpInUse(int port)
        {
            try
            {
                return IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Any(e => e.Port == port);
            }
            catch { return false; }
        }

        public bool Healthy()
        {
            try
            {
                var req = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + HttpPort + "/health");
                req.Timeout = 3000;
                req.Proxy = null;
                using (var resp = (HttpWebResponse)req.GetResponse()) return (int)resp.StatusCode == 200;
            }
            catch { return false; }
        }

        // The admin account the server created on its first start (written by desktop-host).
        public string[] AdminLogin()
        {
            string email = "admin@clinic.local", password = "";
            try
            {
                var f = Path.Combine(DataDir, "config.properties");
                if (File.Exists(f))
                {
                    foreach (var raw in File.ReadAllLines(f))
                    {
                        var line = raw.Trim();
                        if (line.StartsWith("admin_email=")) email = Unescape(line.Substring(12));
                        else if (line.StartsWith("admin_password=")) password = Unescape(line.Substring(15));
                    }
                }
            }
            catch { }
            return new[] { email, password };
        }

        static string Unescape(string v) { return v.Replace("\\:", ":").Replace("\\=", "=").Replace("\\\\", "\\"); }

        // ---- start / stop -------------------------------------------------------------------

        public void Start()
        {
            lock (gate)
            {
                if (state == State.Running || state == State.Starting) return;
                wanted = true;
                restarts.Clear();
                LastError = "";
                SetState(State.Starting);
                if (!Launch()) { wanted = false; SetState(State.Error); return; }
            }
            bool ok = WaitHealthy(180);
            lock (gate)
            {
                if (!wanted) return;
                if (ok)
                {
                    SetState(State.Running);
                    Log("الخادم يعمل: " + LanUrl);
                }
                else
                {
                    LastError = LastError.Length > 0 ? LastError : "لم يستجب الخادم خلال 3 دقائق. راجع السجل.";
                    Log(LastError);
                    KillServer();
                    wanted = false;
                    SetState(State.Error);
                    return;
                }
            }
            EnsureWatchdog();
            EnsureRequestWatcher();
        }

        bool WaitHealthy(int seconds)
        {
            for (int i = 0; i < seconds * 2; i++)
            {
                if (!wanted) return false;
                if (Healthy()) return true;
                var p = server;
                if (p == null || p.HasExited)
                {
                    LastError = "توقف الخادم أثناء التشغيل. راجع السجل (logs).";
                    return false;
                }
                Thread.Sleep(500);
            }
            return false;
        }

        bool Launch()
        {
            if (TcpInUse(HttpPort) && !Healthy())
            {
                LastError = "المنفذ " + HttpPort + " مستخدم من برنامج آخر. غيّره من الإعدادات.";
                Log(LastError);
                return false;
            }
            if (Healthy())
            {
                // A server from an earlier panel is still running; stop it first.
                StopLeftovers();
            }
            var lib = Path.Combine(Root, @"server\lib");
            if (!Directory.Exists(lib))
            {
                LastError = "ملفات الخادم غير موجودة في " + lib;
                Log(LastError);
                return false;
            }
            File.Delete(Path.Combine(DataDir, "stop.request"));
            int mem = Math.Max(256, Config.GetInt("JAVA_MEMORY_MB", 1024));
            var psi = new ProcessStartInfo(JavaExe,
                "-Xms64m -Xmx" + mem + "m -Dfile.encoding=UTF-8 -Djava.awt.headless=true -cp \"" + lib + "\\*\" com.clinichost.desktop.MainKt")
            {
                UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = DataDir,
                RedirectStandardOutput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8,
            };
            psi.EnvironmentVariables["CLINIC_HOST_HOME"] = DataDir;
            psi.EnvironmentVariables["CLINIC_HOST_MANAGED"] = "1";
            psi.EnvironmentVariables["SERVER_PORT"] = HttpPort.ToString();
            psi.EnvironmentVariables["HTTPS_PORT"] = HttpsPort.ToString();
            psi.EnvironmentVariables["LOCAL_HTTPS"] = LocalHttps ? "true" : "false";
            psi.EnvironmentVariables["LOCAL_HOSTNAME"] = HostName;
            psi.EnvironmentVariables["TLS_DIR"] = Path.Combine(DataDir, "tls");
            psi.EnvironmentVariables["UPLOADS_PATH"] = UploadsDir;
            psi.EnvironmentVariables["DATABASE_PATH"] = DatabaseFile;
            try
            {
                var console = Path.Combine(LogDir, "server-console.log");
                try
                {
                    var fi = new FileInfo(console);
                    if (fi.Exists && fi.Length > 5 * 1024 * 1024) { File.Delete(console + ".old"); File.Move(console, console + ".old"); }
                }
                catch { }
                var p = new Process { StartInfo = psi, EnableRaisingEvents = true };
                DataReceivedEventHandler sink = (s, e) =>
                {
                    if (e.Data == null) return;
                    try { lock (backupGate) File.AppendAllText(console, e.Data + Environment.NewLine, Encoding.UTF8); } catch { }
                };
                p.OutputDataReceived += sink;
                p.ErrorDataReceived += sink;
                p.Start();
                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
                server = p;
                File.WriteAllText(PidFile, p.Id.ToString());
                Log("بدء تشغيل الخادم (Java " + p.Id + ")");
                return true;
            }
            catch (Exception ex)
            {
                LastError = "تعذّر تشغيل Java: " + ex.Message;
                Log(LastError);
                return false;
            }
        }

        // ---- requests from the /server-admin web page (desktop-host's PanelHostControl) ----------

        Thread requestWatcher;

        void EnsureRequestWatcher()
        {
            if (requestWatcher != null && requestWatcher.IsAlive) return;
            requestWatcher = new Thread(RequestLoop) { IsBackground = true, Name = "web-requests" };
            requestWatcher.Start();
        }

        void RequestLoop()
        {
            while (true)
            {
                Thread.Sleep(1000);
                try
                {
                    var settingsFile = Path.Combine(DataDir, "settings.request");
                    if (File.Exists(settingsFile))
                    {
                        var lines = File.ReadAllLines(settingsFile, Encoding.UTF8);
                        File.Delete(settingsFile);
                        bool restart = ApplyWebSettings(lines);
                        if (restart && wanted)
                        {
                            Thread.Sleep(1500); // let the page get its answer first
                            Stop();
                            Start();
                        }
                    }
                    var restartFile = Path.Combine(DataDir, "restart.request");
                    if (File.Exists(restartFile))
                    {
                        File.Delete(restartFile);
                        if (wanted)
                        {
                            Log("إعادة تشغيل الخادم من صفحة الإعدادات في المتصفح");
                            Thread.Sleep(1500);
                            Stop();
                            Start();
                        }
                    }
                }
                catch (Exception ex) { Log("تعذّر تنفيذ طلب صفحة الإعدادات: " + ex.Message); }
            }
        }

        static readonly string[] RestartKeys = { "HTTP_PORT", "HTTPS_PORT", "LOCAL_HTTPS", "HOST_NAME", "JAVA_MEMORY_MB" };

        // Saves KEY=VALUE lines sent by the web page; only keys this panel knows. Returns whether the server must restart.
        bool ApplyWebSettings(string[] lines)
        {
            bool restart = false;
            var changed = new List<string>();
            foreach (var raw in lines)
            {
                int eq = raw.IndexOf('=');
                if (eq <= 0) continue;
                string key = raw.Substring(0, eq).Trim(), value = raw.Substring(eq + 1).Trim();
                if (!Config.Defaults.Any(d => d[0] == key)) continue;
                if (Config.Get(key) == value) continue;
                Config.Set(key, value);
                changed.Add(key);
                if (RestartKeys.Contains(key)) restart = true;
            }
            if (changed.Count == 0) return false;
            Config.Save();
            Log("غُيّرت الإعدادات من صفحة المتصفح: " + string.Join("، ", changed.ToArray()));
            var h = ConfigChanged;
            if (h != null) try { h(); } catch { }
            return restart;
        }

        // Asks the running server to send a test notification with the saved ntfy settings. Null = sent.
        public string TestNtfy()
        {
            if (!Healthy()) return "الخادم متوقف. شغّله أولاً.";
            var res = Path.Combine(DataDir, "ntfy-test.result");
            if (File.Exists(res)) File.Delete(res);
            File.WriteAllText(Path.Combine(DataDir, "ntfy-test.request"), "test", new UTF8Encoding(false));
            for (int i = 0; i < 60; i++)
            {
                Thread.Sleep(500);
                if (!File.Exists(res)) continue;
                string answer;
                try { answer = File.ReadAllText(res, Encoding.UTF8).Trim(); } catch { continue; }
                if (answer.Length == 0) continue;
                try { File.Delete(res); } catch { }
                return answer == "ok" ? null : answer.StartsWith("error: ") ? answer.Substring(7) : answer;
            }
            return "لم يرد الخادم على طلب التجربة.";
        }

        void EnsureWatchdog()
        {
            if (watchdog != null && watchdog.IsAlive) return;
            watchdog = new Thread(WatchLoop) { IsBackground = true, Name = "watchdog" };
            watchdog.Start();
        }

        // Starts the server again if it stops on its own (a crash, or killed from Task Manager).
        void WatchLoop()
        {
            while (true)
            {
                Thread.Sleep(3000);
                if (!wanted) continue;
                var p = server;
                if (p != null && !p.HasExited) continue;
                lock (gate)
                {
                    if (!wanted || state == State.Starting) continue;
                    restarts.RemoveAll(t => (DateTime.Now - t).TotalMinutes > 10);
                    if (restarts.Count >= 5)
                    {
                        wanted = false;
                        LastError = "توقف الخادم 5 مرات خلال 10 دقائق، فلم يُعد تشغيله. راجع السجل.";
                        Log(LastError);
                        SetState(State.Error);
                        continue;
                    }
                    restarts.Add(DateTime.Now);
                    Log("توقف الخادم فجأة، يُعاد تشغيله");
                    SetState(State.Starting);
                    if (!Launch()) { wanted = false; SetState(State.Error); continue; }
                }
                bool ok = WaitHealthy(180);
                lock (gate)
                {
                    if (!wanted) continue;
                    SetState(ok ? State.Running : State.Starting);
                    if (ok) Log("عاد الخادم للعمل");
                }
            }
        }

        public void Stop()
        {
            lock (gate)
            {
                wanted = false;
                if (server == null || server.HasExited) { server = null; SetState(State.Stopped); return; }
                SetState(State.Stopping);
            }
            Log("إيقاف الخادم");
            StopProcess(server);
            server = null;
            try { File.Delete(PidFile); } catch { }
            SetState(State.Stopped);
            Log("الخادم متوقف");
        }

        void KillServer()
        {
            try { if (server != null && !server.HasExited) server.Kill(); } catch { }
            server = null;
        }

        // Asks the server to stop cleanly (it checkpoints the database), and kills it after 20 s.
        void StopProcess(Process p)
        {
            try { File.WriteAllText(Path.Combine(DataDir, "stop.request"), "stop"); } catch { }
            try
            {
                if (!p.WaitForExit(20000))
                {
                    Log("لم يتوقف الخادم خلال 20 ثانية، فأُغلق بالقوة");
                    p.Kill();
                    p.WaitForExit(5000);
                }
            }
            catch { }
            try { File.Delete(Path.Combine(DataDir, "stop.request")); } catch { }
        }

        public void ClosePanels()
        {
            int self = Process.GetCurrentProcess().Id;
            foreach (var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(Application.ExecutablePath)))
            {
                try
                {
                    if (p.Id == self) continue;
                    if (!string.Equals(p.MainModule.FileName, Application.ExecutablePath, StringComparison.OrdinalIgnoreCase)) continue;
                    p.Kill();
                    p.WaitForExit(5000);
                }
                catch { }
            }
        }

        // --stop from the command line, or a server left from an earlier panel.
        public void StopLeftovers()
        {
            Process p = null;
            try
            {
                int pid;
                if (File.Exists(PidFile) && int.TryParse(File.ReadAllText(PidFile).Trim(), out pid))
                {
                    p = Process.GetProcessById(pid);
                    if (p.ProcessName.IndexOf("java", StringComparison.OrdinalIgnoreCase) < 0) p = null;
                }
            }
            catch { p = null; }
            if (p != null) StopProcess(p);
            try { File.Delete(PidFile); } catch { }
        }

        // ---- backups ------------------------------------------------------------------------

        public List<FileInfo> Backups()
        {
            try
            {
                var d = new DirectoryInfo(BackupDir);
                if (!d.Exists) return new List<FileInfo>();
                return d.GetFiles("*.zip").OrderByDescending(f => f.LastWriteTime).ToList();
            }
            catch { return new List<FileInfo>(); }
        }

        // A zip with the same layout as the Android server's backups (clinicsystem.db and
        // uploads\), so a backup from the tablet restores here and the other way round.
        public bool BackupNow(string reason, out string result)
        {
            lock (backupGate)
            {
                string tmp = Path.Combine(DataDir, "backup-copy.db");
                try
                {
                    Directory.CreateDirectory(BackupDir);
                    string stamp = DateTime.Now.ToString("yyyy-MM-dd_HHmmss");
                    string zip = Path.Combine(BackupDir, "azo-clinic-backup-" + stamp + (reason == "auto" ? "" : "-" + reason) + ".zip");
                    if (File.Exists(tmp)) File.Delete(tmp);
                    // Asked through the data folder, so this also works from `--backup` in
                    // another process while the panel's server runs.
                    bool running = Healthy();
                    if (running)
                    {
                        // A consistent copy made by the server itself while it keeps serving.
                        var res = Path.Combine(DataDir, "backup.result");
                        if (File.Exists(res)) File.Delete(res);
                        File.WriteAllText(Path.Combine(DataDir, "backup.request"), tmp, new UTF8Encoding(false));
                        string answer = null;
                        for (int i = 0; i < 600 && answer == null; i++)
                        {
                            Thread.Sleep(500);
                            if (File.Exists(res)) { try { answer = File.ReadAllText(res).Trim(); File.Delete(res); } catch { } }
                        }
                        if (answer == null) throw new Exception("لم يرد الخادم على طلب النسخ");
                        if (answer != "ok") throw new Exception(answer);
                    }
                    else if (File.Exists(DatabaseFile))
                    {
                        File.Copy(DatabaseFile, tmp, true);
                    }
                    else throw new Exception("لا توجد قاعدة بيانات بعد. شغّل الخادم مرة أولاً.");

                    using (var fs = new FileStream(zip + ".part", FileMode.Create))
                    using (var archive = new ZipArchive(fs, ZipArchiveMode.Create))
                    {
                        archive.CreateEntryFromFile(tmp, "clinicsystem.db", CompressionLevel.Optimal);
                        if (Directory.Exists(UploadsDir))
                        {
                            foreach (var f in Directory.GetFiles(UploadsDir, "*", SearchOption.AllDirectories))
                            {
                                string rel = f.Substring(UploadsDir.Length).TrimStart('\\').Replace('\\', '/');
                                archive.CreateEntryFromFile(f, "uploads/" + rel, CompressionLevel.Fastest);
                            }
                        }
                        var props = Path.Combine(DataDir, "config.properties");
                        if (File.Exists(props)) archive.CreateEntryFromFile(props, "windows-host/config.properties");
                    }
                    if (File.Exists(zip)) File.Delete(zip);
                    File.Move(zip + ".part", zip);
                    result = zip;
                    Log("نسخة احتياطية: " + zip);
                    if (reason == "auto") Prune();
                    return true;
                }
                catch (Exception ex)
                {
                    result = ex.Message;
                    Log("تعذّرت النسخة الاحتياطية: " + ex.Message);
                    return false;
                }
                finally
                {
                    try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                }
            }
        }

        void Prune()
        {
            int keep = Math.Max(1, Config.GetInt("KEEP_BACKUPS", 14));
            var autos = Backups().Where(f => System.Text.RegularExpressions.Regex.IsMatch(f.Name, @"^azo-clinic-backup-[0-9_-]+\.zip$")).ToList();
            foreach (var f in autos.Skip(keep)) { try { f.Delete(); } catch { } }
        }

        // Keeps the newest `keep` backups made for `reason` (e.g. before-update).
        public void PruneBackups(string reason, int keep)
        {
            var list = Backups().Where(f => f.Name.EndsWith("-" + reason + ".zip", StringComparison.OrdinalIgnoreCase)).ToList();
            foreach (var f in list.Skip(keep)) { try { f.Delete(); } catch { } }
        }

        public bool Restore(string zip, out string message)
        {
            bool wasRunning = wanted;
            string safety;
            if (File.Exists(DatabaseFile) && !BackupNow("before-restore", out safety))
            {
                message = "تعذّرت النسخة الاحتياطية قبل الاستعادة: " + safety;
                return false;
            }
            Stop();
            try
            {
                using (var archive = ZipFile.OpenRead(zip))
                {
                    if (!archive.Entries.Any(e => e.FullName == "clinicsystem.db")) throw new Exception("الملف لا يحتوي على قاعدة بيانات العيادة (clinicsystem.db)");
                    foreach (var suffix in new[] { "", "-wal", "-shm", "-journal" })
                    {
                        var f = DatabaseFile + suffix;
                        if (File.Exists(f)) File.Delete(f);
                    }
                    if (Directory.Exists(UploadsDir)) Directory.Delete(UploadsDir, true);
                    foreach (var e in archive.Entries)
                    {
                        string name = e.FullName.Replace('\\', '/');
                        if (name.EndsWith("/") || name.Contains("..")) continue;
                        string dest = null;
                        if (name == "clinicsystem.db" || name == "clinicsystem.db-wal") dest = Path.Combine(DataDir, name);
                        else if (name.StartsWith("uploads/")) dest = Path.Combine(UploadsDir, name.Substring(8).Replace('/', '\\'));
                        if (dest == null) continue;
                        Directory.CreateDirectory(Path.GetDirectoryName(dest));
                        e.ExtractToFile(dest, true);
                    }
                }
                Log("استُعيدت النسخة: " + zip);
                message = "تمت الاستعادة.";
                return true;
            }
            catch (Exception ex)
            {
                message = ex.Message;
                Log("تعذّرت الاستعادة: " + ex.Message);
                return false;
            }
            finally
            {
                if (wasRunning) new Thread(Start) { IsBackground = true }.Start();
            }
        }

        // A backup once a day while the server runs (and once soon after start if the last one is older).
        public void StartAutoBackup()
        {
            if (autoBackup != null) return;
            autoBackup = new Thread(() =>
            {
                Thread.Sleep(60000);
                while (true)
                {
                    try
                    {
                        if (Config.GetBool("AUTO_BACKUP") && state == State.Running)
                        {
                            var last = Backups().FirstOrDefault();
                            if (last == null || (DateTime.Now - last.LastWriteTime).TotalHours >= 24)
                            {
                                string r;
                                BackupNow("auto", out r);
                            }
                        }
                    }
                    catch { }
                    Thread.Sleep(10 * 60000);
                }
            }) { IsBackground = true, Name = "auto-backup" };
            autoBackup.Start();
        }

        // ---- firewall -----------------------------------------------------------------------

        const string RuleName = "Azo Clinic Host";

        public bool FirewallReady()
        {
            try
            {
                var psi = new ProcessStartInfo("netsh", "advfirewall firewall show rule name=\"" + RuleName + "\" verbose")
                { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true };
                using (var p = Process.Start(psi))
                {
                    string output = p.StandardOutput.ReadToEnd();
                    p.WaitForExit(10000);
                    return p.ExitCode == 0 && output.IndexOf(JavaExe, StringComparison.OrdinalIgnoreCase) >= 0;
                }
            }
            catch { return false; }
        }

        // Lets phones and other computers reach the server (asks for administrator rights once).
        public bool SetupFirewall()
        {
            string java = Path.GetFullPath(JavaExe);
            string args = "/c netsh advfirewall firewall delete rule name=\"" + RuleName + "\" >nul & " +
                "netsh advfirewall firewall add rule name=\"" + RuleName + "\" dir=in action=allow program=\"" + java + "\" enable=yes profile=any";
            try
            {
                var psi = new ProcessStartInfo("cmd.exe", args) { UseShellExecute = true, Verb = "runas", WindowStyle = ProcessWindowStyle.Hidden };
                using (var p = Process.Start(psi)) p.WaitForExit(60000);
                bool ok = FirewallReady();
                Log(ok ? "سُمح لأجهزة الشبكة بالوصول إلى الخادم (جدار الحماية)" : "لم يُضف استثناء جدار الحماية");
                return ok;
            }
            catch (Exception ex)
            {
                Log("أُلغي طلب صلاحية المسؤول: " + ex.Message);
                return false;
            }
        }
    }

    // ---- server updates -------------------------------------------------------------------
    //
    // The server for Windows has its own releases, apart from the app's: every build of the
    // release branch publishes `server-v<version>` (version = app version + build number, e.g.
    // 1.0.39.57) with its installer, and refreshes latest-server.json on the fixed release
    // `server-latest`. The panel reads that feed, downloads the installer, checks its SHA-256,
    // makes a backup and runs the installer silently over this folder; the installer stops the
    // server, replaces jre\ and server\, and starts the panel again (installer.iss, /AZOUPDATE).

    class UpdateInfo
    {
        public string Version = "", SetupName = "", SetupUrl = "", Sha256 = "", NotesAr = "", ReleaseDate = "", PageUrl = "";
        public long Size;
        public bool Mandatory;
    }

    class Updater
    {
        public const string DefaultFeed = "https://github.com/rayan23923-cell/tab-host/releases/download/server-latest/latest-server.json";
        public const string ReleasesPage = "https://github.com/rayan23923-cell/tab-host/releases";

        readonly Engine engine;
        readonly object gate = new object();
        public UpdateInfo Available;
        public DateTime LastCheck = DateTime.MinValue;
        public string Status = "", LastError = "", JustUpdated = "", FailedUpdate = "";
        public int Progress = -1;
        public volatile bool Busy;
        public event Action Changed;
        public event Action<UpdateInfo> Found;
        // Set by the window: close it (the installer is about to replace this exe).
        public Action ExitForUpdate;
        Thread loop;
        string announced = "";
        volatile bool installing;

        public Updater(Engine engine)
        {
            this.engine = engine;
            // ServicePointManager defaults to TLS 1.0 on .NET 4.x; GitHub needs TLS 1.2.
            try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; } catch { }
            // What happened to the update started by the panel before this one.
            var pending = PendingFile;
            try
            {
                if (File.Exists(pending))
                {
                    var wanted = File.ReadAllText(pending).Trim();
                    File.Delete(pending);
                    if (Ver(engine.Version) >= Ver(wanted)) { JustUpdated = engine.Version; engine.Log("تم تحديث السيرفر إلى النسخة " + engine.Version); }
                    else { FailedUpdate = wanted; engine.Log("لم يكتمل تحديث السيرفر إلى " + wanted + " (السجل: " + SetupLog + ")"); }
                }
            }
            catch { }
        }

        public string Feed { get { var f = engine.Config.Get("UPDATE_FEED").Trim(); return f.Length > 0 ? f : DefaultFeed; } }
        string Dir { get { return Path.Combine(engine.DataDir, "updates"); } }
        string PendingFile { get { return Path.Combine(Dir, "pending.txt"); } }
        public string SetupLog { get { return Path.Combine(engine.LogDir, "update-setup.log"); } }
        public bool AutoUpdate { get { return engine.Config.GetBool("AUTO_UPDATE"); } }

        public static System.Version Ver(string v)
        {
            var m = System.Text.RegularExpressions.Regex.Match(v ?? "", @"\d+(\.\d+){0,3}");
            System.Version r;
            if (m.Success && System.Version.TryParse(m.Value.Contains(".") ? m.Value : m.Value + ".0", out r)) return r;
            return new System.Version(0, 0);
        }

        void Set(string status, int progress)
        {
            Status = status;
            Progress = progress;
            var c = Changed;
            if (c != null) try { c(); } catch { }
        }

        static WebRequest Request(string url, int timeoutMs)
        {
            var req = WebRequest.Create(url);
            req.Timeout = timeoutMs;
            var http = req as HttpWebRequest;
            if (http != null)
            {
                http.UserAgent = "AzoClinicHost";
                http.ReadWriteTimeout = timeoutMs;
                http.AllowAutoRedirect = true;
                http.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            }
            return req;
        }

        // Reads the feed. Available is the newer server, or null when this one is the newest.
        public UpdateInfo Check()
        {
            lock (gate)
            {
                Busy = true;
                try
                {
                    Set("جاري البحث عن تحديث...", -1);
                    string json;
                    using (var res = Request(Feed, 30000).GetResponse())
                    using (var r = new StreamReader(res.GetResponseStream(), Encoding.UTF8))
                        json = r.ReadToEnd();
                    var info = new UpdateInfo
                    {
                        Version = Str(json, "version"), SetupName = Str(json, "setup"), SetupUrl = Str(json, "setupUrl"),
                        Sha256 = Str(json, "sha256").ToLowerInvariant(), NotesAr = Str(json, "notesAr"),
                        ReleaseDate = Str(json, "releaseDate"), PageUrl = Str(json, "page"),
                        Mandatory = System.Text.RegularExpressions.Regex.IsMatch(json, "\"mandatory\"\\s*:\\s*true"),
                    };
                    long size; long.TryParse(Num(json, "sizeBytes"), out size); info.Size = size;
                    if (info.Version.Length == 0 || info.SetupUrl.Length == 0 || info.SetupName.Length == 0 || info.Sha256.Length != 64
                        || info.SetupName.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)
                        throw new Exception("ملف التحديث غير صالح");
                    LastCheck = DateTime.Now;
                    LastError = "";
                    Available = Ver(info.Version) > Ver(engine.Version) ? info : null;
                    Set(Available == null ? "السيرفر على آخر نسخة." : "تحديث جديد متوفر: " + info.Version, -1);
                    if (Available != null && announced != info.Version)
                    {
                        announced = info.Version;
                        engine.Log("تحديث جديد للسيرفر متوفر: " + info.Version);
                        var f = Found;
                        if (f != null) try { f(info); } catch { }
                    }
                    return Available;
                }
                catch (Exception ex)
                {
                    LastCheck = DateTime.Now;
                    LastError = ex.Message;
                    Set("تعذّر البحث عن تحديث: " + ex.Message, -1);
                    throw;
                }
                finally { Busy = false; }
            }
        }

        string Downloaded(UpdateInfo info)
        {
            var path = Path.Combine(Dir, info.SetupName);
            return File.Exists(path) && Sha256(path) == info.Sha256 ? path : null;
        }

        // Downloads the installer (once) and checks it against the feed's SHA-256.
        public string Download(UpdateInfo info)
        {
            lock (gate)
            {
                Busy = true;
                try
                {
                    var done = Downloaded(info);
                    if (done != null) return done;
                    Directory.CreateDirectory(Dir);
                    foreach (var old in Directory.GetFiles(Dir, "*.exe*")) { try { File.Delete(old); } catch { } }
                    var path = Path.Combine(Dir, info.SetupName);
                    var part = path + ".part";
                    engine.Log("تنزيل تحديث السيرفر " + info.Version);
                    Set("جاري تنزيل التحديث...", 0);
                    using (var res = Request(info.SetupUrl, 60000).GetResponse())
                    using (var input = res.GetResponseStream())
                    using (var output = new FileStream(part, FileMode.Create))
                    {
                        long total = res.ContentLength > 0 ? res.ContentLength : info.Size, got = 0;
                        var buf = new byte[81920];
                        int n, last = -1;
                        while ((n = input.Read(buf, 0, buf.Length)) > 0)
                        {
                            output.Write(buf, 0, n);
                            got += n;
                            int pct = total > 0 ? (int)Math.Min(100, got * 100 / total) : -1;
                            if (pct != last) { last = pct; Set("جاري تنزيل التحديث... " + (pct >= 0 ? pct + "%" : (got / 1048576) + " MB"), pct); }
                        }
                    }
                    if (Sha256(part) != info.Sha256)
                    {
                        File.Delete(part);
                        throw new Exception("الملف الذي نُزّل تالف (لا يطابق البصمة). أعد المحاولة.");
                    }
                    if (File.Exists(path)) File.Delete(path);
                    File.Move(part, path);
                    Set("نُزّل التحديث " + info.Version + " وهو جاهز للتثبيت.", -1);
                    return path;
                }
                catch (Exception ex)
                {
                    LastError = ex.Message;
                    Set("تعذّر تنزيل التحديث: " + ex.Message, -1);
                    throw;
                }
                finally { Busy = false; }
            }
        }

        static bool CanWrite(string dir)
        {
            try
            {
                var f = Path.Combine(dir, ".write-test-" + Guid.NewGuid().ToString("N"));
                File.WriteAllText(f, "x");
                File.Delete(f);
                return true;
            }
            catch { return false; }
        }

        // Backup, then the installer over this folder. interactive = asked from the window (may
        // ask for administrator rights and shows the window after); otherwise only an install that
        // needs no prompt is done. True when the installer was started (this panel must then exit).
        public bool Install(UpdateInfo info, bool interactive, out string message)
        {
            message = "";
            if (installing) { message = "التحديث قيد التثبيت."; return false; }
            installing = true;
            try
            {
                var setup = Download(info);
                bool admin = !CanWrite(engine.Root);
                if (admin && !interactive)
                {
                    message = "مجلد البرنامج يحتاج صلاحية المسؤول للتحديث. افتح اللوحة واضغط «تحديث الآن».";
                    Set(message, -1);
                    return false;
                }
                // An independent copy of the clinic's data before anything changes.
                if (File.Exists(engine.DatabaseFile))
                {
                    Set("نسخة احتياطية قبل التحديث...", -1);
                    string backup;
                    if (!engine.BackupNow("before-update", out backup))
                    {
                        message = "لم يُثبّت التحديث لأن النسخة الاحتياطية تعذّرت: " + backup;
                        Set(message, -1);
                        return false;
                    }
                    engine.PruneBackups("before-update", 3);
                }
                Directory.CreateDirectory(Dir);
                File.WriteAllText(PendingFile, info.Version);
                string args = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CLOSEAPPLICATIONS"
                    + " /DIR=\"" + engine.Root + "\" " + (admin ? "/ALLUSERS" : "/CURRENTUSER")
                    + " /AZOUPDATE /AZOLAUNCH=" + (interactive ? "show" : "tray")
                    + " /LOG=\"" + SetupLog + "\"";
                engine.Log("تثبيت تحديث السيرفر " + info.Version + " (يتوقف الخادم دقيقة ثم يعود)");
                Set("جاري تثبيت التحديث... يتوقف الخادم دقيقة ثم يعود.", -1);
                var psi = new ProcessStartInfo(setup, args) { UseShellExecute = true, WorkingDirectory = Dir };
                if (admin) psi.Verb = "runas";
                // Stopped cleanly here (the database is checkpointed); the installer's own stop
                // then finds nothing left to do.
                bool wasRunning = engine.CurrentState == State.Running || engine.CurrentState == State.Starting;
                engine.Stop();
                try { Process.Start(psi); }
                catch (Exception ex)
                {
                    try { File.Delete(PendingFile); } catch { }
                    message = "أُلغي التحديث: " + ex.Message;
                    Set(message, -1);
                    if (wasRunning) new Thread(engine.Start) { IsBackground = true }.Start();
                    return false;
                }
                var exit = ExitForUpdate;
                if (exit != null) exit();
                return true;
            }
            catch (Exception ex)
            {
                message = ex.Message;
                return false;
            }
            finally { installing = false; }
        }

        // Checks every 6 hours. With automatic updates on, the installer is downloaded as soon as it
        // appears and installed at the chosen hour (night by default, so the clinic is not
        // interrupted), or straight away when "install at once" is on or the update is mandatory.
        public void StartAuto()
        {
            if (loop != null) return;
            loop = new Thread(() =>
            {
                Thread.Sleep(90000);
                while (true)
                {
                    try
                    {
                        if ((DateTime.Now - LastCheck).TotalHours >= 6) { try { Check(); } catch { } }
                        var info = Available;
                        if (info != null && AutoUpdate)
                        {
                            Download(info);
                            var cfg = engine.Config;
                            bool now = cfg.GetBool("UPDATE_AT_ONCE") || info.Mandatory || DateTime.Now.Hour == cfg.GetInt("UPDATE_HOUR", 3);
                            if (now && engine.CurrentState != State.Starting && engine.CurrentState != State.Stopping)
                            {
                                string msg;
                                if (Install(info, false, out msg)) return;
                            }
                        }
                    }
                    catch { }
                    Thread.Sleep(5 * 60000);
                }
            }) { IsBackground = true, Name = "auto-update" };
            loop.Start();
        }

        static string Sha256(string file)
        {
            using (var sha = System.Security.Cryptography.SHA256.Create())
            using (var fs = File.OpenRead(file))
                return BitConverter.ToString(sha.ComputeHash(fs)).Replace("-", "").ToLowerInvariant();
        }

        // The feed is flat JSON; enough of a reader for its string and number fields.
        static string Str(string json, string key)
        {
            var m = System.Text.RegularExpressions.Regex.Match(json, "\"" + key + "\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"");
            if (!m.Success) return "";
            var s = m.Groups[1].Value;
            var sb = new StringBuilder();
            for (int i = 0; i < s.Length; i++)
            {
                char c = s[i];
                if (c != '\\' || i + 1 >= s.Length) { sb.Append(c); continue; }
                char e = s[++i];
                switch (e)
                {
                    case 'n': sb.Append('\n'); break;
                    case 'r': break;
                    case 't': sb.Append('\t'); break;
                    case 'u':
                        if (i + 4 < s.Length) { sb.Append((char)Convert.ToInt32(s.Substring(i + 1, 4), 16)); i += 4; }
                        break;
                    default: sb.Append(e); break;
                }
            }
            return sb.ToString();
        }

        static string Num(string json, string key)
        {
            var m = System.Text.RegularExpressions.Regex.Match(json, "\"" + key + "\"\\s*:\\s*([0-9]+)");
            return m.Success ? m.Groups[1].Value : "";
        }
    }

    static class WindowsStartup
    {
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        const string Name = "AzoClinicHost";

        static string Command { get { return "\"" + Application.ExecutablePath + "\" --autostart"; } }

        public static bool IsOn()
        {
            try { using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue(Name) != null; }
            catch { return false; }
        }

        public static void Set(bool on)
        {
            using (var k = Registry.CurrentUser.CreateSubKey(RunKey))
            {
                if (on) k.SetValue(Name, Command);
                else if (k.GetValue(Name) != null) k.DeleteValue(Name);
            }
        }

        // Keeps the entry pointing here if the program was moved or updated to another folder.
        public static void Refresh()
        {
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(RunKey, true))
                {
                    if (k != null && k.GetValue(Name) != null && (string)k.GetValue(Name) != Command) k.SetValue(Name, Command);
                }
            }
            catch { }
        }
    }

    // ---- look ---------------------------------------------------------------------------------

    static class Ui
    {
        public static readonly Color Bg = Color.FromArgb(241, 245, 249);
        public static readonly Color Card = Color.White;
        public static readonly Color Border = Color.FromArgb(226, 232, 240);
        public static readonly Color Ink = Color.FromArgb(15, 23, 42);
        public static readonly Color Muted = Color.FromArgb(100, 116, 139);
        public static readonly Color Primary = Color.FromArgb(13, 148, 136);
        public static readonly Color PrimaryDark = Color.FromArgb(15, 118, 110);
        public static readonly Color PrimarySoft = Color.FromArgb(204, 251, 241);
        public static readonly Color Side = Color.FromArgb(17, 46, 52);
        public static readonly Color SideHover = Color.FromArgb(27, 64, 71);
        public static readonly Color SideActive = Color.FromArgb(13, 148, 136);
        public static readonly Color SideText = Color.FromArgb(186, 214, 214);
        public static readonly Color Green = Color.FromArgb(22, 163, 74);
        public static readonly Color GreenSoft = Color.FromArgb(220, 252, 231);
        public static readonly Color Red = Color.FromArgb(220, 38, 38);
        public static readonly Color RedSoft = Color.FromArgb(254, 226, 226);
        public static readonly Color Amber = Color.FromArgb(217, 119, 6);
        public static readonly Color AmberSoft = Color.FromArgb(254, 243, 199);
        public static readonly Color GraySoft = Color.FromArgb(241, 245, 249);
        public static readonly Color Disabled = Color.FromArgb(203, 213, 225);

        static float scale = -1;
        public static float Scale
        {
            get
            {
                if (scale < 0)
                {
                    try { using (var g = Graphics.FromHwnd(IntPtr.Zero)) scale = g.DpiX / 96f; } catch { scale = 1; }
                    if (scale < 1) scale = 1;
                }
                return scale;
            }
        }
        public static int S(int px) { return (int)Math.Round(px * Scale); }
        public static Padding P(int l, int t, int r, int b) { return new Padding(S(l), S(t), S(r), S(b)); }

        public static Font Font(float size) { return new Font("Segoe UI", size); }
        public static Font Bold(float size) { return new Font("Segoe UI Semibold", size); }

        static string icons;
        public static string IconFont
        {
            get
            {
                if (icons == null)
                {
                    icons = "";
                    foreach (var name in new[] { "Segoe Fluent Icons", "Segoe MDL2 Assets" })
                    {
                        try { using (var f = new Font(name, 10f)) if (f.Name == name) { icons = name; break; } } catch { }
                    }
                }
                return icons;
            }
        }

        public static Label Label(string text, float size, Color color, bool bold)
        {
            return new Label { Text = text, AutoSize = true, Font = bold ? Bold(size) : Font(size), ForeColor = color, Margin = P(0, 2, 0, 2), BackColor = Color.Transparent };
        }

        public static Label Wrap(string text, float size, Color color)
        {
            var l = Label(text, size, color, false);
            l.Dock = DockStyle.Fill;
            return l;
        }

        public enum Kind { Primary, Secondary, Danger, Success }

        public static Button Button(string text, Kind kind)
        {
            var b = new Button
            {
                Text = text, FlatStyle = FlatStyle.Flat, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink,
                MinimumSize = new Size(S(96), S(38)), Margin = P(0, 4, 8, 4), Padding = P(12, 0, 12, 0),
                Cursor = Cursors.Hand, Font = Bold(10f), UseVisualStyleBackColor = false,
            };
            Style(b, kind);
            return b;
        }

        public static void Style(Button b, Kind kind)
        {
            Color bg, fg, hover, border;
            switch (kind)
            {
                case Kind.Primary: bg = Primary; fg = Color.White; hover = PrimaryDark; border = bg; break;
                case Kind.Danger: bg = Red; fg = Color.White; hover = Color.FromArgb(185, 28, 28); border = bg; break;
                case Kind.Success: bg = Green; fg = Color.White; hover = Color.FromArgb(21, 128, 61); border = bg; break;
                default: bg = Card; fg = Ink; hover = Color.FromArgb(248, 250, 252); border = Color.FromArgb(203, 213, 225); break;
            }
            b.Tag = kind;
            b.BackColor = bg;
            b.ForeColor = fg;
            b.FlatAppearance.BorderColor = border;
            b.FlatAppearance.BorderSize = 1;
            b.FlatAppearance.MouseOverBackColor = hover;
            b.FlatAppearance.MouseDownBackColor = hover;
        }

        public static void Enable(Button b, bool on)
        {
            if (b.Enabled == on) return;
            var kind = b.Tag is Kind ? (Kind)b.Tag : Kind.Secondary;
            b.Enabled = on;
            if (on) Style(b, kind);
            else
            {
                bool filled = kind != Kind.Secondary;
                b.BackColor = filled ? Disabled : Card;
                b.FlatAppearance.BorderColor = filled ? Disabled : Border;
                b.Tag = kind;
            }
        }

        public static FlowLayoutPanel Row(params Control[] items)
        {
            var f = new FlowLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = true, Margin = P(0, 4, 0, 0), Dock = DockStyle.Fill, BackColor = Color.Transparent };
            f.Controls.AddRange(items);
            return f;
        }

        public static GraphicsPath Round(Rectangle r, int radius)
        {
            int d = Math.Max(1, radius * 2);
            var path = new GraphicsPath();
            path.AddArc(r.X, r.Y, d, d, 180, 90);
            path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        public static Label NewPill()
        {
            return new Label { AutoSize = true, Font = Bold(9.5f), Padding = P(12, 4, 12, 4), Margin = P(0, 4, 0, 4), Text = "-" };
        }

        public static void Pill(Label l, string text, Color fg, Color bg)
        {
            if (l.Text != text) l.Text = text;
            l.ForeColor = fg;
            l.BackColor = bg;
        }
    }

    class Card : TableLayoutPanel
    {
        public Card()
        {
            ColumnCount = 1;
            ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            AutoSize = true;
            AutoSizeMode = AutoSizeMode.GrowAndShrink;
            Padding = Ui.P(22, 18, 22, 18);
            Margin = Ui.P(0, 0, 0, 16);
            Dock = DockStyle.Fill;
            BackColor = Ui.Card;
            DoubleBuffered = true;
            ResizeRedraw = true;
        }

        public T Add<T>(T c) where T : Control
        {
            RowStyles.Add(new RowStyle(SizeType.AutoSize));
            Controls.Add(c, 0, RowCount);
            RowCount++;
            return c;
        }

        public Card Title(string title, string subtitle)
        {
            Add(Ui.Label(title, 12.5f, Ui.Ink, true)).Margin = Ui.P(0, 0, 0, 2);
            if (!string.IsNullOrEmpty(subtitle)) Add(Ui.Wrap(subtitle, 9.5f, Ui.Muted)).Margin = Ui.P(0, 0, 0, 10);
            return this;
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            e.Graphics.Clear(Parent != null ? Parent.BackColor : Ui.Bg);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            var r = new Rectangle(0, 0, Width - 1, Height - 1);
            using (var path = Ui.Round(r, Ui.S(12)))
            using (var fill = new SolidBrush(BackColor))
            using (var pen = new Pen(Ui.Border))
            {
                e.Graphics.FillPath(fill, path);
                e.Graphics.DrawPath(pen, path);
            }
        }
    }

    class Page : Panel
    {
        public readonly TableLayoutPanel Body;

        public Page(string title, string subtitle)
        {
            AutoScroll = true;
            BackColor = Ui.Bg;
            Dock = DockStyle.Fill;
            Padding = Ui.P(28, 22, 28, 12);
            Visible = false;
            Body = new TableLayoutPanel
            {
                Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 1,
                BackColor = Ui.Bg, Margin = Padding.Empty, Padding = Padding.Empty,
            };
            Body.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            Controls.Add(Body);
            Add(Ui.Label(title, 17f, Ui.Ink, true)).Margin = Ui.P(0, 0, 0, 0);
            Add(Ui.Wrap(subtitle, 10f, Ui.Muted)).Margin = Ui.P(0, 0, 0, 16);
        }

        public T Add<T>(T c) where T : Control
        {
            Body.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            Body.Controls.Add(c, 0, Body.RowCount);
            Body.RowCount++;
            return c;
        }
    }

    class NavItem : Panel
    {
        readonly Label icon, text;
        bool selected, hover;

        public NavItem(string glyph, string caption)
        {
            Height = Ui.S(44);
            Dock = DockStyle.Top;
            Cursor = Cursors.Hand;
            Padding = Ui.P(18, 0, 14, 0);
            BackColor = Ui.Side;
            icon = new Label { Text = glyph, Dock = DockStyle.Left, Width = Ui.S(30), TextAlign = ContentAlignment.MiddleLeft, ForeColor = Ui.SideText, RightToLeft = RightToLeft.No };
            if (Ui.IconFont.Length > 0) icon.Font = new Font(Ui.IconFont, 12f); else icon.Visible = false;
            text = new Label { Text = caption, Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft, ForeColor = Ui.SideText, Font = Ui.Font(10.5f) };
            Controls.Add(text);
            Controls.Add(icon);
            text.BringToFront();
            foreach (Control c in new Control[] { this, icon, text })
            {
                c.MouseEnter += (s, e) => { hover = true; Repaint(); };
                c.MouseLeave += (s, e) => { hover = false; Repaint(); };
                if (c != this) c.Click += (s, e) => OnClick(e);
            }
        }

        public bool Selected
        {
            get { return selected; }
            set { selected = value; Repaint(); }
        }

        void Repaint()
        {
            BackColor = selected ? Ui.SideActive : (hover ? Ui.SideHover : Ui.Side);
            icon.ForeColor = text.ForeColor = selected ? Color.White : Ui.SideText;
            text.Font = selected ? Ui.Bold(10.5f) : Ui.Font(10.5f);
        }
    }

    // ---- the window ---------------------------------------------------------------------------

    class MainForm : Form
    {
        readonly Engine engine;
        readonly bool autostart;
        bool startHidden, initialized, exiting;
        public string ScreenshotDir;

        NotifyIcon tray;
        readonly List<NavItem> navItems = new List<NavItem>();
        readonly List<Page> pages = new List<Page>();
        Panel content;
        System.Windows.Forms.Timer uiTimer;

        // home
        Label statePill, stateDetail, footDot, footState, adminEmail, adminPassword;
        Button startBtn, stopBtn, restartBtn, openBtn;
        TextBox logBox;
        FlowLayoutPanel addressRows;
        string addressKey = "";
        // network
        Label firewallPill;
        Button firewallBtn;
        // backups
        ListBox backupList;
        Label backupDirLabel, lastBackupLabel;
        Button backupBtn, restoreBtn;
        // updates
        readonly Updater updater;
        Label updVersion, updPill, updStatus, updNotes;
        ProgressBar updBar;
        Button updCheck, updInstall;
        int balloonPage = -1;
        public bool ForceStart;
        // settings
        readonly Dictionary<string, Control> fields = new Dictionary<string, Control>();
        CheckBox startWithWindows;

        public MainForm(Engine engine, bool autostart)
        {
            this.engine = engine;
            this.autostart = autostart;
            startHidden = autostart;

            if (!engine.Config.Exists)
            {
                // First launch: start with Windows and start the server by default, like a
                // clinic station is meant to.
                try { WindowsStartup.Set(true); } catch { }
                try { engine.Config.Save(); } catch { }
            }
            WindowsStartup.Refresh();

            updater = new Updater(engine);
            BuildUi();
            updater.Changed += () =>
            {
                if (!IsHandleCreated) return;
                try { BeginInvoke(new Action(RefreshUpdate)); } catch { }
            };
            updater.Found += info =>
            {
                if (!IsHandleCreated) return;
                try
                {
                    BeginInvoke(new Action(() => Balloon("تحديث جديد للسيرفر: " + info.Version,
                        updater.AutoUpdate && !info.Mandatory && !engine.Config.GetBool("UPDATE_AT_ONCE")
                            ? "سيُثبّت تلقائياً الساعة " + engine.Config.GetInt("UPDATE_HOUR", 3) + ":00. أو اضغط هنا لتحديثه الآن."
                            : "اضغط هنا لفتح صفحة التحديثات.", ToolTipIcon.Info, UpdatesPage)));
                }
                catch { }
            };
            updater.ExitForUpdate = () =>
            {
                // The installer replaces this exe and starts the new panel when it is done.
                try { BeginInvoke(new Action(() => { exiting = true; tray.Visible = false; Application.Exit(); })); } catch { }
            };
            engine.Logged += line =>
            {
                if (!IsHandleCreated) return;
                try { BeginInvoke(new Action(() => AppendLog(line))); } catch { }
            };
            engine.ConfigChanged += () => { try { BeginInvoke(new Action(ReloadFields)); } catch { } };
            engine.StateChanged += () =>
            {
                if (!IsHandleCreated) return;
                try { BeginInvoke(new Action(RefreshUi)); } catch { }
            };

            var show = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\AzoClinicHostPanelShow");
            var t = new Thread(() =>
            {
                while (true)
                {
                    show.WaitOne();
                    try { BeginInvoke(new Action(ShowPanel)); } catch { }
                }
            });
            t.IsBackground = true;
            t.Start();

            uiTimer = new System.Windows.Forms.Timer { Interval = 2000 };
            uiTimer.Tick += (s, e) => RefreshUi();
            uiTimer.Start();

            Load += (s, e) => { FitToScreen(); Init(); };
        }

        void Init()
        {
            if (initialized) return;
            initialized = true;
            LoadRecentLog();
            RefreshUi();
            RefreshBackups();
            if (ScreenshotDir != null)
            {
                BeginInvoke(new Action(TakeScreenshots));
                return;
            }
            if (autostart || ForceStart || engine.Config.GetBool("AUTO_START_SERVER")) RunAsync(engine.Start);
            engine.StartAutoBackup();
            CheckFirewallAsync();
            RefreshUpdate();
            updater.StartAuto();
            if (updater.JustUpdated.Length > 0)
                Balloon("تم تحديث السيرفر", "النسخة " + updater.JustUpdated + " تعمل الآن. بيانات العيادة كما هي.", ToolTipIcon.Info, UpdatesPage);
            else if (updater.FailedUpdate.Length > 0)
                Balloon("لم يكتمل تحديث السيرفر", "ما زالت النسخة " + engine.Version + " تعمل. أعد المحاولة من صفحة التحديثات.", ToolTipIcon.Warning, UpdatesPage);
        }

        protected override void SetVisibleCore(bool value)
        {
            if (startHidden)
            {
                startHidden = false;
                if (!IsHandleCreated) CreateHandle();
                value = false;
                Init();
            }
            base.SetVisibleCore(value);
        }

        void FitToScreen()
        {
            var wa = Screen.FromPoint(Cursor.Position).WorkingArea;
            int w = Math.Min(Width, wa.Width - Ui.S(24)), h = Math.Min(Height, wa.Height - Ui.S(24));
            MinimumSize = new Size(Math.Min(MinimumSize.Width, w), Math.Min(MinimumSize.Height, h));
            Size = new Size(w, h);
            Location = new Point(wa.Left + (wa.Width - w) / 2, wa.Top + (wa.Height - h) / 2);
        }

        void BuildUi()
        {
            Text = "Azo Clinic Host - سيرفر العيادة";
            RightToLeft = RightToLeft.Yes;
            RightToLeftLayout = true;
            Font = Ui.Font(10f);
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(Ui.S(1020), Ui.S(680));
            MinimumSize = new Size(Ui.S(800), Ui.S(520));
            StartPosition = FormStartPosition.Manual;
            BackColor = Ui.Bg;
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            // footer
            var footer = new TableLayoutPanel { Dock = DockStyle.Bottom, Height = Ui.S(32), ColumnCount = 3, BackColor = Ui.Card, Padding = Ui.P(16, 0, 16, 0) };
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            footer.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            footer.Paint += (s, e) => { using (var pen = new Pen(Ui.Border)) e.Graphics.DrawLine(pen, 0, 0, footer.Width, 0); };
            footDot = new Label { Text = "●", AutoSize = true, Anchor = AnchorStyles.Left, Font = Ui.Font(10f), ForeColor = Ui.Muted, Margin = Ui.P(0, 0, 4, 0) };
            footState = new Label { Text = "", AutoSize = true, Anchor = AnchorStyles.Left, ForeColor = Ui.Muted, Font = Ui.Font(9f) };
            var footVersion = new Label { Text = "النسخة " + engine.Version, AutoSize = true, Anchor = AnchorStyles.Right, ForeColor = Ui.Muted, Font = Ui.Font(9f) };
            footer.Controls.Add(footDot, 0, 0);
            footer.Controls.Add(footState, 1, 0);
            footer.Controls.Add(footVersion, 2, 0);

            // side menu
            var side = new Panel { Dock = DockStyle.Left, Width = Ui.S(220), BackColor = Ui.Side };
            var brand = new Panel { Dock = DockStyle.Top, Height = Ui.S(86), BackColor = Ui.Side, Padding = Ui.P(18, 18, 14, 10) };
            var brandName = new Label { Text = "Azo Clinic", Dock = DockStyle.Top, Height = Ui.S(30), ForeColor = Color.White, Font = Ui.Bold(14f), RightToLeft = RightToLeft.No, TextAlign = ContentAlignment.MiddleRight };
            var brandSub = new Label { Text = "سيرفر العيادة لويندوز", Dock = DockStyle.Top, Height = Ui.S(24), ForeColor = Ui.SideText, Font = Ui.Font(9.5f) };
            brand.Controls.Add(brandSub);
            brand.Controls.Add(brandName);
            content = new Panel { Dock = DockStyle.Fill, BackColor = Ui.Bg };

            var specs = new[]
            {
                new[] { "\uE80F", "الرئيسية" },
                new[] { "\uE774", "الشبكة والأجهزة" },
                new[] { "\uE8F1", "النسخ الاحتياطي" },
                new[] { "\uE713", "الإعدادات" },
                new[] { "\uE895", "التحديثات" },
            };
            pages.Add(BuildHome());
            pages.Add(BuildNetwork());
            pages.Add(BuildBackups());
            pages.Add(BuildSettings());
            pages.Add(BuildUpdates());
            for (int i = specs.Length - 1; i >= 0; i--)
            {
                var item = new NavItem(specs[i][0], specs[i][1]);
                int index = i;
                item.Click += (s, e) => ShowPage(index);
                side.Controls.Add(item);
                navItems.Insert(0, item);
            }
            side.Controls.Add(brand);
            foreach (var p in pages) content.Controls.Add(p);

            Controls.Add(content);
            Controls.Add(side);
            Controls.Add(footer);
            ShowPage(0);

            // tray
            var menu = new ContextMenuStrip { RightToLeft = RightToLeft.Yes };
            menu.Items.Add("فتح اللوحة", null, (s, e) => ShowPanel());
            menu.Items.Add("فتح العيادة في المتصفح", null, (s, e) => OpenUrl(engine.LocalUrl));
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("تشغيل الخادم", null, (s, e) => RunAsync(engine.Start));
            menu.Items.Add("إيقاف الخادم", null, (s, e) => RunAsync(engine.Stop));
            menu.Items.Add("تحديث السيرفر...", null, (s, e) => { ShowPanel(); ShowPage(UpdatesPage); CheckUpdateAsync(); });
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("خروج (يوقف الخادم)", null, (s, e) => ExitApp());
            tray = new NotifyIcon { Text = "Azo Clinic Host", ContextMenuStrip = menu, Visible = ScreenshotDir == null };
            try { tray.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { tray.Icon = SystemIcons.Application; }
            tray.DoubleClick += (s, e) => ShowPanel();
            tray.BalloonTipClicked += (s, e) =>
            {
                if (balloonPage < 0) return;
                ShowPanel();
                ShowPage(balloonPage);
            };

            FormClosing += (s, e) =>
            {
                if (exiting || ScreenshotDir != null || e.CloseReason == CloseReason.WindowsShutDown) return;
                // Closing the window keeps the server running in the tray.
                e.Cancel = true;
                Hide();
                Balloon("Azo Clinic Host", "الخادم يعمل في الخلفية. افتح اللوحة من أيقونة الساعة.", ToolTipIcon.Info, -1);
            };
            FormClosed += (s, e) =>
            {
                tray.Visible = false;
                if (e.CloseReason == CloseReason.WindowsShutDown) engine.Stop();
            };
        }

        void ShowPage(int index)
        {
            for (int i = 0; i < pages.Count; i++)
            {
                pages[i].Visible = i == index;
                navItems[i].Selected = i == index;
            }
            if (index == 2) RefreshBackups();
        }

        void ShowPanel()
        {
            Show();
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            Activate();
        }

        void ExitApp()
        {
            exiting = true;
            tray.Visible = false;
            Cursor = Cursors.WaitCursor;
            engine.Stop();
            Application.Exit();
        }

        // ---- pages --------------------------------------------------------------------------

        Page BuildHome()
        {
            var page = new Page("الرئيسية", "سيرفر العيادة يعمل على هذا الحاسوب، وأجهزة العيادة (التابلت والموبايل والحاسوب) تتصل به عبر الشبكة.");

            var status = page.Add(new Card()).Title("حالة الخادم", null);
            statePill = Ui.NewPill();
            stateDetail = Ui.Wrap("", 9.5f, Ui.Muted);
            status.Add(Ui.Row(statePill));
            status.Add(stateDetail);
            startBtn = Ui.Button("تشغيل", Ui.Kind.Success);
            stopBtn = Ui.Button("إيقاف", Ui.Kind.Danger);
            restartBtn = Ui.Button("إعادة تشغيل", Ui.Kind.Secondary);
            openBtn = Ui.Button("فتح العيادة في المتصفح", Ui.Kind.Primary);
            startBtn.Click += (s, e) => RunAsync(engine.Start);
            stopBtn.Click += (s, e) => RunAsync(engine.Stop);
            restartBtn.Click += (s, e) => RunAsync(() => { engine.Stop(); engine.Start(); });
            openBtn.Click += (s, e) => OpenUrl(engine.LocalUrl);
            status.Add(Ui.Row(startBtn, stopBtn, restartBtn, openBtn));

            var addresses = page.Add(new Card()).Title("عناوين الخادم", "في التطبيق: إعدادات الخادم ← عنوان الخادم. التطبيقات تجد الخادم تلقائياً على نفس الشبكة.");
            addressRows = new FlowLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, FlowDirection = FlowDirection.TopDown, WrapContents = false, Dock = DockStyle.Fill, BackColor = Color.Transparent };
            addresses.Add(addressRows);

            var admin = page.Add(new Card()).Title("حساب المدير", "أول دخول للنظام. غيّر كلمة المرور من داخل التطبيق بعد الدخول.");
            adminEmail = Ui.Label("", 10.5f, Ui.Ink, true);
            adminEmail.RightToLeft = RightToLeft.No;
            adminPassword = Ui.Label("", 10.5f, Ui.Ink, true);
            adminPassword.RightToLeft = RightToLeft.No;
            var copyLogin = Ui.Button("نسخ", Ui.Kind.Secondary);
            copyLogin.Click += (s, e) => { var a = engine.AdminLogin(); CopyText(a[0] + " / " + a[1]); };
            admin.Add(Ui.Row(Ui.Label("البريد:", 10f, Ui.Muted, false), adminEmail));
            admin.Add(Ui.Row(Ui.Label("كلمة المرور:", 10f, Ui.Muted, false), adminPassword, copyLogin));

            var log = page.Add(new Card()).Title("السجل", null);
            logBox = new TextBox
            {
                Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, Height = Ui.S(160), Dock = DockStyle.Fill,
                BackColor = Color.FromArgb(248, 250, 252), BorderStyle = BorderStyle.None, Font = Ui.Font(9f),
            };
            log.Add(logBox);
            var openLogs = Ui.Button("فتح مجلد السجلات", Ui.Kind.Secondary);
            openLogs.Click += (s, e) => OpenUrl(engine.LogDir);
            log.Add(Ui.Row(openLogs));
            return page;
        }

        Page BuildNetwork()
        {
            var page = new Page("الشبكة والأجهزة", "حتى تصل الأجهزة الأخرى إلى الخادم يجب أن تكون على نفس شبكة الواي فاي، وأن يسمح جدار حماية ويندوز بالاتصال.");

            var fw = page.Add(new Card()).Title("جدار حماية ويندوز", "اضغط مرة واحدة ليُسمح لأجهزة الشبكة بالوصول للخادم. يطلب ويندوز صلاحية المسؤول.");
            firewallPill = Ui.NewPill();
            firewallBtn = Ui.Button("السماح لأجهزة الشبكة", Ui.Kind.Primary);
            firewallBtn.Click += (s, e) =>
            {
                Ui.Enable(firewallBtn, false);
                RunAsync(() =>
                {
                    bool ok = engine.SetupFirewall();
                    Invoke(new Action(() => { SetFirewall(ok); Ui.Enable(firewallBtn, true); }));
                });
            };
            fw.Add(Ui.Row(firewallPill));
            fw.Add(Ui.Row(firewallBtn));

            var https = page.Add(new Card()).Title("الاتصال الآمن (HTTPS) بدون إنترنت",
                "مثل تطبيق السيرفر على الأندرويد: للخادم شهادة أمان محلية باسم azo-clinic.local. ثبّت الشهادة مرة واحدة على كل جهاز من صفحة الإعداد، ثم افتح العنوان الآمن.");
            var setup = Ui.Button("فتح صفحة إعداد الأجهزة", Ui.Kind.Secondary);
            setup.Click += (s, e) => OpenUrl(engine.HttpsSetupUrl);
            var copySetup = Ui.Button("نسخ رابط الصفحة", Ui.Kind.Secondary);
            copySetup.Click += (s, e) => CopyText(engine.HttpsSetupUrl);
            https.Add(Ui.Row(setup, copySetup));

            var apps = page.Add(new Card()).Title("ربط التطبيقات",
                "تطبيق العيادة (أندرويد أو ويندوز) يبحث عن الخادم تلقائياً على الشبكة. إن لم يجده، اكتب عنوان الخادم من الصفحة الرئيسية في: إعدادات الخادم ← عنوان الخادم. ويمكن فتح العيادة من أي متصفح بنفس العنوان.");
            var copyLan = Ui.Button("نسخ عنوان الخادم", Ui.Kind.Primary);
            copyLan.Click += (s, e) => CopyText(engine.LanUrl);
            apps.Add(Ui.Row(copyLan));

            var printers = page.Add(new Card()).Title("الطباعة من الويب عبر هذا الحاسوب",
                "عند فتح العيادة من المتصفح تُرسل الوصفات والإيصالات إلى هذا الخادم فيطبعها. تعمل الطابعات المثبتة في ويندوز (USB أو شبكة)، وطابعات البلوتوث المقترنة عبر منفذ COM، وطابعات الشبكة مباشرة. أضف الطابعة من العيادة: الإعدادات ← الطباعة ← طابعات السيرفر.");
            var openPrinters = Ui.Button("فتح العيادة لإعداد الطابعات", Ui.Kind.Primary);
            openPrinters.Click += (s, e) => OpenUrl(engine.LocalUrl);
            var winPrinters = Ui.Button("طابعات ويندوز", Ui.Kind.Secondary);
            winPrinters.Click += (s, e) => OpenUrl("ms-settings:printers");
            printers.Add(Ui.Row(openPrinters, winPrinters));
            return page;
        }

        Page BuildBackups()
        {
            var page = new Page("النسخ الاحتياطي", "نسخة من قاعدة البيانات وصور المرضى في ملف واحد. صيغة الملف نفسها في تطبيق الأندرويد، فيمكن نقل العيادة من التابلت إلى الحاسوب وبالعكس.");

            var now = page.Add(new Card()).Title("نسخة الآن", null);
            backupDirLabel = Ui.Wrap("", 9.5f, Ui.Muted);
            lastBackupLabel = Ui.Wrap("", 9.5f, Ui.Muted);
            now.Add(backupDirLabel);
            now.Add(lastBackupLabel);
            backupBtn = Ui.Button("نسخة احتياطية الآن", Ui.Kind.Primary);
            backupBtn.Click += (s, e) =>
            {
                Ui.Enable(backupBtn, false);
                RunAsync(() =>
                {
                    string result;
                    bool ok = engine.BackupNow("manual", out result);
                    Invoke(new Action(() =>
                    {
                        Ui.Enable(backupBtn, true);
                        RefreshBackups();
                        Notify(ok ? "تم حفظ النسخة:\n" + result : "تعذّرت النسخة الاحتياطية:\n" + result, !ok);
                    }));
                });
            };
            var openDir = Ui.Button("فتح المجلد", Ui.Kind.Secondary);
            openDir.Click += (s, e) => { Directory.CreateDirectory(engine.BackupDir); OpenUrl(engine.BackupDir); };
            now.Add(Ui.Row(backupBtn, openDir));

            var list = page.Add(new Card()).Title("استعادة", "تستبدل الاستعادة كل بيانات العيادة الحالية بالنسخة المختارة (تُحفظ نسخة من الحالية قبلها تلقائياً).");
            backupList = new ListBox { Height = Ui.S(180), Dock = DockStyle.Fill, BorderStyle = BorderStyle.FixedSingle, Font = Ui.Font(9.5f), RightToLeft = RightToLeft.No };
            list.Add(backupList);
            restoreBtn = Ui.Button("استعادة المحددة", Ui.Kind.Danger);
            restoreBtn.Click += (s, e) =>
            {
                var f = backupList.SelectedItem as BackupItem;
                if (f == null) { Notify("اختر نسخة من القائمة أولاً.", true); return; }
                RestoreFrom(f.File.FullName);
            };
            var fromFile = Ui.Button("استعادة من ملف...", Ui.Kind.Secondary);
            fromFile.Click += (s, e) =>
            {
                using (var dlg = new OpenFileDialog { Filter = "Backup (*.zip)|*.zip", Title = "اختر ملف النسخة الاحتياطية" })
                {
                    if (dlg.ShowDialog(this) == DialogResult.OK) RestoreFrom(dlg.FileName);
                }
            };
            list.Add(Ui.Row(restoreBtn, fromFile));
            return page;
        }

        class BackupItem
        {
            public FileInfo File;
            public override string ToString()
            {
                return File.LastWriteTime.ToString("yyyy-MM-dd  HH:mm") + "    " + File.Name + "    (" + (File.Length / 1048576.0).ToString("0.0") + " MB)";
            }
        }

        void RestoreFrom(string zip)
        {
            var answer = MessageBox.Show(this, "ستُستبدل كل بيانات العيادة على هذا الحاسوب بالنسخة:\n" + Path.GetFileName(zip) + "\n\nيتوقف الخادم دقيقة أثناء الاستعادة. متابعة؟",
                "استعادة نسخة", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2, MessageBoxOptions.RtlReading | MessageBoxOptions.RightAlign);
            if (answer != DialogResult.Yes) return;
            Ui.Enable(restoreBtn, false);
            RunAsync(() =>
            {
                string msg;
                bool ok = engine.Restore(zip, out msg);
                Invoke(new Action(() =>
                {
                    Ui.Enable(restoreBtn, true);
                    RefreshBackups();
                    Notify(ok ? "تمت الاستعادة، والخادم يعود للعمل." : "تعذّرت الاستعادة:\n" + msg, !ok);
                }));
            });
        }

        Page BuildSettings()
        {
            var page = new Page("الإعدادات", "تُحفظ الإعدادات ثم يُعاد تشغيل الخادم لتطبيقها.");
            var cfg = engine.Config;

            var server = page.Add(new Card()).Title("الخادم", null);
            AddField(server, "HTTP_PORT", "منفذ الخادم", Number(1, 65535, cfg.GetInt("HTTP_PORT", 8080)), "الافتراضي 8080، نفس تطبيق الأندرويد.");
            AddField(server, "HTTPS_PORT", "منفذ الاتصال الآمن", Number(1, 65535, cfg.GetInt("HTTPS_PORT", 8443)), "الافتراضي 8443.");
            AddField(server, "LOCAL_HTTPS", null, new CheckBox { Text = "اتصال آمن (HTTPS) بشهادة محلية بدون إنترنت", Checked = cfg.GetBool("LOCAL_HTTPS"), AutoSize = true }, null);
            AddField(server, "HOST_NAME", "اسم السيرفر على الشبكة", new TextBox { Text = cfg.Get("HOST_NAME"), Width = Ui.S(220), RightToLeft = RightToLeft.No }, "يصير العنوان: <الاسم>.local");
            AddField(server, "JAVA_MEMORY_MB", "ذاكرة الخادم (ميغابايت)", Number(256, 16384, cfg.GetInt("JAVA_MEMORY_MB", 1024)), null);

            var start = page.Add(new Card()).Title("التشغيل", null);
            startWithWindows = new CheckBox { Text = "التشغيل مع ويندوز (في الخلفية)", Checked = WindowsStartup.IsOn(), AutoSize = true, Margin = Ui.P(0, 4, 0, 4) };
            start.Add(startWithWindows);
            AddField(start, "AUTO_START_SERVER", null, new CheckBox { Text = "تشغيل الخادم عند فتح اللوحة", Checked = cfg.GetBool("AUTO_START_SERVER"), AutoSize = true }, null);

            var backup = page.Add(new Card()).Title("النسخ الاحتياطي", null);
            AddField(backup, "AUTO_BACKUP", null, new CheckBox { Text = "نسخة احتياطية تلقائية كل يوم", Checked = cfg.GetBool("AUTO_BACKUP"), AutoSize = true }, null);
            AddField(backup, "KEEP_BACKUPS", "عدد النسخ التلقائية المحفوظة", Number(1, 365, cfg.GetInt("KEEP_BACKUPS", 14)), null);
            var dirBox = new TextBox { Text = engine.BackupDir, Width = Ui.S(360), RightToLeft = RightToLeft.No };
            var browse = Ui.Button("اختيار...", Ui.Kind.Secondary);
            browse.Click += (s, e) =>
            {
                using (var dlg = new FolderBrowserDialog { SelectedPath = dirBox.Text })
                    if (dlg.ShowDialog(this) == DialogResult.OK) dirBox.Text = dlg.SelectedPath;
            };
            fields["BACKUP_DIR"] = dirBox;
            backup.Add(Ui.Label("مجلد النسخ الاحتياطية", 10f, Ui.Ink, true));
            backup.Add(Ui.Row(dirBox, browse));
            backup.Add(Ui.Wrap("اختر مجلداً خارج مجلد البرنامج، ويفضّل على قرص آخر أو فلاشة.", 9f, Ui.Muted));

            var ntfy = page.Add(new Card()).Title("إشعارات الهواتف (ntfy)", "تصل إشعارات العيادة (طلبات التحليل والأشعة والوصفات، النتائج الجاهزة، الرسائل) إلى الهواتف حتى خارج العيادة والتطبيق مغلق. يحتاج هذا الحاسوب إلى إنترنت. على كل هاتف: ثبّت تطبيق ntfy المجاني، اضغط + واكتب اسم القناة.");
            AddField(ntfy, "NTFY_ENABLED", null, new CheckBox { Text = "إرسال الإشعارات إلى الهواتف عبر ntfy", Checked = cfg.GetBool("NTFY_ENABLED"), AutoSize = true }, null);
            var topicBox = new TextBox { Text = cfg.Get("NTFY_TOPIC"), Width = Ui.S(260), RightToLeft = RightToLeft.No };
            var copyTopic = Ui.Button("نسخ", Ui.Kind.Secondary);
            copyTopic.Click += (s, e) => { if (topicBox.Text.Trim().Length > 0) CopyText(topicBox.Text.Trim()); };
            fields["NTFY_TOPIC"] = topicBox;
            ntfy.Add(Ui.Label("اسم القناة (Topic)", 10f, Ui.Ink, true));
            ntfy.Add(Ui.Row(topicBox, copyTopic));
            ntfy.Add(Ui.Wrap("سرّي: كل من يعرف هذا الاسم يقرأ الإشعارات، فأعطه للموظفين فقط. اتركه فارغاً واحفظ لتوليد اسم جديد.", 9f, Ui.Muted));
            AddField(ntfy, "NTFY_DETAILS", null, new CheckBox { Text = "إظهار أسماء المرضى في الإشعار", Checked = cfg.GetBool("NTFY_DETAILS"), AutoSize = true }, "عند الإيقاف يصل العنوان فقط، مثل «طلب تحليل جديد».");
            AddField(ntfy, "NTFY_SERVER", "سيرفر ntfy", new TextBox { Text = cfg.Get("NTFY_SERVER"), Width = Ui.S(260), RightToLeft = RightToLeft.No }, "الافتراضي https://ntfy.sh");
            AddField(ntfy, "NTFY_TOKEN", "رمز الدخول (اختياري)", new TextBox { Text = cfg.Get("NTFY_TOKEN"), Width = Ui.S(260), RightToLeft = RightToLeft.No, UseSystemPasswordChar = true }, "فقط إذا كانت القناة محمية بحساب.");
            var testNtfy = Ui.Button("إرسال إشعار تجريبي", Ui.Kind.Secondary);
            testNtfy.Click += (s, e) =>
            {
                Ui.Enable(testNtfy, false);
                RunAsync(() =>
                {
                    string problem;
                    try { problem = engine.TestNtfy(); } catch (Exception ex) { problem = ex.Message; }
                    try
                    {
                        BeginInvoke(new Action(() =>
                        {
                            Ui.Enable(testNtfy, true);
                            Notify(problem ?? "أُرسل الإشعار. يجب أن يظهر الآن على الهواتف المشتركة في القناة.", problem != null);
                        }));
                    }
                    catch { }
                });
            };
            ntfy.Add(Ui.Row(testNtfy));
            ntfy.Add(Ui.Wrap("التجربة تستخدم الإعدادات المحفوظة، فاحفظ أي تغيير قبلها.", 9f, Ui.Muted));

            var web = page.Add(new Card()).Title("صفحة الإعدادات من المتصفح", "من أي جهاز في العيادة افتح العنوان التالي لتغيير هذه الإعدادات أو إعادة تشغيل الخادم. تحميها كلمة سر السيرفر، وتُعيَّن أول مرة من هذا الحاسوب.");
            var webUrl = Ui.Wrap(engine.LanUrl + "server-admin", 10f, Ui.Ink);
            webUrl.RightToLeft = RightToLeft.No;
            web.Add(webUrl);
            var openWeb = Ui.Button("فتح صفحة الإعدادات", Ui.Kind.Secondary);
            openWeb.Click += (s, e) => OpenUrl(engine.LocalUrl + "server-admin");
            web.Add(Ui.Row(openWeb));
            web.Add(Ui.Wrap("التشغيل برسالة SMS متاح في سيرفر الأندرويد فقط، لأن الحاسوب لا يستقبل الرسائل.", 9f, Ui.Muted));

            var data = page.Add(new Card()).Title("مجلد البيانات", null);
            var dataLabel = Ui.Wrap(engine.DataDir, 9.5f, Ui.Muted);
            dataLabel.RightToLeft = RightToLeft.No;
            data.Add(dataLabel);
            var openData = Ui.Button("فتح المجلد", Ui.Kind.Secondary);
            openData.Click += (s, e) => OpenUrl(engine.DataDir);
            data.Add(Ui.Row(openData));

            var save = Ui.Button("حفظ وإعادة تشغيل الخادم", Ui.Kind.Primary);
            save.Click += (s, e) => SaveSettings();
            page.Add(Ui.Row(save));
            return page;
        }

        const int UpdatesPage = 4;

        Page BuildUpdates()
        {
            var page = new Page("التحديثات", "للسيرفر إصدارات مستقلة عن التطبيق. قبل كل تحديث تُحفظ نسخة احتياطية من بيانات العيادة، ثم يتوقف الخادم نحو دقيقة ويعود بالنسخة الجديدة. البيانات والإعدادات لا تتغير.");
            var cfg = engine.Config;

            var current = page.Add(new Card()).Title("نسخة السيرفر", null);
            updVersion = Ui.Label(engine.Version, 10.5f, Ui.Ink, true);
            updVersion.RightToLeft = RightToLeft.No;
            current.Add(Ui.Row(Ui.Label("النسخة الحالية:", 10f, Ui.Muted, false), updVersion));
            updPill = Ui.NewPill();
            current.Add(Ui.Row(updPill));
            updStatus = Ui.Wrap("", 9.5f, Ui.Muted);
            current.Add(updStatus);
            updBar = new ProgressBar { Minimum = 0, Maximum = 100, Height = Ui.S(10), Width = Ui.S(360), Visible = false, Margin = Ui.P(0, 4, 0, 4) };
            current.Add(updBar);
            updNotes = Ui.Wrap("", 9.5f, Ui.Ink);
            current.Add(updNotes);
            updCheck = Ui.Button("البحث عن تحديث", Ui.Kind.Secondary);
            updCheck.Click += (s, e) => CheckUpdateAsync();
            updInstall = Ui.Button("تحديث الآن", Ui.Kind.Primary);
            updInstall.Click += (s, e) => InstallUpdate();
            var all = Ui.Button("كل الإصدارات", Ui.Kind.Secondary);
            all.Click += (s, e) => OpenUrl(Updater.ReleasesPage);
            current.Add(Ui.Row(updInstall, updCheck, all));

            var auto = page.Add(new Card()).Title("التحديث التلقائي", "يبحث السيرفر عن نسخة جديدة كل 6 ساعات، ويُنزّلها فور صدورها، ثم يثبّتها في الساعة المختارة حتى لا يتوقف العمل أثناء الدوام.");
            var autoBox = new CheckBox { Text = "تحديث السيرفر تلقائياً", Checked = cfg.GetBool("AUTO_UPDATE"), AutoSize = true };
            var hour = Number(0, 23, cfg.GetInt("UPDATE_HOUR", 3));
            var atOnce = new CheckBox { Text = "تثبيت التحديث فور تنزيله (يتوقف الخادم دقيقة ولو أثناء الدوام)", Checked = cfg.GetBool("UPDATE_AT_ONCE"), AutoSize = true };
            AddField(auto, "AUTO_UPDATE", null, autoBox, null);
            AddField(auto, "UPDATE_HOUR", "ساعة التثبيت (0 - 23)", hour, "3 = الثالثة فجراً. يجب أن يبقى الحاسوب يعمل في هذه الساعة.");
            AddField(auto, "UPDATE_AT_ONCE", null, atOnce, null);
            var save = Ui.Button("حفظ", Ui.Kind.Primary);
            save.Click += (s, e) =>
            {
                cfg.Set("AUTO_UPDATE", autoBox.Checked ? "1" : "0");
                cfg.Set("UPDATE_HOUR", ((int)hour.Value).ToString());
                cfg.Set("UPDATE_AT_ONCE", atOnce.Checked ? "1" : "0");
                try { cfg.Save(); Notify("حُفظت إعدادات التحديث.", false); }
                catch (Exception ex) { Notify("تعذّر الحفظ: " + ex.Message, true); }
            };
            auto.Add(Ui.Row(save));
            return page;
        }

        void CheckUpdateAsync()
        {
            if (updater.Busy) return;
            Ui.Enable(updCheck, false);
            RunAsync(() =>
            {
                try { updater.Check(); } catch { }
                try { BeginInvoke(new Action(RefreshUpdate)); } catch { }
            });
        }

        void InstallUpdate()
        {
            var info = updater.Available;
            if (info == null) return;
            var answer = MessageBox.Show(this, "سيُحدَّث السيرفر إلى النسخة " + info.Version + ".\n\nتُحفظ نسخة احتياطية من بيانات العيادة أولاً، ثم يتوقف الخادم نحو دقيقة ويعود تلقائياً. متابعة؟",
                "تحديث السيرفر", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button1, MessageBoxOptions.RtlReading | MessageBoxOptions.RightAlign);
            if (answer != DialogResult.Yes) return;
            Ui.Enable(updInstall, false);
            Ui.Enable(updCheck, false);
            RunAsync(() =>
            {
                string msg;
                if (updater.Install(info, true, out msg)) return;
                try { BeginInvoke(new Action(() => { RefreshUpdate(); Notify("لم يُثبّت التحديث:\n" + msg, true); })); } catch { }
            });
        }

        void RefreshUpdate()
        {
            if (updPill == null) return;
            var info = updater.Available;
            if (info != null) Ui.Pill(updPill, "تحديث متوفر: " + info.Version, Ui.Amber, Ui.AmberSoft);
            else if (updater.LastError.Length > 0) Ui.Pill(updPill, "تعذّر البحث عن تحديث", Ui.Red, Ui.RedSoft);
            else if (updater.LastCheck == DateTime.MinValue) Ui.Pill(updPill, "لم يُبحث بعد", Ui.Muted, Ui.GraySoft);
            else Ui.Pill(updPill, "على آخر نسخة", Ui.Green, Ui.GreenSoft);
            string status = updater.Status;
            if (updater.LastCheck != DateTime.MinValue) status += (status.Length > 0 ? "\n" : "") + "آخر بحث: " + updater.LastCheck.ToString("yyyy-MM-dd HH:mm");
            if (status.Length == 0) status = "يبحث السيرفر عن تحديث بعد دقيقة ونصف من التشغيل ثم كل 6 ساعات.";
            updStatus.Text = status;
            updBar.Visible = updater.Busy && updater.Progress >= 0;
            if (updBar.Visible) updBar.Value = Math.Max(0, Math.Min(100, updater.Progress));
            updNotes.Text = info != null && info.NotesAr.Length > 0 ? "الجديد:\n" + info.NotesAr : "";
            updNotes.Visible = updNotes.Text.Length > 0;
            Ui.Enable(updCheck, !updater.Busy);
            Ui.Enable(updInstall, info != null && !updater.Busy);
        }

        void Balloon(string title, string text, ToolTipIcon icon, int page)
        {
            balloonPage = page;
            try { tray.ShowBalloonTip(6000, title, text, icon); } catch { }
        }

        static NumericUpDown Number(int min, int max, int value)
        {
            return new NumericUpDown { Minimum = min, Maximum = max, Value = Math.Max(min, Math.Min(max, value)), Width = Ui.S(120), RightToLeft = RightToLeft.No };
        }

        void AddField(Card card, string key, string caption, Control input, string hint)
        {
            fields[key] = input;
            if (caption != null) card.Add(Ui.Label(caption, 10f, Ui.Ink, true)).Margin = Ui.P(0, 6, 0, 2);
            input.Margin = Ui.P(0, 2, 0, 2);
            card.Add(input);
            if (hint != null) card.Add(Ui.Wrap(hint, 9f, Ui.Muted));
        }

        // Shows values changed elsewhere (the /server-admin web page) in this window's fields.
        void ReloadFields()
        {
            var cfg = engine.Config;
            foreach (var kv in fields)
            {
                if (kv.Value is CheckBox) ((CheckBox)kv.Value).Checked = cfg.GetBool(kv.Key);
                else if (kv.Value is NumericUpDown)
                {
                    var n = (NumericUpDown)kv.Value;
                    n.Value = Math.Max(n.Minimum, Math.Min(n.Maximum, cfg.GetInt(kv.Key, (int)n.Value)));
                }
                else if (kv.Key == "BACKUP_DIR") kv.Value.Text = engine.BackupDir;
                else kv.Value.Text = cfg.Get(kv.Key);
            }
            addressKey = "";
            RefreshUi();
        }

        void SaveSettings()
        {
            var cfg = engine.Config;
            string topic = fields["NTFY_TOPIC"].Text.Trim(), ntfyServer = fields["NTFY_SERVER"].Text.Trim(), ntfyToken = fields["NTFY_TOKEN"].Text.Trim();
            if (topic.Length > 0 && !Regex.IsMatch(topic, "^[A-Za-z0-9_-]{1,64}$")) { Notify("اسم قناة ntfy: حروف إنجليزية وأرقام و - و _ فقط، حتى 64.", true); return; }
            if (ntfyServer.Length > 0 && !Regex.IsMatch(ntfyServer, "^https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?/?$")) { Notify("عنوان سيرفر ntfy غير صالح. مثال: https://ntfy.sh", true); return; }
            if (!Regex.IsMatch(ntfyToken, "^[!-~]*$")) { Notify("رمز ntfy غير صالح.", true); return; }
            foreach (var kv in fields)
            {
                string v;
                if (kv.Value is CheckBox) v = ((CheckBox)kv.Value).Checked ? "1" : "0";
                else if (kv.Value is NumericUpDown) v = ((int)((NumericUpDown)kv.Value).Value).ToString();
                else v = kv.Value.Text.Trim();
                if (kv.Key == "BACKUP_DIR" && v == Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "AzoClinicBackups")) v = "";
                cfg.Set(kv.Key, v);
            }
            if (cfg.Get("HTTP_PORT") == cfg.Get("HTTPS_PORT")) { Notify("منفذ الخادم ومنفذ الاتصال الآمن يجب أن يختلفا.", true); return; }
            try
            {
                cfg.Save();
                WindowsStartup.Set(startWithWindows.Checked);
            }
            catch (Exception ex) { Notify("تعذّر حفظ الإعدادات: " + ex.Message, true); return; }
            engine.Log("حُفظت الإعدادات");
            addressKey = "";
            fields["NTFY_TOPIC"].Text = cfg.Get("NTFY_TOPIC"); // a new one is made when it was left empty
            RefreshBackups();
            if (engine.CurrentState == State.Running || engine.CurrentState == State.Error) RunAsync(() => { engine.Stop(); engine.Start(); });
            Notify("حُفظت الإعدادات.", false);
        }

        // ---- refresh ------------------------------------------------------------------------

        void RefreshUi()
        {
            var st = engine.CurrentState;
            string text; Color fg, bg;
            switch (st)
            {
                case State.Running: text = "يعمل"; fg = Ui.Green; bg = Ui.GreenSoft; break;
                case State.Starting: text = "جاري التشغيل..."; fg = Ui.Amber; bg = Ui.AmberSoft; break;
                case State.Stopping: text = "جاري الإيقاف..."; fg = Ui.Amber; bg = Ui.AmberSoft; break;
                case State.Error: text = "خطأ"; fg = Ui.Red; bg = Ui.RedSoft; break;
                default: text = "متوقف"; fg = Ui.Muted; bg = Ui.GraySoft; break;
            }
            Ui.Pill(statePill, text, fg, bg);
            stateDetail.Text = st == State.Error ? engine.LastError
                : st == State.Running ? "الخادم يستقبل اتصالات أجهزة العيادة. إغلاق النافذة لا يوقفه."
                : st == State.Stopped ? "الخادم متوقف، فلا تستطيع أجهزة العيادة الاتصال."
                : "";
            footDot.ForeColor = fg;
            footState.Text = "الخادم: " + text + (st == State.Running ? "   " + engine.LanUrl : "");
            tray.Text = "Azo Clinic Host - " + text;
            Ui.Enable(startBtn, st == State.Stopped || st == State.Error);
            Ui.Enable(stopBtn, st == State.Running || st == State.Starting);
            Ui.Enable(restartBtn, st == State.Running);
            Ui.Enable(openBtn, st == State.Running);

            var login = engine.AdminLogin();
            adminEmail.Text = login[0];
            adminPassword.Text = login[1].Length > 0 ? login[1] : "(يظهر بعد أول تشغيل)";

            var ips = Engine.LocalAddresses();
            string key = string.Join(",", ips.ToArray()) + "|" + engine.HttpPort + "|" + engine.HttpsPort + "|" + engine.LocalHttps + "|" + engine.HostName;
            if (key != addressKey)
            {
                addressKey = key;
                addressRows.SuspendLayout();
                addressRows.Controls.Clear();
                foreach (var ip in ips) AddAddress("على الشبكة", "http://" + ip + ":" + engine.HttpPort);
                if (engine.LocalHttps) AddAddress("آمن (بعد تثبيت الشهادة)", engine.SecureUrl.TrimEnd('/'));
                AddAddress("على هذا الحاسوب", engine.LocalUrl.TrimEnd('/'));
                if (ips.Count == 0) addressRows.Controls.Add(Ui.Label("الحاسوب غير متصل بشبكة. اتصل بالواي فاي أو بكابل الشبكة.", 10f, Ui.Amber, true));
                addressRows.ResumeLayout();
            }
        }

        void AddAddress(string caption, string url)
        {
            var name = Ui.Label(caption, 10f, Ui.Muted, false);
            name.MinimumSize = new Size(Ui.S(170), 0);
            var link = new LinkLabel { Text = url, AutoSize = true, Font = Ui.Bold(10.5f), LinkColor = Ui.PrimaryDark, RightToLeft = RightToLeft.No, Margin = Ui.P(0, 6, 8, 2) };
            link.LinkClicked += (s, e) => OpenUrl(url);
            var copy = Ui.Button("نسخ", Ui.Kind.Secondary);
            copy.MinimumSize = new Size(Ui.S(64), Ui.S(30));
            copy.Click += (s, e) => CopyText(url);
            var row = Ui.Row(name, link, copy);
            row.WrapContents = false;
            row.Dock = DockStyle.None;
            addressRows.Controls.Add(row);
        }

        void RefreshBackups()
        {
            if (backupList == null) return;
            backupDirLabel.Text = "المجلد: " + engine.BackupDir;
            var list = engine.Backups();
            lastBackupLabel.Text = list.Count > 0 ? "آخر نسخة: " + list[0].LastWriteTime.ToString("yyyy-MM-dd HH:mm") : "لا توجد نسخ بعد.";
            backupList.BeginUpdate();
            backupList.Items.Clear();
            foreach (var f in list) backupList.Items.Add(new BackupItem { File = f });
            backupList.EndUpdate();
        }

        void SetFirewall(bool ok)
        {
            if (ok) Ui.Pill(firewallPill, "مسموح لأجهزة الشبكة", Ui.Green, Ui.GreenSoft);
            else Ui.Pill(firewallPill, "غير مضبوط بعد", Ui.Amber, Ui.AmberSoft);
        }

        void CheckFirewallAsync()
        {
            RunAsync(() =>
            {
                bool ok = engine.FirewallReady();
                try { BeginInvoke(new Action(() => SetFirewall(ok))); } catch { }
            });
        }

        void LoadRecentLog()
        {
            try
            {
                var f = Path.Combine(engine.LogDir, "panel.log");
                if (!File.Exists(f)) return;
                var lines = File.ReadAllLines(f, Encoding.UTF8);
                logBox.Text = string.Join(Environment.NewLine, lines.Skip(Math.Max(0, lines.Length - 60)).ToArray()) + Environment.NewLine;
                logBox.SelectionStart = logBox.TextLength;
                logBox.ScrollToCaret();
            }
            catch { }
        }

        void AppendLog(string line)
        {
            if (logBox.TextLength > 60000) logBox.Text = logBox.Text.Substring(30000);
            logBox.AppendText(line + Environment.NewLine);
        }

        // ---- helpers ------------------------------------------------------------------------

        void RunAsync(Action a)
        {
            var t = new Thread(() =>
            {
                try { a(); }
                catch (Exception ex) { engine.Log("خطأ: " + ex.Message); }
            });
            t.IsBackground = true;
            t.Start();
        }

        void Notify(string message, bool error)
        {
            MessageBox.Show(this, message, "Azo Clinic Host", MessageBoxButtons.OK, error ? MessageBoxIcon.Warning : MessageBoxIcon.Information,
                MessageBoxDefaultButton.Button1, MessageBoxOptions.RtlReading | MessageBoxOptions.RightAlign);
        }

        void CopyText(string text)
        {
            try
            {
                Clipboard.SetText(text);
                balloonPage = -1;
                tray.ShowBalloonTip(2000, "Azo Clinic Host", "نُسخ: " + text, ToolTipIcon.Info);
            }
            catch { }
        }

        static void OpenUrl(string url)
        {
            try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
        }

        // CI: a picture of every page, to check the look and that nothing is cut off.
        void TakeScreenshots()
        {
            Directory.CreateDirectory(ScreenshotDir);
            var errors = new StringBuilder();
            for (int i = 0; i < pages.Count; i++)
            {
                try
                {
                    ShowPage(i);
                    Application.DoEvents();
                    Thread.Sleep(300);
                    Application.DoEvents();
                    using (var bmp = new Bitmap(Width, Height))
                    {
                        DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                        bmp.Save(Path.Combine(ScreenshotDir, "page-" + (i + 1) + ".png"), ImageFormat.Png);
                    }
                }
                catch (Exception ex) { errors.AppendLine("page " + (i + 1) + ": " + ex); }
            }
            if (errors.Length > 0) File.WriteAllText(Path.Combine(ScreenshotDir, "errors.txt"), errors.ToString());
            exiting = true;
            tray.Visible = false;
            Close();
        }
    }
}
