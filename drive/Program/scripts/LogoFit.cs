// LogoFit.cs - a logo's picture trimmed to the logo itself, with the same thin
// see-through border on every side, so RetroBat shows it centred and full size.
// (2026-12-07, Steven: Run 2, Duck Life 3 and others sat off centre or small,
// "anywhere a logo shows ... check it will be the right size and correctly placed".)
// Leaves a logo alone when it is already centred and not mostly empty space,
// which is how scraped logos come. Loaded by LogoFit.ps1 with Add-Type.
// C# 5, System.Drawing only.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class LogoFitV1
{
    // Returns "fit" (written to outPath), "ok" (fine as it is) or "skip" (not a see-through logo).
    public static string Fit(string path, string outPath, double maxOff, double maxWaste)
    {
        Bitmap bmp;
        using (MemoryStream ms = new MemoryStream(File.ReadAllBytes(path)))
        using (Image im = Image.FromStream(ms))
        {
            bmp = new Bitmap(im.Width, im.Height, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(bmp)) { g.Clear(Color.Transparent); g.DrawImage(im, 0, 0, im.Width, im.Height); }
        }
        try
        {
            int w = bmp.Width, h = bmp.Height, n = w * h;
            if (w < 8 || h < 8) return "skip";
            int[] px = new int[n];
            BitmapData d = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < h; y++) Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), px, y * w, w);
            bmp.UnlockBits(d);

            int clear = 0;
            for (int i = 0; i < n; i++) if (((px[i] >> 24) & 255) < 8) clear++;
            if (clear < n / 50) return "skip";   // no see-through space to speak of

            // the logo = islands of real pixels; faint specks and dust left by a cut do not count
            bool[] seen = new bool[n];
            int minIsl = Math.Max(12, n / 20000);
            int x0 = w, y0 = h, x1 = -1, y1 = -1;
            Queue<int> q = new Queue<int>();
            List<int> isl = new List<int>();
            for (int s = 0; s < n; s++)
            {
                if (seen[s] || ((px[s] >> 24) & 255) < 24) continue;
                isl.Clear(); int maxA = 0;
                seen[s] = true; q.Enqueue(s);
                while (q.Count > 0)
                {
                    int j = q.Dequeue(); isl.Add(j);
                    int a = (px[j] >> 24) & 255; if (a > maxA) maxA = a;
                    int jx = j % w, jy = j / w;
                    for (int k = 0; k < 4; k++)
                    {
                        int nx = jx + (k == 0 ? 1 : k == 1 ? -1 : 0), ny = jy + (k == 2 ? 1 : k == 3 ? -1 : 0);
                        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
                        int jj = ny * w + nx;
                        if (seen[jj] || ((px[jj] >> 24) & 255) < 24) continue;
                        seen[jj] = true; q.Enqueue(jj);
                    }
                }
                if (maxA < 64 || isl.Count < minIsl) continue;
                foreach (int j in isl) { int jx = j % w, jy = j / w; if (jx < x0) x0 = jx; if (jx > x1) x1 = jx; if (jy < y0) y0 = jy; if (jy > y1) y1 = jy; }
            }
            if (x1 < 0) return "skip";
            int cw = x1 - x0 + 1, ch = y1 - y0 + 1;
            double offX = Math.Abs(x0 - (w - 1 - x1)) / (double)w, offY = Math.Abs(y0 - (h - 1 - y1)) / (double)h;
            double waste = 1.0 - (double)cw * ch / n;
            if (offX <= maxOff && offY <= maxOff && waste <= maxWaste) return "ok";

            int m = Math.Max(3, (int)Math.Round(Math.Max(cw, ch) * 0.02));
            int ow = cw + 2 * m, oh = ch + 2 * m;
            int[] outp = new int[ow * oh];
            for (int y = 0; y < oh; y++)
            {
                int sy = y0 - m + y; if (sy < 0 || sy >= h) continue;
                for (int x = 0; x < ow; x++)
                {
                    int sx = x0 - m + x; if (sx < 0 || sx >= w) continue;
                    outp[y * ow + x] = px[sy * w + sx];
                }
            }
            using (Bitmap o = new Bitmap(ow, oh, PixelFormat.Format32bppArgb))
            {
                BitmapData od = o.LockBits(new Rectangle(0, 0, ow, oh), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                for (int y = 0; y < oh; y++) Marshal.Copy(outp, y * ow, new IntPtr(od.Scan0.ToInt64() + (long)y * od.Stride), ow);
                o.UnlockBits(od);
                o.Save(outPath, ImageFormat.Png);
            }
            return "fit";
        }
        finally { bmp.Dispose(); }
    }
}
