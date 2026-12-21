using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace MPZoo
{
    /// <summary>Colours, fonts and helpers of the launcher's dark theme (the same family as the MPFever launcher, in green).</summary>
    static class Theme
    {
        public static readonly Color Bg = Color.FromArgb(15, 18, 17);
        public static readonly Color Surface = Color.FromArgb(24, 29, 27);
        public static readonly Color Raised = Color.FromArgb(34, 41, 38);
        public static readonly Color RaisedHover = Color.FromArgb(43, 52, 48);
        public static readonly Color Border = Color.FromArgb(44, 54, 50);
        public static readonly Color Text = Color.FromArgb(232, 238, 235);
        public static readonly Color Muted = Color.FromArgb(146, 160, 154);
        public static readonly Color Faint = Color.FromArgb(96, 110, 104);
        public static readonly Color Accent = Color.FromArgb(74, 222, 128);
        public static readonly Color AccentHover = Color.FromArgb(110, 231, 152);
        public static readonly Color AccentPressed = Color.FromArgb(52, 190, 104);
        public static readonly Color OnAccent = Color.FromArgb(8, 30, 17);
        public static readonly Color Success = Color.FromArgb(74, 222, 128);
        public static readonly Color Warning = Color.FromArgb(250, 204, 21);
        public static readonly Color Danger = Color.FromArgb(248, 113, 113);

        /// <summary>Screen DPI / 96: every pixel size of the window goes through <see cref="S"/>.</summary>
        public static float Scale = 1f;
        public static int S(int px) => (int)Math.Round(px * Scale);

        public static Font Ui(float pt, FontStyle st = FontStyle.Regular) => Pick(pt, st, "Segoe UI");
        public static Font Semibold(float pt) => TryFont("Segoe UI Semibold", pt, FontStyle.Regular) ?? Ui(pt, FontStyle.Bold);
        public static Font Mono(float pt) => Pick(pt, FontStyle.Regular, "Cascadia Mono", "Consolas");

        static Font TryFont(string name, float pt, FontStyle st)
        {
            var f = new Font(name, pt, st);
            if (string.Equals(f.Name, name, StringComparison.OrdinalIgnoreCase)) return f;
            f.Dispose();
            return null;
        }

        static Font Pick(float pt, FontStyle st, params string[] names)
        {
            foreach (var n in names) { var f = TryFont(n, pt, st); if (f != null) return f; }
            return new Font(FontFamily.GenericSansSerif, pt, st);
        }

        public static Color Mix(Color a, Color b, float t) =>
            Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));

        public static GraphicsPath Round(RectangleF r, float radius)
        {
            var p = new GraphicsPath();
            float d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            if (d <= 0) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        /// <summary>Rounded box with an optional 1 px border, drawn over the parent's colour.</summary>
        public static void Box(Graphics g, Control c, Color back, Color fill, Color border, int radius)
        {
            g.Clear(back);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            var r = new RectangleF(0.5f, 0.5f, c.Width - 1.5f, c.Height - 1.5f);
            using (var path = Round(r, radius))
            {
                if (fill.A > 0) using (var b = new SolidBrush(fill)) g.FillPath(b, path);
                if (border.A > 0) using (var pen = new Pen(border)) g.DrawPath(pen, path);
            }
        }

        public static Color BackOf(Control c) => c.Parent?.BackColor ?? Bg;

        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hwnd, string app, string idList);

        public static void InitDpi()
        {
            try { using (var g = Graphics.FromHwnd(IntPtr.Zero)) Scale = Math.Max(1f, g.DpiX / 96f); } catch { }
        }

        /// <summary>Dark title bar (Windows 10 1809+ / 11) in the window's background colour (Windows 11).</summary>
        public static void DarkTitleBar(IntPtr h)
        {
            try
            {
                int on = 1;
                if (DwmSetWindowAttribute(h, 20, ref on, 4) != 0) DwmSetWindowAttribute(h, 19, ref on, 4);
                int caption = ColorTranslator.ToWin32(Bg);
                DwmSetWindowAttribute(h, 35, ref caption, 4);
            }
            catch { }
        }

        public static void DarkScrollBars(Control c)
        {
            try { SetWindowTheme(c.Handle, "DarkMode_Explorer", null); } catch { }
        }

        public static Icon AppIcon()
        {
            try { return Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { return null; }
        }
    }

    enum ButtonKind { Primary, Secondary, Ghost, Segment }

    /// <summary>Flat button with rounded corners, hover and pressed states.</summary>
    class ModernButton : Button
    {
        public readonly ButtonKind Kind;
        bool hover, down, active;

        /// <summary>Segment buttons: the option currently chosen.</summary>
        public bool Active { get => active; set { if (active != value) { active = value; Invalidate(); } } }

        public ModernButton(ButtonKind kind)
        {
            Kind = kind;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            Cursor = Cursors.Hand;
            Font = kind == ButtonKind.Primary ? Theme.Semibold(10.5f) : Theme.Ui(9.75f);
            Height = Theme.S(kind == ButtonKind.Ghost ? 30 : kind == ButtonKind.Primary ? 46 : 38);
            UseVisualStyleBackColor = false;
        }

        public ModernButton Fit(int extra = 28)
        {
            Width = TextRenderer.MeasureText(Text, Font).Width + Theme.S(extra);
            return this;
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; Invalidate(); } base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnEnabledChanged(EventArgs e) { if (!Enabled) hover = down = false; Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            bool en = Enabled;
            Color fill, fore, border = Color.Transparent;
            switch (Kind)
            {
                case ButtonKind.Primary:
                    fill = !en ? Theme.Raised : down ? Theme.AccentPressed : hover ? Theme.AccentHover : Theme.Accent;
                    fore = en ? Theme.OnAccent : Theme.Faint;
                    break;
                case ButtonKind.Segment:
                    if (active && en)
                    {
                        fill = Theme.Mix(Theme.Raised, Theme.Accent, hover ? 0.26f : 0.18f);
                        fore = Theme.AccentHover;
                        border = Theme.Mix(Theme.Raised, Theme.Accent, 0.6f);
                    }
                    else
                    {
                        fill = !en ? Theme.Mix(Theme.Surface, Theme.Raised, 0.5f) : down ? Theme.Border : hover ? Theme.RaisedHover : Theme.Raised;
                        fore = en ? Theme.Text : Theme.Faint;
                    }
                    break;
                case ButtonKind.Ghost:
                    fill = en && (hover || down) ? Theme.Raised : Color.Transparent;
                    fore = !en ? Theme.Faint : hover ? Theme.Text : Theme.Muted;
                    border = Theme.Border;
                    break;
                default:
                    fill = !en ? Theme.Mix(Theme.Surface, Theme.Raised, 0.5f) : down ? Theme.Border : hover ? Theme.RaisedHover : Theme.Raised;
                    fore = en ? Theme.Text : Theme.Faint;
                    border = en ? Theme.Border : Color.Transparent;
                    break;
            }
            if (Focused && ShowFocusCues && en) border = Theme.Accent;
            Theme.Box(e.Graphics, this, Theme.BackOf(this), fill, border, Theme.S(7));
            TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, fore,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
        }
    }

    /// <summary>Rounded panel with a thin border.</summary>
    class Card : Panel
    {
        public Card()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Surface;
            ForeColor = Theme.Text;
        }

        protected override void OnPaintBackground(PaintEventArgs e) =>
            Theme.Box(e.Graphics, this, Theme.BackOf(this), Theme.Surface, Theme.Border, Theme.S(12));
    }

    /// <summary>A borderless text box inside a rounded field that lights up when focused.</summary>
    sealed class InputBox : Panel
    {
        public readonly TextBox Inner;
        bool focused;

        public InputBox(TextBox inner)
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Theme.Raised;
            Height = Theme.S(36);
            Padding = new Padding(Theme.S(11), 0, Theme.S(8), 0);
            Cursor = Cursors.IBeam;
            Inner = inner;
            inner.BackColor = Theme.Raised;
            inner.ForeColor = Theme.Text;
            inner.Font = Theme.Ui(10f);
            inner.BorderStyle = BorderStyle.None;
            Controls.Add(inner);
            inner.GotFocus += (s, e) => { focused = true; Invalidate(); };
            inner.LostFocus += (s, e) => { focused = false; Invalidate(); };
            Click += (s, e) => inner.Focus();
        }

        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e);
            if (Inner == null) return;
            int h = Math.Max(Inner.PreferredSize.Height, Inner.Font.Height + Theme.S(2));
            Inner.SetBounds(Padding.Left, Math.Max(0, (Height - h) / 2), Math.Max(10, Width - Padding.Horizontal), h);
        }

        protected override void OnPaintBackground(PaintEventArgs e) =>
            Theme.Box(e.Graphics, this, Theme.BackOf(this), Theme.Raised, focused ? Theme.Accent : Theme.Border, Theme.S(7));
    }
}
