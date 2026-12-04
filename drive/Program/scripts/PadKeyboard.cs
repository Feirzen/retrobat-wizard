// ===========================================================================
//  PadKeyboard - an on-screen keyboard you drive with a controller.
//  Written 2026-11-22 for Steven's couch mouse (RetroBat) and meant to be the
//  same keyboard in Ruby's Doghouse, so both feel identical.
//
//  Works like the Xbox keyboard: the D-pad (or a flick of the left stick)
//  moves a highlight over the keys, A types the key, X deletes, Y is space,
//  LB / RB move the text cursor, clicking the left stick is caps, LT is &123,
//  Menu (Start) is Enter, B closes it. (2026-11-30: matched to the Xbox one,
//  smaller, calmer button colours.)
//  A mouse can click the keys too.
//
//  It NEVER takes the focus away from the game or page underneath: the
//  window cannot be activated, and every key is sent to whatever window is
//  in front, through Windows' own SendInput (as Unicode, so any character
//  works in any keyboard layout).
//
//  THE HOST drives it. This class knows nothing about controllers, so the
//  same file works under PowerShell (SDL pads) and in the Doghouse (XInput):
//      kb.Open()  kb.Dismiss()  kb.IsOpen
//      kb.Nav(dx, dy)   kb.Press()   kb.Backspace()  kb.Space()
//      kb.TypeEnter()  kb.CursorLeft()  kb.CursorRight()  kb.ToggleShift()
//      kb.ToggleCaps()  kb.TogglePage()
//      kb.Tick()   call about every 16 ms while open (animation, fading)
//
//  C# 5 only (Windows PowerShell 5.1's Add-Type compiles C# 5), ASCII only.
// ===========================================================================
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class PadKeyboard : Form
{
    // ------------------------------------------------------------ the keys
    class Key
    {
        public string Label;   // what is drawn
        public string Text;    // what is typed (letters/symbols); null for actions
        public string Act;     // shift, page, space, back, enter, com
        public float X, W;     // in key units, 10 units per row
        public int Row;
        public RectangleF R;   // on screen, worked out in Layout()
    }

    static readonly string[][] Letters = {
        new[] { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" },
        new[] { "q", "w", "e", "r", "t", "y", "u", "i", "o", "p" },
        new[] { "a", "s", "d", "f", "g", "h", "j", "k", "l", "@" },
        new[] { "z", "x", "c", "v", "b", "n", "m", ",", ".", "-" } };
    static readonly string[][] Symbols = {
        new[] { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" },
        new[] { "!", "@", "#", "$", "%", "&", "*", "(", ")", "?" },
        new[] { "-", "_", "=", "+", "/", "\\", ":", ";", "'", "\"" },
        new[] { "<", ">", "[", "]", "{", "}", "~", "`", ",", "." } };

    List<Key> keys = new List<Key>();
    int page = 0;          // 0 letters, 1 symbols
    int shift = 0;         // 0 off, 1 next letter, 2 caps lock
    int sel = 11;          // highlighted key (starts on "q")
    float memX = -1;       // the column you were in, so up/down through Space comes back
    string typed = "";     // what was typed since it opened, shown in the pill

    // ------------------------------------------------------------ the look
    // Dark glass with a warm gold highlight, the same gold as the couch-mouse
    // pop-up. Xbox colours on the button hints.
    static readonly Color Gold = Color.FromArgb(229, 184, 59);
    const int Pad = 18, Gap = 7, HintH = 30, PillH = 36, Radius = 22;
    float unit, keyH;
    RectangleF hl, hlTarget;       // the highlight, animated toward the target
    int flashKey = -1; DateTime flashAt = DateTime.MinValue;
    bool closing = false; double slide = 1.0; int baseTop;
    Font fKey, fSmall, fPill, fHint;

    public bool IsOpen { get { return Visible && !closing; } }

    public PadKeyboard()
    {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; TopMost = true;
        StartPosition = FormStartPosition.Manual; DoubleBuffered = true;
        BackColor = Color.FromArgb(16, 18, 26); Opacity = 0;
        fKey = new Font("Segoe UI Semibold", 16f, FontStyle.Regular, GraphicsUnit.Pixel);
        fSmall = new Font("Segoe UI Semibold", 12f, FontStyle.Regular, GraphicsUnit.Pixel);
        fPill = new Font("Segoe UI", 15f, FontStyle.Regular, GraphicsUnit.Pixel);
        fHint = new Font("Segoe UI", 12f, FontStyle.Regular, GraphicsUnit.Pixel);
        Build();
    }

    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x08000000 | 0x00000080 | 0x00000008;   // no activate, tool window, topmost
            return cp;
        }
    }

    void Build()
    {
        keys.Clear();
        string[][] rows = page == 0 ? Letters : Symbols;
        for (int r = 0; r < 4; r++)
            for (int c = 0; c < 10; c++)
                keys.Add(new Key { Label = rows[r][c], Text = rows[r][c], X = c, W = 1, Row = r });
        if (page == 0) keys.Add(new Key { Label = "Shift", Act = "shift", X = 0, W = 1.5f, Row = 4 });
        else keys.Add(new Key { Label = ".com", Act = "com", X = 0, W = 1.5f, Row = 4 });
        keys.Add(new Key { Label = page == 0 ? "&123" : "ABC", Act = "page", X = 1.5f, W = 1.5f, Row = 4 });
        keys.Add(new Key { Label = "space", Act = "space", X = 3, W = 4, Row = 4 });
        keys.Add(new Key { Label = "Delete", Act = "back", X = 7, W = 1.5f, Row = 4 });
        keys.Add(new Key { Label = "Enter", Act = "enter", X = 8.5f, W = 1.5f, Row = 4 });
        if (Width > 0) Layout2();
    }

    // Size and place it: bottom middle of the screen the game is on.
    void Place()
    {
        Screen s = Screen.FromHandle(GetForegroundWindow());
        Rectangle b = s.Bounds;
        int w = Math.Min(900, Math.Max(620, (int)(b.Width * 0.46)));
        unit = (w - 2 * Pad - 9 * Gap) / 10f;
        keyH = unit * 0.7f;
        int h = (int)(Pad * 2 + PillH + Gap + 5 * keyH + 4 * Gap + HintH);
        Width = w; Height = h;
        Left = b.Left + (b.Width - w) / 2;
        baseTop = b.Bottom - h - Math.Max(24, b.Height / 22);
        Top = baseTop + 24;
        using (GraphicsPath p = Rounded(new RectangleF(0, 0, w, h), Radius)) Region = new Region(p);
        Layout2();
    }

    void Layout2()
    {
        float top = Pad + PillH + Gap;
        foreach (Key k in keys)
        {
            float x = Pad + k.X * (unit + Gap);
            float wpx = k.W * unit + (k.W - 1) * Gap;
            k.R = new RectangleF(x, top + k.Row * (keyH + Gap), wpx, keyH);
        }
        if (sel >= keys.Count) sel = keys.Count - 1;
        hlTarget = keys[sel].R;
    }

    // ------------------------------------------------------------ the API
    public void Open()
    {
        typed = ""; shift = 0; closing = false;
        if (page != 0) { page = 0; Build(); }
        Place();
        hl = hlTarget;
        slide = 1.0; Opacity = 0;
        if (!Visible) Show();
        Invalidate();
    }

    public void Dismiss() { if (Visible) closing = true; }

    public void Nav(int dx, int dy)
    {
        if (!IsOpen) return;
        Key cur = keys[sel];
        if (dx != 0)
        {
            List<int> row = RowOf(cur.Row);
            int i = row.IndexOf(sel);
            i = (i + dx + row.Count) % row.Count;
            sel = row[i];
            memX = keys[sel].X + keys[sel].W / 2f;
        }
        if (dy != 0)
        {
            int r = Math.Max(0, Math.Min(4, cur.Row + dy));
            if (r == cur.Row) { Bump(); return; }
            if (memX < 0) memX = cur.X + cur.W / 2f;
            float best = float.MaxValue; int pick = sel;
            foreach (int i in RowOf(r))
            {
                Key k = keys[i];
                float d = (memX >= k.X && memX <= k.X + k.W) ? 0 : Math.Abs(k.X + k.W / 2f - memX);
                if (d < best) { best = d; pick = i; }
            }
            sel = pick;
        }
        hlTarget = keys[sel].R;
        Invalidate();
    }

    public void Press()
    {
        if (!IsOpen) return;
        Flash(sel);
        Key k = keys[sel];
        if (k.Text != null)
        {
            string t = k.Text;
            if (page == 0 && shift > 0) t = t.ToUpperInvariant();
            TypeText(t);
            if (shift == 1) shift = 0;
        }
        else switch (k.Act)
        {
            case "shift": ToggleShift(); return;
            case "page": page = 1 - page; Build(); hlTarget = keys[sel].R; break;
            case "space": TypeText(" "); break;
            case "back": DoBackspace(); break;
            case "enter": DoEnter(); break;
            case "com": TypeText(".com"); break;
        }
        Invalidate();
    }

    public void Backspace() { if (!IsOpen) return; Flash(Find("back")); DoBackspace(); Invalidate(); }
    public void Space()     { if (!IsOpen) return; Flash(Find("space")); TypeText(" "); Invalidate(); }
    public void TypeEnter() { if (!IsOpen) return; Flash(Find("enter")); DoEnter(); Invalidate(); }
    public void CursorLeft()  { if (IsOpen) SendVk(0x25, true); }
    public void CursorRight() { if (IsOpen) SendVk(0x27, true); }
    // Xbox: clicking the left stick is caps lock, on and off
    public void ToggleCaps()
    {
        if (!IsOpen) return;
        if (page != 0) { page = 0; Build(); }
        shift = shift == 2 ? 0 : 2;
        Flash(Find("shift"));
        Invalidate();
    }
    // Xbox: LT swaps letters and &123
    public void TogglePage()
    {
        if (!IsOpen) return;
        page = 1 - page; Build(); hlTarget = keys[sel].R;
        Flash(Find("page"));
        Invalidate();
    }
    public void ToggleShift()
    {
        if (!IsOpen) return;
        if (page != 0) { page = 0; Build(); }
        shift = (shift + 1) % 3;
        Flash(Find("shift"));
        Invalidate();
    }

    // Animation: the highlight glides, the window fades and slides in/out.
    public void Tick()
    {
        if (!Visible) return;
        bool moved = false;
        float a = 0.34f;
        RectangleF n = new RectangleF(hl.X + (hlTarget.X - hl.X) * a, hl.Y + (hlTarget.Y - hl.Y) * a,
                                      hl.Width + (hlTarget.Width - hl.Width) * a, hl.Height + (hlTarget.Height - hl.Height) * a);
        if (Math.Abs(n.X - hl.X) > 0.2f || Math.Abs(n.Y - hl.Y) > 0.2f || Math.Abs(n.Width - hl.Width) > 0.2f) { hl = n; moved = true; }
        else if (hl != hlTarget) { hl = hlTarget; moved = true; }
        if (flashKey >= 0 && (DateTime.UtcNow - flashAt).TotalMilliseconds > 160) { flashKey = -1; moved = true; }

        if (closing)
        {
            slide = Math.Min(1.0, slide + 0.16);
            Opacity = Math.Max(0, 0.97 * (1 - slide));
            if (slide >= 1.0) { closing = false; Hide(); return; }
        }
        else if (slide > 0)
        {
            slide = Math.Max(0, slide - 0.12);
            Opacity = 0.97 * (1 - slide);
        }
        int want = baseTop + (int)Math.Round(24 * Ease(slide));
        if (Top != want) Top = want;
        if (moved) Invalidate();
    }

    // ------------------------------------------------------------ helpers
    List<int> RowOf(int r)
    {
        List<int> l = new List<int>();
        for (int i = 0; i < keys.Count; i++) if (keys[i].Row == r) l.Add(i);
        return l;
    }
    int Find(string act) { for (int i = 0; i < keys.Count; i++) if (keys[i].Act == act) return i; return -1; }
    void Flash(int i) { flashKey = i; flashAt = DateTime.UtcNow; }
    void Bump() { Flash(sel); Invalidate(); }
    static double Ease(double t) { return t * t * (3 - 2 * t); }

    void DoBackspace() { SendVk(0x08, false); if (typed.Length > 0) typed = typed.Substring(0, typed.Length - 1); }
    void DoEnter() { SendVk(0x0D, false); typed = ""; }
    void TypeText(string t)
    {
        foreach (char c in t) SendChar(c);
        typed += t;
        if (typed.Length > 60) typed = typed.Substring(typed.Length - 60);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        for (int i = 0; i < keys.Count; i++)
            if (keys[i].R.Contains(e.Location)) { sel = i; hlTarget = keys[i].R; memX = keys[i].X + keys[i].W / 2f; Press(); return; }
    }

    // ------------------------------------------------------------ drawing
    static GraphicsPath Rounded(RectangleF r, float rad)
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

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        Rectangle all = ClientRectangle;

        // glass: a soft top-to-bottom sheen and a thin bright rim
        using (LinearGradientBrush bg = new LinearGradientBrush(all, Color.FromArgb(34, 37, 50), Color.FromArgb(16, 18, 26), 90f))
            g.FillRectangle(bg, all);
        using (GraphicsPath rim = Rounded(new RectangleF(1, 1, Width - 3, Height - 3), Radius - 1))
        using (Pen p = new Pen(Color.FromArgb(46, 255, 255, 255), 1f)) g.DrawPath(p, rim);

        // the pill: what has been typed so far
        RectangleF pill = new RectangleF(Pad, Pad, Width - 2 * Pad, PillH);
        using (GraphicsPath pp = Rounded(pill, PillH / 2f))
        {
            using (SolidBrush b = new SolidBrush(Color.FromArgb(28, 31, 43))) g.FillPath(b, pp);
            using (Pen p = new Pen(Color.FromArgb(60, Gold), 1f)) g.DrawPath(p, pp);
        }
        StringFormat left = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.None, FormatFlags = StringFormatFlags.NoWrap };
        string show = typed.Length == 0 ? "Type with A. Your text goes into the game." : typed;
        using (SolidBrush tb = new SolidBrush(typed.Length == 0 ? Color.FromArgb(120, 124, 140) : Color.White))
        {
            SizeF sz = g.MeasureString(show, fPill);
            float room = pill.Width - 40;
            float tx = pill.X + 20 + Math.Min(0, room - sz.Width);   // keep the end in view
            Region old = g.Clip; g.SetClip(new RectangleF(pill.X + 16, pill.Y, pill.Width - 32, pill.Height));
            g.DrawString(show, fPill, tb, new RectangleF(tx, pill.Y, Math.Max(room, sz.Width) + 4, pill.Height), left);
            if (typed.Length > 0)
                using (Pen caret = new Pen(Gold, 2f)) g.DrawLine(caret, tx + sz.Width + 1, pill.Y + 10, tx + sz.Width + 1, pill.Bottom - 10);
            g.Clip = old;
        }

        // the keys
        StringFormat mid = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
        for (int i = 0; i < keys.Count; i++)
        {
            Key k = keys[i];
            RectangleF r = k.R;
            bool action = k.Text == null;
            bool lit = (k.Act == "shift" && shift > 0);
            if (i == flashKey) r.Inflate(-2.5f, -2.5f);
            Color fill = action ? Color.FromArgb(30, 33, 45) : Color.FromArgb(41, 45, 60);
            if (lit) fill = Color.FromArgb(shift == 2 ? 120 : 80, Gold);
            if (i == flashKey) fill = Color.FromArgb(96, 102, 130);
            using (GraphicsPath kp = Rounded(r, 9))
            {
                using (SolidBrush b = new SolidBrush(fill)) g.FillPath(b, kp);
                using (Pen p = new Pen(Color.FromArgb(28, 255, 255, 255), 1f)) g.DrawPath(p, kp);
            }
            string label = k.Label;
            if (k.Text != null && page == 0 && shift > 0) label = label.ToUpperInvariant();
            if (k.Act == "shift" && shift == 2) label = "CAPS";
            using (SolidBrush tb = new SolidBrush(action ? Color.FromArgb(200, 204, 218) : Color.White))
                g.DrawString(label, action ? fSmall : fKey, tb, r, mid);
        }

        // the highlight, gliding
        RectangleF h = hl; h.Inflate(2, 2);
        using (GraphicsPath hp = Rounded(h, 12))
        {
            using (SolidBrush glow = new SolidBrush(Color.FromArgb(38, Gold))) g.FillPath(glow, hp);
            using (Pen p = new Pen(Color.FromArgb(220, Gold), 2.5f)) g.DrawPath(p, hp);
        }

        // button hints, Xbox colours
        float hy = Height - Pad - HintH + 6;
        float x = Pad + 4;
        Color grey = Color.FromArgb(70, 74, 88);
        x = Hint(g, x, hy, "A", Color.FromArgb(74, 120, 66), "type");
        x = Hint(g, x, hy, "X", Color.FromArgb(58, 88, 140), "delete");
        x = Hint(g, x, hy, "Y", Color.FromArgb(142, 118, 52), "space");
        x = Hint(g, x, hy, "LB RB", grey, "move");
        x = Hint(g, x, hy, "L3", grey, "caps");
        x = Hint(g, x, hy, "LT", grey, "&123");
        x = Hint(g, x, hy, "Menu", grey, "enter");
        x = Hint(g, x, hy, "B", Color.FromArgb(138, 62, 58), "close");
    }

    float Hint(Graphics g, float x, float y, string btn, Color c, string what)
    {
        SizeF bs = g.MeasureString(btn, fHint);
        float bw = Math.Max(20, bs.Width + 8);
        RectangleF br = new RectangleF(x, y, bw, 20);
        using (GraphicsPath p = Rounded(br, 10)) using (SolidBrush b = new SolidBrush(c)) g.FillPath(b, p);
        StringFormat mid = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
        using (SolidBrush wb = new SolidBrush(Color.FromArgb(225, 255, 255, 255))) g.DrawString(btn, fHint, wb, br, mid);
        x += bw + 5;
        using (SolidBrush t = new SolidBrush(Color.FromArgb(170, 174, 190)))
        {
            SizeF ws = g.MeasureString(what, fHint);
            g.DrawString(what, fHint, t, new RectangleF(x, y, ws.Width + 4, 20), new StringFormat { LineAlignment = StringAlignment.Center });
            return x + ws.Width + 13;
        }
    }

    // ------------------------------------------------------------ typing
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)]
    struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public InputUnion U; }
    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();

    static INPUT KeyInput(ushort vk, ushort scan, uint flags)
    {
        INPUT i = new INPUT();
        i.type = 1;
        i.U.ki.wVk = vk; i.U.ki.wScan = scan; i.U.ki.dwFlags = flags;
        return i;
    }
    static void SendChar(char c)
    {
        INPUT[] a = { KeyInput(0, c, 0x0004), KeyInput(0, c, 0x0004 | 0x0002) };   // UNICODE, then KEYUP
        SendInput(2, a, Marshal.SizeOf(typeof(INPUT)));
    }
    static void SendVk(ushort vk, bool extended)
    {
        uint ext = extended ? 0x0001u : 0u;
        INPUT[] a = { KeyInput(vk, 0, ext), KeyInput(vk, 0, ext | 0x0002) };
        SendInput(2, a, Marshal.SizeOf(typeof(INPUT)));
    }
}
