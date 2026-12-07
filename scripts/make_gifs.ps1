# Renders the two short looped animations for the talk (GIF) and one still frame of each (PNG).
# Run from anywhere:  powershell -ExecutionPolicy Bypass -File scripts\make_gifs.ps1
# Output:
#   demo/drum-mode.gif          4 s loop: the slowest drum mode J0(2.405 r/R) of the cylinder cross-section (slide 8)
#   demo/sphere-collapse.gif    4.9 s loop: R = 5, 10, 20 um plotted against z, then against z/R (slide 7)
#   slides/figs/drum-still.png, slides/figs/sphere-still.png   static backups (backup slide B7)
# No Python needed: frames are drawn with System.Drawing and encoded by a small GIF89a writer below.
# Sphere curves use the same exact formula as scripts/make_data.ps1 (paper's Eqs. 5-6, source at 0.95 R).
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

$src = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;

public static class GifAnim
{
    // ------------------------------------------------------------------ colours: the slides' visual system (slides/main.tex)
    // one main colour, one accent, neutrals. The accent marks the absorbing wall (c = 0), as on slide 4.
    static readonly Color Ink = Color.FromArgb(28, 33, 39);        // ink    #1C2127: text, the membrane's radius
    static readonly Color Muted = Color.FromArgb(95, 104, 115);    // muted  #5F6873: axes, ticks, secondary text
    static readonly Color Hair = Color.FromArgb(191, 198, 206);    // hair   #BFC6CE: rest position, drum edge
    static readonly Color Main = Color.FromArgb(35, 70, 110);      // main   #23466E: concentration, displacement
    static readonly Color MainDark = Color.FromArgb(18, 35, 55);   // main!50!black: top of the heat map
    static readonly Color Accent = Color.FromArgb(200, 70, 43);    // accent #C8462B: absorbing wall, c = 0
    static readonly Color Tint1 = Color.FromArgb(156, 172, 190);   // main!45: R = 5 um  (slide 7, series1, solid)
    static readonly Color Tint2 = Color.FromArgb(97, 122, 151);    // main!72: R = 10 um (series2, dashed)
    static readonly Color Tint3 = Main;                            // main:    R = 20 um (series3, dotted)
    static readonly Color Env = Color.FromArgb(140, 148, 158);     // envelope +-J0, dashed
    static readonly Color Wall = Color.FromArgb(233, 236, 239);    // side wall of the drum, flat

    static Color Lerp(Color a, Color b, double t)
    {
        if (t < 0) t = 0;
        if (t > 1) t = 1;
        return Color.FromArgb((int)Math.Round(a.R + (b.R - a.R) * t), (int)Math.Round(a.G + (b.G - a.G) * t), (int)Math.Round(a.B + (b.B - a.B) * t));
    }
    static Color Shade(Color c, double f)
    {
        if (f > 1) f = 1;
        if (f < 0) f = 0;
        return Color.FromArgb((int)(c.R * f), (int)(c.G * f), (int)(c.B * f));
    }

    // ------------------------------------------------------------------ fixed palette: 255 colours; index 255 = transparent
    const int TRANSP = 255;
    static Color[] pal;
    static byte[] lut;

    static void Ramp(List<Color> l, Color a, Color b, int n)
    {
        for (int i = 1; i <= n; i++) l.Add(Lerp(a, b, (double)i / n));
    }

    static void BuildPalette()
    {
        if (pal != null) return;
        var l = new List<Color>();
        l.Add(Color.White);
        Ramp(l, Color.White, Color.Black, 24);   // greys (flat membrane in shade)
        Ramp(l, Color.White, Ink, 20);           // text and lines
        Ramp(l, Color.White, Muted, 12);
        Ramp(l, Color.White, Hair, 4);
        Ramp(l, Color.White, Main, 48);          // heat map, drum, curves (tint1 and tint2 lie on this ramp)
        Ramp(l, Main, MainDark, 12);
        Ramp(l, Color.White, Accent, 16);        // absorbing wall
        Ramp(l, Accent, Color.Black, 4);
        Ramp(l, Main, Accent, 8);                // rim drawn over the membrane
        foreach (double f in new double[] { 0.62, 0.72, 0.82, 0.92 })
            Ramp(l, Shade(Color.White, f), Shade(Main, f), 12);   // shaded membrane
        Ramp(l, Color.White, Wall, 3);
        Ramp(l, Wall, Hair, 3);
        while (l.Count < 255) l.Add(Color.White);
        if (l.Count > 255) l.RemoveRange(255, l.Count - 255);
        l.Add(Color.FromArgb(255, 0, 255));
        pal = l.ToArray();
        int[] pr = new int[255], pg = new int[255], pb = new int[255];
        for (int k = 0; k < 255; k++) { pr[k] = pal[k].R; pg[k] = pal[k].G; pb[k] = pal[k].B; }
        lut = new byte[1 << 18];
        for (int r = 0; r < 64; r++)
            for (int g = 0; g < 64; g++)
                for (int b = 0; b < 64; b++)
                {
                    int R = r * 4 + 2, G = g * 4 + 2, B = b * 4 + 2, best = 0, bd = int.MaxValue;
                    for (int k = 0; k < 255; k++)
                    {
                        int dr = R - pr[k], dg = G - pg[k], db = B - pb[k];
                        int d = 2 * dr * dr + 4 * dg * dg + 3 * db * db;
                        if (d < bd) { bd = d; best = k; }
                    }
                    lut[(r << 12) | (g << 6) | b] = (byte)best;
                }
    }

