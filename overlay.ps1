param(
  [Parameter(Mandatory = $true)][string]$StateFile,
  [string]$Label = 'DSH is using your computer',
  [string]$KeyHint = 'Esc',
  [string]$Hint = 'Cancel',
  [string]$DimMode = 'edge',
  [string]$FontName = 'STXingkai',
  [double]$FontSize = 15,
  [string]$CursorFx = 'off'
)

# DeepSeek Harness Computer Use status overlay.
# - Top status bar (blue), edge-only vignette with a hairline frame, action log card.
# - Click-through, never activates, and excluded from screen captures.
# - Activity, log lines and the action point come from the JSON state file.
# NOTE: keep this file ASCII-only; localized text arrives through -Label/-Hint.

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

public static class OverlayNative {
  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool SetWindowDisplayAffinity(IntPtr hwnd, uint dwAffinity);

  [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hDC);
  [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hdc);
  [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr hObject);
  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize,
    IntPtr hdcSrc, ref POINT pptSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);

  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int x; public int y; }
  [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx; public int cy; }
  [StructLayout(LayoutKind.Sequential)] public struct BLENDFUNCTION {
    public byte BlendOp; public byte BlendFlags; public byte SourceConstantAlpha; public byte AlphaFormat;
  }

  public const int AC_SRC_OVER = 0x00;
  public const int AC_SRC_ALPHA = 0x01;
  public const int ULW_ALPHA = 0x02;

  [DllImport("shcore.dll")] public static extern int SetProcessDpiAwareness(int value);

  [DllImport("user32.dll")] public static extern bool SetSystemCursor(IntPtr hcur, uint id);
  [DllImport("user32.dll")] public static extern IntPtr CopyIcon(IntPtr hIcon);
  [DllImport("user32.dll")] public static extern IntPtr CreateIconIndirect(ref ICONINFO piconinfo);
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateDIBSection(IntPtr hdc, ref BITMAPINFO pbmi, uint usage, out IntPtr ppvBits, IntPtr hSection, uint offset);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateBitmap(int w, int h, uint planes, uint bitsPerPixel, IntPtr bitsPtr);
  [DllImport("kernel32.dll", EntryPoint = "RtlMoveMemory")] public static extern void CopyMemory(IntPtr d, IntPtr s, uint n);

  [StructLayout(LayoutKind.Sequential)] public struct ICONINFO {
    public int fIcon; public int xHotspot; public int yHotspot; public IntPtr hbmMask; public IntPtr hbmColor;
  }
  [StructLayout(LayoutKind.Sequential)] public struct BITMAPINFO {
    public int biSize; public int biWidth; public int biHeight; public short biPlanes; public short biBitCount;
    public int biCompression; public int biSizeImage; public int biXPelsPerMeter; public int biYPelsPerMeter;
    public int biClrUsed; public int biClrImportant; public int colors;
  }

  /** Push a 32bpp premultiplied-free surface to a layered window at (x, y). */
  public static void Present(IntPtr hwnd, Bitmap surface, int x, int y) {
    IntPtr screenDc = GetDC(IntPtr.Zero);
    IntPtr memDc = CreateCompatibleDC(screenDc);
    IntPtr hBitmap = IntPtr.Zero;
    IntPtr oldBitmap = IntPtr.Zero;
    try {
      hBitmap = surface.GetHbitmap(Color.FromArgb(0));
      oldBitmap = SelectObject(memDc, hBitmap);
      SIZE size = new SIZE();
      size.cx = surface.Width;
      size.cy = surface.Height;
      POINT src = new POINT();
      POINT dst = new POINT();
      dst.x = x;
      dst.y = y;
      BLENDFUNCTION blend = new BLENDFUNCTION();
      blend.BlendOp = AC_SRC_OVER;
      blend.SourceConstantAlpha = 255;
      blend.AlphaFormat = AC_SRC_ALPHA;
      UpdateLayeredWindow(hwnd, screenDc, ref dst, ref size, memDc, ref src, 0, ref blend, ULW_ALPHA);
    } finally {
      if (hBitmap != IntPtr.Zero) {
        SelectObject(memDc, oldBitmap);
        DeleteObject(hBitmap);
      }
      ReleaseDC(IntPtr.Zero, screenDc);
      DeleteDC(memDc);
    }
  }

  public static GraphicsPath RoundedRect(RectangleF r, float radius) {
    GraphicsPath p = new GraphicsPath();
    float d = Math.Min(radius * 2f, Math.Min(r.Width, r.Height));
    if (d <= 0.5f) { p.AddRectangle(r); return p; }
    p.AddArc(r.X, r.Y, d, d, 180f, 90f);
    p.AddArc(r.Right - d, r.Y, d, d, 270f, 90f);
    p.AddArc(r.Right - d, r.Bottom - d, d, d, 0f, 90f);
    p.AddArc(r.X, r.Bottom - d, d, d, 90f, 90f);
    p.CloseFigure();
    return p;
  }

  /** Copy a 32bpp bitmap into a DIB section so the alpha channel survives. */
  public static IntPtr ToHBitmap(Bitmap bmp) {
    int w = bmp.Width;
    int h = bmp.Height;
    BitmapData bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
    IntPtr dc = CreateCompatibleDC(IntPtr.Zero);
    BITMAPINFO bmi = new BITMAPINFO();
    bmi.biSize = Marshal.SizeOf(typeof(BITMAPINFO));
    bmi.biWidth = w;
    bmi.biHeight = -h;
    bmi.biPlanes = 1;
    bmi.biBitCount = 32;
    IntPtr bits;
    IntPtr hbmp = CreateDIBSection(dc, ref bmi, 0, out bits, IntPtr.Zero, 0);
    for (int y = 0; y < h; y++) {
      CopyMemory(new IntPtr(bits.ToInt64() + (long)y * w * 4), new IntPtr(bd.Scan0.ToInt64() + (long)y * bd.Stride), (uint)(w * 4));
    }
    bmp.UnlockBits(bd);
    DeleteDC(dc);
    return hbmp;
  }

  /** Build an HICON from a bitmap; Windows normalizes the hotspot to the canvas center. */
  public static IntPtr BuildIcon(Bitmap bmp, int hotX, int hotY) {
    IntPtr hColor = ToHBitmap(bmp);
    IntPtr hMask = CreateBitmap(bmp.Width, bmp.Height, 1, 1, IntPtr.Zero);
    ICONINFO ii = new ICONINFO();
    ii.fIcon = 1;
    ii.xHotspot = hotX;
    ii.yHotspot = hotY;
    ii.hbmMask = hMask;
    ii.hbmColor = hColor;
    IntPtr hIcon = CreateIconIndirect(ref ii);
    DeleteObject(hColor);
    DeleteObject(hMask);
    return hIcon;
  }

  /**
   * Replace every pointer the agent can land on with the same shard, so the session
   * never mixes two cursor shapes. OCR_NORMAL 32512 (arrow), OCR_HAND 32649 (link hand).
   * SetSystemCursor consumes the handle it is given, so each id needs its own CopyIcon.
   */
  public static string ApplySystemCursor(IntPtr hIcon) {
    uint[] ids = new uint[] { 32512, 32649 };
    System.Text.StringBuilder log = new System.Text.StringBuilder();
    for (int i = 0; i < ids.Length; i++) {
      IntPtr copy = CopyIcon(hIcon);
      if (copy == IntPtr.Zero) { log.Append(ids[i]).Append("=noCopy;"); continue; }
      bool ok = SetSystemCursor(copy, ids[i]);
      log.Append(ids[i]).Append("=").Append(ok ? "ok" : "fail").Append(";");
    }
    return log.ToString();
  }

  /** Resolve a font family against a fallback chain; a missing family must not break the bar. */
  public static string PickFont(string preferred, string[] chain) {
    string[] candidates = new string[chain.Length + 1];
    candidates[0] = preferred;
    for (int i = 0; i < chain.Length; i++) { candidates[i + 1] = chain[i]; }
    for (int i = 0; i < candidates.Length; i++) {
      string c = candidates[i];
      if (c == null || c.Length == 0) { continue; }
      try {
        FontFamily ff = new FontFamily(c);
        string resolved = ff.Name;
        ff.Dispose();
        if (resolved.Length > 0) { return c; }
      } catch { }
    }
    return "Segoe UI";
  }
  public static void RestoreSystemCursors() {
    SystemParametersInfo(0x0057, 0, IntPtr.Zero, 0x0001 | 0x0002);
  }

}

