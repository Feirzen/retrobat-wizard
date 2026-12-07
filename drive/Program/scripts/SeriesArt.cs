// SeriesArt.cs - the box art of a game series: every version's logo on its own
// card, the cards stacked like a fanned-out deck, newest on top, with
// "Games in this collection:" written above the top card. (2026-12-07, Steven
// picked the card stack, tinted cards and the heading.)
// Loaded by GameSeries.ps1 with Add-Type. C# 5, System.Drawing only.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;

public static class SeriesArtV1
{
    const int W = 800, H = 1000;

    // the part of a logo that is not see-through
    static Bitmap Trim(Image src)
    {
        Bitmap b = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(b)) { g.Clear(Color.Transparent); g.DrawImage(src, 0, 0, src.Width, src.Height); }
        Rectangle r = new Rectangle(0, 0, b.Width, b.Height);
        BitmapData d = b.LockBits(r, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] px = new byte[d.Stride * b.Height];
        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length);
        b.UnlockBits(d);
        int x0 = b.Width, y0 = b.Height, x1 = -1, y1 = -1;
        for (int y = 0; y < b.Height; y++)
            for (int x = 0; x < b.Width; x++)
                if (px[y * d.Stride + x * 4 + 3] > 10) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
        if (x1 < 0) return b;
        Bitmap c = b.Clone(new Rectangle(x0, y0, x1 - x0 + 1, y1 - y0 + 1), PixelFormat.Format32bppArgb);
        b.Dispose();
        return c;
    }

    // the logo's own colour: the average of its strong-coloured pixels
    static Color Tint(Bitmap b)
    {
        long r = 0, g = 0, bl = 0, n = 0, ra = 0, ga = 0, ba = 0, na = 0;
        int step = Math.Max(1, (int)Math.Sqrt((double)b.Width * b.Height / 20000.0));
        for (int y = 0; y < b.Height; y += step)
            for (int x = 0; x < b.Width; x += step)
            {
                Color c = b.GetPixel(x, y);
                if (c.A < 200) continue;
                ra += c.R; ga += c.G; ba += c.B; na++;
                int mx = Math.Max(c.R, Math.Max(c.G, c.B)), mn = Math.Min(c.R, Math.Min(c.G, c.B));
                if (mx - mn > 60) { r += c.R; g += c.G; bl += c.B; n++; }
            }
        if (n > 30) return Color.FromArgb((int)(r / n), (int)(g / n), (int)(bl / n));
        if (na > 0) return Color.FromArgb((int)(ra / na), (int)(ga / na), (int)(ba / na));
        return Color.FromArgb(120, 120, 130);
    }

    static Color Mix(Color a, Color b, double t, int alpha)
    {
        return Color.FromArgb(alpha, (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }

    static GraphicsPath Round(RectangleF r, float rad)
    {
        GraphicsPath p = new GraphicsPath();
        float d = rad * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    static SizeF Fit(Bitmap b, float w, float h)
    {
        float s = Math.Min(w / b.Width, h / b.Height);
        return new SizeF(b.Width * s, b.Height * s);
    }

    static FontFamily Family()
    {
        string[] want = { "Segoe UI", "Arial", "DejaVu Sans" };
        foreach (string n in want)
            foreach (FontFamily f in FontFamily.Families)
                if (string.Equals(f.Name, n, StringComparison.OrdinalIgnoreCase)) return f;
        return FontFamily.GenericSansSerif;
    }

    // One card: tinted grey glass, soft shadow under it, the logo inside.
    static void Card(Graphics g, RectangleF r, Color tint, Bitmap logo, RectangleF logoBox)
    {
        const float rad = 30f;
        // soft shadow
        for (int i = 12; i >= 1; i--)
        {
            RectangleF s = new RectangleF(r.X - i + 2, r.Y - i + 12, r.Width + i * 2 - 4, r.Height + i * 2 - 4);
            using (GraphicsPath p = Round(s, rad + i))
            using (SolidBrush br = new SolidBrush(Color.FromArgb(9, 0, 0, 0))) g.FillPath(br, p);
        }
        Color greyTop = Color.FromArgb(78, 81, 94), greyBot = Color.FromArgb(34, 36, 46);
        using (GraphicsPath p = Round(r, rad))
        {
            using (LinearGradientBrush br = new LinearGradientBrush(new PointF(0, r.Top), new PointF(0, r.Bottom + 1), Mix(greyTop, tint, 0.38, 242), Mix(greyBot, tint, 0.22, 242)))
                g.FillPath(br, p);
            // a little shine across the top
            RectangleF top = new RectangleF(r.X, r.Y, r.Width, Math.Min(r.Height, 90));
            using (LinearGradientBrush br = new LinearGradientBrush(new PointF(0, top.Top), new PointF(0, top.Bottom + 1), Color.FromArgb(46, 255, 255, 255), Color.FromArgb(0, 255, 255, 255)))
            {
                Region old = g.Clip; g.SetClip(p, CombineMode.Intersect); g.FillRectangle(br, top); g.Clip = old;
            }
            using (Pen pen = new Pen(Color.FromArgb(95, 255, 255, 255), 2f)) g.DrawPath(pen, p);
        }
        if (logo == null) return;
        SizeF sz = Fit(logo, logoBox.Width, logoBox.Height);
        float lx = logoBox.X + (logoBox.Width - sz.Width) / 2, ly = logoBox.Y + (logoBox.Height - sz.Height) / 2;
        // the logo's own soft shadow
        using (ImageAttributes ia = new ImageAttributes())
        {
            ColorMatrix cm = new ColorMatrix(new float[][] {
                new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, 0, 0 }, new float[] { 0, 0, 0, 0, 0 },
                new float[] { 0, 0, 0, 0.45f, 0 }, new float[] { 0, 0, 0, 0, 1 } });
            ia.SetColorMatrix(cm);
            g.DrawImage(logo, new Rectangle((int)(lx + 3), (int)(ly + 5), (int)sz.Width, (int)sz.Height), 0, 0, logo.Width, logo.Height, GraphicsUnit.Pixel, ia);
        }
        g.DrawImage(logo, lx, ly, sz.Width, sz.Height);
    }

    public static bool Render(string[] files, string outPath)
    {
        List<Bitmap> logos = new List<Bitmap>();
        try
        {
            foreach (string f in files)
            {
                try { using (MemoryStream ms = new MemoryStream(File.ReadAllBytes(f))) using (Image im = Image.FromStream(ms)) logos.Add(Trim(im)); }
                catch { }
            }
            int n = logos.Count;
            if (n == 0) return false;
            using (Bitmap bmp = new Bitmap(W, H, PixelFormat.Format32bppArgb))
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.CompositingQuality = CompositingQuality.HighQuality;

                const float headH = 78f, gapH = 14f;
                float top = 16f + headH + gapH, bottom = H - 26f, avail = bottom - top;
                float cw = W - 110f;
                float maxLh = n <= 2 ? 250f : (n == 3 ? 200f : 170f);
                float[] lh = new float[n];
                float big = 0;
                for (int i = 0; i < n; i++) { lh[i] = Fit(logos[i], cw - 70, maxLh).Height; big = Math.Max(big, lh[i]); }
                float strip = big + 44f;
                float chh = Math.Max(lh[n - 1] + 80f, strip * 1.25f);
                float step = n > 1 ? Math.Min(strip, (avail - chh) / (n - 1)) : 0f;
                float tot = step * (n - 1) + chh;
                float y0 = top + (avail - tot) / 2f;
                float dx = n > 1 ? (W - cw - 30f) / (n - 1) : 0f;
                float x0 = n > 1 ? 15f : (W - cw) / 2f;

                // the heading, just above the top card
                using (FontFamily fam = Family())
                using (GraphicsPath tp = new GraphicsPath())
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Far;
                    float emSize = 46f;
                    RectangleF tr = new RectangleF(0, y0 - gapH - headH, W, headH);
                    tp.AddString("Games in this collection:", fam, (int)FontStyle.Bold, emSize, tr, sf);
                    RectangleF tb = tp.GetBounds();
                    if (tb.Width > W - 40)
                    {
                        using (Matrix m = new Matrix())
                        {
                            float k = (W - 40) / tb.Width;
                            m.Translate(W / 2f, tb.Bottom); m.Scale(k, k); m.Translate(-W / 2f, -tb.Bottom);
                            tp.Transform(m);
                        }
                    }
                    using (Pen dark = new Pen(Color.FromArgb(200, 10, 10, 16), 7f)) { dark.LineJoin = LineJoin.Round; g.DrawPath(dark, tp); }
                    using (SolidBrush wb = new SolidBrush(Color.FromArgb(250, 255, 255, 255))) g.FillPath(wb, tp);
                }

                for (int i = 0; i < n; i++)
                {
                    RectangleF r = new RectangleF(x0 + i * dx, y0 + i * step, cw, chh);
                    float vis = n > 1 ? Math.Min(strip, step) : chh;
                    RectangleF box = (i < n - 1)
                        ? new RectangleF(r.X + 35, r.Y + 13, cw - 70, vis - 26)
                        : new RectangleF(r.X + 35, r.Y + 30, cw - 70, chh - 60);
                    Card(g, r, Tint(logos[i]), logos[i], box);
                }
                string tmp = outPath + ".part";
                bmp.Save(tmp, ImageFormat.Png);
                if (File.Exists(outPath)) File.Delete(outPath);
                File.Move(tmp, outPath);
            }
            return true;
        }
        finally { foreach (Bitmap b in logos) b.Dispose(); }
    }
}