    static byte[] Quantize(Bitmap bmp)
    {
        int w = bmp.Width, h = bmp.Height;
        var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int[] px = new int[w * h];
        for (int y = 0; y < h; y++) Marshal.Copy(data.Scan0 + y * data.Stride, px, y * w, w);
        bmp.UnlockBits(data);
        byte[] idx = new byte[w * h];
        for (int i = 0; i < px.Length; i++)
        {
            int c = px[i];
            idx[i] = lut[((((c >> 16) & 255) >> 2) << 12) | ((((c >> 8) & 255) >> 2) << 6) | ((c & 255) >> 2)];
        }
        return idx;
    }

    // ------------------------------------------------------------------ GIF89a writer: global palette, endless loop,
    // each frame stores only the changed rectangle, unchanged pixels inside it are transparent
    class GifWriter : IDisposable
    {
        readonly Stream s;
        readonly int W, H;
        byte[] prev;

        public GifWriter(string path, int w, int h)
        {
            s = File.Create(path); W = w; H = h;
            Ascii("GIF89a"); U16(w); U16(h);
            s.WriteByte(0xF7); s.WriteByte(0); s.WriteByte(0);
            for (int k = 0; k < 256; k++) { s.WriteByte(pal[k].R); s.WriteByte(pal[k].G); s.WriteByte(pal[k].B); }
            s.WriteByte(0x21); s.WriteByte(0xFF); s.WriteByte(11); Ascii("NETSCAPE2.0");
            s.WriteByte(3); s.WriteByte(1); U16(0); s.WriteByte(0);
        }
        void Ascii(string t) { foreach (char ch in t) s.WriteByte((byte)ch); }
        void U16(int v) { s.WriteByte((byte)(v & 255)); s.WriteByte((byte)((v >> 8) & 255)); }

        public void Add(byte[] idx, int delayCs)
        {
            bool diff = prev != null;
            int x0 = 0, y0 = 0, x1 = W - 1, y1 = H - 1;
            if (diff)
            {
                x0 = W; y0 = H; x1 = -1; y1 = -1;
                for (int y = 0; y < H; y++)
                {
                    int row = y * W;
                    for (int x = 0; x < W; x++)
                        if (idx[row + x] != prev[row + x])
                        {
                            if (x < x0) x0 = x;
                            if (x > x1) x1 = x;
                            if (y < y0) y0 = y;
                            y1 = y;
                        }
                }
                if (x1 < 0) { x0 = 0; y0 = 0; x1 = 0; y1 = 0; }
            }
            int w = x1 - x0 + 1, h = y1 - y0 + 1;
            byte[] sub = new byte[w * h];
            for (int y = 0; y < h; y++)
                for (int x = 0; x < w; x++)
                {
                    int i = (y0 + y) * W + x0 + x;
                    sub[y * w + x] = (diff && idx[i] == prev[i]) ? (byte)TRANSP : idx[i];
                }
            s.WriteByte(0x21); s.WriteByte(0xF9); s.WriteByte(4);
            s.WriteByte((byte)((1 << 2) | (diff ? 1 : 0)));
            U16(delayCs); s.WriteByte((byte)TRANSP); s.WriteByte(0);
            s.WriteByte(0x2C); U16(x0); U16(y0); U16(w); U16(h); s.WriteByte(0);
            Lzw(s, sub);
            prev = idx;
        }

        public void Dispose() { s.WriteByte(0x3B); s.Dispose(); }
    }