/**
 * Full-screen layer. Two modes:
 *   edge - clear in the middle, about 8% darkening only near the borders (default)
 *   full - uniform light dim
 * A hairline frame is drawn in both modes.
 */
public class DimLayer : Form {
  private Bitmap surface;
  private readonly float scale;
  private readonly string mode;

  public DimLayer(Rectangle bounds, float dpiScale, string dimMode) {
    scale = dpiScale;
    mode = dimMode;
    FormBorderStyle = FormBorderStyle.None;
    ShowInTaskbar = false;
    TopMost = true;
    StartPosition = FormStartPosition.Manual;
    Bounds = bounds;
    surface = new Bitmap(Math.Max(1, bounds.Width), Math.Max(1, bounds.Height), PixelFormat.Format32bppArgb);
    Render();
  }

  protected override bool ShowWithoutActivation { get { return true; } }
  protected override CreateParams CreateParams {
    get {
      CreateParams cp = base.CreateParams;
      cp.ExStyle |= 0x00080000;
      cp.ExStyle |= 0x00000020;
      cp.ExStyle |= 0x08000000;
      return cp;
    }
  }

  void Render() {
    using (Graphics g = Graphics.FromImage(surface)) {
      g.SmoothingMode = SmoothingMode.AntiAlias;
      g.Clear(Color.Transparent);
      Rectangle r = new Rectangle(0, 0, surface.Width, surface.Height);

      if (mode == "full") {
        using (SolidBrush b = new SolidBrush(Color.FromArgb(38, 3, 6, 14))) {
          g.FillRectangle(b, r);
        }
      } else if (mode != "none") {
        // radial falloff: fully transparent center, ~8% at the outer edge
        RectangleF wide = new RectangleF(-r.Width * 0.12f, -r.Height * 0.12f, r.Width * 1.24f, r.Height * 1.24f);
        using (GraphicsPath path = new GraphicsPath()) {
          path.AddEllipse(wide);
          using (PathGradientBrush pg = new PathGradientBrush(path)) {
            pg.CenterPoint = new PointF(r.Width / 2f, r.Height * 0.48f);
            pg.CenterColor = Color.FromArgb(0, 3, 6, 14);
            Color[] surround = new Color[path.PointCount];
            for (int i = 0; i < surround.Length; i++) { surround[i] = Color.FromArgb(22, 3, 6, 14); }
            pg.SurroundColors = surround;
            g.FillPath(pg, path);
          }
        }
      }

      if (mode != "none") {
        RectangleF frame = new RectangleF(6f * scale, 6f * scale, r.Width - 12f * scale, r.Height - 12f * scale);
        using (GraphicsPath fp = OverlayNative.RoundedRect(frame, 14f * scale))
        using (Pen pen = new Pen(Color.FromArgb(46, 45, 212, 191), Math.Max(1f, 1.1f * scale))) {
          g.DrawPath(pen, fp);
        }
      }
    }
  }

