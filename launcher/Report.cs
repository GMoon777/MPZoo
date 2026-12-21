using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace MPZoo
{
    /// <summary>"Report a problem": one zip with the mod's log of every player of the session, and a GitHub issue.
    /// The mod gathers the other players' logs (report.lua): the launcher asks for them with the file MPZoo\report.ask, or the
    /// player clicked the button of the game's panel; MPZoo\report\players.txt, written last, says they are there.
    /// Every log was cleaned on its own PC before it left it (mpz_report in mpzoo.c); everything is cleaned once more here:
    /// addresses, Steam IDs, account and PC names, e-mail addresses, the players' chat.
    /// With a report service (reporturl in launcher.ini, or DefaultService) the zip goes there and the service opens the issue
    /// itself (same request as MPFever's: POST /api/report). Without one, the browser opens a new issue, already written, and
    /// the Explorer shows the zip to drop into it.</summary>
    static class Reporter
    {
        /// <summary>The report service of MPZoo; empty: none, the player sends the issue.</summary>
        public const string DefaultService = "";
        const long MaxFile = 2 * 1024 * 1024, MaxZip = 31L * 1024 * 1024;

        public sealed class Player { public string File = "", Name = "", State = ""; }
        public sealed class Gathered { public string Me = "", Role = "", Phase = ""; public readonly List<Player> Players = new List<Player>(); }
        public sealed class Answer { public string Issue = "", File = ""; }

        public static string DataDir(string gameDir) => Path.Combine(gameDir ?? "", "MPZoo");
        static string AskFile(string data) => Path.Combine(data, "report.ask");
        static string ReadyFile(string data) => Path.Combine(data, "report", "players.txt");
        public static string OutDir => Path.Combine(Updater.AppDir, "reports");

        /// <summary>Asks the running mod for every player's log.</summary>
        public static bool Ask(string data)
        {
            try { if (File.Exists(ReadyFile(data))) File.Delete(ReadyFile(data)); File.WriteAllText(AskFile(data), "1"); return true; } catch { return false; }
        }
        /// <summary>The mod read the request (it removes the file); a mod that does not run leaves it there.</summary>
        public static bool AskTaken(string data) { try { return !File.Exists(AskFile(data)); } catch { return false; } }
        public static void AskForget(string data) { try { File.Delete(AskFile(data)); } catch { } }
        public static bool Ready(string data) { try { return File.Exists(ReadyFile(data)) && new FileInfo(ReadyFile(data)).Length > 0; } catch { return false; } }
        /// <summary>What was gathered was sent, or refused by the player: it is not offered again.</summary>
        public static void Forget(string data)
        {
            try { var d = Path.Combine(data, "report"); if (Directory.Exists(d)) foreach (var f in Directory.GetFiles(d, "player*.*")) File.Delete(f); } catch { }
        }

        public static Gathered Read(string data)
        {
            var g = new Gathered();
            try
            {
                foreach (var line in File.ReadAllLines(ReadyFile(data), Encoding.UTF8))
                {
                    var a = line.Split('|');
                    if (a[0] == "me" && a.Length >= 3) { g.Me = a[1]; g.Role = a[2]; }
                    else if (a[0] == "phase" && a.Length >= 2) g.Phase = a[1];
                    else if (a.Length >= 3 && (a[0] == "-" || Regex.IsMatch(a[0], @"^player_\d{1,2}\.log$"))) g.Players.Add(new Player { File = a[0] == "-" ? "" : a[0], Name = a[1], State = a[2] });
                }
            }
            catch { }
            return g;
        }

        // ---------------------------------------------------------------- what never goes out

        static readonly Regex Ip = new Regex(@"(?<![\d.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?![\d]|\.\d)");
        static readonly Regex SteamId = new Regex(@"(?<!\d)7656119\d{10}(?!\d)");
        static readonly Regex UserPath = new Regex(@"([\\/]users[\\/])[^\\/\r\n""<]+", RegexOptions.IgnoreCase);
        static readonly Regex Mail = new Regex(@"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}");
        static readonly Regex Chat = new Regex(@"(CHAT\|[^|\r\n]*\|)[^\r\n]+");

        /// <summary>The text without what tells who and where the players are (the issues are public).</summary>
        public static string Clean(string s, IEnumerable<string> hide)
        {
            foreach (var h in hide.Where(x => x != null && x.Length >= 4)) s = Regex.Replace(s, Regex.Escape(h), "<hidden>", RegexOptions.IgnoreCase);
            s = Chat.Replace(s, "$1(chat text)");
            s = Ip.Replace(s, m =>
            {
                var v = new int[4];
                for (int i = 0; i < 4; i++) if ((v[i] = int.Parse(m.Groups[i + 1].Value, CultureInfo.InvariantCulture)) > 255) return m.Value;
                bool lan = v[0] == 10 || v[0] == 127 || (v[0] == 192 && v[1] == 168) || (v[0] == 172 && v[1] >= 16 && v[1] <= 31) || (v[0] == 169 && v[1] == 254);
                return lan ? "<lan ip>" : "<public ip>";
            });
            s = SteamId.Replace(s, "<steam id>");
            s = UserPath.Replace(s, "$1<user>");
            return Mail.Replace(s, "<e-mail>");
        }

        /// <summary>This PC's own words to take out: account and PC names, and from config.lua the password and a host given by name.</summary>
        static List<string> Hidden(string data)
        {
            var l = new List<string> { Environment.UserName, Environment.MachineName };
            try
            {
                var cfg = File.ReadAllText(Path.Combine(data, "config.lua"), Encoding.UTF8);
                foreach (Match m in Regex.Matches(cfg, "\\b(password|last|peer)\\s*=\\s*\"([^\"]*)\""))
                {
                    var v = Regex.Replace(m.Groups[2].Value, @":\d+$", "");
                    if (!Regex.IsMatch(v, @"^[\d.]*$") && !v.StartsWith("steam:")) l.Add(v);
                }
            }
            catch { }
            // a player whose name in the game is the account's name keeps it: it is the name the others see
            var me = Read(data).Me;
            l.RemoveAll(x => string.Equals(x, me, StringComparison.OrdinalIgnoreCase));
            return l;
        }

        /// <summary>The end of a text file, from the start of a line.</summary>
        static string Tail(string file, long max)
        {
            using (var fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                bool cut = fs.Length > max;
                if (cut) fs.Seek(-max, SeekOrigin.End);
                using (var r = new StreamReader(fs, new UTF8Encoding(false)))
                {
                    if (cut) r.ReadLine();
                    return (cut ? "[the beginning was left out]\r\n" : "") + r.ReadToEnd();
                }
            }
        }

        // ---------------------------------------------------------------- the zip

        static string Safe(string name)
        {
            var s = Regex.Replace(name ?? "", @"[^\p{L}\p{Nd} _\-]", "_").Trim();
            return s == "" ? "player" : s.Length > 32 ? s.Substring(0, 32).Trim() : s;
        }

        static string WindowsVersion()
        {
            try
            {
                using (var k = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                {
                    int build = int.Parse((string)k.GetValue("CurrentBuildNumber"), CultureInfo.InvariantCulture);
                    return "Windows " + (build >= 22000 ? "11" : "10") + " build " + build + "." + k.GetValue("UBR");
                }
            }
            catch { return Environment.OSVersion.VersionString; }
        }

        static string GameBuild(string gameDir)
        {
            try
            {
                var f = new FileInfo(Path.Combine(gameDir, "PlanetZoo2.exe"));
                return FileVersionInfo.GetVersionInfo(f.FullName).FileVersion + " (" + f.Length + " bytes)";
            }
            catch { return "unknown"; }
        }

        /// <summary>The top of the issue and of report.txt, in English as the project's issues.</summary>
        public static string Summary(string gameDir, Gathered g, string what)
        {
            var sb = new StringBuilder();
            sb.AppendLine("### What happened");
            sb.AppendLine(string.IsNullOrWhiteSpace(what) ? "_(not described)_" : what.Trim());
            sb.AppendLine();
            sb.AppendLine("### Setup");
            sb.AppendLine("- MPZoo " + Updater.Version + " (mod in the game: " + (Core.InstalledVersion(gameDir) ?? "none") + ")");
            sb.AppendLine("- Planet Zoo 2: " + GameBuild(gameDir) + (Core.GameRunning() ? ", running" : ", closed") + " when the report was made");
            sb.AppendLine("- " + WindowsVersion());
            if (g.Role != "") sb.AppendLine("- Role: " + g.Role + (g.Phase != "" ? ", phase: " + g.Phase : ""));
            sb.AppendLine("- Logs: this player" + string.Concat(g.Players.Select(p => ", " + p.Name + (p.State == "ok" ? "" : " (" + p.State + ")"))));
            return sb.ToString();
        }

        public static string Title(string what)
        {
            var s = Regex.Replace((what ?? "").Trim().Split('\n')[0], @"\s+", " ").Trim();
            if (s.Length > 70) s = s.Substring(0, 70).TrimEnd() + "…";
            return s == "" ? "Problem report (MPZoo " + Updater.Version + ")" : s;
        }

        /// <summary>Makes the zip: this player's logs, the ones of the others, and the summary.</summary>
        public static void Collect(string gameDir, string data, string what, string zip)
        {
            var g = Read(data);
            var hide = Hidden(data);
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(zip)));
            using (var z = ZipFile.Open(zip, ZipArchiveMode.Create))
            {
                Action<string, string> put = (name, text) => { using (var w = new StreamWriter(z.CreateEntry(name, CompressionLevel.Optimal).Open(), new UTF8Encoding(false))) w.Write(text); };
                Action<string, string> add = (name, file) =>
                {
                    if (!File.Exists(file)) return;
                    string text;
                    try { text = Clean(Tail(file, MaxFile), hide); } catch (Exception e) { name += ".error.txt"; text = Clean(e.Message, hide); }
                    put(name, text);
                };
                add("me/out.log", Path.Combine(data, "out.log"));
                add("me/out.old.log", Path.Combine(data, "out.old.log"));
                var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (var p in g.Players.Where(p => p.File != "" && p.State == "ok"))
                {
                    var n = Safe(p.Name);
                    for (int i = 2; !used.Add(n); i++) n = Safe(p.Name) + "-" + i;
                    add("players/" + n + "/out.log", Path.Combine(data, "report", p.File));
                }
                put("report.txt", Clean(Summary(gameDir, g, what), hide) + "\r\nTaken out of every log: IP addresses, Steam IDs, Windows account and PC names, e-mail addresses, the players' chat.\r\n");
            }
        }

        /// <summary>The issue's text, cleaned like the logs.</summary>
        public static string Body(string gameDir, string data, string what) => Clean(Summary(gameDir, Read(data), what), Hidden(data));

        public static string NewZipPath()
        {
            var dir = OutDir;
            try { Directory.CreateDirectory(dir); File.WriteAllText(Path.Combine(dir, ".w"), ""); File.Delete(Path.Combine(dir, ".w")); }
            catch { dir = Path.Combine(Path.GetTempPath(), "mpzoo_reports"); Directory.CreateDirectory(dir); }
            // the last ten are kept
            try { foreach (var f in new DirectoryInfo(dir).GetFiles("MPZoo-report-*.zip").OrderByDescending(f => f.LastWriteTimeUtc).Skip(9)) f.Delete(); } catch { }
            var name = Path.Combine(dir, "MPZoo-report-" + DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture));
            var path = name + ".zip";
            for (int i = 2; File.Exists(path); i++) path = name + "-" + i + ".zip";
            return path;
        }

        // ---------------------------------------------------------------- where it goes

        /// <summary>An address a report may go to: https, or this PC (tests).</summary>
        public static string Service(string setting)
        {
            var u = (string.IsNullOrWhiteSpace(setting) ? DefaultService : setting).Trim().TrimEnd('/');
            Uri uri;
            if (u == "" || u == "0" || !Uri.TryCreate(u, UriKind.Absolute, out uri)) return "";
            return uri.Scheme == Uri.UriSchemeHttps || (uri.Scheme == Uri.UriSchemeHttp && uri.IsLoopback) ? u : "";
        }

        /// <summary>POST /api/report: a 4-byte length, the JSON {title, body}, the zip.</summary>
        public static Answer Upload(string service, string zip, string title, string body)
        {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            var file = File.ReadAllBytes(zip);
            if (file.Length > MaxZip) throw new InvalidOperationException(Lang.T("le rapport est trop gros", "the report is too large"));
            var json = Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(new Dictionary<string, object> { ["title"] = title, ["body"] = body }));
            var req = (HttpWebRequest)WebRequest.Create(service + "/api/report");
            req.Method = "POST";
            req.ContentType = "application/octet-stream";
            req.UserAgent = "MPZoo-launcher";
            req.Timeout = req.ReadWriteTimeout = 120000;
            req.AllowAutoRedirect = false;
            req.ContentLength = 4 + json.Length + file.Length;
            using (var s = req.GetRequestStream()) { s.Write(BitConverter.GetBytes(json.Length), 0, 4); s.Write(json, 0, json.Length); s.Write(file, 0, file.Length); }
            string text;
            try { using (var r = req.GetResponse()) using (var sr = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) text = sr.ReadToEnd(); }
            catch (WebException e) when (e.Response != null) { using (var sr = new StreamReader(e.Response.GetResponseStream(), Encoding.UTF8)) text = sr.ReadToEnd(); }
            Dictionary<string, object> d = null;
            try { d = new JavaScriptSerializer().DeserializeObject(text) as Dictionary<string, object>; } catch { }
            Func<string, string> get = k => d != null && d.TryGetValue(k, out var v) ? v as string ?? "" : "";
            if (d == null || !d.TryGetValue("ok", out var ok) || !(ok is bool b) || !b)
                throw new InvalidOperationException(get("error") != "" ? get("error") : Lang.T("réponse illisible", "unreadable answer"));
            var a = new Answer();
            if (get("issue").StartsWith("https://github.com/dkdknight/MPZoo/", StringComparison.OrdinalIgnoreCase)) a.Issue = get("issue");
            if (get("file").StartsWith("https://", StringComparison.OrdinalIgnoreCase) || new Uri(service).IsLoopback) a.File = get("file");
            return a;
        }

        /// <summary>A new issue, already written, in the browser: the player reads it and sends it.</summary>
        public static string IssueUrl(string title, string body, string end)
        {
            string url = Links.Issues + "/new?title=" + Uri.EscapeDataString(title) + "&body=", e = Uri.EscapeDataString(end);
            var b = Uri.EscapeDataString(body);
            while (url.Length + b.Length + e.Length > 7500 && body.Length > 10)
            {
                body = body.Substring(0, body.Length * 3 / 4);
                if (char.IsHighSurrogate(body[body.Length - 1])) body = body.Substring(0, body.Length - 1);
                b = Uri.EscapeDataString(body + "…");
            }
            return url + b + e;
        }

        public static void ShowFile(string path)
        {
            try { Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + path + "\"") { UseShellExecute = false }); } catch { }
        }
    }
}
