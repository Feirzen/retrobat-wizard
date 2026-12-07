// LogoGlow.cs - picture work for LogoGlow.ps1 and the Logo glow picker (Show-LogoGlow.ps1).
// v4 (2026-11-28): a thin white OUTLINE (default) or a soft glow, only around dark parts of a logo
// that stand on their own on the black background. Every setting is one short text, for example
//     mode=outline;size=1.5;str=0.9;sens=0.5;pts=+0.12,0.40/-0.80,0.55
//   mode  outline | glow
//   size  thickness, 0.5 to 6 (in steps of a 360 x 200 copy of the logo)
//   str   brightness, 0.1 to 1
//   sens  catch more (1) or fewer (0) dark parts, 0.5 = normal
//   pts   clicks on the logo (x,y from 0 to 1 on the ORIGINAL logo): + adds the word under it, - removes it;
//         +p / -p (2026-11-30) add or remove only the one dark piece under it (a letter or two), not the whole word
//   fine  (2026-12-06) 1 = look at the logo in much more detail (up to 1100 x 620 instead of 360 x 200),
//         so thin letters (A Link to the Past's black "THE LEGEND OF") can be picked. Thickness is
//         still measured on the 360 x 200 copy, so the outline looks the same either way.
// ASCII only. C# 5 (Windows PowerShell 5.1 Add-Type).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;

