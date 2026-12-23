using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace FtlCoop
{
    /// <summary>
    /// The launcher's FTL look. Colors are FTL's own; the pictures are read from the player's own FTL files
    /// while the launcher runs, so none of FTL's art is inside this program.
    /// </summary>
    static class Look
    {
        public static readonly Color White = Color.FromArgb(235, 245, 229), Grey = Color.FromArgb(164, 171, 160), Yellow = Color.FromArgb(255, 230, 94),
            Ink = Color.FromArgb(25, 49, 51), Dark = Color.FromArgb(18, 24, 30), Faint = Color.FromArgb(170, 182, 176), Off = Color.FromArgb(86, 92, 88),
            Green = Color.FromArgb(120, 220, 110), Red = Color.FromArgb(240, 96, 80), Blue = Color.FromArgb(120, 200, 235);

        static readonly string Family = new[] { "Bahnschrift SemiBold Condensed", "Bahnschrift", "Segoe UI Semibold" }
            .FirstOrDefault(f => FontFamily.Families.Any(x => x.Name == f.Split(' ')[0]) && Exists(f)) ?? "Segoe UI";

        static bool Exists(string name)
        {
            using (var f = new Font(name, 10)) return f.Name == name;
        }

        static readonly Dictionary<float, Font> fonts = new Dictionary<float, Font>();
        public static float FontScale = 1;
        public static Font Font(float size)
        {
            // Reuse cached fonts across nearby window sizes during a live drag.
            size = (float)Math.Round(size * FontScale * 4) / 4f;
            Font f;
            if (!fonts.TryGetValue(size, out f)) fonts[size] = f = new Font(Family, size, GraphicsUnit.Point);
            return f;
        }

        /// <summary>A rectangle with its corners cut off, the shape of FTL's windows and buttons.</summary>
        public static GraphicsPath Shape(RectangleF r, float cut)
        {
            var p = new GraphicsPath();
            p.AddPolygon(new[]
            {
                new PointF(r.Left + cut, r.Top), new PointF(r.Right - cut, r.Top), new PointF(r.Right, r.Top + cut), new PointF(r.Right, r.Bottom - cut),
                new PointF(r.Right - cut, r.Bottom), new PointF(r.Left + cut, r.Bottom), new PointF(r.Left, r.Bottom - cut), new PointF(r.Left, r.Top + cut),
            });
            return p;
        }

        public static void Window(Graphics g, Rectangle r, float scale, string title)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float w = 3 * scale, cut = 10 * scale;
            var inner = new RectangleF(r.X + w / 2, r.Y + w / 2, r.Width - w, r.Height - w);
            using (var path = Shape(inner, cut))
            {
                using (var glow = new Pen(Color.FromArgb(60, White), w * 3)) g.DrawPath(glow, path);
                using (var fill = new SolidBrush(Color.FromArgb(232, Dark))) g.FillPath(fill, path);
                using (var pen = new Pen(White, w)) g.DrawPath(pen, path);
            }
            if (title == null) return;
            // The title sits on a tab, like FTL's window headings
            var font = Font(13);
            var size = g.MeasureString(title, font);
            var tab = new RectangleF(r.X + 14 * scale, r.Y - 13 * scale, size.Width + 24 * scale, 26 * scale);
            using (var path = Shape(tab, 7 * scale))
            {
                using (var fill = new SolidBrush(White)) g.FillPath(fill, path);
            }
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            using (var ink = new SolidBrush(Ink))
                g.DrawString(title, font, ink, tab, new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center });
        }

        /// <summary>Pictures from the player's FTL, or null when it is not there (then the launcher draws its own).</summary>
        public static Image Picture(string ftlDat, string name)
        {
            try
            {
                if (ftlDat == null || !File.Exists(ftlDat)) return null;
                var dat = new PkgArchive(ftlDat);
                if (!dat.Contains(name)) return null;
                using (var ms = new MemoryStream(dat.Read(name))) return new Bitmap(ms);
            }
            catch (Exception e) when (e is IOException || e is InvalidDataException || e is ArgumentException || e is UnauthorizedAccessException) { return null; }
        }

        /// <summary>Stars for when FTL's own picture cannot be read.</summary>
        public static Image Stars(int w, int h)
        {
            var b = new Bitmap(w, h);
            var random = new Random(7);
            using (var g = Graphics.FromImage(b))
            {
                using (var sky = new LinearGradientBrush(new Rectangle(0, 0, w, h), Color.FromArgb(10, 14, 28), Color.FromArgb(30, 20, 40), 30f)) g.FillRectangle(sky, 0, 0, w, h);
                for (int i = 0; i < w * h / 900; i++)
                {
                    int a = random.Next(60, 255), s = random.Next(10) == 0 ? 2 : 1;
                    using (var star = new SolidBrush(Color.FromArgb(a, 220, 230, 255))) g.FillRectangle(star, random.Next(w), random.Next(h), s, s);
                }
            }
            return b;
        }
    }

    /// <summary>Something drawn on the stage: a window or a piece of text.</summary>
    abstract class Item
    {
        public Stage Stage;
        public Rectangle Bounds;
        public bool Visible = true;
        public abstract void Draw(Graphics g);
        public void Redraw() { if (Stage != null) Stage.Invalidate(Bounds); }
    }

    sealed class WindowItem : Item
    {
        public string Title;
        public override void Draw(Graphics g) { Look.Window(g, Bounds, Stage.Zoom, Title); }
    }

    /// <summary>The strip along the bottom for the status line and small buttons.</summary>
    sealed class BandItem : Item
    {
        public override void Draw(Graphics g)
        {
            using (var b = new SolidBrush(Color.FromArgb(225, Look.Dark))) g.FillRectangle(b, Bounds);
            using (var pen = new Pen(Color.FromArgb(120, Look.White))) g.DrawLine(pen, Bounds.Left, Bounds.Top, Bounds.Right, Bounds.Top);
        }
    }

    /// <summary>The frame around a text field.</summary>
    sealed class FieldItem : Item
    {
        public override void Draw(Graphics g)
        {
            using (var b = new SolidBrush(Look.Dark)) g.FillRectangle(b, Bounds);
            using (var pen = new Pen(Look.Grey, 2)) g.DrawRectangle(pen, Rectangle.Inflate(Bounds, -1, -1));
        }
    }

    sealed class TextItem : Item
    {
        string text = "";
        Color color = Look.Faint;
        public Font Font = Look.Font(10.5f);
        public StringAlignment Align = StringAlignment.Near;
        public string Text { get { return text; } set { if (text == (value ?? "")) return; text = value ?? ""; Redraw(); } }
        public Color Color { get { return color; } set { if (color == value) return; color = value; Redraw(); } }
        public override void Draw(Graphics g)
        {
            if (text == "") return;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            using (var b = new SolidBrush(color))
                g.DrawString(text, Font, b, Bounds, new StringFormat { Alignment = Align, Trimming = StringTrimming.EllipsisWord });
        }
    }

    /// <summary>The page: FTL's picture with windows and text drawn on it. Buttons and fields are real controls on top.</summary>
    sealed class Stage : Panel
    {
        public readonly List<Item> Items = new List<Item>();
        public Image Backdrop;
        public float Zoom = 1;

        public Stage()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        }

        public T Add<T>(T item) where T : Item
        {
            item.Stage = this;
            Items.Add(item);
            Invalidate(item.Bounds);
            return item;
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            var g = e.Graphics;
            if (Backdrop != null)
            {
                // Fills the page, cropping what does not fit
                float k = Math.Max((float)Width / Backdrop.Width, (float)Height / Backdrop.Height);
                float w = Backdrop.Width * k, h = Backdrop.Height * k;
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                g.DrawImage(Backdrop, (Width - w) / 2, (Height - h) / 2, w, h);
            }
            else g.Clear(Look.Dark);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            foreach (var item in Items) if (item.Visible && item.Bounds.IntersectsWith(e.ClipRectangle)) item.Draw(e.Graphics);
        }
    }

    /// <summary>A button as FTL draws them: grey, white while held, yellow under the mouse.</summary>
    sealed class FtlButton : Control
    {
        bool hover, down;
        public bool Selected;
        public float Cut = 6;

        public FtlButton()
        {
            SetStyle(ControlStyles.SupportsTransparentBackColor | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint |
                ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.StandardClick | ControlStyles.StandardDoubleClick, false);
            BackColor = Color.Transparent;
            Cursor = Cursors.Hand;
        }

        public bool On { get { return Selected; } set { if (Selected != value) { Selected = value; Invalidate(); } } }

        protected override void OnEnabledChanged(EventArgs e) { base.OnEnabledChanged(e); Invalidate(); }
        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; Invalidate(); } base.OnMouseDown(e); }
        // Clicks on release over the button, also when another window covers the spot on the screen
        protected override void OnMouseUp(MouseEventArgs e)
        {
            bool click = down && e.Button == MouseButtons.Left && ClientRectangle.Contains(e.Location);
            down = false;
            Invalidate();
            base.OnMouseUp(e);
            if (click && Enabled) OnClick(EventArgs.Empty);
        }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

        protected override bool IsInputKey(Keys key) { return key == Keys.Enter || key == Keys.Space || base.IsInputKey(key); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { e.Handled = true; OnClick(EventArgs.Empty); }
            base.OnKeyDown(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            // A disabled button that is on shows a choice someone else made
            Color fill = !Enabled ? (Selected ? Look.White : Look.Off) : down || Selected ? Look.White : hover || Focused && ShowFocusCues ? Look.Yellow : Look.Grey;
            float scale = (Parent as Stage)?.Zoom ?? DeviceDpi / 96f;
            using (var path = Look.Shape(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), Cut * scale))
            using (var b = new SolidBrush(fill)) g.FillPath(b, path);
            using (var ink = new SolidBrush(Enabled || Selected ? Look.Ink : Color.FromArgb(150, 156, 150)))
                g.DrawString(Text.ToUpperInvariant(), Font, ink, new RectangleF(4, 0, Width - 8, Height),
                    new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap });
        }
    }

    /// <summary>A tick box drawn in FTL's colors.</summary>
    sealed class FtlCheck : Control
    {
        bool hover;
        bool ticked;
        public bool Checked { get { return ticked; } set { ticked = value; Invalidate(); } }

        public FtlCheck()
        {
            SetStyle(ControlStyles.SupportsTransparentBackColor | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint, true);
            SetStyle(ControlStyles.StandardClick | ControlStyles.StandardDoubleClick, false);
            BackColor = Color.Transparent;
            Cursor = Cursors.Hand;
        }

        bool down;
        protected override void OnClick(EventArgs e) { Checked = !Checked; base.OnClick(e); }
        // Ticks on release over the box, like the buttons, and not through Windows' own click
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) down = true; base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e)
        {
            bool click = down && e.Button == MouseButtons.Left && ClientRectangle.Contains(e.Location);
            down = false;
            base.OnMouseUp(e);
            if (click && Enabled) OnClick(EventArgs.Empty);
        }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            int s = Height - 8;
            var box = new Rectangle(2, 4, s, s);
            using (var pen = new Pen(hover ? Look.Yellow : Look.White, 2)) g.DrawRectangle(pen, box);
            if (ticked) using (var b = new SolidBrush(hover ? Look.Yellow : Look.White)) g.FillRectangle(b, Rectangle.Inflate(box, -4, -4));
            using (var ink = new SolidBrush(Look.White))
                g.DrawString(Text, Font, ink, new RectangleF(s + 10, 0, Width - s - 10, Height), new StringFormat { LineAlignment = StringAlignment.Center });
        }
    }
}