  public void Present() {
    OverlayNative.Present(Handle, surface, Left, Top);
  }
}

/** Blue top status bar: a single status line, no key hints. */
public class TopBarLayer : Form {
  private Bitmap surface;
  private readonly string title;
  private readonly float scale;
  private readonly float padY = 12f;
  private readonly float padX = 22f;
  private readonly float radius = 12f;
  private readonly float shadow = 5f;

  private readonly string fontName;
  private readonly float fontSize;
  public TopBarLayer(float dpiScale, string title, string fontName, float fontSize) {
    this.fontName = fontName;
    this.fontSize = fontSize;
    this.scale = dpiScale;
    this.title = title;

    FormBorderStyle = FormBorderStyle.None;
    ShowInTaskbar = false;
    TopMost = true;
    StartPosition = FormStartPosition.Manual;

    // Size the bar from the real glyph ink box, not the padded layout box.
    RectangleF ink = InkBox();
    Width = (int)Math.Ceiling(ink.Width + (padX * 2f + shadow * 2f) * scale);
    Height = (int)Math.Ceiling(ink.Height + (padY * 2f + shadow * 2f) * scale);
    surface = new Bitmap(Math.Max(1, Width), Math.Max(1, Height), PixelFormat.Format32bppArgb);
    surface.SetResolution(96f * scale, 96f * scale);
  }

  protected override bool ShowWithoutActivation { get { return true; } }
  protected override CreateParams CreateParams {
    get {
      CreateParams cp = base.CreateParams;
      cp.ExStyle |= 0x00080000;
      cp.ExStyle |= 0x00000020;
      cp.ExStyle |= 0x08000000;
      return cp;
    }
  }

  float EmSize() { return fontSize * (96f * scale) / 72f; }
  RectangleF InkBox() {
    using (Font f1 = TitleFont())
    using (GraphicsPath tp = new GraphicsPath()) {
      tp.AddString(title, f1.FontFamily, (int)f1.Style, EmSize(), new PointF(0f, 0f), StringFormat.GenericTypographic);
      return tp.GetBounds();
    }
  }
  Font TitleFont() { return new Font(fontName, fontSize, FontStyle.Regular, GraphicsUnit.Point); }
  Font HintFont() { return new Font("Microsoft YaHei UI", 11f, FontStyle.Regular, GraphicsUnit.Point); }
  Font KeyFont() { return new Font("Segoe UI", 10.5f, FontStyle.Bold, GraphicsUnit.Point); }
  static StringFormat Tight() {
    StringFormat sf = (StringFormat)StringFormat.GenericTypographic.Clone();
    sf.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap;
    return sf;
  }

  public void Render() {
    float s = scale;
    using (Graphics g = Graphics.FromImage(surface)) {
      g.SmoothingMode = SmoothingMode.AntiAlias;
      g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
      g.Clear(Color.Transparent);

      RectangleF body = new RectangleF(shadow * s, shadow * s, Width - shadow * 2f * s, Height - shadow * 2f * s);

      // drop shadow
      for (int i = 10; i >= 1; i--) {
        RectangleF sr = body;
        sr.Inflate(i * s * 0.8f, i * s * 0.8f);
        using (GraphicsPath sp = OverlayNative.RoundedRect(sr, radius * s + i * s))
        using (SolidBrush sb = new SolidBrush(Color.FromArgb(Math.Min(4 + (10 - i) * 2, 22), 2, 6, 20))) {
          g.FillPath(sb, sp);
        }
      }

      using (GraphicsPath path = OverlayNative.RoundedRect(body, radius * s)) {
        using (SolidBrush fill = new SolidBrush(Color.FromArgb(244, 0, 118, 205))) {
          g.FillPath(fill, path);
        }
        using (Pen edge = new Pen(Color.FromArgb(70, 255, 255, 255), Math.Max(1f, 1f * s))) {
          g.DrawPath(edge, path);
        }
      }

      float x = body.X + padX * s;
      float midY = body.Y + body.Height / 2f;

      // Draw with real text rendering (ClearType) so thin strokes stay solid;
      // the glyph path is only used to measure the ink box for exact centering.
      using (Font f1 = TitleFont())
      using (StringFormat sf = Tight()) {
        RectangleF ink = InkBox();
        PointF origin = new PointF(
          body.X + (body.Width - ink.Width) / 2f - ink.X,
          body.Y + (body.Height - ink.Height) / 2f - ink.Y);
        using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 246, 251, 255))) {
          g.DrawString(title, f1, b, origin, sf);
        }
      }
    }
    OverlayNative.Present(Handle, surface, Left, Top);
  }

  public void PlaceCentered(int screenLeft, int screenTop, int screenWidth, float dpiScale) {
    int x = screenLeft + (screenWidth - Width) / 2;
    // shadow padding pushes the visible edge down; compensate so it sits 5px from the top
    int y = screenTop + (int)Math.Round(5f * dpiScale) - (int)Math.Round(shadow * dpiScale);
    Location = new Point(x, y);
    Render();
  }
}

