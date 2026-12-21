using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace MPZoo
{
    static class Program
    {
        [STAThread]
        static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Theme.InitDpi();
            var args = Environment.GetCommandLineArgs();
            // Without a window, for scripts and for the tests of a release (exit code 0 = done, 1 = refused, reason in --result <file>):
            //   MPZoo.exe --install [game folder]      MPZoo.exe --uninstall [game folder]
            //   MPZoo.exe --config host|guest|solo [--peer address] [--port n] [--password text] [--game folder]
            Func<string, string> opt = name => { int k = Array.IndexOf(args, name); return k > 0 && k + 1 < args.Length && !args[k + 1].StartsWith("--") ? args[k + 1] : null; };
            if (Array.IndexOf(args, "--install") > 0 || Array.IndexOf(args, "--uninstall") > 0 || Array.IndexOf(args, "--config") > 0)
            {
                string dir = opt("--install") ?? opt("--uninstall") ?? opt("--game") ?? Core.FindGame(), err = null;
                if (Array.IndexOf(args, "--uninstall") > 0) err = Core.Uninstall(dir);
                if (err == null && Array.IndexOf(args, "--install") > 0) err = Core.Install(dir);
                if (err == null && Array.IndexOf(args, "--config") > 0)
                {
                    var st = new Settings { Role = opt("--config") ?? "solo", Peer = opt("--peer") ?? "", Password = opt("--password") ?? "" };
                    if (int.TryParse(opt("--port"), out int port)) st.Port = port;
                    err = st.Role == "guest" && !Core.ValidPeer(st.Peer) ? "peer address missing" : Core.WriteConfig(dir, st);
                }
                try { if (opt("--result") != null) System.IO.File.WriteAllText(opt("--result"), err ?? "ok"); } catch { }
                Environment.ExitCode = err == null ? 0 : 1;
                return;
            }
            int i = Array.IndexOf(args, "--shot");
            if (i > 0 && i + 1 < args.Length)
            {
                // draws the window into a picture and exits: used to check the layout without touching the screen
                using (var f = new MainForm())
                {
                    if (Array.IndexOf(args, "--guest") > 0) f.SetRole("guest");
                    f.Show();
                    // --replay <out.log>: the status box as it would read after that log (checks the texts shown to the player)
                    if (opt("--replay") != null)
                        foreach (var line in System.IO.File.ReadAllLines(opt("--replay")))
                        {
                            var ev = LogWatcher.Translate(line);
                            if (ev != null) f.AddEvent(ev.Item1, ev.Item2, ev.Item3);
                        }
                    Application.DoEvents();
                    using (var bmp = new Bitmap(f.Width, f.Height))
                    {
                        f.DrawToBitmap(bmp, new Rectangle(0, 0, f.Width, f.Height));
                        bmp.Save(args[i + 1], System.Drawing.Imaging.ImageFormat.Png);
                    }
                }
                return;
            }
            Application.Run(new MainForm());
        }
    }

    /// <summary>The launcher's only window: the game folder and the mod's installation, the session (host, join, solo),
    /// the button that starts the game through Steam, and what the mod reports while the game runs.</summary>
    sealed class MainForm : Form
    {
        const string RepoUrl = "https://github.com/dkdknight/MPZoo";
        readonly Settings set = Settings.Load();
        readonly LogWatcher watcher = new LogWatcher();
        readonly Timer timer = new Timer { Interval = 1000 };
        Label lblPath, lblStatus, lblHelp, lblAddr, lblPeer, lblRunning, lblOther;
        ModernButton btnInstall, btnUninstall, btnHost, btnGuest, btnSolo, btnLaunch, btnCopy;
        InputBox inPeer, inPort, inPass;
        RichTextBox log;
        bool building, wasRunning;

        static int S(int px) => Theme.S(px);
        static string T(string fr, string en) => Lang.T(fr, en);

        public MainForm()
        {
            if (set.Language == "fr") Lang.Fr = true; else if (set.Language == "en") Lang.Fr = false;
            if (!Core.IsGameDir(set.GameDir)) set.GameDir = Core.FindGame() ?? "";
            Text = "MPZoo";
            Icon = Theme.AppIcon();
            BackColor = Theme.Bg;
            ForeColor = Theme.Text;
            Font = Theme.Ui(9.75f);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(S(820), S(722));
            AutoScaleMode = AutoScaleMode.None;
            BuildUi();
            timer.Tick += (s, e) => OnTick();
            timer.Start();
            FormClosing += (s, e) => { ReadInputs(); set.Save(); };
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            Theme.DarkTitleBar(Handle);
        }

        // ---------------------------------------------------------------- building the window

        Label Lbl(Control parent, string text, int x, int y, int w, int h, Font font, Color color)
        {
            var l = new Label { Text = text, Left = S(x), Top = S(y), Width = S(w), Height = S(h), Font = font, ForeColor = color, BackColor = Color.Transparent, AutoEllipsis = true, UseMnemonic = false };
            parent.Controls.Add(l);
            return l;
        }

        ModernButton Btn(Control parent, ButtonKind kind, string text, int x, int y, int w, EventHandler click)
        {
            var b = new ModernButton(kind) { Text = text, Left = S(x), Top = S(y), Width = S(w) };
            b.Click += click;
            parent.Controls.Add(b);
            return b;
        }

        InputBox Input(Control parent, string text, int x, int y, int w)
        {
            var b = new InputBox(new TextBox { Text = text }) { Left = S(x), Top = S(y), Width = S(w) };
            parent.Controls.Add(b);
            return b;
        }

        Card NewCard(int y, int h, string title)
        {
            var c = new Card { Left = S(24), Top = S(y), Width = S(772), Height = S(h) };
            Controls.Add(c);
            Lbl(c, title.ToUpperInvariant(), 20, 14, 400, 18, Theme.Semibold(8f), Theme.Faint);
            return c;
        }

        void BuildUi()
        {
            building = true;
            SuspendLayout();
            var old = Controls.Cast<Control>().ToArray();
            Controls.Clear();
            foreach (var c in old) c.Dispose();

            // title
            Lbl(this, "MPZoo", 24, 16, 200, 40, Theme.Semibold(20f), Theme.Text);
            string v = Core.PayloadVersion();
            Lbl(this, T("Jouez à deux dans le même zoo de Planet Zoo 2", "Two players in the same Planet Zoo 2 zoo") + (v != null ? "  ·  " + v : ""), 26, 56, 560, 20, Theme.Ui(9.5f), Theme.Muted);
            var bLang = Btn(this, ButtonKind.Ghost, Lang.Fr ? "English" : "Français", 706, 22, 90, (s, e) => { ReadInputs(); Lang.Fr = !Lang.Fr; set.Language = Lang.Fr ? "fr" : "en"; BuildUi(); });
            Btn(this, ButtonKind.Ghost, T("Aide", "Help"), 626, 22, 72, (s, e) => OpenHelp());

            // the game and the mod's installation
            var cg = NewCard(92, 124, "Planet Zoo 2");
            lblPath = Lbl(cg, "", 20, 38, 560, 22, Theme.Ui(10f), Theme.Text);
            lblStatus = Lbl(cg, "", 20, 62, 560, 20, Theme.Ui(9.5f), Theme.Muted);
            Btn(cg, ButtonKind.Ghost, T("Parcourir…", "Browse…"), 642, 34, 110, (s, e) => Browse());
            btnInstall = Btn(cg, ButtonKind.Secondary, "", 20, 86 - 6, 200, (s, e) => DoInstall(true));
            btnInstall.Height = S(32);
            btnUninstall = Btn(cg, ButtonKind.Ghost, T("Désinstaller", "Uninstall"), 230, 86 - 5, 130, (s, e) => DoUninstall());
            Btn(cg, ButtonKind.Ghost, T("Ouvrir le dossier du mod", "Open the mod folder"), 572, 86 - 5, 180, (s, e) => OpenModFolder());

            // the session
            var cs = NewCard(228, 222, T("Partie", "Session"));
            btnHost = Btn(cs, ButtonKind.Segment, T("Héberger", "Host"), 20, 40, 160, (s, e) => SetRole("host"));
            btnGuest = Btn(cs, ButtonKind.Segment, T("Rejoindre", "Join"), 188, 40, 160, (s, e) => SetRole("guest"));
            btnSolo = Btn(cs, ButtonKind.Segment, T("Jouer seul", "Play alone"), 356, 40, 160, (s, e) => SetRole("solo"));
            lblHelp = Lbl(cs, "", 20, 88, 732, 40, Theme.Ui(9.5f), Theme.Muted);
            lblHelp.AutoEllipsis = false;
            lblPeer = Lbl(cs, T("Adresse de l'hôte", "Host's address"), 20, 134, 300, 18, Theme.Ui(9f), Theme.Muted);
            inPeer = Input(cs, set.Peer, 20, 156, 330);
            lblAddr = Lbl(cs, "", 20, 160, 250, 26, Theme.Semibold(11f), Theme.Text);
            lblOther = Lbl(cs, "", 20, 194, 732, 18, Theme.Ui(8.5f), Theme.Faint);
            btnCopy = Btn(cs, ButtonKind.Ghost, T("Copier", "Copy"), 270, 157, 80, (s, e) => CopyAddress());
            Lbl(cs, "Port", 370, 134, 100, 18, Theme.Ui(9f), Theme.Muted);
            inPort = Input(cs, set.Port.ToString(), 370, 156, 100);
            Lbl(cs, T("Mot de passe (facultatif, le même des deux côtés)", "Password (optional, the same on both sides)"), 490, 134, 270, 18, Theme.Ui(9f), Theme.Muted);
            inPass = Input(cs, set.Password, 490, 156, 262);

            // start
            btnLaunch = Btn(this, ButtonKind.Primary, "", 24, 462, 772, (s, e) => DoLaunch());
            lblRunning = Lbl(this, "", 24, 512, 772, 18, Theme.Ui(9f), Theme.Muted);
            lblRunning.TextAlign = ContentAlignment.MiddleCenter;

            // what the mod reports
            var cl = NewCard(538, 146, T("État de la partie", "Session status"));
            log = new RichTextBox
            {
                Left = S(18), Top = S(38), Width = S(738), Height = S(98), ReadOnly = true, BorderStyle = BorderStyle.None, BackColor = Theme.Surface, ForeColor = Theme.Muted,
                Font = Theme.Ui(9.5f), ScrollBars = RichTextBoxScrollBars.Vertical, DetectUrls = false, TabStop = false
            };
            cl.Controls.Add(log);
            log.HandleCreated += (s, e) => Theme.DarkScrollBars(log);
            AddEvent(null, T("Les messages du mod s'affichent ici pendant que le jeu tourne.", "The mod's messages appear here while the game runs."), 0);

            var foot = Lbl(this, T("Mod gratuit et libre (GPL-3.0), sans lien avec Frontier Developments. Chaque joueur doit posséder le jeu.",
                "Free and open mod (GPL-3.0), not affiliated with Frontier Developments. Each player must own the game."), 24, 688 - 14 + 4, 772, 18, Theme.Ui(8.25f), Theme.Faint);
            foot.Top = S(722) - foot.Height - S(8);
            foot.TextAlign = ContentAlignment.MiddleCenter;

            ResumeLayout();
            building = false;
            watcher.SetGameDir(set.GameDir);
            SetRole(set.Role);
            RefreshGame();
        }

        // ---------------------------------------------------------------- state

        void ReadInputs()
        {
            if (building || inPeer == null) return;
            set.Peer = inPeer.Inner.Text.Trim();
            set.Password = inPass.Inner.Text;
            if (int.TryParse(inPort.Inner.Text.Trim(), out int p) && p > 0 && p < 65536) set.Port = p;
        }

        internal void SetRole(string role)
        {
            set.Role = role;
            btnHost.Active = role == "host"; btnGuest.Active = role == "guest"; btnSolo.Active = role == "solo";
            bool host = role == "host", guest = role == "guest";
            inPeer.Visible = guest;
            lblAddr.Visible = btnCopy.Visible = lblOther.Visible = host;
            lblPeer.Visible = host || guest;
            lblPeer.Text = guest ? T("Adresse de l'hôte", "Host's address") : T("Votre adresse, à donner à l'autre joueur", "Your address, to give to the other player");
            inPort.Enabled = inPass.Enabled = inPort.Inner.Enabled = inPass.Inner.Enabled = host || guest;
            if (host)
            {
                var a = Core.LocalAddresses();
                lblAddr.Text = a.Count > 0 ? a[0] : T("aucun réseau", "no network");
                lblOther.Text = a.Count > 1 ? T("Autres réseaux (VPN…) : ", "Other networks (VPN…): ") + string.Join(", ", a.Skip(1).Take(3)) : "";
                lblHelp.Text = T("Lancez le jeu et chargez votre zoo. Dès que l'autre joueur se connecte, votre zoo lui est envoyé et vous jouez ensemble. Par Internet : ouvrez le port TCP ci-dessous sur votre box, ou utilisez un réseau privé (ZeroTier, Tailscale, Radmin VPN…).",
                    "Start the game and load your zoo. As soon as the other player connects, your zoo is sent to them and you play together. Over the Internet: forward the TCP port below on your router, or use a private network (ZeroTier, Tailscale, Radmin VPN…).");
            }
            else if (guest)
                lblHelp.Text = T("Lancez le jeu et restez au menu principal : le zoo de l'hôte se charge tout seul dès qu'il est dans sa partie. Votre jeu peut afficher l'écran de chargement à chaque resynchronisation.",
                    "Start the game and stay on the main menu: the host's zoo loads by itself as soon as the host is in their zoo. Your game may show the loading screen at each resynchronisation.");
            else
                lblHelp.Text = T("Le mod reste installé mais ne fait rien : le jeu se comporte comme sans MPZoo.", "The mod stays installed but does nothing: the game behaves as without MPZoo.");
            btnLaunch.Text = host ? T("Héberger : lancer Planet Zoo 2", "Host: start Planet Zoo 2") : guest ? T("Rejoindre : lancer Planet Zoo 2", "Join: start Planet Zoo 2") : T("Lancer Planet Zoo 2", "Start Planet Zoo 2");
        }

        void RefreshGame()
        {
            bool ok = Core.IsGameDir(set.GameDir);
            lblPath.Text = ok ? set.GameDir : T("Planet Zoo 2 n'a pas été trouvé : indiquez son dossier.", "Planet Zoo 2 was not found: choose its folder.");
            lblPath.ForeColor = ok ? Theme.Text : Theme.Warning;
            string inst = ok ? Core.InstalledVersion(set.GameDir) : null, pay = Core.PayloadVersion();
            if (!ok) { lblStatus.Text = ""; }
            else if (inst == null) { lblStatus.Text = T("● Mod non installé", "● Mod not installed"); lblStatus.ForeColor = Theme.Muted; }
            else if (pay != null && inst != pay) { lblStatus.Text = T("● Mod installé : " + inst + " (ce launcher apporte " + pay + ")", "● Mod installed: " + inst + " (this launcher brings " + pay + ")"); lblStatus.ForeColor = Theme.Warning; }
            else { lblStatus.Text = T("● Mod installé : ", "● Mod installed: ") + inst; lblStatus.ForeColor = Theme.Success; }
            btnInstall.Text = inst == null ? T("Installer le mod", "Install the mod") : (pay != null && inst != pay) ? T("Mettre à jour le mod", "Update the mod") : T("Réinstaller le mod", "Reinstall the mod");
            btnInstall.Enabled = ok && pay != null;
            btnUninstall.Enabled = ok && inst != null;
            btnLaunch.Enabled = ok;
            watcher.SetGameDir(set.GameDir);
        }

        void OnTick()
        {
            bool run = Core.GameRunning();
            if (run != wasRunning)
            {
                wasRunning = run;
                lblRunning.Text = run ? T("Planet Zoo 2 est en cours d'exécution. Un changement de réglage ci-dessus prend effet au prochain lancement du jeu.",
                    "Planet Zoo 2 is running. A change of the settings above takes effect the next time the game starts.") : "";
            }
            foreach (var e in watcher.Poll()) AddEvent(e.Item1, e.Item2, e.Item3);
        }

        internal void AddEvent(string time, string text, int kind)
        {
            if (log == null || log.IsDisposed) return;
            if (log.TextLength > 20000) log.Clear();
            log.SelectionStart = log.TextLength;
            if (time != null) { log.SelectionColor = Theme.Faint; log.AppendText(time + "   "); }
            log.SelectionColor = kind == 1 ? Theme.Success : kind == 2 ? Theme.Warning : kind == 3 ? Theme.Danger : (time == null ? Theme.Faint : Theme.Text);
            log.AppendText(text + "\n");
            log.SelectionStart = log.TextLength;
            log.ScrollToCaret();
        }

        // ---------------------------------------------------------------- actions

        void Error(string msg) => MessageBox.Show(this, msg, "MPZoo", MessageBoxButtons.OK, MessageBoxIcon.Warning);

        void Browse()
        {
            using (var d = new FolderBrowserDialog { Description = T("Dossier de Planet Zoo 2 (celui qui contient PlanetZoo2.exe)", "Planet Zoo 2 folder (the one that holds PlanetZoo2.exe)"), ShowNewFolderButton = false })
            {
                if (Core.IsGameDir(set.GameDir)) d.SelectedPath = set.GameDir;
                if (d.ShowDialog(this) != DialogResult.OK) return;
                if (!Core.IsGameDir(d.SelectedPath)) { Error(T("PlanetZoo2.exe n'est pas dans ce dossier.", "PlanetZoo2.exe is not in this folder.")); return; }
                set.GameDir = d.SelectedPath;
                set.Save();
                RefreshGame();
            }
        }

        bool DoInstall(bool tell)
        {
            var err = Core.Install(set.GameDir);
            RefreshGame();
            if (err != null) { Error(err); return false; }
            if (tell) AddEvent(DateTime.Now.ToString("HH:mm:ss"), T("Mod installé dans le dossier du jeu.", "Mod installed in the game folder."), 1);
            return true;
        }

        void DoUninstall()
        {
            if (MessageBox.Show(this, T("Retirer MPZoo du dossier du jeu ? Le jeu et vos sauvegardes ne sont pas touchés.", "Remove MPZoo from the game folder? The game and your saves are not touched."),
                "MPZoo", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            var err = Core.Uninstall(set.GameDir);
            RefreshGame();
            if (err != null) Error(err);
            else AddEvent(DateTime.Now.ToString("HH:mm:ss"), T("Mod retiré du dossier du jeu.", "Mod removed from the game folder."), 0);
        }

        void DoLaunch()
        {
            ReadInputs();
            if (!Core.IsGameDir(set.GameDir)) { Error(T("Indiquez d'abord le dossier de Planet Zoo 2.", "Choose the Planet Zoo 2 folder first.")); return; }
            if (!int.TryParse(inPort.Inner.Text.Trim(), out int p) || p < 1024 || p > 65535) { Error(T("Le port doit être un nombre entre 1024 et 65535 (47800 par défaut).", "The port must be a number between 1024 and 65535 (47800 by default).")); return; }
            if (set.Role == "guest" && !Core.ValidPeer(set.Peer)) { Error(T("Indiquez l'adresse de l'hôte (par exemple 192.168.1.20).", "Enter the host's address (for example 192.168.1.20).")); return; }
            if (Core.GameRunning()) { Error(T("Planet Zoo 2 tourne déjà : fermez-le, puis relancez-le d'ici pour appliquer ces réglages.", "Planet Zoo 2 is already running: close it, then start it from here to apply these settings.")); return; }
            string inst = Core.InstalledVersion(set.GameDir), pay = Core.PayloadVersion();
            if (pay != null && inst != pay && !DoInstall(false)) return;
            if (Core.InstalledVersion(set.GameDir) == null) { Error(T("Le mod n'est pas installé.", "The mod is not installed.")); return; }
            var err = Core.WriteConfig(set.GameDir, set) ?? Core.Launch();
            set.Save();
            if (err != null) { Error(err); return; }
            AddEvent(DateTime.Now.ToString("HH:mm:ss"), T("Jeu lancé par Steam…", "Game started through Steam…"), 0);
        }

        void CopyAddress()
        {
            try { Clipboard.SetText(lblAddr.Text); AddEvent(DateTime.Now.ToString("HH:mm:ss"), T("Adresse copiée : ", "Address copied: ") + lblAddr.Text, 0); } catch { }
        }

        void OpenModFolder()
        {
            try
            {
                var d = Path.Combine(set.GameDir, "MPZoo");
                Process.Start(new ProcessStartInfo("explorer.exe", "\"" + (Directory.Exists(d) ? d : set.GameDir) + "\"") { UseShellExecute = true });
            }
            catch { }
        }

        void OpenHelp()
        {
            try
            {
                var f = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, Lang.Fr ? "LISEZMOI.txt" : "README.txt");
                Process.Start(new ProcessStartInfo(File.Exists(f) ? f : RepoUrl) { UseShellExecute = true });
            }
            catch { }
        }
    }
}
