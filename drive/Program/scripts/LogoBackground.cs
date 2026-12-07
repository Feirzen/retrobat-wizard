// LogoBackground.cs - picture work for LogoBackground.ps1 and the Logo backgrounds window
// (Show-LogoBackground.ps1). Written 2026-12-05.
// Takes the plain background off a logo (the solid block Flashpoint's logos come on) and leaves a
// see-through PNG, so the logo sits on RetroBat's black like a real wheel logo. Every setting is one
// short text, the same way as LogoGlow.cs, for example
//     fill=edges;tol=0.18;soft=0.5;clean=0.4;crop=1;pts=-0.50,0.40/+w0.20,0.30
//   fill   edges = only background that touches the edge of the picture (letters keep their inside)
//          all   = that colour everywhere, holes inside letters too
//          none  = (2026-12-06) no automatic cut at all: only the mask, shapes and clicks
//   mask   (2026-12-06) 1 = a ready-made cut is kept beside the original as <name>.mask.png (white =
//          keep, black = gone). It is a starting point only: right-click keeps still bring back
//          anything it took. Used for the logos Claude cut by hand on 2026-12-06.
//   shp    (2026-12-06) shapes drawn on the logo, x,y from 0 to 1 on the ORIGINAL picture:
//          i = take away everything inside, o = take away everything outside. Shapes are split by /,
//          points by spaces, e.g. shp=i0.1,0.1 0.5,0.1 0.5,0.4 0.1,0.4. Steven: "draw a box or
//          custom shape and just delete everything inside it".
//   tol    how much counts as background, 0.02 to 0.6 (colour distance from the background colour)
//   ctol   (2026-12-06) the same for YOUR clicks only, so the first automatic cut and the clicks can be
//          set apart (Steven: "set the initial auto to pull lots of the background without it then
//          adjusting every click I've made"). Not there = the same as tol (older logos look the same).
//   soft   how soft the cut edge is, 0 to 1
//   clean  how hard leftover background tint is pulled out of the edge pixels, 0 to 1
//   crop   1 = trim the empty space around the logo afterwards, 0 = keep the size
//   line   (2026-12-05) 1 = a solid line around the cut logo (covers the rough edge), 0 = none
//   lw     its thickness, 0.5 to 12 (pixels on a logo 400 wide; bigger logos get it in proportion)
//   lc     its colour, RRGGBB
//   pts    clicks (x,y from 0 to 1 on the ORIGINAL logo): - takes the area under the click away too
//          (inside an O, a box behind the words), + keeps the area under it; "w" after the sign =
//          that colour everywhere in the logo, not just the area that touches the click.
//          (2026-12-05) a third number is the click's reach: the area only spreads that far from
//          the click (share of the logo's longer side), e.g. -0.5,0.4,0.12. None = no limit (older clicks).
//   rot    (2026-12-05) turn the logo first, in degrees, + = clockwise, -180 to 180. Steven: "rotate the
//          logos ... some are at an angle in a picture ... turn them so theyre flatter". The new corners
//          get the background colour (so it comes off with the rest); clicks stay on the original
//          picture's x,y, so turning again never moves them.
//   center (2026-12-05) 1 = put the logo in the middle of its picture, by its solid part (some logos
//          sat off to one side after the cut). Steven: "some of the logos are off center once I strip
//          them, maybe allow me to recenter them".
//   mx, my nudge it sideways / up-down by that share of the logo's width / height, -0.5 to 0.5
//          (+ = right / down). Done by adding see-through space, so nothing is ever cut off.
// ASCII only. C# 5 (Windows PowerShell 5.1 Add-Type).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;

// (2026-12-06, evening) one step of editing, kept in the order it was done
public class LogoOp {
    public char Kind;            // i = take away inside, o = take away outside, r = bring back inside, c = a click
    public List<double[]> Pts = new List<double[]>();
    public bool Restore;         // clicks: true = bring back, false = take away
    public bool Whole;           // clicks: that colour everywhere
    public double Reach;         // clicks: how far it spreads (share of the longer side), 0 = no limit
}