/** Bottom-left action log: the last few operations, dimmed and compact. */
public class LogLayer : Form {
  private Bitmap surface;
  private readonly float scale;
  private readonly float padX = 13f;
  private readonly float padY = 12f;
  private readonly float lineH = 19f;
  private readonly float radius = 12f;
  private readonly float shadow = 12f;
  private readonly float accentW = 3f;
  private string[] lines = new string[0];
  private readonly string header;

  public LogLayer(float dpiScale, string title) {
    scale = dpiScale;
    header = title;
    FormBorderStyle = FormBorderStyle.None;
    ShowInTaskbar = false;
    TopMost = true;
    StartPosition = FormStartPosition.Manual;
    surface = new Bitmap(1, 1, PixelFormat.Format32bppArgb);
  }

  protected override bool ShowWithoutActivation { get { return true; } }
  protected override CreateParams CreateParams {
    get {
      CreateParams cp = base.CreateParams;
      cp.ExStyle |= 0x00080000;
      cp.ExStyle |= 0x00000020;
      cp.ExStyle |= 0x08000000;
      return cp;
    }
  }

  static StringFormat Tight() {
    StringFormat sf = (StringFormat)StringFormat.GenericTypographic.Clone();
    sf.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap;
    return sf;
  }
  Font HeaderFont() { return new Font("Microsoft YaHei UI", 9f, FontStyle.Bold, GraphicsUnit.Point); }
  Font LineFont() { return new Font("Microsoft YaHei UI", 10f, FontStyle.Regular, GraphicsUnit.Point); }

  public void SetLines(string[] next) {
    string key = string.Join("\n", next);
    string old = string.Join("\n", lines);
    lines = next;
    if (key == old && Width > 1) return;
    Relayout();
  }

  void Relayout() {
    float s = scale;
    float maxW = 0f;
    using (Bitmap probe = new Bitmap(1, 1)) {
      probe.SetResolution(96f * s, 96f * s);
      using (Graphics g = Graphics.FromImage(probe)) {
        using (Font f = HeaderFont()) using (StringFormat sf = Tight()) { maxW = Math.Max(maxW, g.MeasureString(header, f, int.MaxValue, sf).Width); }
        using (Font f = LineFont()) using (StringFormat sf = Tight()) {
          foreach (string line in lines) { maxW = Math.Max(maxW, g.MeasureString(line, f, int.MaxValue, sf).Width); }
        }
      }
    }
    int rows = Math.Max(1, lines.Length);
    float contentW = padX * 2f + accentW + 10f + maxW + 6f;
    float contentH = padY * 2f + 16f + 6f + rows * lineH;
    Surface(contentW, contentH);
    Render();
  }

  void Surface(float contentW, float contentH) {
    float s = scale;
    int w = (int)Math.Ceiling(contentW * s + shadow * 2f * s);
    int h = (int)Math.Ceiling(contentH * s + shadow * 2f * s);
    if (surface != null) surface.Dispose();
    surface = new Bitmap(Math.Max(1, w), Math.Max(1, h), PixelFormat.Format32bppArgb);
    surface.SetResolution(96f * s, 96f * s);
    Width = w;
    Height = h;
  }