    // LZW for GIF, minimum code size 8 (same logic as the omggif encoder)
    static void Lzw(Stream s, byte[] data)
    {
        const int minCode = 8;
        s.WriteByte(minCode);
        int clear = 1 << minCode, eoi = clear + 1, next = eoi + 1, size = minCode + 1;
        var outb = new List<byte>(data.Length / 2 + 16);
        int cur = 0, shift = 0;
        var table = new Dictionary<int, int>();
        Action<int> emit = c =>
        {
            cur |= c << shift; shift += size;
            while (shift >= 8) { outb.Add((byte)(cur & 255)); cur >>= 8; shift -= 8; }
        };
        emit(clear);
        int ib = data[0];
        for (int i = 1; i < data.Length; i++)
        {
            int kk = data[i], key = (ib << 8) | kk, code;
            if (table.TryGetValue(key, out code)) { ib = code; continue; }
            emit(ib);
            if (next == 4096) { emit(clear); next = eoi + 1; size = minCode + 1; table.Clear(); }
            else { if (next >= (1 << size)) size++; table[key] = next++; }
            ib = kk;
        }
        emit(ib); emit(eoi);
        if (shift > 0) outb.Add((byte)(cur & 255));
        for (int i = 0; i < outb.Count; i += 255)
        {
            int n = Math.Min(255, outb.Count - i);
            s.WriteByte((byte)n);
            for (int j = 0; j < n; j++) s.WriteByte(outb[i + j]);
        }
        s.WriteByte(0);
    }

    // ------------------------------------------------------------------ text helpers
    // One family, one weight (as in the slides, emphasis comes from size and the accent colour, not weight).
    // GDI+ cannot draw the slides' Latin Modern (CFF outlines), so the frames use Segoe UI.
    static Font Fnt(float px, bool italic)
    {
        return new Font("Segoe UI", px, italic ? FontStyle.Italic : FontStyle.Regular, GraphicsUnit.Pixel);
    }
    static readonly Font fTitle = Fnt(36, false);
    static readonly Font fTitleI = Fnt(36, true);
    static readonly Font fLab = Fnt(22, false);
    static readonly Font fLabI = Fnt(22, true);
    static readonly Font fTick = Fnt(19, false);
    static readonly Font fTickI = Fnt(19, true);
    static readonly Font fSmall = Fnt(17, false);
    static readonly Font fSmallI = Fnt(17, true);
    static readonly Font fBig = Fnt(28, false);
    static readonly Font fBigI = Fnt(28, true);

    static float Width(Graphics g, Font f, string t)
    {
        var fmt = (StringFormat)StringFormat.GenericTypographic.Clone();
        fmt.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces;
        return g.MeasureString(t, f, PointF.Empty, fmt).Width;
    }
    // runs = font, text, font, text, ...; align 0 = left, 1 = centre, 2 = right; returns the width
    static float Runs(Graphics g, float x, float y, Color col, int align, params object[] runs)
    {
        float total = 0;
        for (int i = 0; i < runs.Length; i += 2) total += Width(g, (Font)runs[i], (string)runs[i + 1]);
        float px = align == 0 ? x : (align == 1 ? x - total / 2 : x - total);
        var fmt = (StringFormat)StringFormat.GenericTypographic.Clone();
        fmt.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces;
        using (var br = new SolidBrush(col))
            for (int i = 0; i < runs.Length; i += 2)
            {
                var f = (Font)runs[i];
                var t = (string)runs[i + 1];
                g.DrawString(t, f, br, px, y, fmt);
                px += Width(g, f, t);
            }
        return total;
    }
    static string Num(double v)
    {
        string t = Math.Abs(v).ToString(CultureInfo.InvariantCulture);
        return v < 0 ? "\u2212" + t : t;
    }
    static void Setup(Graphics g)
    {
        g.Clear(Color.White);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
    }

    // ------------------------------------------------------------------ Bessel functions (power series; x <= 2.5 here)
    const double X01 = 2.404825557695773;
    static double J0(double x) { double s = 0, t = 1; for (int m = 0; m < 40; m++) { if (m > 0) t *= -(x / 2) * (x / 2) / ((double)m * m); s += t; } return s; }
    static double J1(double x) { double s = 0, t = x / 2; for (int m = 0; m < 40; m++) { if (m > 0) t *= -(x / 2) * (x / 2) / ((double)m * (m + 1)); s += t; } return s; }

    // ================================================================== animation 1: the drum mode
    static PointF Pt(float cx, float cy, float s, float k, float hgt, double r, double t, double w)
    {
        return new PointF((float)(cx + s * r * Math.Cos(t)), (float)(cy + s * k * r * Math.Sin(t) - hgt * w));
    }

