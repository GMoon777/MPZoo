using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace MPZoo
{
    /// <summary>French and English texts: the launcher follows Windows' language, the button in the title switches.</summary>
    static class Lang
    {
        public static bool Fr = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "fr";
        public static string T(string fr, string en) => Fr ? fr : en;
    }

    /// <summary>The launcher's own settings, kept in %APPDATA%\MPZoo\launcher.ini. Hosting and joining are chosen in
    /// the game (the Multiplayer card of the main menu); Role, Peer, Port and Password only serve the command line
    /// (--config), used by scripts and by the tests of a release.</summary>
    class Settings
    {
        public string GameDir = "";
        public string Role = "solo";      // host | guest | solo (command line only)
        public string Peer = "";
        public int Port = 47800;
        public string Password = "";
        public string Language = "";
        /// <summary>1 (default): a new release is installed by itself; ask: offered first; 0: never looked for.</summary>
        public string AutoUpdate = "1";
        /// <summary>False after the player removed the mod: it is then only put back by "Install" or "Play".</summary>
        public bool AutoInstall = true;
        /// <summary>Another report service than MPZoo's (Reporter.DefaultService); 0: none, the reports are sent by hand.</summary>
        public string ReportUrl = "";

        static string FilePath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "MPZoo", "launcher.ini");

        public static Settings Load()
        {
            var s = new Settings();
            try
            {
                foreach (var line in File.ReadAllLines(FilePath, Encoding.UTF8))
                {
                    int i = line.IndexOf('=');
                    if (i <= 0) continue;
                    string k = line.Substring(0, i).Trim(), v = line.Substring(i + 1).Trim();
                    switch (k)
                    {
                        case "game": s.GameDir = v; break;
                        case "language": s.Language = v; break;
                        case "autoupdate": v = v.ToLowerInvariant(); if (v == "0" || v == "1" || v == "ask") s.AutoUpdate = v; break;
                        case "autoinstall": s.AutoInstall = v != "0"; break;
                        case "reporturl": s.ReportUrl = v; break;
                    }
                }
            }
            catch { }
            return s;
        }

        public void Save()
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
                File.WriteAllLines(FilePath, new[] { "game=" + GameDir, "language=" + Language, "autoupdate=" + AutoUpdate, "autoinstall=" + (AutoInstall ? "1" : "0"), "reporturl=" + ReportUrl }, Encoding.UTF8);
            }
            catch { }
        }
    }

    /// <summary>Everything the launcher does outside its window: find the game, install the mod, write the session's settings.</summary>
    static class Core
    {
        public const string SteamAppId = "3219030";
        public const string GameExe = "PlanetZoo2.exe";

        /// <summary>The folder next to MPZoo.exe that holds the files to copy into the game (files\game\...).</summary>
        public static string PayloadDir => Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "files", "game");

        public static bool IsGameDir(string dir)
        {
            try { return !string.IsNullOrEmpty(dir) && File.Exists(Path.Combine(dir, GameExe)); } catch { return false; }
        }

        public static string SteamPath()
        {
            foreach (var key in new[] { @"HKEY_CURRENT_USER\Software\Valve\Steam", @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam", @"HKEY_LOCAL_MACHINE\SOFTWARE\Valve\Steam" })
            {
                foreach (var name in new[] { "SteamPath", "InstallPath" })
                {
                    try
                    {
                        var v = Registry.GetValue(key, name, null) as string;
                        if (!string.IsNullOrEmpty(v) && File.Exists(Path.Combine(v, "steam.exe"))) return Path.GetFullPath(v);
                    }
                    catch { }
                }
            }
            return null;
        }

        /// <summary>Looks for Planet Zoo 2 in every Steam library of this PC.</summary>
        public static string FindGame()
        {
            var steam = SteamPath();
            if (steam == null) return null;
            var libs = new List<string> { steam };
            try
            {
                var vdf = File.ReadAllText(Path.Combine(steam, "steamapps", "libraryfolders.vdf"));
                foreach (Match m in Regex.Matches(vdf, "\"path\"\\s+\"([^\"]+)\"")) libs.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
            }
            catch { }
            foreach (var lib in libs.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                try
                {
                    var acf = Path.Combine(lib, "steamapps", "appmanifest_" + SteamAppId + ".acf");
                    if (!File.Exists(acf)) continue;
                    var m = Regex.Match(File.ReadAllText(acf), "\"installdir\"\\s+\"([^\"]+)\"");
                    var dir = Path.Combine(lib, "steamapps", "common", m.Success ? m.Groups[1].Value : "Planet Zoo 2");
                    if (IsGameDir(dir)) return dir;
                }
                catch { }
            }
            return null;
        }

        public static bool GameRunning()
        {
            try { return Process.GetProcessesByName(Path.GetFileNameWithoutExtension(GameExe)).Length > 0; } catch { return false; }
        }

        static string ReadVersion(string file)
        {
            try
            {
                var m = Regex.Match(File.ReadAllText(file), "return\\s+\"([^\"]+)\"");
                return m.Success ? m.Groups[1].Value : null;
            }
            catch { return null; }
        }

        /// <summary>Version of the mod shipped with this launcher.</summary>
        public static string PayloadVersion() => ReadVersion(Path.Combine(PayloadDir, "MPZoo", "version.lua"));

        /// <summary>Version of the mod found in the game folder, null when it is not installed.</summary>
        public static string InstalledVersion(string gameDir)
        {
            if (!IsGameDir(gameDir)) return null;
            if (!File.Exists(Path.Combine(gameDir, "mpzoo.dll")) || !File.Exists(Path.Combine(gameDir, "Win64", "ovldata", "MPZoo", "Main.ovl"))) return null;
            return ReadVersion(Path.Combine(gameDir, "MPZoo", "version.lua"));
        }

        static IEnumerable<string> PayloadFiles()
        {
            var root = PayloadDir;
            foreach (var f in Directory.GetFiles(root, "*", SearchOption.AllDirectories)) yield return f.Substring(root.Length).TrimStart('\\', '/');
        }

        /// <summary>Copies the mod into the game folder. Returns null, or the reason it could not.</summary>
        public static string Install(string gameDir)
        {
            if (!IsGameDir(gameDir)) return Lang.T("Dossier du jeu introuvable.", "Game folder not found.");
            if (!Directory.Exists(PayloadDir)) return Lang.T("Le dossier « files » manque à côté de MPZoo.exe : décompressez toute l'archive.", "The \"files\" folder is missing next to MPZoo.exe: extract the whole archive.");
            if (GameRunning()) return Lang.T("Fermez Planet Zoo 2 avant d'installer.", "Close Planet Zoo 2 before installing.");
            try
            {
                foreach (var rel in PayloadFiles())
                {
                    var dst = Path.Combine(gameDir, rel);
                    Directory.CreateDirectory(Path.GetDirectoryName(dst));
                    File.Copy(Path.Combine(PayloadDir, rel), dst, true);
                }
                return null;
            }
            catch (UnauthorizedAccessException)
            {
                return Lang.T("Windows refuse l'écriture dans le dossier du jeu. Vérifiez ses droits (le launcher ne demande jamais les droits d'administrateur).",
                    "Windows refuses to write into the game folder. Check its permissions (the launcher never asks for administrator rights).");
            }
            catch (Exception e) { return e.Message; }
        }

        /// <summary>Removes every file the mod put in the game folder. Returns null, or the reason it could not.</summary>
        public static string Uninstall(string gameDir)
        {
            if (!IsGameDir(gameDir)) return Lang.T("Dossier du jeu introuvable.", "Game folder not found.");
            if (GameRunning()) return Lang.T("Fermez Planet Zoo 2 avant de désinstaller.", "Close Planet Zoo 2 before uninstalling.");
            try
            {
                var f = Path.Combine(gameDir, "mpzoo.dll");
                if (File.Exists(f)) File.Delete(f);
                foreach (var d in new[] { Path.Combine(gameDir, "Win64", "ovldata", "MPZoo"), Path.Combine(gameDir, "MPZoo") })
                    if (Directory.Exists(d)) Directory.Delete(d, true);
                return null;
            }
            catch (Exception e) { return e.Message; }
        }

        static string LuaString(string s)
        {
            var sb = new StringBuilder("\"");
            foreach (char c in s ?? "")
            {
                if (c == '\\' || c == '"') sb.Append('\\').Append(c);
                else if (c >= 32) sb.Append(c);
            }
            return sb.Append('"').ToString();
        }

        /// <summary>Writes MPZoo\config.lua, read by the mod when the game starts.</summary>
        public static string WriteConfig(string gameDir, Settings s)
        {
            try
            {
                var sb = new StringBuilder("-- Written by the MPZoo launcher at each start of the game.\nreturn {");
                var file = Path.Combine(gameDir, "MPZoo", "config.lua");
                if (File.Exists(file) && Regex.IsMatch(File.ReadAllText(file, Encoding.UTF8), @"\breportshare\s*=\s*false\b")) sb.Append(" reportshare = false,");
                if (s.Role == "host") sb.Append(" role = \"host\",");
                else if (s.Role == "guest") sb.Append(" role = \"guest\", peer = " + LuaString(s.Peer.Trim()) + ",");
                sb.Append(" port = " + s.Port.ToString(CultureInfo.InvariantCulture) + ", password = " + LuaString(s.Password) + " }\n");
                Directory.CreateDirectory(Path.Combine(gameDir, "MPZoo"));
                File.WriteAllText(Path.Combine(gameDir, "MPZoo", "config.lua"), sb.ToString(), new UTF8Encoding(false));
                return null;
            }
            catch (Exception e) { return e.Message; }
        }

        /// <summary>Before the game starts from the launcher's window: MPZoo\config.lua keeps its port, its password and
        /// the last address joined, and loses any "host" or "join" order: the session is chosen in the game.</summary>
        public static string ClearSession(string gameDir)
        {
            try
            {
                var file = Path.Combine(gameDir, "MPZoo", "config.lua");
                string old = File.Exists(file) ? File.ReadAllText(file, Encoding.UTF8) : "";
                if (!Regex.IsMatch(old, @"\brole\s*=")) return null;
                var port = Regex.Match(old, @"\bport\s*=\s*(\d+)");
                var pass = Regex.Match(old, "\\bpassword\\s*=\\s*(\"(?:[^\"\\\\]|\\\\.)*\")");
                var last = Regex.Match(old, "\\blast\\s*=\\s*(\"[A-Za-z0-9\\.\\-:]*\")");
                var sb = new StringBuilder("-- Written by MPZoo.\nreturn {");
                sb.Append(" port = " + (port.Success ? port.Groups[1].Value : "47800") + ", password = " + (pass.Success ? pass.Groups[1].Value : "\"\""));
                if (last.Success) sb.Append(", last = " + last.Groups[1].Value);
                var name = Regex.Match(old, "\\bname\\s*=\\s*(\"[^\"\\\\\n]*\")");
                if (name.Success) sb.Append(", name = " + name.Groups[1].Value);
                if (Regex.IsMatch(old, @"\breportshare\s*=\s*false\b")) sb.Append(", reportshare = false");
                sb.Append(" }\n");
                File.WriteAllText(file, sb.ToString(), new UTF8Encoding(false));
                return null;
            }
            catch (Exception e) { return e.Message; }
        }

        /// <summary>Starts the game through Steam, never the executable itself.</summary>
        public static string Launch()
        {
            try { Process.Start(new ProcessStartInfo("steam://rungameid/" + SteamAppId) { UseShellExecute = true }); return null; }
            catch (Exception e) { return e.Message; }
        }

        /// <summary>This PC's IPv4 addresses on its networks (home network first, then VPN adapters), for the host to give to the guest.</summary>
        public static List<string> LocalAddresses()
        {
            var r = new List<string>();
            try
            {
                foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (ni.OperationalStatus != OperationalStatus.Up || ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                    foreach (var a in ni.GetIPProperties().UnicastAddresses)
                    {
                        if (a.Address.AddressFamily != AddressFamily.InterNetwork || IPAddress.IsLoopback(a.Address)) continue;
                        var s = a.Address.ToString();
                        if (s.StartsWith("169.254.")) continue;
                        r.Add(s);
                    }
                }
            }
            catch { }
            // the home network first (private ranges), then the others (VPN adapters such as Hamachi or Radmin)
            Func<string, int> rank = s => s.StartsWith("192.168.") ? 0 : s.StartsWith("10.") ? 1 : Regex.IsMatch(s, @"^172\.(1[6-9]|2\d|3[01])\.") ? 2 : 3;
            return r.Distinct().OrderBy(rank).ToList();
        }

        public static bool ValidPeer(string s)
        {
            s = (s ?? "").Trim();
            return s.Length > 0 && s.Length < 254 && Regex.IsMatch(s, @"^[A-Za-z0-9\.\-:]+$");
        }
    }

    /// <summary>Follows MPZoo\out.log while the game runs and turns the mod's lines into what the player needs to know.</summary>
    class LogWatcher
    {
        string _file;
        long _pos = -1;
        string _rest = "";

        public void SetGameDir(string gameDir)
        {
            var f = string.IsNullOrEmpty(gameDir) ? null : Path.Combine(gameDir, "MPZoo", "out.log");
            if (f == _file) return;
            _file = f; _pos = -1; _rest = "";
        }

        /// <summary>New events since the last call: (time, text, kind) with kind 0 neutral, 1 good, 2 warning, 3 error.</summary>
        public List<Tuple<string, string, int>> Poll()
        {
            var r = new List<Tuple<string, string, int>>();
            if (_file == null) return r;
            try
            {
                var fi = new FileInfo(_file);
                if (!fi.Exists) { _pos = 0; return r; }
                if (_pos < 0 || fi.Length < _pos) { _pos = fi.Length; _rest = ""; return r; }   // first look, or a new log: only what comes next
                if (fi.Length == _pos) return r;
                using (var fs = new FileStream(_file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    fs.Seek(_pos, SeekOrigin.Begin);
                    var buf = new byte[Math.Min(fi.Length - _pos, 1 << 20)];
                    int n = fs.Read(buf, 0, buf.Length);
                    _pos += n;
                    var text = _rest + Encoding.UTF8.GetString(buf, 0, n);
                    int last = text.LastIndexOf('\n');
                    _rest = last < 0 ? text : text.Substring(last + 1);
                    if (last < 0) return r;
                    foreach (var line in text.Substring(0, last).Split('\n'))
                    {
                        var e = Translate(line.TrimEnd('\r'));
                        if (e != null) r.Add(e);
                    }
                }
            }
            catch { }
            return r;
        }

        static Tuple<string, string, int> Ev(string time, string text, int kind) => Tuple.Create(time, text, kind);

        internal static Tuple<string, string, int> Translate(string line)
        {
            var m = Regex.Match(line, @"^\[(\d\d:\d\d:\d\d)\.\d+\] (.*)$");
            if (!m.Success) return null;
            string t = m.Groups[1].Value, s = m.Groups[2].Value;
            Match x;
            if ((x = Regex.Match(s, @"^mod version (\S+)")).Success) return Ev(t, Lang.T("Le jeu a chargé MPZoo " + x.Groups[1].Value.TrimEnd(','), "The game loaded MPZoo " + x.Groups[1].Value.TrimEnd(',')), 0);
            if ((x = Regex.Match(s, @"^LINK listen (\d+) -> (.*)$")).Success)
                return Ev(t, Lang.T("En attente d'un joueur sur le port " + x.Groups[1].Value, "Waiting for a player on port " + x.Groups[1].Value), 0);
            if ((x = Regex.Match(s, @"^LINK connect (\S+) -> (.*)$")).Success) return Ev(t, Lang.T("Connexion à " + x.Groups[1].Value + "…", "Connecting to " + x.Groups[1].Value + "…"), 0);
            if (s == "LINK peer connected") return Ev(t, Lang.T("Connecté à l'autre joueur", "Connected to the other player"), 1);
            if (s.StartsWith("LINK peer silent")) return Ev(t, Lang.T("L'autre joueur ne répond plus : connexion fermée", "The other player no longer answers: connection closed"), 2);
            if (s == "LINK peer lost") return Ev(t, Lang.T("Connexion perdue", "Connection lost"), 2);
            if (s.StartsWith("LINK zoo saved")) return Ev(t, Lang.T("Envoi du zoo à l'autre joueur…", "Sending the zoo to the other player…"), 0);
            if (s == "LINK resync begins") return Ev(t, Lang.T("Réception du zoo de l'hôte…", "Receiving the host's zoo…"), 0);
            if (s.StartsWith("LINK load requested")) return Ev(t, Lang.T("Chargement du zoo de l'hôte…", "Loading the host's zoo…"), 0);
            if (s.StartsWith("LINK zoo loaded")) return Ev(t, Lang.T("Zoo chargé : les deux parties sont identiques", "Zoo loaded: both games are identical"), 1);
            if (s == "LINK recv RESYNC|DONE") return Ev(t, Lang.T("L'autre joueur a chargé le zoo : les deux parties sont identiques", "The other player loaded the zoo: both games are identical"), 1);
            if ((x = Regex.Match(s, @"^LINK recv RESYNC\|FAILED\|(.*)$")).Success) return Ev(t, Lang.T("Synchronisation échouée : ", "Synchronisation failed: ") + x.Groups[1].Value, 3);
            if ((x = Regex.Match(s, @"^LINK recv BYE\|(.*)$")).Success) return Ev(t, Lang.T("Refusé par l'autre joueur : ", "Refused by the other player: ") + x.Groups[1].Value, 3);
            if ((x = Regex.Match(s, @"^LINK send BYE\|(.*) ->")).Success) return Ev(t, Lang.T("Joueur refusé : ", "Player refused: ") + x.Groups[1].Value, 2);
            if (s.StartsWith("LINK game versions differ")) return Ev(t, Lang.T("Les deux joueurs n'ont pas la même version de Planet Zoo 2 : mettez le jeu à jour des deux côtés", "The two players do not have the same version of Planet Zoo 2: update the game on both sides"), 2);
            if (s == "LINK the host's zoo could not be loaded") return Ev(t, Lang.T("Le zoo de l'hôte n'a pas pu être chargé (version du jeu ou contenu manquant ?)", "The host's zoo could not be loaded (game version or missing content?)"), 3);
            if (s.StartsWith("DRIFT animal ") && s.Contains("removed here")) return Ev(t, Lang.T("Un animal qui n'est plus chez l'hôte a été retiré", "An animal the host no longer has was removed"), 0);
            if (s.StartsWith("DRIFT the zoos differ")) return Ev(t, Lang.T("Écart détecté entre les deux zoos : resynchronisation demandée", "The two zoos differ: synchronisation requested"), 2);
            if (s.StartsWith("DRIFT NOT ASKED")) return Ev(t, Lang.T("Un écart revient sans cesse : merci de le signaler avec le fichier MPZoo\\out.log", "A difference keeps coming back: please report it with the file MPZoo\\out.log"), 3);
            if (s.StartsWith("LINK session stop")) return Ev(t, Lang.T("Sortie du zoo : le co-op est en pause", "Left the zoo: co-op is paused"), 0);
            return null;
        }
    }
}