  public void Render() {
    if (surface == null) return;
    float s = scale;
    using (Graphics g = Graphics.FromImage(surface)) {
      g.SmoothingMode = SmoothingMode.AntiAlias;
      g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
      g.Clear(Color.Transparent);

      RectangleF body = new RectangleF(shadow * s, shadow * s, Width - shadow * 2f * s, Height - shadow * 2f * s);
      for (int i = 8; i >= 1; i--) {
        RectangleF sr = body;
        sr.Inflate(i * s * 0.8f, i * s * 0.8f);
        using (GraphicsPath sp = OverlayNative.RoundedRect(sr, radius * s + i * s))
        using (SolidBrush sb = new SolidBrush(Color.FromArgb(Math.Min(3 + (8 - i) * 2, 18), 2, 6, 20))) {
          g.FillPath(sb, sp);
        }
      }

      using (GraphicsPath path = OverlayNative.RoundedRect(body, radius * s)) {
        using (SolidBrush fill = new SolidBrush(Color.FromArgb(92, 10, 16, 30))) {
          g.FillPath(fill, path);
        }
        using (Pen edge = new Pen(Color.FromArgb(40, 148, 163, 184), Math.Max(1f, 1f * s))) {
          g.DrawPath(edge, path);
        }
      }

      // left accent bar
      RectangleF accent = new RectangleF(body.X + 6f * s, body.Y + 9f * s, accentW * s, body.Height - 18f * s);
      using (GraphicsPath ap = OverlayNative.RoundedRect(accent, accentW * s / 2f))
      using (SolidBrush ab = new SolidBrush(Color.FromArgb(160, 56, 189, 248))) {
        g.FillPath(ab, ap);
      }

      float x = body.X + 6f * s + accentW * s + 10f * s;
      float y = body.Y + padY * s;
      using (Font hf = HeaderFont())
      using (StringFormat sf = Tight())
      using (SolidBrush hb = new SolidBrush(Color.FromArgb(190, 125, 211, 252))) {
        g.DrawString(header, hf, hb, new PointF(x, y), sf);
      }
      y += 16f * s + 6f * s;
      using (Font lf = LineFont())
      using (StringFormat sf = Tight()) {
        foreach (string line in lines) {
          using (SolidBrush lb = new SolidBrush(Color.FromArgb(242, 226, 232, 240))) {
            g.DrawString(line, lf, lb, new PointF(x, y), sf);
          }
          y += lineH * s;
        }
      }
    }
    OverlayNative.Present(Handle, surface, Left, Top);
  }

  public void PlaceAt(int screenLeft, int screenTop, int screenHeight, float dpiScale) {
    int x = screenLeft + (int)Math.Round(18f * dpiScale);
    int y = screenTop + screenHeight - Height - (int)Math.Round(72f * dpiScale);
    Location = new Point(x, y);
    Render();
  }
}

// ============================================================================
// GENERATED BLOCK - do not edit here.
// Source of truth: cua-probe/ShardCursor2.cs, embedded by cua-probe/sync_cursor.ps1.
// GemCursor draws the shard pointer used for OCR_NORMAL and OCR_HAND.
// ============================================================================

// Brilliant-blue gem shard cursor. Silhouette measured from the Codex reference,
// normalised to h = apex -> bottom point:
//
//        A (0,0)  apex / hotspot
//          \  .  B (0.875, 0.536)  long right point
//           \ .
//            P (0.328, 0.445)  inner four-face vertex
//             \   \  N (0.513, 0.653)  concave notch -> this is what makes it a shard
//              \   \ /
//               C (0.313, 1.000)  bottom needle
//
// Outline: A -> B -> N -> C (concave at N). Four facets, all meeting at P:
//   f1 left ice face   (A, P, C)
//   f2 top hero face   (A, B, P)
//   f3 dark right face (P, B, N)
//   f4 bottom glow     (P, N, C)
public static class GemCursor
{
    const float AX = 0f, AY = 0f;
    const float BX = 0.875f, BY = 0.536f;
    const float NX = 0.415f, NY = 0.590f;
    const float CX = 0.313f, CY = 1.000f;
    const float PX = 0.328f, PY = 0.445f;