public class LogoGlowOpts {
    public string Mode = "outline"; public double Size = 1.5, Str = 0.9, Sens = 0.5; public bool Fine = false;
    public List<double[]> Pts = new List<double[]>();   // {x, y, +1/-1, 0 = word / 1 = piece}
    static readonly CultureInfo IC = CultureInfo.InvariantCulture;
    public static LogoGlowOpts Parse(string s) {
        var o = new LogoGlowOpts();
        if (string.IsNullOrEmpty(s)) return o;
        foreach (var part in s.Split(';')) {
            int e = part.IndexOf('='); if (e < 0) continue;
            string k = part.Substring(0, e).Trim().ToLowerInvariant(), v = part.Substring(e + 1).Trim();
            double d;
            if (k == "mode") o.Mode = v.ToLowerInvariant() == "glow" ? "glow" : "outline";
            else if (k == "size" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Size = Math.Max(0.5, Math.Min(6, d));
            else if (k == "str" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Str = Math.Max(0.05, Math.Min(1, d));
            else if (k == "sens" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Sens = Math.Max(0, Math.Min(1, d));
            else if (k == "fine") o.Fine = (v == "1" || v.ToLowerInvariant() == "on");
            else if (k == "pts") {
                foreach (var p in v.Split('/')) {
                    string t = p.Trim(); if (t.Length < 4) continue;
                    double sign = t[0] == '-' ? -1 : 1; if (t[0] == '+' || t[0] == '-') t = t.Substring(1);
                    double piece = 0; if (t.Length > 0 && t[0] == 'p') { piece = 1; t = t.Substring(1); }
                    var xy = t.Split(','); double x, y;
                    if (xy.Length == 2 && double.TryParse(xy[0], NumberStyles.Float, IC, out x) && double.TryParse(xy[1], NumberStyles.Float, IC, out y))
                        o.Pts.Add(new double[] { x, y, sign, piece });
                }
            }
        }
        return o;
    }
    public override string ToString() {
        var s = string.Format(IC, "mode={0};size={1:0.##};str={2:0.##};sens={3:0.##}", Mode, Size, Str, Sens);
        if (Fine) s += ";fine=1";
        if (Pts.Count > 0) {
            var a = new List<string>();
            foreach (var p in Pts) a.Add(string.Format(IC, "{0}{1}{2:0.###},{3:0.###}", p[2] < 0 ? "-" : "+", (p.Length > 3 && p[3] > 0) ? "p" : "", p[0], p[1]));
            s += ";pts=" + string.Join("/", a.ToArray());
        }
        return s;
    }
}

public static class LogoGlow {
    const int SW = 360, SH = 200;

    static byte[] Read(Bitmap b, out int stride) {
        var d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        stride = d.Stride; var px = new byte[stride * b.Height];
        Marshal.Copy(d.Scan0, px, 0, px.Length); b.UnlockBits(d); return px;
    }
    static Bitmap Load(string path) {
        // read through a copy so the file is never locked
        using (var ms = new MemoryStream(File.ReadAllBytes(path)))
        using (var raw = Image.FromStream(ms)) {
            var b = new Bitmap(raw.Width, raw.Height, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(b)) g.DrawImage(raw, 0, 0, raw.Width, raw.Height);
            return b;
        }
    }

    // groups of 4-connected pixels where m[i] is true
    static List<List<int>> Groups(bool[] m, int w, int h) {
        var res = new List<List<int>>(); var seen = new bool[w * h]; var st = new Stack<int>();
        for (int s = 0; s < w * h; s++) {
            if (!m[s] || seen[s]) continue;
            var c = new List<int>(); seen[s] = true; st.Push(s);
            while (st.Count > 0) {
                int p = st.Pop(); c.Add(p); int x = p % w, y = p / w;
                if (x + 1 < w && m[p + 1] && !seen[p + 1]) { seen[p + 1] = true; st.Push(p + 1); }
                if (x > 0 && m[p - 1] && !seen[p - 1]) { seen[p - 1] = true; st.Push(p - 1); }
                if (y + 1 < h && m[p + w] && !seen[p + w]) { seen[p + w] = true; st.Push(p + w); }
                if (y > 0 && m[p - w] && !seen[p - w]) { seen[p - w] = true; st.Push(p - w); }
            }
            res.Add(c);
        }
        return res;
    }
    static bool[] Grow(bool[] m, int w, int h, int r) {
        var t = new bool[w * h]; var o = new bool[w * h];
        for (int y = 0; y < h; y++) { int last = -100000; for (int x = 0; x < w; x++) { if (m[y * w + x]) last = x; t[y * w + x] = x - last <= r; } last = 100000; for (int x = w - 1; x >= 0; x--) { if (m[y * w + x]) last = x; if (last - x <= r) t[y * w + x] = true; } }
        for (int x = 0; x < w; x++) { int last = -100000; for (int y = 0; y < h; y++) { if (t[y * w + x]) last = y; o[y * w + x] = y - last <= r; } last = 100000; for (int y = h - 1; y >= 0; y--) { if (t[y * w + x]) last = y; if (last - y <= r) o[y * w + x] = true; } }
        return o;
    }

    static int[] Index(List<List<int>> groups, int n) {
        var of = new int[n]; for (int i = 0; i < n; i++) of[i] = -1;
        for (int i = 0; i < groups.Count; i++) foreach (int p in groups[i]) of[p] = i;
        return of;
    }

    public class Result { public bool[] Small; public int W, H, Solid, Kept; public double Sc, ScBase; }

    // which dark parts get the outline, worked out on a copy no bigger than 360 x 200
    public static Result Analyse(Bitmap full, LogoGlowOpts o) {
        double scBase = Math.Min(1.0, Math.Min((double)SW / full.Width, (double)SH / full.Height));
        double sc = o.Fine ? Math.Min(1.0, Math.Min(1100.0 / full.Width, 620.0 / full.Height)) : scBase;
        double k = sc / scBase;     // 1 normally; how much bigger the detailed copy is
        int w = Math.Max(1, (int)Math.Round(full.Width * sc)), h = Math.Max(1, (int)Math.Round(full.Height * sc));
        var r = new Result { W = w, H = h, Sc = sc, ScBase = scBase };
        byte[] px; int st;
        using (var b = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(b)) { g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.DrawImage(full, 0, 0, w, h); }
            px = Read(b, out st);
        }
        var solid = new bool[w * h]; var bright = new bool[w * h]; var dark = new bool[w * h];
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int i = y * st + x * 4; if (px[i + 3] <= 150) continue;
            int v = Math.Max(px[i + 2], Math.Max(px[i + 1], px[i])), j = y * w + x;
            solid[j] = true; r.Solid++; bright[j] = v >= 150; dark[j] = v < 125;
        }
        double cut = 0.03 + 0.18 * o.Sens;
        var kept = new bool[w * h];
        var darkGroups = Groups(dark, w, h);
        foreach (var c in darkGroups) {
            if (c.Count < 6 * k * k) continue;
            double tb = 0, tc = 0;
            foreach (int p in c) {
                int x = p % w, y = p / w;
                for (int d = 0; d < 4; d++) {
                    int nx = x + (d == 0 ? 1 : d == 1 ? -1 : 0), ny = y + (d == 2 ? 1 : d == 3 ? -1 : 0);
                    if (nx < 0 || ny < 0 || nx >= w || ny >= h) { tc++; continue; }
                    int q = ny * w + nx;
                    if (dark[q]) continue;
                    if (!solid[q]) tc++; else if (bright[q]) tb++; else tc += 0.5;
                }
            }
            if (tb + tc > 0 && tb / (tb + tc) < cut) foreach (int p in c) kept[p] = true;
        }
        // letters of one word sit close together: drop small lone spots
        var near = Grow(kept, w, h, (int)Math.Round(5 * k));
        var clusters = Groups(near, w, h); var sizes = new int[clusters.Count]; int big = 0;
        for (int i = 0; i < clusters.Count; i++) { foreach (int p in clusters[i]) if (kept[p]) sizes[i]++; big = Math.Max(big, sizes[i]); }
        double minc = Math.Max(25 * k * k, big * 0.12 * (1 - o.Sens));
        var fin = new bool[w * h];
        for (int i = 0; i < clusters.Count; i++) if (sizes[i] >= minc) foreach (int p in clusters[i]) if (kept[p]) fin[p] = true;
        // clicks: the whole word (dark pieces close together) under the click goes in or out,
        // or (a "p" click) only the one piece under it: dark pixels joined by a 1-pixel bridge at most
        if (o.Pts.Count > 0) {
            List<List<int>> words = null, pieces = null; int[] wordOf = null, pieceOf = null;
            foreach (var pt in o.Pts) {
                bool piece = pt.Length > 3 && pt[3] > 0;
                if (piece && pieces == null) { pieces = Groups(Grow(dark, w, h, 1), w, h); pieceOf = Index(pieces, w * h); }
                if (!piece && words == null) { words = Groups(Grow(dark, w, h, (int)Math.Round(4 * k)), w, h); wordOf = Index(words, w * h); }
                var groups = piece ? pieces : words; var of = piece ? pieceOf : wordOf;
                int cx = (int)(pt[0] * w), cy = (int)(pt[1] * h), best = -1; double bd = 1e9; int rr = (int)Math.Round(8 * k);
                for (int y = Math.Max(0, cy - rr); y < Math.Min(h, cy + rr + 1); y++) for (int x = Math.Max(0, cx - rr); x < Math.Min(w, cx + rr + 1); x++) {
                    int p = y * w + x; if (of[p] < 0 || !dark[p]) continue;
                    double dd = (x - cx) * (x - cx) + (y - cy) * (y - cy); if (dd < bd) { bd = dd; best = of[p]; }
                }
                if (best < 0) continue;
                foreach (int p in groups[best]) if (dark[p]) fin[p] = pt[2] > 0;
            }
        }
        r.Small = fin; foreach (bool v in fin) if (v) r.Kept++;
        return r;
    }

    // share of the logo that would get the outline (0..1); -1 = logo has no see-through background
    public static double Score(string path, string opts, out int pixels) {
        pixels = 0;
        using (var b = Load(path)) {
            int st; var px = Read(b, out st); bool clear = false;
            for (int i = 3; i < px.Length && !clear; i += 4) if (px[i] < 200) clear = true;
            if (!clear) return -1;
            var r = Analyse(b, LogoGlowOpts.Parse(opts));
            pixels = r.Kept;
            return r.Solid == 0 ? 0 : (double)r.Kept / r.Solid;
        }
    }

    public static int Pad(int w, int h, LogoGlowOpts o) {
        double sc = Math.Min(1.0, Math.Min((double)SW / w, (double)SH / h));
        return (int)Math.Ceiling((o.Size * 2.5 + 3) / sc);
    }

    static Bitmap Make(Bitmap src, LogoGlowOpts o) {
        var r = Analyse(src, o);
        int W = src.Width, H = src.Height, pad = Pad(W, H, o), PW = W + 2 * pad, PH = H + 2 * pad;
        int st; var px = Read(src, out st);
        // the full-size mask: dark pixels close to a picked pixel of the small copy
        var smallNear = Grow(r.Small, r.W, r.H, 1);
        var m = new bool[PW * PH]; bool any = false;
        for (int y = 0; y < H; y++) {
            int sy = Math.Min(r.H - 1, (int)(y * r.Sc));
            for (int x = 0; x < W; x++) {
                int sx = Math.Min(r.W - 1, (int)(x * r.Sc));
                if (!smallNear[sy * r.W + sx]) continue;
                int i = y * st + x * 4; if (px[i + 3] <= 100) continue;
                if (Math.Max(px[i + 2], Math.Max(px[i + 1], px[i])) >= 140) continue;
                m[(y + pad) * PW + x + pad] = true; any = true;
            }
        }
        var alpha = new float[PW * PH];
        double rad = o.Size / r.ScBase;     // thickness in full-size pixels (always measured on the 360 x 200 copy)
        if (any && o.Mode == "outline") {
            var dist = Dist(m, PW, PH);
            for (int i = 0; i < alpha.Length; i++) { double a = rad + 0.5 - dist[i]; alpha[i] = (float)(Math.Max(0, Math.Min(1, a)) * o.Str); }
        } else if (any) {
            var g = Grow(m, PW, PH, Math.Max(1, (int)Math.Round(0.5 / r.ScBase)));
            for (int i = 0; i < alpha.Length; i++) alpha[i] = g[i] ? 1f : 0f;
            int br = Math.Max(1, (int)Math.Round(rad * 1.3));
            for (int k = 0; k < 3; k++) alpha = Blur(alpha, PW, PH, br);
            for (int i = 0; i < alpha.Length; i++) alpha[i] = (float)(Math.Min(1, alpha[i] * 1.8) * o.Str * 0.6);
        }
        var outB = new Bitmap(PW, PH, PixelFormat.Format32bppArgb);
        var d = outB.LockBits(new Rectangle(0, 0, PW, PH), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        var op = new byte[d.Stride * PH];
        for (int y = 0; y < PH; y++) for (int x = 0; x < PW; x++) {
            int i = y * d.Stride + x * 4; byte a = (byte)Math.Round(alpha[y * PW + x] * 255);
            op[i] = 255; op[i + 1] = 255; op[i + 2] = 255; op[i + 3] = a;
        }
        Marshal.Copy(op, 0, d.Scan0, op.Length); outB.UnlockBits(d);
        using (var g2 = Graphics.FromImage(outB)) {
            g2.CompositingMode = System.Drawing.Drawing2D.CompositingMode.SourceOver;
            g2.DrawImage(src, new Rectangle(pad, pad, W, H), 0, 0, W, H, GraphicsUnit.Pixel);
        }
        return outB;
    }

    // distance from each pixel to the nearest picked pixel (two-pass chamfer, close to round)
    static float[] Dist(bool[] m, int w, int h) {
        const float A = 1f, B = 1.4142f; var d = new float[w * h];
        for (int i = 0; i < d.Length; i++) d[i] = m[i] ? 0f : 1e6f;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int i = y * w + x; float v = d[i];
            if (x > 0) v = Math.Min(v, d[i - 1] + A);
            if (y > 0) { v = Math.Min(v, d[i - w] + A); if (x > 0) v = Math.Min(v, d[i - w - 1] + B); if (x + 1 < w) v = Math.Min(v, d[i - w + 1] + B); }
            d[i] = v;
        }
        for (int y = h - 1; y >= 0; y--) for (int x = w - 1; x >= 0; x--) {
            int i = y * w + x; float v = d[i];
            if (x + 1 < w) v = Math.Min(v, d[i + 1] + A);
            if (y + 1 < h) { v = Math.Min(v, d[i + w] + A); if (x + 1 < w) v = Math.Min(v, d[i + w + 1] + B); if (x > 0) v = Math.Min(v, d[i + w - 1] + B); }
            d[i] = v;
        }
        return d;
    }
    static float[] Blur(float[] a, int w, int h, int r) {
        var t = new float[a.Length]; var o = new float[a.Length]; float n = 2 * r + 1;
        for (int y = 0; y < h; y++) { float s = 0; for (int x = -r; x <= r; x++) s += a[y * w + Math.Max(0, Math.Min(w - 1, x))]; for (int x = 0; x < w; x++) { t[y * w + x] = s / n; s += a[y * w + Math.Min(w - 1, x + r + 1)] - a[y * w + Math.Max(0, x - r)]; } }
        for (int x = 0; x < w; x++) { float s = 0; for (int y = -r; y <= r; y++) s += t[Math.Max(0, Math.Min(h - 1, y)) * w + x]; for (int y = 0; y < h; y++) { o[y * w + x] = s / n; s += t[Math.Min(h - 1, y + r + 1) * w + x] - t[Math.Max(0, y - r) * w + x]; } }
        return o;
    }

    // write the outlined logo (src may be the same file as dst)
    public static void Render(string src, string dst, string opts) {
        using (var b = Load(src)) using (var o = Make(b, LogoGlowOpts.Parse(opts))) {
            var tmp = dst + ".tmp"; o.Save(tmp, ImageFormat.Png);
            if (File.Exists(dst)) File.Delete(dst);
            File.Move(tmp, dst);
        }
    }
    // a PNG in memory for the picker's preview
    public static byte[] RenderPng(string src, string opts) {
        using (var b = Load(src)) using (var o = Make(b, LogoGlowOpts.Parse(opts))) using (var ms = new MemoryStream()) { o.Save(ms, ImageFormat.Png); return ms.ToArray(); }
    }
    // the picker shows the outlined (padded) picture: turn a click on it into a point on the original logo
    public static double[] ToOriginal(string src, string opts, double nx, double ny) {
        int w, h;
        using (var b = Load(src)) { w = b.Width; h = b.Height; }
        int pad = Pad(w, h, LogoGlowOpts.Parse(opts));
        return new double[] { (nx * (w + 2 * pad) - pad) / w, (ny * (h + 2 * pad) - pad) / h };
    }
    // add a click to a settings text
    public static string AddPoint(string opts, double x, double y, bool add) { return AddPoint(opts, x, y, add, false); }
    // piece = true: only the dark piece under the click (the normal click from 2026-11-30); false: the whole word (Shift+click)
    public static string AddPoint(string opts, double x, double y, bool add, bool piece) {
        var o = LogoGlowOpts.Parse(opts);
        if (x < -0.05 || y < -0.05 || x > 1.05 || y > 1.05) return o.ToString();
        o.Pts.Add(new double[] { Math.Round(x, 3), Math.Round(y, 3), add ? 1 : -1, piece ? 1 : 0 });
        return o.ToString();
    }
    public static string Clean(string opts) { return LogoGlowOpts.Parse(opts).ToString(); }
}