    static void DrawDrum(Graphics g, int W, int H, double amp)
    {
        Setup(g);
        Runs(g, 50, 22, Ink, 0, fTitle, "The slowest drum mode: first zero at 2.405");

        // ---- left: the cross-section as a membrane clamped at its rim (oblique view)
        const int NR = 24, NT = 96;
        float cx = 330, cy = 395, s = 245, k = 0.5f, hgt = 112, shell = 52;
        double hs = hgt / s;
        double lx = -0.45, ly = 0.55, lz = 1.0, ln = Math.Sqrt(lx * lx + ly * ly + lz * lz);
        lx /= ln; ly /= ln; lz /= ln;
        double[] wr = new double[NR + 1];
        for (int i = 0; i <= NR; i++) wr[i] = amp * J0(X01 * i / NR);
        var rimRect = new RectangleF(cx - s, cy - s * k, 2 * s, 2 * s * k);
        using (var rimPen = new Pen(Accent, 6f))
        using (var meshPen = new Pen(Color.FromArgb(95, Ink), 1.4f))
        {
            g.DrawArc(rimPen, rimRect, 180, 180);                            // far half of the rim
            var order = new List<int>();
            for (int q = 0; q < NR * NT; q++) order.Add(q);
            order.Sort((a, b) =>
            {
                double da = (a / NT + 0.5) * Math.Sin(2 * Math.PI * (a % NT + 0.5) / NT);
                double db = (b / NT + 0.5) * Math.Sin(2 * Math.PI * (b % NT + 0.5) / NT);
                return da.CompareTo(db);
            });
            foreach (int q in order)                                          // far to near
            {
                int i = q / NT, j = q % NT;
                double r0 = (double)i / NR, r1 = (double)(i + 1) / NR;
                double t0 = 2 * Math.PI * j / NT, t1 = 2 * Math.PI * (j + 1) / NT;
                PointF a1 = Pt(cx, cy, s, k, hgt, r0, t0, wr[i]), a2 = Pt(cx, cy, s, k, hgt, r1, t0, wr[i + 1]);
                PointF a3 = Pt(cx, cy, s, k, hgt, r1, t1, wr[i + 1]), a4 = Pt(cx, cy, s, k, hgt, r0, t1, wr[i]);
                double rm = (i + 0.5) / NR, tm = 2 * Math.PI * (j + 0.5) / NT;
                double wm = amp * J0(X01 * rm);
                double dz = hs * amp * (-X01 * J1(X01 * rm));
                double nx = -dz * Math.Cos(tm), ny = -dz * Math.Sin(tm), nn = Math.Sqrt(nx * nx + ny * ny + 1);
                double dif = (nx * lx + ny * ly + lz) / nn;
                Color baseC = Lerp(Color.White, Main, Math.Abs(wm));      // colour = size of the displacement; the shape shows its sign
                Color c = Shade(baseC, 0.62 + 0.45 * Math.Max(0, dif));
                g.SmoothingMode = SmoothingMode.None;
                using (var br = new SolidBrush(c)) g.FillPolygon(br, new PointF[] { a1, a2, a3, a4 });
                g.SmoothingMode = SmoothingMode.AntiAlias;
                if (j % 6 == 0) g.DrawLine(meshPen, a1, a2);
                if ((j + 1) % 6 == 0) g.DrawLine(meshPen, a4, a3);
                if (i % 4 == 0 && i > 0) g.DrawLine(meshPen, a1, a4);
                if ((i + 1) % 4 == 0 && i + 1 < NR) g.DrawLine(meshPen, a2, a3);
            }
            var radius = new PointF[41];                                      // the radius that is plotted on the right
            for (int m = 0; m <= 40; m++) radius[m] = Pt(cx, cy, s, k, hgt, m / 40.0, 0, amp * J0(X01 * m / 40.0));
            using (var inkPen = new Pen(Ink, 3.5f)) g.DrawLines(inkPen, radius);
            using (var path = new GraphicsPath())                             // front wall of the drum
            {
                path.AddArc(rimRect, 0, 180);
                path.AddArc(new RectangleF(cx - s, cy - s * k + shell, 2 * s, 2 * s * k), 180, -180);
                path.CloseFigure();
                using (var wb = new SolidBrush(Wall)) g.FillPath(wb, path);
                using (var edge = new Pen(Hair, 1.5f)) g.DrawPath(edge, path);
            }
            g.DrawArc(rimPen, rimRect, 0, 180);                              // near half of the rim
        }
        Runs(g, cx + s + 12, cy - 14, Accent, 0, fLabI, "c", fLab, " = 0");
        Runs(g, cx, cy + s * k + shell + 16, Muted, 1, fLab, "cross-section of the cell, clamped at the rim");

        // ---- right: the radial profile; open axes with ticks outside, as in the slides' plots
        float x0 = 790, x1 = 1222, y0 = 180, y1 = 572;
        Func<double, float> X = r => (float)(x0 + (x1 - x0) * r);
        Func<double, float> Y = v => (float)(y0 + (y1 - y0) * (1.15 - v) / 2.3);
        using (var hp = new Pen(Hair, 1.2f)) g.DrawLine(hp, x0, Y(0), x1, Y(0));     // rest position of the membrane
        double[] yv = { 1, 0.5, 0, -0.5, -1 };
        using (var ap = new Pen(Muted, 1.6f))
        {
            g.DrawLine(ap, x0, y0, x0, y1);
            g.DrawLine(ap, x0, y1, x1, y1);
            foreach (double v in yv) g.DrawLine(ap, x0 - 7, Y(v), x0, Y(v));
            for (int m = 0; m <= 4; m++) g.DrawLine(ap, X(m * 0.25), y1, X(m * 0.25), y1 + 7);
        }
        foreach (double v in yv) Runs(g, x0 - 12, Y(v) - 12, Muted, 2, fTick, Num(v));
        for (int m = 0; m < 4; m++) Runs(g, X(m * 0.25), y1 + 10, Muted, 1, fTick, Num(m * 0.25));
        Runs(g, X(1), y1 + 10, Accent, 1, fTick, "1");
        Runs(g, (x0 + x1) / 2, y1 + 38, Muted, 1, fLabI, "r", fLab, " / ", fLabI, "R");
        var st = g.Save();
        g.TranslateTransform(x0 - 66, (y0 + y1) / 2);
        g.RotateTransform(-90);
        Runs(g, 0, -14, Muted, 1, fLabI, "\u0109", fLab, "(", fLabI, "r", fLab, ")");
        g.Restore(st);

        const int NP = 80;
        var up = new PointF[NP + 1];
        var dn = new PointF[NP + 1];
        var cur = new PointF[NP + 1];
        for (int m = 0; m <= NP; m++)
        {
            double r = (double)m / NP, j0 = J0(X01 * r);
            up[m] = new PointF(X(r), Y(j0)); dn[m] = new PointF(X(r), Y(-j0)); cur[m] = new PointF(X(r), Y(amp * j0));
        }
        var fill = new PointF[NP + 3];
        Array.Copy(cur, fill, NP + 1);
        fill[NP + 1] = new PointF(X(1), Y(0)); fill[NP + 2] = new PointF(X(0), Y(0));
        using (var fb = new SolidBrush(Color.FromArgb(60, Main))) g.FillPolygon(fb, fill);
        using (var ep = new Pen(Env, 2.2f)) { ep.DashPattern = new float[] { 4f, 3f }; g.DrawLines(ep, up); g.DrawLines(ep, dn); }
        using (var cp = new Pen(Ink, 4f)) { cp.LineJoin = LineJoin.Round; g.DrawLines(cp, cur); }
        using (var rp = new Pen(Accent, 5f)) g.DrawLine(rp, X(1), y0, X(1), y1);
        using (var sb = new SolidBrush(Accent)) g.FillEllipse(sb, X(1) - 7, Y(0) - 7, 14, 14);
        Runs(g, X(1) - 14, y0 + 8, Accent, 2, fLab, "clamped at the rim");
        Runs(g, X(1) - 14, y0 + 36, Accent, 2, fLabI, "c", fLab, " = 0 at ", fLabI, "r", fLab, " = ", fLabI, "R");

        float ly0 = y0 - 46;                                                  // legend above the plot
        using (var ep = new Pen(Env, 2.2f)) { ep.DashPattern = new float[] { 4f, 3f }; g.DrawLine(ep, x0, ly0 + 13, x0 + 40, ly0 + 13); }
        float w1 = Runs(g, x0 + 50, ly0, Ink, 0, fTick, "\u00b1 J\u2080(2.405 ", fTickI, "r", fTick, "/", fTickI, "R", fTick, ")");
        float lx2 = x0 + 50 + w1 + 34;
        using (var cp = new Pen(Ink, 4f)) g.DrawLine(cp, lx2, ly0 + 13, lx2 + 40, ly0 + 13);
        Runs(g, lx2 + 50, ly0, Ink, 0, fTick, "J\u2080(2.405 ", fTickI, "r", fTick, "/", fTickI, "R", fTick, ") cos ", fTickI, "\u03c9t");
    }