    public static Bitmap Render(float scale, out int hotspot)
    {
        if (scale <= 0f) scale = 1f;
        float h = 34f * scale;

        int margin = (int)Math.Ceiling(h * 0.56f);
        int side = (int)Math.Ceiling(h + margin * 2f);
        if ((side & 1) != 0) side += 1;
        int half = side / 2;
        hotspot = half;

        PointF A = new PointF(half + AX * h, half + AY * h);
        PointF B = new PointF(half + BX * h, half + BY * h);
        PointF N = new PointF(half + NX * h, half + NY * h);
        PointF C = new PointF(half + CX * h, half + CY * h);
        PointF P = new PointF(half + PX * h, half + PY * h);

        Bitmap bmp = new Bitmap(side, side, PixelFormat.Format32bppArgb);

        GraphicsPath outer = new GraphicsPath();
        outer.AddPolygon(new PointF[] { A, B, N, C });

        DrawHalo(bmp, outer, h);

        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.CompositingMode = CompositingMode.SourceOver;

            using (SolidBrush baseB = new SolidBrush(Color.FromArgb(255, 2, 8, 36)))
                g.FillPath(baseB, outer);

            GraphicsPath f1 = Poly(new PointF[] { A, P, C });
            FillGrad(g, f1, A, C, new Color[] {
                Color.FromArgb(255, 248, 253, 255),
                Color.FromArgb(255, 214, 240, 255),
                Color.FromArgb(255, 152, 202, 255),
                Color.FromArgb(255, 66, 146, 240) },
                new float[] { 0f, 0.24f, 0.68f, 1f });

            GraphicsPath f2 = Poly(new PointF[] { A, B, P });
            FillGrad(g, f2, A, B, new Color[] {
                Color.FromArgb(255, 246, 252, 255),
                Color.FromArgb(255, 96, 198, 255),
                Color.FromArgb(255, 6, 122, 255),
                Color.FromArgb(255, 3, 58, 196) },
                new float[] { 0f, 0.16f, 0.60f, 1f });

            GraphicsPath f3 = Poly(new PointF[] { P, B, N });
            FillGrad(g, f3, P, Lerp(B, N, 0.5f), new Color[] {
                Color.FromArgb(255, 8, 20, 68),
                Color.FromArgb(255, 14, 56, 156),
                Color.FromArgb(255, 26, 104, 224),
                Color.FromArgb(255, 96, 192, 255) },
                new float[] { 0f, 0.40f, 0.80f, 1f });

            GraphicsPath f4 = Poly(new PointF[] { P, N, C });
            FillGrad(g, f4, P, C, new Color[] {
                Color.FromArgb(255, 2, 18, 66),
                Color.FromArgb(255, 10, 84, 198),
                Color.FromArgb(255, 72, 176, 255),
                Color.FromArgb(255, 226, 250, 255) },
                new float[] { 0f, 0.42f, 0.78f, 1f });

            // caustics, tight and clipped
            Clip(g, f3, delegate(Graphics gg) {
                DrawPool(gg, B.X, B.Y, 0.22f * h, Color.FromArgb(150, 190, 240, 255), Color.FromArgb(0, 12, 100, 235));
                DrawPool(gg, N.X, N.Y, 0.20f * h, Color.FromArgb(120, 150, 220, 255), Color.FromArgb(0, 8, 60, 190));
            });
            Clip(g, f2, delegate(Graphics gg) {
                DrawPool(gg, B.X, B.Y, 0.24f * h, Color.FromArgb(165, 214, 248, 255), Color.FromArgb(0, 14, 110, 240));
            });
            Clip(g, f1, delegate(Graphics gg) {
                DrawPool(gg, Lerp(A, C, 0.30f).X, Lerp(A, C, 0.30f).Y, 0.26f * h, Color.FromArgb(130, 240, 253, 255), Color.FromArgb(0, 60, 160, 250));
            });
            Clip(g, f4, delegate(Graphics gg) {
                DrawPool(gg, C.X, C.Y, 0.24f * h, Color.FromArgb(215, 232, 252, 255), Color.FromArgb(0, 30, 140, 255));
            });

            // ---- outer rims: bright on the two edges leaving the apex, softer on the notch ----
            float rimW = Math.Max(0.9f, 0.042f * h);
            DrawFadeLine(g, A, B, rimW, Color.FromArgb(255, 255, 255, 255), Color.FromArgb(150, 176, 232, 255));
            DrawFadeLine(g, A, C, rimW, Color.FromArgb(255, 255, 255, 255), Color.FromArgb(130, 160, 224, 255));
            DrawFadeLine(g, B, N, Math.Max(0.9f, 0.038f * h), Color.FromArgb(235, 226, 246, 255), Color.FromArgb(190, 170, 224, 255));
            DrawFadeLine(g, N, C, Math.Max(0.9f, 0.036f * h), Color.FromArgb(215, 214, 248, 255), Color.FromArgb(165, 176, 236, 255));

            // ---- interior seams: luminous creases radiating from P ----
            DrawFadeLine(g, A, P, Math.Max(0.8f, 0.020f * h), Color.FromArgb(210, 255, 255, 255), Color.FromArgb(70, 120, 200, 255));
            DrawFadeLine(g, P, B, Math.Max(0.7f, 0.016f * h), Color.FromArgb(170, 214, 248, 255), Color.FromArgb(40, 70, 170, 250));
            DrawFadeLine(g, P, N, Math.Max(0.7f, 0.015f * h), Color.FromArgb(160, 208, 246, 255), Color.FromArgb(35, 60, 160, 245));
            DrawFadeLine(g, P, C, Math.Max(0.6f, 0.013f * h), Color.FromArgb(140, 200, 244, 255), Color.FromArgb(30, 50, 150, 240));

            // ---- apex bead, clipped ----
            GraphicsState sa = g.Save();
            g.SetClip(outer, CombineMode.Intersect);
            DrawPool(g, Lerp(A, P, 0.12f).X, Lerp(A, P, 0.12f).Y, 0.11f * h,
                Color.FromArgb(160, 255, 255, 255), Color.FromArgb(0, 140, 220, 255));
            g.Restore(sa);

            f1.Dispose(); f2.Dispose(); f3.Dispose(); f4.Dispose();
        }

