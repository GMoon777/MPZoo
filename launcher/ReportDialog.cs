using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace MPZoo
{
    /// <summary>The window of a problem report: gathers the logs (or finds them gathered by the game's button), says what goes
    /// in, asks what happened, and sends. Nothing leaves this PC before the player clicks.</summary>
    sealed class ReportDialog : Form
    {
        readonly string gameDir, data, service;
        readonly Label status = new Label { AutoSize = false, BackColor = Color.Transparent, UseMnemonic = false };
        readonly TextBox what = new TextBox { Multiline = true, BorderStyle = BorderStyle.None, MaxLength = 3000 };
        readonly ModernButton send = new ModernButton(ButtonKind.Primary), look = new ModernButton(ButtonKind.Ghost), close = new ModernButton(ButtonKind.Secondary);
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval = 300 };
        DateTime askedAt;
        bool asked, taken, ready, busy, done;

        /// <summary>Closed while the game still gathers: the report that comes is not wanted any more.</summary>
        public bool Abandoned => asked && taken && !ready;

        static int S(int px) => Theme.S(px);
        static string T(string fr, string en) => Lang.T(fr, en);

        /// <summary>gathered: the game already has every player's log ready. live false: drawn for a picture.</summary>
        public ReportDialog(string gameDir, string data, string serviceSetting, bool gathered, bool live)
        {
            this.gameDir = gameDir;
            this.data = data;
            service = Reporter.Service(serviceSetting);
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
            ClientSize = new Size(S(660), S(452));

            var card = new Card { Left = S(14), Top = S(14), Width = S(632), Height = S(424) };
            Controls.Add(card);
            Func<string, int, int, Font, Color, Label> lbl = (text, y, h, font, color) =>
            {
                var l = new Label { Text = text, Left = S(22), Top = S(y), Width = S(588), Height = S(h), Font = font, ForeColor = color, BackColor = Color.Transparent, UseMnemonic = false };
                card.Controls.Add(l);
                return l;
            };
            lbl(T("Signaler un problème", "Report a problem"), 16, 30, Theme.Semibold(13f), Theme.Text);
            lbl(T("Que s'est-il passé ? Dites ce que vous faisiez juste avant, et ce que les autres joueurs ont vu.",
                  "What happened? Say what you were doing just before, and what the other players saw."), 50, 22, Theme.Ui(9.5f), Theme.Muted);
            var frame = new Panel { Left = S(22), Top = S(78), Width = S(588), Height = S(128), BackColor = Theme.Raised, Padding = new Padding(S(10), S(8), S(6), S(8)) };
            what.Dock = DockStyle.Fill;
            what.BackColor = Theme.Raised;
            what.ForeColor = Theme.Text;
            what.Font = Theme.Ui(10f);
            frame.Controls.Add(what);
            card.Controls.Add(frame);
            status.Left = S(22); status.Top = S(218); status.Width = S(588); status.Height = S(44); status.Font = Theme.Ui(9.75f); status.ForeColor = Theme.Text;
            card.Controls.Add(status);
            lbl(T("Le rapport contient le journal du mod de chaque joueur, la version du jeu et celle de Windows. Les adresses IP, les identifiants Steam, les noms de compte et la discussion en sont retirés. Il sera public, sur GitHub : n'écrivez rien de personnel ci-dessus.",
                  "The report holds every player's mod log, the game's version and Windows' version. IP addresses, Steam IDs, account names and the chat are taken out. It will be public, on GitHub: write nothing personal above."), 266, 56, Theme.Ui(9f), Theme.Muted);
            if (service == "")
                lbl(T("Votre navigateur ouvrira le message, déjà rédigé : glissez-y le fichier affiché, puis envoyez-le.",
                      "Your browser opens the message, already written: drop the file shown into it, then send it."), 330, 22, Theme.Ui(9f), Theme.Muted);

            send.Text = service != "" ? T("Envoyer le rapport", "Send the report") : T("Préparer le rapport", "Prepare the report");
            look.Text = T("Voir le contenu", "See what is in it");
            close.Text = T("Annuler", "Cancel");
            foreach (var b in new[] { send, look, close }) { b.Top = S(370); b.Height = S(34); b.Fit(); card.Controls.Add(b); }
            send.Left = S(22);
            look.Left = send.Right + S(8);
            close.Left = card.Width - S(22) - close.Width;
            send.Click += (s, e) => Send();
            look.Click += (s, e) => { try { Reporter.ShowFile(MakeZip()); } catch (Exception x) { Fail(x.Message); } };
            close.Click += (s, e) => Close();
            CancelButton = close;

            if (gathered || !live) ready = true;
            else if (Core.GameRunning() && Reporter.Ask(data))
            {
                asked = true;
                askedAt = DateTime.Now;
                status.Text = T("Je demande les journaux des autres joueurs…", "Asking for the other players' logs…");
            }
            else { Reporter.Forget(data); ready = true; }
            send.Enabled = look.Enabled = ready;
            if (ready) ShowReady();
            timer.Tick += (s, e) => Poll();
            if (live) timer.Start();
            FormClosing += (s, e) =>
            {
                if (busy) { e.Cancel = true; return; }
                timer.Stop();
                if (asked && !taken) Reporter.AskForget(data);
                if (live && ready) Reporter.Forget(data);
            };
        }

        void Poll()
        {
            if (ready || !asked) return;
            double sec = (DateTime.Now - askedAt).TotalSeconds;
            if (!taken && Reporter.AskTaken(data)) taken = true;
            if (Reporter.Ready(data)) ready = true;
            else if (!taken && sec > 8) { Reporter.AskForget(data); ready = true; }   // the game runs without the mod, or it is stuck: this player's log only
            else if (sec > 150 || !Core.GameRunning()) ready = true;
            else if (taken) status.Text = T("Je rassemble les journaux de tous les joueurs… ", "Gathering every player's log… ") + (int)sec + " s";
            if (ready) { send.Enabled = look.Enabled = true; ShowReady(); }
        }

        void ShowReady()
        {
            var g = Reporter.Read(data);
            var ok = g.Players.Where(p => p.State == "ok").Select(p => p.Name).ToList();
            var no = g.Players.Where(p => p.State != "ok").Select(p => p.Name + " (" + State(p.State) + ")").ToList();
            status.ForeColor = Theme.Text;
            status.Text = T("Dans le rapport : votre journal", "In the report: your log") + (ok.Count > 0 ? T(", et ceux de ", ", and those of ") + string.Join(", ", ok) : "") + "."
                + (no.Count > 0 ? "\n" + T("Manquants : ", "Missing: ") + string.Join(", ", no) : "");
        }

        static string State(string s)
        {
            switch (s)
            {
                case "kept": return T("ne partage pas son journal", "does not share its log");
                case "left": return T("parti", "left");
                case "no answer": return T("pas de réponse", "no answer");
                case "connection lost": return T("connexion perdue", "connection lost");
                case "unreadable": return T("illisible", "unreadable");
                case "busy with another report": return T("un autre rapport vient d'être fait, réessayez dans une minute", "another report was just made, try again in a minute");
                default: return s;
            }
        }

        string MakeZip()
        {
            var zip = Reporter.NewZipPath();
            Reporter.Collect(gameDir, data, what.Text, zip);
            return zip;
        }

        void Fail(string why)
        {
            status.ForeColor = Theme.Danger;
            status.Text = T("Le rapport n'a pas pu être fait : ", "The report could not be made: ") + why;
        }

        void Send()
        {
            if (busy || done) return;
            string zip, title, body;
            try { zip = MakeZip(); body = Reporter.Body(gameDir, data, what.Text); title = Reporter.Title(Reporter.Clean(what.Text, new string[0])); }
            catch (Exception e) { Fail(e.Message); return; }
            if (service == "") { ByHand(zip, title, body, null); return; }
            busy = true;
            send.Enabled = look.Enabled = close.Enabled = false;
            status.ForeColor = Theme.Text;
            status.Text = T("Envoi du rapport…", "Sending the report…");
            new Thread(() =>
            {
                Reporter.Answer a = null;
                string error = null;
                try { a = Reporter.Upload(service, zip, title, body); } catch (Exception e) { error = e.Message; }
                try { BeginInvoke((Action)(() => Answered(a, error, zip, title, body))); } catch { }
            }) { IsBackground = true, Name = "Report" }.Start();
        }

        void Answered(Reporter.Answer a, string error, string zip, string title, string body)
        {
            busy = false;
            close.Enabled = true;
            if (a != null && a.Issue != "")
            {
                Sent(T("Rapport envoyé, merci ! La page qui s'ouvre permet de le suivre.", "Report sent, thank you! The page that opens lets you follow it."));
                Links.Open(a.Issue);
            }
            else if (a != null && a.File != "")
            {
                Sent(T("Fichier envoyé. Il reste à envoyer le message qui s'ouvre dans votre navigateur.", "File sent. Now send the message that opens in your browser."));
                Links.Open(Reporter.IssueUrl(title, body, "\n### Logs\n" + a.File + "\n"));
            }
            else ByHand(zip, title, body, error ?? "?");
        }

        void ByHand(string zip, string title, string body, string error)
        {
            Links.Open(Reporter.IssueUrl(title, body, "\n### Logs\n_(drop the file " + Path.GetFileName(zip) + " here)_\n"));
            Reporter.ShowFile(zip);
            Sent((error == null ? "" : T("Le service de rapports n'a pas répondu (", "The report service did not answer (") + error + "). ")
                + T("Glissez le fichier affiché (", "Drop the file shown (") + Path.GetFileName(zip)
                + T(") dans le message ouvert dans votre navigateur, puis envoyez-le. Merci !", ") into the message open in your browser, then send it. Thank you!"));
        }

        void Sent(string text)
        {
            done = true;
            status.ForeColor = Theme.Success;
            status.Text = text;
            send.Enabled = look.Enabled = false;
            close.Text = T("Fermer", "Close");
        }

        /// <summary>For the pictures of the layout (--shot).</summary>
        internal void Sample(string text, string state) { what.Text = text; status.Text = state; }
    }
}
