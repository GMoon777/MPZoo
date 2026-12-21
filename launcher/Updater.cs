using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace MPZoo
{
    /// <summary>A published MPZoo release and its zip.</summary>
    sealed class UpdateInfo
    {
        public string Tag, Version, PageUrl, ZipUrl, Sha256;
        public long ZipSize;
    }

    /// <summary>Automatic update from the GitHub releases of MPZoo (github.com/dkdknight/MPZoo/releases), as in MPFever.
    /// At startup the launcher asks GitHub for the newest release. When it is newer than this launcher, the update
    /// downloads the release's zip, checks its size and SHA-256, puts its files into the launcher's folder and starts the
    /// new MPZoo.exe, which then installs the new mod into the game as usual. The files it replaces wait in .update_old
    /// until the next start: a running MPZoo.exe can be moved, not overwritten. On an error they are put back.
    /// autoupdate in %APPDATA%\MPZoo\launcher.ini: 1 (default) installs by itself, ask offers it first, 0 turns the check off.</summary>
    static class Updater
    {
        public const string Repo = "dkdknight/MPZoo";
        public const string ReleasesPage = "https://github.com/" + Repo + "/releases";
        const string Api = "https://api.github.com/repos/" + Repo + "/releases?per_page=20";
        /// <summary>How long the launcher waits at most for GitHub's answer.</summary>
        public const int CheckTimeoutMs = 6000;
        /// <summary>How often a launcher that stays open asks GitHub again.</summary>
        public const int RecheckMinutes = 30;
        const string OldDirName = ".update_old";

        public static string AppDir => AppDomain.CurrentDomain.BaseDirectory;
        static string TempDir => Path.Combine(Path.GetTempPath(), "mpzoo_update");
        static string WorkDir => Path.Combine(TempDir, Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture));

        /// <summary>This launcher's version (the release it comes from).</summary>
        public static string Version
        {
            get { var v = Assembly.GetExecutingAssembly().GetName().Version; return v.Major + "." + v.Minor + "." + v.Build; }
        }

        /// <summary>MPZoo.exe runs from an unpacked release (files\game next to it), not from a build folder.</summary>
        public static bool InReleaseFolder => File.Exists(Path.Combine(AppDir, "files", "game", "mpzoo.dll"));

        // ---------------------------------------------------------------- versions

        /// <summary>The numbers of the first version in a text ("0.3.10-beta", "v1.2", "MPZoo-0.4.0.zip"), or null.</summary>
        public static int[] ParseVersion(string s)
        {
            if (string.IsNullOrEmpty(s)) return null;
            var m = Regex.Match(s, @"\d+(?:\.\d+)+");
            if (!m.Success) return null;
            try { return m.Value.Split('.').Select(x => int.Parse(x, NumberStyles.None, CultureInfo.InvariantCulture)).ToArray(); }
            catch (OverflowException) { return null; }
        }

        /// <summary>Compares two versions number by number (0.3.10 is newer than 0.3.9; 0.3 equals 0.3.0).</summary>
        public static int CompareVersions(int[] a, int[] b)
        {
            for (int i = 0; i < Math.Max(a.Length, b.Length); i++)
            {
                int x = i < a.Length ? a[i] : 0, y = i < b.Length ? b[i] : 0;
                if (x != y) return x.CompareTo(y);
            }
            return 0;
        }

        static object Get(Dictionary<string, object> d, string k) => d.TryGetValue(k, out var v) ? v : null;
        static string Str(Dictionary<string, object> d, string k) => Get(d, k) as string ?? "";

        /// <summary>From GitHub's list of releases: the newest published one (no draft, no pre-release) that has the
        /// players' archive MPZoo-&lt;version&gt;.zip, when it is newer than <paramref name="current"/>; else null.</summary>
        public static UpdateInfo Newest(string json, string current)
        {
            var cur = ParseVersion(current) ?? new[] { 0 };
            if (!(new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json) is object[] releases)) return null;
            UpdateInfo best = null;
            int[] bestV = null;
            foreach (var r in releases.OfType<Dictionary<string, object>>())
            {
                if (Get(r, "draft") is bool draft && draft) continue;
                if (Get(r, "prerelease") is bool pre && pre) continue;
                var v = ParseVersion(Str(r, "tag_name")) ?? ParseVersion(Str(r, "name"));
                if (v == null || (bestV != null && CompareVersions(v, bestV) <= 0)) continue;
                // the archive named exactly MPZoo-<version>.zip: another zip added to a release later is never taken for it
                var want = "MPZoo-" + string.Join(".", v) + ".zip";
                var zip = (Get(r, "assets") as object[] ?? new object[0]).OfType<Dictionary<string, object>>().FirstOrDefault(a =>
                    string.Equals(Str(a, "name"), want, StringComparison.OrdinalIgnoreCase)
                    && Str(a, "browser_download_url").StartsWith("https://github.com/" + Repo + "/", StringComparison.OrdinalIgnoreCase));
                if (zip == null) continue;
                var digest = Str(zip, "digest");
                best = new UpdateInfo
                {
                    Tag = Str(r, "tag_name"),
                    Version = string.Join(".", v),
                    PageUrl = Str(r, "html_url").StartsWith("https://github.com/", StringComparison.OrdinalIgnoreCase) ? Str(r, "html_url") : ReleasesPage,
                    ZipUrl = Str(zip, "browser_download_url"),
                    ZipSize = Get(zip, "size") is IConvertible size ? size.ToInt64(CultureInfo.InvariantCulture) : 0,
                    Sha256 = digest.StartsWith("sha256:", StringComparison.OrdinalIgnoreCase) ? digest.Substring(7).ToLowerInvariant() : null,
                };
                bestV = v;
            }
            return best != null && CompareVersions(bestV, cur) > 0 ? best : null;
        }

        // ---------------------------------------------------------------- GitHub

        static HttpWebRequest Request(string url, int timeoutMs)
        {
            // .NET 4.8 uses the TLS versions of Windows (SystemDefault); an older explicit setting gets TLS 1.2 added for GitHub
            try { if (ServicePointManager.SecurityProtocol != SecurityProtocolType.SystemDefault) ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.UserAgent = "MPZoo-Launcher/" + Version;   // GitHub refuses requests without one
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            return req;
        }

        /// <summary>The newest release when it is newer than this launcher, else null (throws when GitHub cannot be reached).</summary>
        public static UpdateInfo Check()
        {
            var req = Request(Api, CheckTimeoutMs);
            req.Accept = "application/vnd.github+json";
            req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            using (var resp = req.GetResponse())
            using (var r = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                return Newest(r.ReadToEnd(), Version);
        }

        /// <summary>Downloads the update and puts its files into the launcher's folder (see <see cref="Install"/>).
        /// <paramref name="progress"/>: bytes received and expected; <paramref name="installing"/>: download finished.</summary>
        public static void Run(UpdateInfo u, Action<long, long> progress, Action installing)
        {
            var work = WorkDir;
            if (Directory.Exists(work)) Directory.Delete(work, true);
            Directory.CreateDirectory(work);
            var zip = Path.Combine(work, "update.zip");
            Download(u, zip, progress);
            installing?.Invoke();
            var files = Path.Combine(work, "files");
            Unpack(zip, files);
            Install(files, AppDir);
        }

        /// <summary>The zip of the release, checked against the size and SHA-256 given by GitHub.</summary>
        static void Download(UpdateInfo u, string zip, Action<long, long> progress)
        {
            var req = Request(u.ZipUrl, 30000);
            using (var resp = req.GetResponse())
            using (var src = resp.GetResponseStream())
            using (var dst = File.Create(zip))
            using (var sha = SHA256.Create())
            {
                long total = u.ZipSize > 0 ? u.ZipSize : resp.ContentLength, done = 0;
                var buf = new byte[81920];
                int n;
                while ((n = src.Read(buf, 0, buf.Length)) > 0)
                {
                    dst.Write(buf, 0, n);
                    sha.TransformBlock(buf, 0, n, null, 0);
                    done += n;
                    if (done > 200L * 1024 * 1024) throw new IOException("update too large");
                    progress?.Invoke(done, total);
                }
                sha.TransformFinalBlock(buf, 0, 0);
                if (u.ZipSize > 0 && done != u.ZipSize)
                    throw new IOException(string.Format(Lang.T("le fichier téléchargé n'a pas la bonne taille ({0} octets au lieu de {1})", "the downloaded file has the wrong size ({0} bytes instead of {1})"), done, u.ZipSize));
                var hex = BitConverter.ToString(sha.Hash).Replace("-", "").ToLowerInvariant();
                if (u.Sha256 != null && hex != u.Sha256)
                    throw new IOException(Lang.T("le fichier téléchargé est endommagé (somme SHA-256 différente)", "the downloaded file is damaged (SHA-256 checksum differs)"));
            }
        }

        /// <summary>Unpacks the zip into <paramref name="dst"/>. The release zip holds one folder (MPZoo\...): its content
        /// is what goes into the launcher's folder.</summary>
        public static void Unpack(string zip, string dst)
        {
            Directory.CreateDirectory(dst);
            var root = Path.GetFullPath(dst).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            using (var z = ZipFile.OpenRead(zip))
            {
                var names = z.Entries.Select(e => e.FullName.Replace('\\', '/')).Where(x => x != "").ToList();
                string prefix = "";
                var tops = names.Select(x => x.Split('/')[0]).Distinct().ToList();
                if (tops.Count == 1 && names.All(x => x.StartsWith(tops[0] + "/", StringComparison.Ordinal))) prefix = tops[0] + "/";
                foreach (var e in z.Entries)
                {
                    var name = e.FullName.Replace('\\', '/');
                    if (prefix != "" && name.StartsWith(prefix, StringComparison.Ordinal)) name = name.Substring(prefix.Length);
                    if (name == "" || name.EndsWith("/", StringComparison.Ordinal)) continue;   // a folder
                    var path = Path.GetFullPath(Path.Combine(dst, name.Replace('/', Path.DirectorySeparatorChar)));
                    if (!path.StartsWith(root, StringComparison.OrdinalIgnoreCase)) throw new IOException("zip entry outside the folder: " + e.FullName);
                    Directory.CreateDirectory(Path.GetDirectoryName(path));
                    e.ExtractToFile(path, true);
                }
            }
            if (!File.Exists(Path.Combine(dst, "MPZoo.exe")) || !File.Exists(Path.Combine(dst, "files", "game", "mpzoo.dll")))
                throw new IOException(Lang.T("MPZoo.exe ou le mod manque dans la mise à jour", "MPZoo.exe or the mod is missing from the update"));
        }

        /// <summary>Puts the unpacked files into <paramref name="appDir"/>. Each file or folder it replaces is first moved
        /// to .update_old (Windows lets a running exe be moved, not overwritten); a folder of the release (files\) replaces
        /// the old one as a whole, so files removed from the mod go too. On an error everything is put back as it was,
        /// then the error is thrown again.</summary>
        public static void Install(string files, string appDir)
        {
            var oldRoot = Path.Combine(appDir, OldDirName);
            try { if (Directory.Exists(oldRoot)) Directory.Delete(oldRoot, true); } catch { }   // left by an earlier update
            var old = Path.Combine(oldRoot, DateTime.Now.Ticks.ToString(CultureInfo.InvariantCulture));
            Directory.CreateDirectory(old);
            try { new DirectoryInfo(oldRoot).Attributes |= FileAttributes.Hidden; } catch { }
            var moved = new List<KeyValuePair<string, string>>();   // original path -> where it was moved
            var added = new List<string>();
            try
            {
                foreach (var src in Directory.GetFileSystemEntries(files))
                {
                    var name = Path.GetFileName(src);
                    var target = Path.Combine(appDir, name);
                    bool isDir = Directory.Exists(src);
                    if (File.Exists(target) || Directory.Exists(target))
                    {
                        var aside = Path.Combine(old, name);
                        if (Directory.Exists(target)) Directory.Move(target, aside); else File.Move(target, aside);
                        moved.Add(new KeyValuePair<string, string>(target, aside));
                    }
                    added.Add(target);
                    if (isDir) CopyDir(src, target); else File.Copy(src, target);
                }
            }
            catch
            {
                for (int i = added.Count - 1; i >= 0; i--)
                    try { if (Directory.Exists(added[i])) Directory.Delete(added[i], true); else if (File.Exists(added[i])) File.Delete(added[i]); } catch { }
                for (int i = moved.Count - 1; i >= 0; i--)
                    try { if (Directory.Exists(moved[i].Value)) Directory.Move(moved[i].Value, moved[i].Key); else File.Move(moved[i].Value, moved[i].Key); } catch { }
                throw;
            }
        }

        static void CopyDir(string src, string dst)
        {
            Directory.CreateDirectory(dst);
            foreach (var f in Directory.GetFiles(src)) File.Copy(f, Path.Combine(dst, Path.GetFileName(f)), true);
            foreach (var d in Directory.GetDirectories(src)) CopyDir(d, Path.Combine(dst, Path.GetFileName(d)));
        }

        /// <summary>Starts the new MPZoo.exe with --updated (this launcher then closes).</summary>
        public static void Restart()
        {
            Process.Start(new ProcessStartInfo(Path.Combine(AppDir, "MPZoo.exe"), "--updated") { UseShellExecute = false, WorkingDirectory = AppDir });
        }

        /// <summary>At startup: the files replaced by the last update and the downloads of earlier launchers are deleted
        /// (the old MPZoo.exe may still be closing, so it tries again for a few seconds).</summary>
        public static void CleanUp()
        {
            var old = Path.Combine(AppDir, OldDirName);
            string tmp = TempDir, mine = WorkDir;
            if (!Directory.Exists(old) && !Directory.Exists(tmp)) return;
            new Thread(() =>
            {
                for (int i = 0; i < 20; i++)
                {
                    try { if (Directory.Exists(old)) Directory.Delete(old, true); } catch { }
                    try
                    {
                        if (Directory.Exists(tmp))
                            foreach (var d in Directory.GetDirectories(tmp))
                                if (!string.Equals(Path.GetFullPath(d), Path.GetFullPath(mine), StringComparison.OrdinalIgnoreCase))
                                    try { Directory.Delete(d, true); } catch { }
                    }
                    catch { }
                    if (!Directory.Exists(old)) break;
                    Thread.Sleep(500);
                }
            }) { IsBackground = true, Name = "Update cleanup" }.Start();
        }

        /// <summary>The reason of a failed check or update, for the player.</summary>
        public static string Describe(Exception e)
        {
            if (e is UnauthorizedAccessException) return string.Format(Lang.T("pas de droit d'écriture dans {0}", "no write access to {0}"), AppDir.TrimEnd('\\', '/'));
            if (e is WebException we && we.Response is HttpWebResponse hr) return "HTTP " + (int)hr.StatusCode + " " + hr.StatusDescription;
            return e.Message;
        }
    }

    /// <summary>The window of an update: it downloads and installs (at once, or after the player's click when
    /// autoupdate=ask), and lets the player go on without the update when it fails.</summary>
    sealed class UpdateDialog : Form
    {
        readonly UpdateInfo update;
        readonly ModernButton updateBtn = new ModernButton(ButtonKind.Primary);
        readonly ModernButton skipBtn = new ModernButton(ButtonKind.Ghost);
        readonly ProgressLine bar = new ProgressLine { Visible = false };
        readonly Label progressText = new Label { AutoSize = false, AutoEllipsis = true, TextAlign = ContentAlignment.MiddleLeft, BackColor = Color.Transparent, UseMnemonic = false };
        bool busy;
        int shownPercent = -1;

        static int S(int px) => Theme.S(px);
        static string T(string fr, string en) => Lang.T(fr, en);

        public UpdateDialog(UpdateInfo u, bool auto)
        {
            update = u;
            Text = "MPZoo";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = MinimizeBox = false;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = Theme.Bg;
            ForeColor = Theme.Text;
            Font = Theme.Ui(9.75f);
            AutoScaleMode = AutoScaleMode.None;
            var icon = Theme.AppIcon();
            if (icon != null) Icon = icon;
            HandleCreated += (s, e) => Theme.DarkTitleBar(Handle);
            ClientSize = new Size(S(540), S(236));

            var card = new Card { Left = S(14), Top = S(14), Width = S(512), Height = S(208) };
            Controls.Add(card);
            Func<string, int, int, Font, Color, Label> lbl = (text, y, h, font, color) =>
            {
                var l = new Label { Text = text, Left = S(22), Top = S(y), Width = S(468), Height = S(h), Font = font, ForeColor = color, BackColor = Color.Transparent, UseMnemonic = false };
                card.Controls.Add(l);
                return l;
            };
            lbl(auto ? T("Mise à jour de MPZoo", "Updating MPZoo") : T("Nouvelle mise à jour disponible", "New update available"), 16, 30, Theme.Semibold(13f), Theme.Text);
            lbl(string.Format(T("MPZoo {0} est disponible. Version installée : {1}.", "MPZoo {0} is available. Installed version: {1}."), u.Version, Updater.Version), 50, 22, Theme.Ui(9.75f), Theme.Muted);
            var notes = lbl(T("Voir les nouveautés", "See what's new"), 74, 22, Theme.Ui(9.25f, FontStyle.Underline), Theme.Accent);
            notes.Width = TextRenderer.MeasureText(notes.Text, notes.Font).Width + S(8);
            notes.Cursor = Cursors.Hand;
            notes.Click += (s, e) => { try { Process.Start(new ProcessStartInfo(update.PageUrl) { UseShellExecute = true }); } catch { } };

            progressText.Left = S(22); progressText.Top = S(106); progressText.Width = S(468); progressText.Height = S(22);
            progressText.Font = Theme.Ui(9f); progressText.ForeColor = Theme.Muted;
            bar.Left = S(22); bar.Top = S(132); bar.Width = S(468);
            card.Controls.Add(progressText);
            card.Controls.Add(bar);

            updateBtn.Text = T("Mettre à jour", "Update");
            updateBtn.Height = S(38);
            updateBtn.Fit(44);
            skipBtn.Text = T("Continuer sans mettre à jour", "Continue without updating");
            skipBtn.Height = S(38);
            skipBtn.Fit(32);
            updateBtn.Left = S(490) - updateBtn.Width; updateBtn.Top = S(154);
            skipBtn.Left = updateBtn.Left - S(10) - skipBtn.Width; skipBtn.Top = S(154);
            card.Controls.Add(updateBtn);
            card.Controls.Add(skipBtn);

            skipBtn.Click += (s, e) => { if (!busy) DialogResult = DialogResult.Cancel; };
            updateBtn.Click += (s, e) => StartUpdate();
            if (auto) Shown += (s, e) => StartUpdate();
            FormClosing += (s, e) => { if (busy) e.Cancel = true; };   // no closing while the files are being replaced
        }

        void OnUi(Action a)
        {
            try { if (IsHandleCreated && !IsDisposed) BeginInvoke(a); } catch { }
        }

        void SetStatus(string s, Color c) { progressText.Text = s; progressText.ForeColor = c; }

        void StartUpdate()
        {
            if (busy) return;
            busy = true;
            updateBtn.Enabled = skipBtn.Enabled = false;
            bar.Visible = true;
            bar.Value = 0;
            shownPercent = -1;
            SetStatus(T("Téléchargement… 0 %", "Downloading… 0 %"), Theme.Muted);
            new Thread(() =>
            {
                try
                {
                    Updater.Run(update,
                        (done, total) =>
                        {
                            int pct = total > 0 ? (int)Math.Min(100, done * 100 / total) : -1;
                            if (pct == shownPercent) return;
                            shownPercent = pct;
                            var shown = pct >= 0 ? pct + " %" : (done / 1048576.0).ToString("0.0", CultureInfo.CurrentCulture) + " MB";
                            OnUi(() => { bar.Value = pct >= 0 ? pct / 100f : 0; SetStatus(T("Téléchargement… ", "Downloading… ") + shown, Theme.Muted); });
                        },
                        () => OnUi(() => { bar.Value = 1; SetStatus(T("Installation…", "Installing…"), Theme.Muted); }));
                    OnUi(() =>
                    {
                        SetStatus(T("Redémarrage de MPZoo…", "Restarting MPZoo…"), Theme.Success);
                        busy = false;
                        DialogResult = DialogResult.OK;   // closes the window: the launcher restarts
                    });
                }
                catch (Exception e)
                {
                    var why = Updater.Describe(e);
                    OnUi(() =>
                    {
                        busy = false;
                        bar.Visible = false;
                        SetStatus(T("Échec de la mise à jour : ", "Update failed: ") + why, Theme.Danger);
                        updateBtn.Text = T("Réessayer", "Try again");
                        updateBtn.Enabled = skipBtn.Enabled = true;
                    });
                }
            }) { IsBackground = true, Name = "Update" }.Start();
        }
    }

    /// <summary>Thin rounded progress bar in the accent colour.</summary>
    sealed class ProgressLine : Control
    {
        float fraction;

        public float Value { get => fraction; set { fraction = Math.Max(0f, Math.Min(1f, value)); Invalidate(); } }

        public ProgressLine()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Height = Theme.S(6);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Theme.Box(e.Graphics, this, Theme.BackOf(this), Theme.Raised, Color.Transparent, Height / 2);
            float w = (Width - 1.5f) * fraction;
            if (w <= 0) return;
            using (var path = Theme.Round(new RectangleF(0.5f, 0.5f, Math.Max(Height - 1.5f, w), Height - 1.5f), Height / 2f))
            using (var b = new SolidBrush(Theme.Accent))
                e.Graphics.FillPath(b, path);
        }
    }
}