        outer.Dispose();
        return bmp;
    }

    static GraphicsPath Poly(PointF[] pts)
    {
        GraphicsPath p = new GraphicsPath();
        p.AddPolygon(pts);
        return p;
    }

    static void Clip(Graphics g, GraphicsPath path, Action<Graphics> draw)
    {
        GraphicsState s = g.Save();
        g.SetClip(path, CombineMode.Intersect);
        draw(g);
        g.Restore(s);
    }

    static void FillGrad(Graphics g, GraphicsPath path, PointF p0, PointF p1, Color[] cols, float[] pos)
    {
        using (LinearGradientBrush br = new LinearGradientBrush(p0, p1, cols[0], cols[cols.Length - 1]))
        {
            ColorBlend cb = new ColorBlend();
            cb.Colors = cols;
            cb.Positions = pos;
            br.InterpolationColors = cb;
            br.WrapMode = WrapMode.TileFlipXY;
            g.FillPath(br, path);
        }
    }

    static void DrawFadeLine(Graphics g, PointF p0, PointF p1, float w, Color c0, Color c1)
    {
        using (LinearGradientBrush br = new LinearGradientBrush(p0, p1, c0, c1))
        {
            br.WrapMode = WrapMode.TileFlipXY;
            using (Pen pen = new Pen(br, w))
            {
                pen.StartCap = LineCap.Flat;
                pen.EndCap = LineCap.Flat;
                pen.LineJoin = LineJoin.Miter;
                g.DrawLine(pen, p0, p1);
            }
        }
    }

    static void DrawPool(Graphics g, float cx, float cy, float r, Color center, Color edge)
    {
        if (r < 1f) return;
        using (GraphicsPath gp = new GraphicsPath())
        {
            gp.AddEllipse(cx - r, cy - r, 2f * r, 2f * r);
            using (PathGradientBrush pb = new PathGradientBrush(gp))
            {
                pb.CenterPoint = new PointF(cx, cy);
                pb.CenterColor = center;
                pb.SurroundColors = new Color[] { edge };
                g.FillPath(pb, gp);
            }
        }
    }

    static PointF Lerp(PointF a, PointF b, float t)
    {
        return new PointF(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t);
    }

    static float[] Blur(float[] src, int n, float sigma)
    {
        int radius = (int)Math.Ceiling(3f * sigma);
        if (radius < 1) radius = 1;
        int len = radius * 2 + 1;
        float[] k = new float[len];
        double sum = 0;
        for (int i = -radius; i <= radius; i++) { double v = Math.Exp(-(i * i) / (2.0 * sigma * sigma)); k[i + radius] = (float)v; sum += v; }
        for (int i = 0; i < len; i++) k[i] = (float)(k[i] / sum);

        float[] tmp = new float[n * n];
        float[] dst = new float[n * n];
        for (int y = 0; y < n; y++)
            for (int x = 0; x < n; x++)
            {
                float acc = 0;
                for (int t = -radius; t <= radius; t++) { int xx = x + t; if (xx < 0) xx = 0; if (xx >= n) xx = n - 1; acc += src[y * n + xx] * k[t + radius]; }
                tmp[y * n + x] = acc;
            }
        for (int y = 0; y < n; y++)
            for (int x = 0; x < n; x++)
            {
                float acc = 0;
                for (int t = -radius; t <= radius; t++) { int yy = y + t; if (yy < 0) yy = 0; if (yy >= n) yy = n - 1; acc += tmp[yy * n + x] * k[t + radius]; }
                dst[y * n + x] = acc;
            }
        return dst;
    }

    static float OutsidePeak(float[] src, float[] blurred, int n)
    {
        float peak = 0f;
        for (int i = 0; i < n * n; i++)
            if (src[i] < 0.02f && blurred[i] > peak) peak = blurred[i];
        return peak > 0.0001f ? peak : 0.0001f;
    }

    static void DrawHalo(Bitmap bmp, GraphicsPath outer, float h)
    {
        int n = bmp.Width;
        Bitmap mask = new Bitmap(n, n, PixelFormat.Format32bppArgb);
        using (Graphics mg = Graphics.FromImage(mask))
        {
            mg.Clear(Color.Transparent);
            mg.SmoothingMode = SmoothingMode.AntiAlias;
            mg.FillPath(Brushes.White, outer);
        }

        float[] src = new float[n * n];
        BitmapData md = mask.LockBits(new Rectangle(0, 0, n, n), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try
        {
            int stride = Math.Abs(md.Stride);
            byte[] raw = new byte[stride * n];
            Marshal.Copy(md.Scan0, raw, 0, raw.Length);
            for (int y = 0; y < n; y++)
                for (int x = 0; x < n; x++)
                    src[y * n + x] = raw[y * stride + x * 4 + 3] / 255f;
        }
        finally { mask.UnlockBits(md); }
        mask.Dispose();

        // two-layer starlight glow: a tight bright rim of light hugging the shard,
        // plus a wide diffused outer bloom. Additive, then capped.
        float[] tight = Blur(src, n, Math.Max(1.0f, 0.085f * h));
        float[] wide = Blur(src, n, Math.Max(1.5f, 0.280f * h));
        float pt = OutsidePeak(src, tight, n);
        float pw = OutsidePeak(src, wide, n);
        const float cap = 0.52f;

        float[] dst = new float[n * n];
        for (int i = 0; i < n * n; i++)
        {
            float a = tight[i] * (0.34f / pt) + wide[i] * (0.26f / pw);
            if (a > cap) a = cap;
            dst[i] = a;
        }
        float k2 = 1f;

        BitmapData od = bmp.LockBits(new Rectangle(0, 0, n, n), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        try
        {
            int stride = Math.Abs(od.Stride);
            byte[] raw = new byte[stride * n];
            for (int y = 0; y < n; y++)
                for (int x = 0; x < n; x++)
                {
                    float a = dst[y * n + x] * k2;
                    if (a > cap) a = cap;
                    if (a <= 0f) continue;
                    int ab = (int)Math.Round(a * 255f);
                    float t = a / cap;
                    byte r = (byte)(52 + (176 - 52) * t);
                    byte gg = (byte)(148 + (232 - 148) * t);
                    int p = y * stride + x * 4;
                    raw[p + 0] = 255;
                    raw[p + 1] = gg;
                    raw[p + 2] = r;
                    raw[p + 3] = (byte)ab;
                }
            Marshal.Copy(raw, 0, od.Scan0, raw.Length);
        }
        finally { bmp.UnlockBits(od); }
    }
}



"@

try { [void][OverlayNative]::SetProcessDpiAwareness(2) } catch { }

$virtual = [System.Windows.Forms.SystemInformation]::VirtualScreen
$primary = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$dpiScale = 1.0
try {
  $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
  $dpiScale = $g.DpiX / 96.0
  $g.Dispose()
} catch { }

$dim = New-Object DimLayer($virtual, $dpiScale, $DimMode)
$dim.Show()
$dim.Present()

$fontChain = @('KaiTi', 'Microsoft YaHei UI', 'Microsoft YaHei', 'Segoe UI')
$resolvedFont = [OverlayNative]::PickFont($FontName, $fontChain)
$bar = New-Object TopBarLayer($dpiScale, $Label, $resolvedFont, [float]$FontSize)
$bar.PlaceCentered($virtual.X, $virtual.Y, $virtual.Width, $dpiScale)
$bar.Show()
$bar.Render()

$log = New-Object LogLayer($dpiScale, 'ACTION LOG')
$log.Show()
$log.SetLines(@())
$log.PlaceAt($virtual.X, $virtual.Y, $virtual.Height, $dpiScale)

[void][OverlayNative]::RestoreSystemCursors()
$script:shardIcon = [IntPtr]::Zero
if ($CursorFx -eq 'on') {
  try {
    $hotspot = 0
    $shardBmp = [GemCursor]::Render([single]$dpiScale, [ref]$hotspot)
    if ($env:DSH_CUA_CURSOR_PNG) {
      try { $shardBmp.Save($env:DSH_CUA_CURSOR_PNG, [System.Drawing.Imaging.ImageFormat]::Png) } catch { }
    }
    $script:shardIcon = [OverlayNative]::BuildIcon($shardBmp, $hotspot, $hotspot)
    $shardBmp.Dispose()
  } catch {
    $script:shardIcon = [IntPtr]::Zero
  }
}
Register-EngineEvent -SourceIdentifier PowerShell.Exiting -SupportEvent -Action {
  [void][OverlayNative]::RestoreSystemCursors()
} | Out-Null

if ($env:DSH_CUA_OVERLAY_CAPTURABLE -ne '1') {
  [void][OverlayNative]::SetWindowDisplayAffinity($dim.Handle, 0x11)
  [void][OverlayNative]::SetWindowDisplayAffinity($bar.Handle, 0x11)
  [void][OverlayNative]::SetWindowDisplayAffinity($log.Handle, 0x11)
}

$script:lastActive = $false
$script:lastSeq = -1
$script:hasLog = $false

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 120
$timer.Add_Tick({
  $payload = $null
  try {
    $raw = [System.IO.File]::ReadAllText($StateFile)
    if ($raw.Trim().Length -gt 0) { $payload = $raw | ConvertFrom-Json }
  } catch {
    $payload = $null
  }

  $now = [DateTime]::UtcNow
  $stamp = $null
  if ($null -ne $payload -and $null -ne $payload.ts) {
    $stamp = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$payload.ts).UtcDateTime
  } else {
    try { $stamp = (Get-Item -LiteralPath $StateFile -ErrorAction Stop).LastWriteTimeUtc } catch { $stamp = $null }
  }
  if ($null -eq $stamp) { $age = 1000000 } else { $age = ($now - $stamp).TotalMilliseconds }

  $active = $age -lt 6000
  if ($active -ne $script:lastActive) {
    $script:lastActive = $active
    if ($active) {
      $dim.Show(); $dim.TopMost = $true
      $bar.Show(); $bar.TopMost = $true
      $log.Show(); $log.TopMost = $true
      if ($script:shardIcon -ne [IntPtr]::Zero) { [void][OverlayNative]::ApplySystemCursor($script:shardIcon) }
    } else {
      $dim.Hide(); $bar.Hide(); $log.Hide()
      if ($CursorFx -eq 'on') { [void][OverlayNative]::RestoreSystemCursors() }
    }
  }

  if ($active -and $null -ne $payload -and $null -ne $payload.log) {
    $entries = @()
    foreach ($entry in $payload.log) { $entries += [string]$entry }
    if ($entries.Count -gt 0) {
      $log.SetLines($entries)
      if (-not $script:hasLog) {
        $script:hasLog = $true
        $log.PlaceAt($virtual.X, $virtual.Y, $virtual.Height, $dpiScale)
        $log.Show(); $log.TopMost = $true
      }
    }
  }

  if ($age -gt 120000) {
    $timer.Stop()
    [void][OverlayNative]::RestoreSystemCursors()
    $dim.Close(); $bar.Close(); $log.Close()
    [System.Windows.Forms.Application]::Exit()
  }
})
$timer.Start()

$dim.Hide(); $bar.Hide(); $log.Hide()

[System.Windows.Forms.Application]::Run()





















