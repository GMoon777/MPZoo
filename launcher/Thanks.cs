using System;
using System.Diagnostics;
using System.Drawing;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace MPZoo
{
    /// <summary>The ways to support the mod, in one place (main window and the window shown when the game closes).</summary>
    static class Links
    {
        public const string KoFi = "https://ko-fi.com/knighthd";
        public const string Discord = "https://discord.gg/DfMxFUQZCR";
        public const string GitHub = "https://github.com/dkdknight/MPZoo";
        public const string Issues = "https://github.com/dkdknight/MPZoo/issues";

        /// <summary>One issue of the project, and nothing after its number.</summary>
        public static bool IsIssue(string url) => url != null && Regex.IsMatch(url, @"^https://github\.com/dkdknight/MPZoo/issues/[0-9]{1,9}\z");
        /// <summary>The addresses above, an issue, or the form of a new one with its text (Reporter.IssueUrl).</summary>
        static bool Known(string url) => url == KoFi || url == Discord || url == GitHub || url == Issues || IsIssue(url) || (url != null && Regex.IsMatch(url, @"^https://github\.com/dkdknight/MPZoo/issues/new\?title=[^\s""<>#\\]*\z"));

        /// <summary>Opens one of the addresses above in the player's browser, and nothing else.</summary>
        public static void Open(string url)
        {
            try { if (Known(url)) Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
        }
    }

    /// <summary>Shown each time Planet Zoo 2 closes: a thank you, and how to support the mod.</summary>
    sealed class ThanksDialog : Form
    {
        /// <summary>True when the player chose to close the launcher too.</summary>
        public bool QuitAll;
        /// <summary>True when the player wants to report a problem.</summary>
        public bool Report;

        static int S(int px) => Theme.S(px);
        static string T(string fr, string en) => Lang.T(fr, en);

        public ThanksDialog()
        {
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
            ClientSize = new Size(S(760), S(250));

            var card = new Card { Left = S(14), Top = S(14), Width = S(732), Height = S(222) };
            Controls.Add(card);
            Func<string, int, int, Font, Color, Label> lbl = (text, y, h, font, color) =>
            {
                var l = new Label { Text = text, Left = S(22), Top = S(y), Width = S(688), Height = S(h), Font = font, ForeColor = color, BackColor = Color.Transparent, UseMnemonic = false };
                card.Controls.Add(l);
                return l;
            };
            lbl(T("Merci d'avoir joué avec MPZoo !", "Thanks for playing with MPZoo!"), 16, 30, Theme.Semibold(13f), Theme.Text);
            lbl(T("MPZoo est gratuit et développé sur mon temps libre. Un don, un commentaire ou une étoile m'aide beaucoup à le faire avancer.",
                  "MPZoo is free and made on my free time. A tip, a comment or a star helps me a lot to keep it going."), 52, 44, Theme.Ui(9.75f), Theme.Muted);

            int x = S(22);
            Action<ButtonKind, string, string> link = (kind, text, url) =>
            {
                var b = new ModernButton(kind) { Text = text, Left = x, Top = S(108), Height = S(34) };
                b.Fit();
                b.Click += (s, e) => { if (url == Links.Issues) { Report = true; Close(); } else Links.Open(url); };
                card.Controls.Add(b);
                x = b.Right + S(8);
            };
            link(ButtonKind.Primary, T("♥ Soutenir sur Ko-fi", "♥ Support on Ko-fi"), Links.KoFi);
            link(ButtonKind.Secondary, "Discord", Links.Discord);
            link(ButtonKind.Secondary, T("Étoile sur GitHub", "Star on GitHub"), Links.GitHub);
            link(ButtonKind.Secondary, T("Signaler un problème", "Report a problem"), Links.Issues);

            var close = new ModernButton(ButtonKind.Secondary) { Text = T("Fermer", "Close"), Top = S(172), Height = S(34) };
            close.Fit();
            close.Left = card.Width - S(22) - close.Width;
            close.Click += (s, e) => Close();
            card.Controls.Add(close);
            var quit = new ModernButton(ButtonKind.Ghost) { Text = T("Tout fermer", "Quit"), Top = S(172), Height = S(34) };
            quit.Fit();
            quit.Left = close.Left - S(8) - quit.Width;
            quit.Click += (s, e) => { QuitAll = true; Close(); };
            card.Controls.Add(quit);
            CancelButton = close;
        }
    }
}