    public static void Drum(string gifPath, string pngPath)
    {
        BuildPalette();
        const int W = 1280, H = 720, N = 100, PERIODS = 2, DELAY = 4;    // 100 frames x 40 ms = 4 s, two oscillations
        using (var gw = new GifWriter(gifPath, W, H))
            for (int f = 0; f < N; f++)
            {
                double amp = Math.Cos(2 * Math.PI * PERIODS * f / N);
                using (var bmp = new Bitmap(W, H, PixelFormat.Format32bppArgb))
                {
                    using (var g = Graphics.FromImage(bmp)) DrawDrum(g, W, H, amp);
                    gw.Add(Quantize(bmp), DELAY);
                    if (f == 0 && pngPath != null) bmp.Save(pngPath, ImageFormat.Png);
                }
            }
    }

    // ================================================================== animation 2: the sphere, rescaled by R
    const double BETA = 0.95;                                                 // source at 0.95 R (epsilon = 0.05 R)
    // c/c0 at (x, z) in units of R: method of images (slide 7)
    static double CSlice(double x, double z)
    {
        double a = 1 / BETA;
        double d1 = Math.Sqrt(x * x + (z - BETA) * (z - BETA)), d2 = Math.Sqrt(x * x + (z - a) * (z - a));
        return 2 * (1 / d1 - a / d2) / (1 - BETA * BETA);
    }
    // cross-section average C/c0 at height u = z/R: paper's Eqs. 5-6, same as scripts/make_data.ps1
    public static double CAvg(double u)
    {
        double a = 1 / BETA;
        double t1 = Math.Sqrt(1 - u * u + (u - BETA) * (u - BETA)) - Math.Abs(u - BETA);
        double t2 = Math.Sqrt(1 - u * u + (u - a) * (u - a)) - Math.Abs(u - a);
        double pre = 2 / (4 * Math.PI * (1 - u * u)), c0 = (1 / (8 * Math.PI)) * (1 - BETA * BETA);
        return pre * (t1 - a * t2) / c0;
    }
    static Color Heat(double t)
    {
        if (t <= 0) return Color.White;
        if (t >= 1) return MainDark;
        return t < 0.78 ? Lerp(Color.White, Main, t / 0.78) : Lerp(Main, MainDark, (t - 0.78) / 0.22);
    }
    static void HeatSphere(Graphics g, float cx, float cy, float rad)
    {
        int n = (int)Math.Ceiling(2 * rad) + 4;
        int ox = (int)Math.Round(cx - n / 2.0), oy = (int)Math.Round(cy - n / 2.0);
        var buf = new int[n * n];
        for (int j = 0; j < n; j++)
            for (int i = 0; i < n; i++)
            {
                double x = (ox + i + 0.5 - cx) / rad, z = (cy - (oy + j + 0.5)) / rad;
                if (x * x + z * z >= 1) { buf[j * n + i] = 0; continue; }
                double c = CSlice(x, z);
                buf[j * n + i] = Heat(c > 0 ? (Math.Log10(c) + 2) / 4 : 0).ToArgb();   // log scale, 10^-2 .. 10^2
            }
        using (var bm = new Bitmap(n, n, PixelFormat.Format32bppArgb))
        {
            var d = bm.LockBits(new Rectangle(0, 0, n, n), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            for (int j = 0; j < n; j++) Marshal.Copy(buf, j * n, d.Scan0 + j * d.Stride, n);
            bm.UnlockBits(d);
            var im = g.InterpolationMode;
            var po = g.PixelOffsetMode;
            g.InterpolationMode = InterpolationMode.NearestNeighbor;
            g.PixelOffsetMode = PixelOffsetMode.Half;
            g.DrawImage(bm, new Rectangle(ox, oy, n, n), 0, 0, n, n, GraphicsUnit.Pixel);
            g.InterpolationMode = im;
            g.PixelOffsetMode = po;
        }
        using (var rp = new Pen(Accent, rad > 50 ? 4f : 3f)) g.DrawEllipse(rp, cx - rad, cy - rad, 2 * rad, 2 * rad);
        using (var sb = new SolidBrush(Ink)) g.FillEllipse(sb, cx - 4, (float)(cy - BETA * rad) - 4, 8, 8);
    }
    static Pen CurvePen(int m)
    {
        Pen p;
        if (m == 0) p = new Pen(Tint1, 3.5f);
        else if (m == 1) { p = new Pen(Tint2, 3.5f); p.DashPattern = new float[] { 3f, 2f }; }
        else { p = new Pen(Tint3, 4.5f); p.DashPattern = new float[] { 0.01f, 1.9f }; p.DashCap = DashCap.Round; }
        p.LineJoin = LineJoin.Round;
        return p;
    }

    static void DrawSphere(Graphics g, int W, int H, int stage)
    {
        Setup(g);
        bool coll = stage == 4;
        if (coll) Runs(g, 50, 22, Ink, 0, fTitle, "Rescale space by ", fTitleI, "R", fTitle, (char)0x2009 + ": the three curves coincide");
        else Runs(g, 50, 22, Ink, 0, fTitle, "Three sizes, ", fTitleI, "R", fTitle, " = 5, 10, 20 \u00b5m, plotted against ", fTitleI, "z");

        double[] Rs = { 5, 10, 20 };
        int nShow = coll ? 3 : stage;

        // ---- left: heat maps of c/c0 (log scale), source near the top pole, absorbing surface in the accent colour
        float cy = 392;
        float[] cxs = coll ? new float[] { 125, 325, 525 } : new float[] { 81, 222, 456 };
        float[] rads = coll ? new float[] { 92, 92, 92 } : new float[] { 31, 62, 124 };    // 6.2 px per um before rescaling
        for (int m = 0; m < nShow; m++)
        {
            HeatSphere(g, cxs[m], cy, rads[m]);
            Runs(g, cxs[m], cy + 124 + 16, Ink, 1, fLabI, "R", fLab, " = " + Num(Rs[m]) + " \u00b5m");
        }
        float bx = 50, by = 598, len = coll ? 92 : 62;                            // ruler: 10 um, then R
        using (var bp = new Pen(Ink, 3f))
        {
            g.DrawLine(bp, bx, by, bx + len, by);
            g.DrawLine(bp, bx, by - 7, bx, by + 7);
            g.DrawLine(bp, bx + len, by - 7, bx + len, by + 7);
        }
        if (coll) Runs(g, bx + len + 12, by - 15, Ink, 0, fLab, "ruler = ", fLabI, "R");
        else Runs(g, bx + len + 12, by - 15, Ink, 0, fLab, "10 \u00b5m");
        using (var sb = new SolidBrush(Ink)) g.FillEllipse(sb, 50, 650, 9, 9);
        float wx = Runs(g, 66, 643, Muted, 0, fSmall, "source near the pole");
        using (var rp = new Pen(Accent, 3f)) g.DrawEllipse(rp, 66 + wx + 26, 648, 13, 13);
        Runs(g, 66 + wx + 48, 643, Muted, 0, fSmall, "absorbing surface, ", fSmallI, "c", fSmall, " = 0");

        // ---- right: cross-section average C(z)/c0, log scale, as on slide 7
        float x0 = 800, x1 = 1225, y0 = 150, y1 = 565;
        double vmin = Math.Log10(5e-4), vmax = 3;
        double xmin = coll ? -1 : -20, xmax = coll ? 1 : 20;
        Func<double, float> Y = v => (float)(y0 + (y1 - y0) * (vmax - v) / (vmax - vmin));
        Func<double, float> X = z => (float)(x0 + (x1 - x0) * (z - xmin) / (xmax - xmin));
        double[] xt = coll ? new double[] { -1, -0.5, 0, 0.5, 1 } : new double[] { -20, -10, 0, 10, 20 };
        using (var ap = new Pen(Muted, 1.6f))                                     // open axes, ticks outside, no grid
        {
            g.DrawLine(ap, x0, y0, x0, y1);
            g.DrawLine(ap, x0, y1, x1, y1);
            for (int e = -3; e <= 3; e++) g.DrawLine(ap, x0 - 7, Y(e), x0, Y(e));
            foreach (double v in xt) g.DrawLine(ap, X(v), y1, X(v), y1 + 7);
        }
        string[] sup = { "\u207b\u00b3", "\u207b\u00b2", "\u207b\u00b9", "\u2070", "\u00b9", "\u00b2", "\u00b3" };
        for (int e = -3; e <= 3; e++) Runs(g, x0 - 12, Y(e) - 12, Muted, 2, fTick, "10" + sup[e + 3]);
        foreach (double v in xt) Runs(g, X(v), y1 + 10, Muted, 1, fTick, Num(v));
        if (coll) Runs(g, (x0 + x1) / 2, y1 + 38, Ink, 1, fBigI, "z", fBig, " / ", fBigI, "R");      // the change: larger, in ink
        else Runs(g, (x0 + x1) / 2, y1 + 40, Muted, 1, fLabI, "z", fLab, " (\u00b5m)");
        var st = g.Save();
        g.TranslateTransform(x0 - 82, (y0 + y1) / 2);
        g.RotateTransform(-90);
        Runs(g, 0, -14, Muted, 1, fLabI, "C", fLab, "(", fLabI, "z", fLab, ") / ", fLabI, "c", fLab, "\u2080");
        g.Restore(st);

        g.SetClip(new RectangleF(x0, y0, x1 - x0, y1 - y0));
        for (int m = 0; m < nShow; m++)
        {
            var pts = new PointF[401];
            for (int q = 0; q <= 400; q++)
            {
                double u = -0.995 + 1.99 * q / 400;
                pts[q] = new PointF(X(coll ? u : u * Rs[m]), Y(Math.Log10(CAvg(u))));
            }
            using (var p = CurvePen(m)) g.DrawLines(p, pts);
        }
        g.ResetClip();
        for (int m = 0; m < nShow; m++)                                          // legend, top left (empty there)
        {
            float yy = y0 + 14 + 30 * m;
            using (var p = CurvePen(m)) g.DrawLine(p, x0 + 18, yy + 13, x0 + 62, yy + 13);
            Runs(g, x0 + 72, yy, Ink, 0, fLabI, "R", fLab, " = " + Num(Rs[m]) + " \u00b5m");
        }
        Runs(g, x1, 668, Muted, 2, fSmall, "exact solution by images (paper's Eqs. 5\u20136), source at 0.95", fSmallI, "R");
    }

    // single frames as PNG, for checking (drum: amplitude -1..1; sphere: stage 1..4)
    public static void DrumFrame(string png, double amp)
    {
        using (var bmp = new Bitmap(1280, 720, PixelFormat.Format32bppArgb))
        {
            using (var g = Graphics.FromImage(bmp)) DrawDrum(g, 1280, 720, amp);
            bmp.Save(png, ImageFormat.Png);
        }
    }
    public static void SphereFrame(string png, int stage)
    {
        using (var bmp = new Bitmap(1280, 720, PixelFormat.Format32bppArgb))
        {
            using (var g = Graphics.FromImage(bmp)) DrawSphere(g, 1280, 720, stage);
            bmp.Save(png, ImageFormat.Png);
        }
    }

    public static void Sphere(string gifPath, string pngPath)
    {
        BuildPalette();
        const int W = 1280, H = 720;
        int[] delays = { 90, 90, 90, 220 };                                       // R = 5, 10, 20, then 2.2 s on the collapse
        using (var gw = new GifWriter(gifPath, W, H))
            for (int stage = 1; stage <= 4; stage++)
                using (var bmp = new Bitmap(W, H, PixelFormat.Format32bppArgb))
                {
                    using (var g = Graphics.FromImage(bmp)) DrawSphere(g, W, H, stage);
                    gw.Add(Quantize(bmp), delays[stage - 1]);
                    if (stage == 4 && pngPath != null) bmp.Save(pngPath, ImageFormat.Png);
                }
    }
}
'@

Add-Type -TypeDefinition $src -ReferencedAssemblies System.Drawing
$demo = Join-Path $root 'demo'
$figs = Join-Path $root 'slides\figs'
New-Item -ItemType Directory -Force $demo, $figs | Out-Null

# same numbers as slides/data/sphere_R*.csv (first and last rows)
Write-Output ("check C/c0 at z/R = -0.995: {0:G6} (csv 0.000676856); at +0.995: {1:G6} (csv 15.753728)" -f [GifAnim]::CAvg(-0.995), [GifAnim]::CAvg(0.995))

$t = [Diagnostics.Stopwatch]::StartNew()
[GifAnim]::Drum((Join-Path $demo 'drum-mode.gif'), (Join-Path $figs 'drum-still.png'))
[GifAnim]::Sphere((Join-Path $demo 'sphere-collapse.gif'), (Join-Path $figs 'sphere-still.png'))
foreach ($f in (Join-Path $demo 'drum-mode.gif'), (Join-Path $demo 'sphere-collapse.gif'), (Join-Path $figs 'drum-still.png'), (Join-Path $figs 'sphere-still.png')) {
  Write-Output ("{0}  {1:N0} KB" -f (Split-Path $f -Leaf), ((Get-Item $f).Length / 1KB))
}
Write-Output ("done in {0:N1} s" -f $t.Elapsed.TotalSeconds)