public class LogoBgOpts {
    public string Fill = "edges"; public double Tol = 0.18, Soft = 0.5, Clean = 0.4; public bool Crop = true;
    public double CTol = -1;   // -1 = same as Tol
    public bool Line = false; public double Lw = 3; public string Lc = "FFFFFF";
    public double Rot = 0;
    public bool Mask = false;
    public List<LogoOp> Shp = new List<LogoOp>();   // shapes and (since 2026-12-06 evening) clicks, in order
    public bool Center = false; public double Mx = 0, My = 0;
    public List<double[]> Pts = new List<double[]>();   // {x, y, +1 keep / -1 remove, 1 = whole colour, reach (0 = no limit)}
    static readonly CultureInfo IC = CultureInfo.InvariantCulture;
    public static LogoBgOpts Parse(string s) {
        var o = new LogoBgOpts();
        if (string.IsNullOrEmpty(s)) return o;
        foreach (var part in s.Split(';')) {
            int e = part.IndexOf('='); if (e < 0) continue;
            string k = part.Substring(0, e).Trim().ToLowerInvariant(), v = part.Substring(e + 1).Trim();
            double d;
            if (k == "fill") { string f = v.ToLowerInvariant(); o.Fill = f == "all" ? "all" : f == "none" ? "none" : "edges"; }
            else if (k == "mask") o.Mask = (v == "1" || v.ToLowerInvariant() == "on");
            else if (k == "shp") {
                foreach (var sh in v.Split('/')) {
                    string t = sh.Trim(); if (t.Length < 2) continue;
                    var op = new LogoOp(); op.Kind = t[0];
                    if (op.Kind == 'c') {
                        t = t.Substring(1); if (t.Length < 2) continue;
                        op.Restore = t[0] == '+'; if (t[0] == '+' || t[0] == '-') t = t.Substring(1);
                        if (t.Length > 0 && t[0] == 'w') { op.Whole = true; t = t.Substring(1); }
                        var xy = t.Split(','); double x, y, r = 0;
                        if (xy.Length >= 2 && double.TryParse(xy[0], NumberStyles.Float, IC, out x) && double.TryParse(xy[1], NumberStyles.Float, IC, out y)) {
                            if (xy.Length >= 3) { double.TryParse(xy[2], NumberStyles.Float, IC, out r); r = Math.Max(0, Math.Min(1, r)); }
                            op.Pts.Add(new double[] { Math.Max(0, Math.Min(1, x)), Math.Max(0, Math.Min(1, y)) }); op.Reach = r; o.Shp.Add(op);
                        }
                        continue;
                    }
                    if (op.Kind != 'i' && op.Kind != 'o' && op.Kind != 'r') { op.Kind = 'i'; } else t = t.Substring(1);
                    foreach (var pt in t.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries)) {
                        var xy = pt.Split(','); double x, y;
                        if (xy.Length == 2 && double.TryParse(xy[0], NumberStyles.Float, IC, out x) && double.TryParse(xy[1], NumberStyles.Float, IC, out y)) op.Pts.Add(new double[] { x, y });
                    }
                    if (op.Pts.Count >= 3) o.Shp.Add(op);
                }
            }
            else if (k == "tol" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Tol = Math.Max(0.02, Math.Min(0.6, d));
            else if (k == "ctol" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.CTol = Math.Max(0.02, Math.Min(0.6, d));
            else if (k == "soft" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Soft = Math.Max(0, Math.Min(1, d));
            else if (k == "clean" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Clean = Math.Max(0, Math.Min(1, d));
            else if (k == "crop") o.Crop = (v != "0" && v.ToLowerInvariant() != "no");
            else if (k == "rot" && double.TryParse(v, NumberStyles.Float, IC, out d)) { d = d % 360; if (d > 180) d -= 360; if (d < -180) d += 360; o.Rot = Math.Abs(d) < 0.01 ? 0 : d; }
            else if (k == "center") o.Center = (v == "1" || v.ToLowerInvariant() == "on");
            else if (k == "mx" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Mx = Math.Abs(d) < 0.0005 ? 0 : Math.Max(-0.5, Math.Min(0.5, d));
            else if (k == "my" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.My = Math.Abs(d) < 0.0005 ? 0 : Math.Max(-0.5, Math.Min(0.5, d));
            else if (k == "line") o.Line = (v == "1" || v.ToLowerInvariant() == "on");
            else if (k == "lw" && double.TryParse(v, NumberStyles.Float, IC, out d)) o.Lw = Math.Max(0.5, Math.Min(12, d));
            else if (k == "lc") { string c = v.TrimStart('#').ToUpperInvariant(); int dummy; if (c.Length == 6 && int.TryParse(c, NumberStyles.HexNumber, IC, out dummy)) o.Lc = c; }
            else if (k == "pts") {
                foreach (var p in v.Split('/')) {
                    string t = p.Trim(); if (t.Length < 4) continue;
                    double sign = t[0] == '-' ? -1 : 1; if (t[0] == '+' || t[0] == '-') t = t.Substring(1);
                    double whole = 0; if (t.Length > 0 && t[0] == 'w') { whole = 1; t = t.Substring(1); }
                    var xy = t.Split(','); double x, y, reach = 0;
                    if (xy.Length >= 2 && double.TryParse(xy[0], NumberStyles.Float, IC, out x) && double.TryParse(xy[1], NumberStyles.Float, IC, out y)) {
                        if (xy.Length >= 3) { double.TryParse(xy[2], NumberStyles.Float, IC, out reach); reach = Math.Max(0, Math.Min(1, reach)); }
                        o.Pts.Add(new double[] { Math.Max(0, Math.Min(1, x)), Math.Max(0, Math.Min(1, y)), sign, whole, reach });
                    }
                }
            }
        }
        return o;
    }
    public override string ToString() {
        var s = string.Format(IC, "fill={0};tol={1:0.###};soft={2:0.##};clean={3:0.##};crop={4}", Fill, Tol, Soft, Clean, Crop ? 1 : 0);
        if (CTol >= 0) s += string.Format(IC, ";ctol={0:0.###}", CTol);
        if (Line) s += string.Format(IC, ";line=1;lw={0:0.##};lc={1}", Lw, Lc);
        if (Rot != 0) s += string.Format(IC, ";rot={0:0.##}", Rot);
        if (Center) s += ";center=1";
        if (Mask) s += ";mask=1";
        if (Shp.Count > 0) {
            var a = new List<string>();
            foreach (var op in Shp) {
                if (op.Kind == 'c') {
                    a.Add(string.Format(IC, "c{0}{1}{2:0.###},{3:0.###}", op.Restore ? "+" : "-", op.Whole ? "w" : "", op.Pts[0][0], op.Pts[0][1]) + (op.Reach > 0 && !op.Whole ? string.Format(IC, ",{0:0.###}", op.Reach) : ""));
                    continue;
                }
                var q = new List<string>();
                foreach (var pt in op.Pts) q.Add(string.Format(IC, "{0:0.####},{1:0.####}", pt[0], pt[1]));
                a.Add(op.Kind + string.Join(" ", q.ToArray()));
            }
            s += ";shp=" + string.Join("/", a.ToArray());
        }
        if (Mx != 0) s += string.Format(IC, ";mx={0:0.###}", Mx);
        if (My != 0) s += string.Format(IC, ";my={0:0.###}", My);
        if (Pts.Count > 0) {
            var a = new List<string>();
            foreach (var p in Pts) a.Add(string.Format(IC, "{0}{1}{2:0.###},{3:0.###}", p[2] < 0 ? "-" : "+", p[3] > 0 ? "w" : "", p[0], p[1]) + (p.Length > 4 && p[4] > 0 ? string.Format(IC, ",{0:0.###}", p[4]) : ""));
            s += ";pts=" + string.Join("/", a.ToArray());
        }
        return s;
    }
}

public static class LogoBackground {
    // --- pixels in and out ----------------------------------------------------------
    static int[] Load(string path, out int w, out int h) {
        byte[] bytes = File.ReadAllBytes(path);                 // never locks the file
        using (var ms = new MemoryStream(bytes))
        using (var img = Image.FromStream(ms))
        using (var bmp = new Bitmap(img.Width, img.Height, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(bmp)) { g.Clear(Color.Transparent); g.DrawImage(img, 0, 0, img.Width, img.Height); }
            w = bmp.Width; h = bmp.Height;
            var px = new int[w * h];
            var bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try { for (int y = 0; y < h; y++) Marshal.Copy(IntPtr.Add(bd.Scan0, y * bd.Stride), px, y * w, w); }
            finally { bmp.UnlockBits(bd); }
            return px;
        }
    }
    static byte[] SavePng(int[] px, int w, int h) {
        using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            var bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            try { for (int y = 0; y < h; y++) Marshal.Copy(px, y * w, IntPtr.Add(bd.Scan0, y * bd.Stride), w); }
            finally { bmp.UnlockBits(bd); }
            using (var ms = new MemoryStream()) { bmp.Save(ms, ImageFormat.Png); return ms.ToArray(); }
        }
    }
    static int A(int c) { return (c >> 24) & 255; }
    static int R(int c) { return (c >> 16) & 255; }
    static int G(int c) { return (c >> 8) & 255; }
    static int B(int c) { return c & 255; }
    // 0 = same colour, 1 = black against white
    static double Dist(int c, int r, int g, int b) {
        double dr = R(c) - r, dg = G(c) - g, db = B(c) - b;
        return Math.Sqrt(dr * dr + dg * dg + db * db) / 441.673;
    }

    // --- the background colour: the most common colour around the edge -----------------
    // Returns how many edge pixels are within tol of it (0-1), or -1 when the edge is already see-through.
    static double BorderColour(int[] px, int w, int h, double tol, out int br, out int bg, out int bb) {
        var count = new Dictionary<int, int>();
        var edge = new List<int>();
        int clear = 0;
        for (int x = 0; x < w; x++) { edge.Add(px[x]); edge.Add(px[(h - 1) * w + x]); }
        for (int y = 1; y < h - 1; y++) { edge.Add(px[y * w]); edge.Add(px[y * w + w - 1]); }
        foreach (int c in edge) {
            if (A(c) < 128) { clear++; continue; }
            int key = ((R(c) >> 4) << 8) | ((G(c) >> 4) << 4) | (B(c) >> 4);
            int n; count.TryGetValue(key, out n); count[key] = n + 1;
        }
        br = bg = bb = 0;
        if (clear * 2 > edge.Count || count.Count == 0) return -1;
        int best = 0, bestN = -1;
        foreach (var kv in count) if (kv.Value > bestN) { best = kv.Key; bestN = kv.Value; }
        long sr = 0, sg = 0, sb = 0; int m = 0;
        foreach (int c in edge) {
            if (A(c) < 128) continue;
            int key = ((R(c) >> 4) << 8) | ((G(c) >> 4) << 4) | (B(c) >> 4);
            if (key == best) { sr += R(c); sg += G(c); sb += B(c); m++; }
        }
        br = (int)(sr / m); bg = (int)(sg / m); bb = (int)(sb / m);
        int near = 0, solid = 0;
        foreach (int c in edge) { if (A(c) < 128) continue; solid++; if (Dist(c, br, bg, bb) <= tol) near++; }
        return solid == 0 ? -1 : (double)near / solid;
    }

    // --- turning (2026-12-05) -----------------------------------------------------------
    // size of the turned picture and the turn itself (exact for quarter turns, so they stay sharp)
    static void RotSize(int w, int h, double deg, out int W, out int H, out double cs, out double sn) {
        double t = deg * Math.PI / 180; cs = Math.Cos(t); sn = Math.Sin(t);
        if (Math.Abs(deg % 90) < 0.001) { cs = Math.Round(cs); sn = Math.Round(sn); }
        W = Math.Max(1, (int)Math.Ceiling(Math.Abs(w * cs) + Math.Abs(h * sn) - 0.001));
        H = Math.Max(1, (int)Math.Ceiling(Math.Abs(w * sn) + Math.Abs(h * cs) - 0.001));
    }
    // turns the pixels; outside the old picture = fill (the background colour, or see-through)
    static int[] Rotate(int[] px, int w, int h, double deg, int fill, out int W, out int H) {
        double cs, sn; RotSize(w, h, deg, out W, out H, out cs, out sn);
        var o = new int[W * H];
        double cx0 = w / 2.0, cy0 = h / 2.0, cx1 = W / 2.0, cy1 = H / 2.0;
        double fa = A(fill) / 255.0;
        for (int Y = 0; Y < H; Y++) for (int X = 0; X < W; X++) {
            double dx = X + 0.5 - cx1, dy = Y + 0.5 - cy1;
            double sx = dx * cs + dy * sn + cx0 - 0.5, sy = -dx * sn + dy * cs + cy0 - 0.5;
            int x0 = (int)Math.Floor(sx), y0 = (int)Math.Floor(sy);
            double fx = sx - x0, fy = sy - y0;
            double sa = 0, sr = 0, sg = 0, sb = 0;
            for (int k = 0; k < 4; k++) {
                int xx = x0 + (k & 1), yy = y0 + (k >> 1);
                double wt = ((k & 1) == 1 ? fx : 1 - fx) * ((k >> 1) == 1 ? fy : 1 - fy);
                if (wt <= 0) continue;
                int c = (xx >= 0 && yy >= 0 && xx < w && yy < h) ? px[yy * w + xx] : fill;
                double a = (xx >= 0 && yy >= 0 && xx < w && yy < h) ? A(c) / 255.0 : fa;
                sa += wt * a; sr += wt * a * R(c); sg += wt * a * G(c); sb += wt * a * B(c);
            }
            if (sa <= 0.0001) { o[Y * W + X] = 0; continue; }
            int na = (int)Math.Round(sa * 255);
            int r = (int)Math.Round(sr / sa), g = (int)Math.Round(sg / sa), b = (int)Math.Round(sb / sa);
            o[Y * W + X] = (Math.Min(255, na) << 24) | (Math.Min(255, r) << 16) | (Math.Min(255, g) << 8) | Math.Min(255, b);
        }
        return o;
    }

    // How plain the background is (share of the edge in one colour), -1 = already see-through.
    // LogoBackground.ps1 only acts by itself above about 0.8.
    public static double Score(string path) {
        int w, h; var px = Load(path, out w, out h);
        int r, g, b;
        return BorderColour(px, w, h, 0.12, out r, out g, out b);
    }

    // flood from the seeds through pixels within hi of the colour, keeping the distance
    static void Flood(int[] px, int w, int h, List<int> seeds, int r, int g, int b, double hi, double[] d, bool[] hit) { Flood(px, w, h, seeds, r, g, b, hi, d, hit, -1, -1, 0); }
    // cx, cy, rad: when rad > 0 the area never spreads further than rad pixels from (cx, cy)
    static void Flood(int[] px, int w, int h, List<int> seeds, int r, int g, int b, double hi, double[] d, bool[] hit, int cx, int cy, double rad) {
        double r2 = rad * rad;
        var q = new Queue<int>();
        foreach (int s in seeds) {
            if (hit[s] || A(px[s]) == 0) { if (A(px[s]) == 0 && !hit[s]) { hit[s] = true; d[s] = 0; q.Enqueue(s); } continue; }
            double ds = Dist(px[s], r, g, b);
            if (ds <= hi) { hit[s] = true; d[s] = ds; q.Enqueue(s); }
        }
        while (q.Count > 0) {
            int i = q.Dequeue(); int x = i % w, y = i / w;
            for (int k = 0; k < 4; k++) {
                int nx = x + (k == 0 ? 1 : k == 1 ? -1 : 0), ny = y + (k == 2 ? 1 : k == 3 ? -1 : 0);
                if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
                int j = ny * w + nx; if (hit[j]) continue;
                if (rad > 0) { double ddx = nx - cx, ddy = ny - cy; if (ddx * ddx + ddy * ddy > r2) continue; }
                double dj = A(px[j]) == 0 ? 0 : Dist(px[j], r, g, b);
                if (dj > hi) continue;
                hit[j] = true; d[j] = dj; q.Enqueue(j);
            }
        }
    }

    // --- the whole job, into pixels. crop = the part of the original that is kept. ---------
    // padX, padY: how far the kept part of the original sits from the result's left / top edge
    static int[] Work(string src, string optsText, out int ow, out int oh, out Rectangle crop, out int padX, out int padY) {
        padX = 0; padY = 0; int pad = 0;
        var o = LogoBgOpts.Parse(optsText);
        int w, h; var px = Load(src, out w, out h);
        int w0 = w, h0 = h; double rcs = 1, rsn = 0;
        // (2026-12-06) the ready-made cut, as grey pixels the same size as the original
        int[] mpx = null;
        if (o.Mask) {
            string mf = Path.Combine(Path.GetDirectoryName(src), Path.GetFileNameWithoutExtension(src) + ".mask.png");
            if (File.Exists(mf)) { int mw, mh; var m = Load(mf, out mw, out mh); if (mw == w && mh == h) mpx = m; }
        }
        if (o.Rot != 0) {
            int fr, fg, fb; int fill = BorderColour(px, w, h, 0.12, out fr, out fg, out fb) >= 0 ? (255 << 24) | (fr << 16) | (fg << 8) | fb : 0;
            int W, H; RotSize(w, h, o.Rot, out W, out H, out rcs, out rsn);
            px = Rotate(px, w, h, o.Rot, fill, out W, out H);
            if (mpx != null) { int W2, H2; mpx = Rotate(mpx, w, h, o.Rot, unchecked((int)0xFF000000), out W2, out H2); }
            w = W; h = H;
        }
        // a click's x,y (0-1 on the original picture) -> the pixel on the turned one
        Func<double[], int> spot = p => {
            double dx = p[0] * w0 - w0 / 2.0, dy = p[1] * h0 - h0 / 2.0;
            int x = (int)Math.Floor(dx * rcs - dy * rsn + w / 2.0), y = (int)Math.Floor(dx * rsn + dy * rcs + h / 2.0);
            x = Math.Max(0, Math.Min(w - 1, x)); y = Math.Max(0, Math.Min(h - 1, y));
            return y * w + x;
        };
        int big = Math.Max(w0, h0);
        int n = w * h;
        double tol = o.Tol, hi = tol * (1 + o.Soft * 1.5) + 0.005;
        double ctol = o.CTol >= 0 ? o.CTol : o.Tol, chi = ctol * (1 + o.Soft * 1.5) + 0.005;   // for the clicks
        var alpha = new double[n];                 // 1 = keep, 0 = gone
        for (int i = 0; i < n; i++) alpha[i] = A(px[i]) / 255.0;
        int br, bgc, bb;
        double plain = BorderColour(px, w, h, tol, out br, out bgc, out bb);
        var mixR = new int[n]; var mixG = new int[n]; var mixB = new int[n];   // the colour each cut pixel is cut against
        var cut = new double[n]; for (int i = 0; i < n; i++) cut[i] = 1;     // 1 = untouched
        Func<List<int>, int, int, int, bool, double, double, double, bool[]> apply = (seeds, r, g, b, whole, rad, tl, th) => {
            var d = new double[n]; var hit = new bool[n];
            if (whole) {
                for (int i = 0; i < n; i++) { double di = A(px[i]) == 0 ? 0 : Dist(px[i], r, g, b); if (di <= th) { hit[i] = true; d[i] = di; } }
            } else if (rad > 0 && seeds != null && seeds.Count == 1) Flood(px, w, h, seeds, r, g, b, th, d, hit, seeds[0] % w, seeds[0] / w, rad);
            else Flood(px, w, h, seeds, r, g, b, th, d, hit);
            for (int i = 0; i < n; i++) {
                if (!hit[i]) continue;
                double a = d[i] <= tl ? 0 : (d[i] - tl) / (th - tl);
                if (a < cut[i]) { cut[i] = a; mixR[i] = r; mixG[i] = g; mixB[i] = b; }
            }
            return hit;
        };
        if (mpx != null) {
            for (int i = 0; i < n; i++) { double mv = R(mpx[i]) / 255.0; if (mv < cut[i]) { cut[i] = mv; mixR[i] = R(px[i]); mixG[i] = G(px[i]); mixB[i] = B(px[i]); } }
        }
        if (plain >= 0 && o.Fill != "none") {
            if (o.Fill == "all") apply(null, br, bgc, bb, true, 0, tol, hi);
            else {
                var seeds = new List<int>();
                for (int x = 0; x < w; x++) { seeds.Add(x); seeds.Add((h - 1) * w + x); }
                for (int y = 0; y < h; y++) { seeds.Add(y * w); seeds.Add(y * w + w - 1); }
                apply(seeds, br, bgc, bb, false, 0, tol, hi);
            }
        }
        // older clicks (pts): take away (-) first, then keep (+), exactly as before
        var keep = new bool[n];
        foreach (var p in o.Pts) {
            int s = spot(p);
            int c = px[s];
            if (p[2] < 0) apply(new List<int> { s }, R(c), G(c), B(c), p[3] > 0, (p.Length > 4 ? p[4] : 0) * big, ctol, chi);
        }
        foreach (var p in o.Pts) {
            if (p[2] > 0) {
                int s = spot(p), x = s % w, y = s / w;
                int c = px[s]; var d = new double[n]; var hit = new bool[n];
                if (p[3] > 0) { for (int i = 0; i < n; i++) if (Dist(px[i], R(c), G(c), B(c)) <= chi) hit[i] = true; }
                else Flood(px, w, h, new List<int> { s }, R(c), G(c), B(c), chi, d, hit, x, y, (p.Length > 4 ? p[4] : 0) * big);
                for (int i = 0; i < n; i++) if (hit[i]) keep[i] = true;
            }
        }
        // (2026-12-06) shapes and newer clicks, in the order they were made, so the last one wins:
        //   i / o = take away inside / outside, r = bring back inside, c- = take away, c+ = bring back
        foreach (var op in o.Shp) {
            if (op.Kind == 'c') {
                int s = spot(new double[] { op.Pts[0][0], op.Pts[0][1] }), x = s % w, y = s / w;
                int c = px[s];
                if (!op.Restore) {
                    var hit = apply(new List<int> { s }, R(c), G(c), B(c), op.Whole, op.Whole ? 0 : op.Reach * big, ctol, chi);
                    for (int i = 0; i < n; i++) if (hit[i]) keep[i] = false;
                } else {
                    var d = new double[n]; var hit = new bool[n];
                    if (op.Whole) { for (int i = 0; i < n; i++) if (Dist(px[i], R(c), G(c), B(c)) <= chi) hit[i] = true; }
                    else Flood(px, w, h, new List<int> { s }, R(c), G(c), B(c), chi, d, hit, x, y, op.Reach * big);
                    for (int i = 0; i < n; i++) if (hit[i]) keep[i] = true;
                }
                continue;
            }
            int m = op.Pts.Count; var vx = new double[m]; var vy = new double[m];
            double bx0 = double.MaxValue, by0 = double.MaxValue, bx1 = double.MinValue, by1 = double.MinValue;
            for (int k = 0; k < m; k++) {
                double dx = op.Pts[k][0] * w0 - w0 / 2.0, dy = op.Pts[k][1] * h0 - h0 / 2.0;
                vx[k] = dx * rcs - dy * rsn + w / 2.0; vy[k] = dx * rsn + dy * rcs + h / 2.0;
                bx0 = Math.Min(bx0, vx[k]); by0 = Math.Min(by0, vy[k]); bx1 = Math.Max(bx1, vx[k]); by1 = Math.Max(by1, vy[k]);
            }
            for (int y = 0; y < h; y++) {
                double py = y + 0.5;
                bool rowIn = py >= by0 && py <= by1;
                for (int x = 0; x < w; x++) {
                    bool inside = false;
                    if (rowIn) {
                        double pxx = x + 0.5;
                        if (pxx >= bx0 && pxx <= bx1) {
                            for (int a = 0, b = m - 1; a < m; b = a++) {
                                if (((vy[a] > py) != (vy[b] > py)) && (pxx < (vx[b] - vx[a]) * (py - vy[a]) / (vy[b] - vy[a]) + vx[a])) inside = !inside;
                            }
                        }
                    }
                    int i = y * w + x;
                    if (op.Kind == 'r') { if (inside) keep[i] = true; }
                    else if (inside != (op.Kind == 'o')) { cut[i] = 0; mixR[i] = R(px[i]); mixG[i] = G(px[i]); mixB[i] = B(px[i]); keep[i] = false; }
                }
            }
        }
        // the new picture: cut pixels lose their background tint
        var outp = new int[n];
        double cl = o.Clean * 0.6;
        for (int i = 0; i < n; i++) {
            double a = keep[i] ? 1 : cut[i];
            int c = px[i];
            int r = R(c), g = G(c), b = B(c);
            if (a < 1) {
                if (cl > 0) a = a <= cl ? 0 : (a - cl) / (1 - cl);
                if (a > 0.01) {      // un-mix: take the background colour back out of the edge pixel
                    r = (int)Math.Round((r - mixR[i] * (1 - a)) / a); g = (int)Math.Round((g - mixG[i] * (1 - a)) / a); b = (int)Math.Round((b - mixB[i] * (1 - a)) / a);
                    r = Math.Max(0, Math.Min(255, r)); g = Math.Max(0, Math.Min(255, g)); b = Math.Max(0, Math.Min(255, b));
                }
            }
            int na = (int)Math.Round(alpha[i] * a * 255);
            outp[i] = (Math.Max(0, Math.Min(255, na)) << 24) | (r << 16) | (g << 8) | b;
        }
        // specks: tiny islands left out in the open are JPEG noise
        int speck = Math.Max(6, n / 1000);   // (2026-12-05: was n/4000; the edge line made leftover bits stand out)
        var seen = new bool[n]; var q = new Queue<int>(); var isl = new List<int>();
        for (int i = 0; i < n; i++) {
            if (seen[i] || A(outp[i]) < 24) continue;
            isl.Clear(); q.Enqueue(i); seen[i] = true;
            while (q.Count > 0) {
                int k = q.Dequeue(); isl.Add(k); int x = k % w, y = k / w;
                for (int t = 0; t < 4; t++) {
                    int nx = x + (t == 0 ? 1 : t == 1 ? -1 : 0), ny = y + (t == 2 ? 1 : t == 3 ? -1 : 0);
                    if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
                    int j = ny * w + nx; if (seen[j] || A(outp[j]) < 24) continue;
                    seen[j] = true; q.Enqueue(j);
                }
            }
            if (isl.Count < speck) { bool kept = false; foreach (int k in isl) if (keep[k]) { kept = true; break; } if (!kept) foreach (int k in isl) outp[k] = outp[k] & 0x00FFFFFF; }
        }
        // trim the empty space
        crop = new Rectangle(0, 0, w, h);
        if (o.Crop) {
            int x0 = w, y0 = h, x1 = -1, y1 = -1;
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (A(outp[y * w + x]) >= 8) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
            if (x1 >= x0 && y1 >= y0) {
                int margin = Math.Max(2, Math.Min(w, h) / 100);
                x0 = Math.Max(0, x0 - margin); y0 = Math.Max(0, y0 - margin); x1 = Math.Min(w - 1, x1 + margin); y1 = Math.Min(h - 1, y1 + margin);
                crop = new Rectangle(x0, y0, x1 - x0 + 1, y1 - y0 + 1);
            }
        }
        ow = crop.Width; oh = crop.Height;
        int[] res = outp;
        if (crop.Width != w || crop.Height != h) {
            res = new int[ow * oh];
            for (int y = 0; y < oh; y++) Array.Copy(outp, (y + crop.Y) * w + crop.X, res, y * ow, ow);
        }
        // (2026-12-05) centre and nudge: see-through space added on one side
        if (o.Center || o.Mx != 0 || o.My != 0) {
            int l = 0, r = 0, t = 0, b = 0;
            if (o.Center) {
                int x0 = ow, y0 = oh, x1 = -1, y1 = -1;
                for (int y = 0; y < oh; y++) for (int x = 0; x < ow; x++) if (A(res[y * ow + x]) >= 128) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
                if (x1 >= x0) {
                    int gl = x0, gr = ow - 1 - x1, gt = y0, gb = oh - 1 - y1;
                    if (gl < gr) l = gr - gl; else r = gl - gr;
                    if (gt < gb) t = gb - gt; else b = gt - gb;
                }
            }
            int sx = (int)Math.Round(o.Mx * ow * 2), sy = (int)Math.Round(o.My * oh * 2);   // the picture is shown centred, so twice the space moves it once
            if (sx > 0) l += sx; else r -= sx;
            if (sy > 0) t += sy; else b -= sy;
            int m = Math.Min(l, r); l -= m; r -= m; m = Math.Min(t, b); t -= m; b -= m;
            if (l + r + t + b > 0) {
                int nw = ow + l + r, nh = oh + t + b;
                var moved = new int[nw * nh];
                for (int y = 0; y < oh; y++) Array.Copy(res, y * ow, moved, (y + t) * nw + l, ow);
                res = moved; ow = nw; oh = nh; padX = l; padY = t;
            }
        }
        if (o.Line) { res = AddLine(res, ref ow, ref oh, o, out pad); padX += pad; padY += pad; }
        return res;
    }

    // (2026-12-05) a solid line around everything that is left, drawn behind the logo and over
    // its soft edge pixels, so a rough cut reads as a clean border. Anti-aliased by distance.
    static int[] AddLine(int[] px, ref int w, ref int h, LogoBgOpts o, out int pad) {
        double t = o.Lw * Math.Max(1.0, Math.Max(w, h) / 400.0);
        pad = (int)Math.Ceiling(t) + 2;
        int W = w + 2 * pad, H = h + 2 * pad, n = W * H;
        var big = new int[n];
        for (int y = 0; y < h; y++) Array.Copy(px, y * w, big, (y + pad) * W + pad, w);
        // distance to the nearest solid pixel (two-pass chamfer, 1 and 1.414)
        const double INF = 1e9;
        var d = new double[n];
        for (int i = 0; i < n; i++) d[i] = A(big[i]) >= 128 ? 0 : INF;
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            int i = y * W + x; double v = d[i];
            if (x > 0) v = Math.Min(v, d[i - 1] + 1);
            if (y > 0) { v = Math.Min(v, d[i - W] + 1); if (x > 0) v = Math.Min(v, d[i - W - 1] + 1.4142); if (x < W - 1) v = Math.Min(v, d[i - W + 1] + 1.4142); }
            d[i] = v;
        }
        for (int y = H - 1; y >= 0; y--) for (int x = W - 1; x >= 0; x--) {
            int i = y * W + x; double v = d[i];
            if (x < W - 1) v = Math.Min(v, d[i + 1] + 1);
            if (y < H - 1) { v = Math.Min(v, d[i + W] + 1); if (x < W - 1) v = Math.Min(v, d[i + W + 1] + 1.4142); if (x > 0) v = Math.Min(v, d[i + W - 1] + 1.4142); }
            d[i] = v;
        }
        int lr = int.Parse(o.Lc.Substring(0, 2), NumberStyles.HexNumber), lg = int.Parse(o.Lc.Substring(2, 2), NumberStyles.HexNumber), lb = int.Parse(o.Lc.Substring(4, 2), NumberStyles.HexNumber);
        var outp = new int[n];
        for (int i = 0; i < n; i++) {
            double la = Math.Max(0, Math.Min(1, t + 0.5 - d[i]));      // the line under this pixel
            int c = big[i]; double fa = A(c) / 255.0;
            if (fa < 1 && d[i] == 0) la = 1;                            // a soft edge pixel: the line fills behind it
            double oa = fa + la * (1 - fa);
            if (oa <= 0) { outp[i] = 0; continue; }
            int r = (int)Math.Round((R(c) * fa + lr * la * (1 - fa)) / oa);
            int g = (int)Math.Round((G(c) * fa + lg * la * (1 - fa)) / oa);
            int b = (int)Math.Round((B(c) * fa + lb * la * (1 - fa)) / oa);
            outp[i] = ((int)Math.Round(oa * 255) << 24) | (r << 16) | (g << 8) | b;
        }
        w = W; h = H;
        return outp;
    }

    public static byte[] RenderPng(string src, string opts) {
        int w, h, padX, padY; Rectangle cr; var px = Work(src, opts, out w, out h, out cr, out padX, out padY);
        return SavePng(px, w, h);
    }
    public static void Render(string src, string dst, string opts) {
        var bytes = RenderPng(src, opts);
        string tmp = dst + ".bgpart";
        File.WriteAllBytes(tmp, bytes);
        if (File.Exists(dst)) File.Delete(dst);
        File.Move(tmp, dst);
    }
    // a click on the (trimmed) preview -> x,y on the original picture
    public static double[] ToOriginal(string src, string opts, double nx, double ny) {
        int w, h, padX, padY; Rectangle cr; Work(src, opts, out w, out h, out cr, out padX, out padY);
        int ow, oh; Load(src, out ow, out oh);
        double px = nx * w - padX, py = ny * h - padY;             // w, h include the line's margin and any centring space
        double rx = cr.X + px, ry = cr.Y + py;                     // on the (turned) full picture
        var o = LogoBgOpts.Parse(opts);
        if (o.Rot != 0) {                                          // turn back onto the original
            int W, H; double cs, sn; RotSize(ow, oh, o.Rot, out W, out H, out cs, out sn);
            double dx = rx - W / 2.0, dy = ry - H / 2.0;
            rx = dx * cs + dy * sn + ow / 2.0; ry = -dx * sn + dy * cs + oh / 2.0;
        }
        return new double[] { Math.Max(0, Math.Min(1, rx / ow)), Math.Max(0, Math.Min(1, ry / oh)) };
    }
    // (2026-12-06) many preview points -> original x,y in one go (a drawn shape), pairs x0,y0,x1,y1...
    public static double[] ToOriginalMany(string src, string opts, double[] nxy) {
        int w, h, padX, padY; Rectangle cr; Work(src, opts, out w, out h, out cr, out padX, out padY);
        int ow, oh; Load(src, out ow, out oh);
        var o = LogoBgOpts.Parse(opts);
        int W = ow, H = oh; double cs = 1, sn = 0;
        if (o.Rot != 0) RotSize(ow, oh, o.Rot, out W, out H, out cs, out sn);
        var res = new double[nxy.Length];
        for (int k = 0; k + 1 < nxy.Length; k += 2) {
            double rx = cr.X + nxy[k] * w - padX, ry = cr.Y + nxy[k + 1] * h - padY;
            if (o.Rot != 0) { double dx = rx - W / 2.0, dy = ry - H / 2.0; rx = dx * cs + dy * sn + ow / 2.0; ry = -dx * sn + dy * cs + oh / 2.0; }
            res[k] = rx / ow; res[k + 1] = ry / oh;      // not clamped: a shape may reach past the edge
        }
        return res;
    }
    // adds a drawn shape (x,y pairs on the original, 0-1). kind: i = take away inside, o = outside, r = bring back inside
    public static string AddShape(string opts, double[] xy, string kind) {
        var o = LogoBgOpts.Parse(opts);
        var op = new LogoOp(); op.Kind = string.IsNullOrEmpty(kind) ? 'i' : kind[0];
        if (op.Kind != 'o' && op.Kind != 'r') op.Kind = 'i';
        for (int k = 0; k + 1 < xy.Length; k += 2) op.Pts.Add(new double[] { xy[k], xy[k + 1] });
        if (op.Pts.Count >= 3) o.Shp.Add(op);
        return o.ToString();
    }
    // adds a click (in order with the shapes): restore = bring back, else take away
    public static string AddClick(string opts, double x, double y, bool restore, bool whole, double reach) {
        var o = LogoBgOpts.Parse(opts);
        var op = new LogoOp(); op.Kind = 'c'; op.Restore = restore; op.Whole = whole; op.Reach = whole ? 0 : Math.Max(0, Math.Min(1, reach));
        op.Pts.Add(new double[] { Math.Max(0, Math.Min(1, x)), Math.Max(0, Math.Min(1, y)) });
        o.Shp.Add(op);
        return o.ToString();
    }
    public static string AddPoint(string opts, double x, double y, bool keep, bool whole) { return AddPoint(opts, x, y, keep, whole, 0); }
    // reach: how far the area may spread from the click, share of the logo's longer side (0 = no limit)
    public static string AddPoint(string opts, double x, double y, bool keep, bool whole, double reach) {
        var o = LogoBgOpts.Parse(opts);
        o.Pts.Add(new double[] { x, y, keep ? 1 : -1, whole ? 1 : 0, whole ? 0 : Math.Max(0, Math.Min(1, reach)) });
        return o.ToString();
    }
    // the settings without the clicks, for comparing with the default
    public static string Clean(string opts) { var o = LogoBgOpts.Parse(opts); o.Pts.Clear(); o.Shp.Clear(); return o.ToString(); }
    // the colour at x,y (0-1) of a picture, RRGGBB, for the colour dropper
    public static string ColourAt(byte[] png, double nx, double ny) {
        using (var ms = new MemoryStream(png)) using (var img = new Bitmap(ms)) {
            int x = Math.Max(0, Math.Min(img.Width - 1, (int)(nx * img.Width))), y = Math.Max(0, Math.Min(img.Height - 1, (int)(ny * img.Height)));
            var c = img.GetPixel(x, y);
            return string.Format("{0:X2}{1:X2}{2:X2}", c.R, c.G, c.B);
        }
    }
}
