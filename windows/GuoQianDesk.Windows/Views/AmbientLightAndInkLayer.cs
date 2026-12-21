using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// 「晴窗竹影」实时斜阳窗棂、微风摇曳竹叶虚影与二十四节气前景微粒大气层（DirectX DrawingContext 原生硬件矢量合成）。
    /// - 窗口隐藏、卸载、处于「静谧微光」或系统关闭客户端动画时自动停表，保持后台 0% CPU/GPU 开销；
    /// - 首帧静态几何亦完整绘制斜阳窗格、竹影与当令节气微粒，确保 2x Retina 离屏快照同样呈现丰富光影层次。
    /// </summary>
    public sealed class WindowSunlightAtmosphereControl : FrameworkElement
    {
        private readonly OrchardPalette _palette;
        private readonly WorkspaceCoordinator.ThemeStyle _themeStyle;
        private readonly WorkspaceCoordinator.AmbientVisualIntensity _intensity;
        private readonly SeasonalSealEngine.AtmosphericParticleKind _particleKind;
        private readonly TimeZoneInfo _timeZone;
        private readonly bool _animateLoop;
        private DispatcherTimer? _frameTimer;
        private double _timeSeconds = 1.35;

        public WindowSunlightAtmosphereControl(
            OrchardPalette palette,
            WorkspaceCoordinator.ThemeStyle themeStyle,
            WorkspaceCoordinator.AmbientVisualIntensity intensity,
            SeasonalSealEngine.AtmosphericParticleKind particleKind,
            TimeZoneInfo timeZone,
            bool animateLoop = true)
        {
            _palette = palette;
            _themeStyle = themeStyle;
            _intensity = intensity;
            _particleKind = particleKind;
            _timeZone = timeZone;
            _animateLoop = animateLoop && !OrchardTheme.ReduceMotion && intensity == WorkspaceCoordinator.AmbientVisualIntensity.Full;
            IsHitTestVisible = false;
            ClipToBounds = true;

            if (_animateLoop)
            {
                Loaded += OnControlLoaded;
                Unloaded += OnControlUnloaded;
                IsVisibleChanged += (_, _) => SyncTimerState();
            }
        }

        private void OnControlLoaded(object sender, RoutedEventArgs e)
        {
            if (_frameTimer == null)
            {
                _frameTimer = new DispatcherTimer(DispatcherPriority.Render)
                {
                    Interval = TimeSpan.FromMilliseconds(42) // 24 FPS 低功耗丝滑微风步进
                };
                _frameTimer.Tick += (_, _) =>
                {
                    if (!IsVisible || !IsLoaded)
                    {
                        _frameTimer?.Stop();
                        return;
                    }
                    _timeSeconds += 0.042;
                    InvalidateVisual();
                };
            }
            SyncTimerState();
        }

        private void OnControlUnloaded(object sender, RoutedEventArgs e)
        {
            _frameTimer?.Stop();
        }

        private void SyncTimerState()
        {
            if (_frameTimer == null) return;
            if (IsVisible && IsLoaded && _animateLoop)
                _frameTimer.Start();
            else
                _frameTimer.Stop();
        }

        protected override void OnRender(DrawingContext dc)
        {
            double w = ActualWidth;
            double h = ActualHeight;
            if (w <= 20 || h <= 20) return;

            var wp = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, _timeZone);
            double hourFloat = wp.Hour + wp.Minute / 60.0;

            DrawWindowLatticeBeams(dc, w, h, hourFloat);
            if (_intensity == WorkspaceCoordinator.AmbientVisualIntensity.Full)
            {
                DrawSwayingBambooShadows(dc, w, h, _timeSeconds, hourFloat);
                DrawSeasonalParticles(dc, w, h, _timeSeconds);
            }
        }

        private void DrawWindowLatticeBeams(DrawingContext dc, double w, double h, double hourFloat)
        {
            double dayProgress = Math.Clamp((hourFloat - 7.0) / 12.0, 0.0, 1.0);
            double slantX = (0.28 + dayProgress * 0.34) * w;

            Color beamCol;
            Color mullionCol;
            bool isFull = _intensity == WorkspaceCoordinator.AmbientVisualIntensity.Full;

            if (_themeStyle == WorkspaceCoordinator.ThemeStyle.EmberNight)
            {
                beamCol = OrchardTheme.Hex("#EF7A63", isFull ? 0.078 : 0.04);
                mullionCol = OrchardTheme.WithAlpha(Colors.Black, 0.085);
            }
            else if (_themeStyle == WorkspaceCoordinator.ThemeStyle.MorningGlass)
            {
                beamCol = OrchardTheme.WithAlpha(Colors.White, isFull ? 0.16 : 0.08);
                mullionCol = OrchardTheme.Hex("#5C6E66", 0.032);
            }
            else
            {
                beamCol = OrchardTheme.Hex("#FFEAB8", isFull ? 0.15 : 0.075);
                mullionCol = OrchardTheme.Hex("#7D6C55", 0.035);
            }

            var mullionPen = new Pen(OrchardTheme.Brush(mullionCol), 5.0);

            for (int i = 0; i < 3; i++)
            {
                double startX = -w * 0.08 + i * (w * 0.33);
                double beamW = w * 0.19;

                var sg = new StreamGeometry();
                using (var ctx = sg.Open())
                {
                    ctx.BeginFigure(new Point(startX, 0), isFilled: true, isClosed: true);
                    ctx.LineTo(new Point(startX + beamW, 0), isStroked: false, isSmoothJoin: false);
                    ctx.LineTo(new Point(startX + beamW + slantX, h), isStroked: false, isSmoothJoin: false);
                    ctx.LineTo(new Point(startX + slantX, h), isStroked: false, isSmoothJoin: false);
                }
                sg.Freeze();

                var grad = new LinearGradientBrush(
                    beamCol,
                    Colors.Transparent,
                    new Point(0.1, 0.0),
                    new Point(0.85, 0.92));
                grad.Freeze();
                dc.DrawGeometry(grad, null, sg);

                double crossY = h * (0.20 + i * 0.15);
                dc.DrawLine(mullionPen, new Point(0, crossY - 4), new Point(w, crossY + 12));
            }
        }

        private void DrawSwayingBambooShadows(DrawingContext dc, double w, double h, double time, double hourFloat)
        {
            Color shadowCol = _palette.IsDark
                ? OrchardTheme.Hex("#F6C85A", 0.056)
                : OrchardTheme.Hex("#3E382E", 0.052);
            var shadowBrush = OrchardTheme.Brush(shadowCol);
            var stemPen = new Pen(shadowBrush, 1.6)
            {
                StartLineCap = PenLineCap.Round,
                EndLineCap = PenLineCap.Round
            };
            stemPen.Freeze();

            double wind = Math.Sin(time * 1.05) * 0.055 + Math.Cos(time * 1.85) * 0.022;
            double shiftByHour = (hourFloat - 12.0) * 1.4;

            DrawBambooBranch(
                dc,
                new Point(w - 14 + shiftByHour, -6),
                2.28 + wind,
                Math.Min(145.0, w * 0.38),
                new[]
                {
                    (0.34, -0.46, 34.0, 7.2, 0.3),
                    (0.48,  0.38, 38.0, 7.6, 1.1),
                    (0.66, -0.52, 42.0, 8.0, 1.9),
                    (0.82,  0.30, 36.0, 6.8, 2.6),
                    (0.96, -0.18, 31.0, 6.2, 3.3)
                },
                time,
                shadowBrush,
                stemPen);

            if (h > 440)
            {
                DrawBambooBranch(
                    dc,
                    new Point(w + 6 + shiftByHour, h * 0.24),
                    2.52 - wind * 0.8,
                    112.0,
                    new[]
                    {
                        (0.42, -0.44, 32.0, 6.6, 0.8),
                        (0.70,  0.36, 35.0, 7.0, 2.0),
                        (0.94, -0.15, 28.0, 5.8, 2.9)
                    },
                    time,
                    shadowBrush,
                    stemPen);
            }
        }

        private static void DrawBambooBranch(
            DrawingContext dc,
            Point origin,
            double baseAngle,
            double length,
            (double T, double AngleOffset, double Len, double Wid, double Phase)[] leaves,
            double time,
            Brush fillBrush,
            Pen stemPen)
        {
            var endPt = new Point(
                origin.X + Math.Cos(baseAngle) * length,
                origin.Y + Math.Sin(baseAngle) * length);
            var ctrlPt = new Point(
                (origin.X + endPt.X) * 0.5 + 8.0,
                (origin.Y + endPt.Y) * 0.5 - 10.0);

            var stemGeo = new StreamGeometry();
            using (var ctx = stemGeo.Open())
            {
                ctx.BeginFigure(origin, isFilled: false, isClosed: false);
                ctx.QuadraticBezierTo(ctrlPt, endPt, isStroked: true, isSmoothJoin: true);
            }
            stemGeo.Freeze();
            dc.DrawGeometry(null, stemPen, stemGeo);

            foreach (var lf in leaves)
            {
                double u = 1.0 - lf.T;
                double px = u * u * origin.X + 2 * u * lf.T * ctrlPt.X + lf.T * lf.T * endPt.X;
                double py = u * u * origin.Y + 2 * u * lf.T * ctrlPt.Y + lf.T * lf.T * endPt.Y;
                double flutter = Math.Sin(time * 1.65 + lf.Phase) * 0.075;
                double ang = baseAngle + lf.AngleOffset + flutter;

                var tip = new Point(px + Math.Cos(ang) * lf.Len, py + Math.Sin(ang) * lf.Len);
                double nx = -Math.Sin(ang) * lf.Wid;
                double ny = Math.Cos(ang) * lf.Wid;
                var mid = new Point(px + Math.Cos(ang) * (lf.Len * 0.42), py + Math.Sin(ang) * (lf.Len * 0.42));

                var blade = new StreamGeometry();
                using (var ctx = blade.Open())
                {
                    ctx.BeginFigure(new Point(px, py), isFilled: true, isClosed: true);
                    ctx.QuadraticBezierTo(new Point(mid.X + nx, mid.Y + ny), tip, isStroked: false, isSmoothJoin: true);
                    ctx.QuadraticBezierTo(new Point(mid.X - nx * 0.85, mid.Y - ny * 0.85), new Point(px, py), isStroked: false, isSmoothJoin: true);
                }
                blade.Freeze();
                dc.DrawGeometry(fillBrush, null, blade);
            }
        }

        private void DrawSeasonalParticles(DrawingContext dc, double w, double h, double time)
        {
            if (_themeStyle == WorkspaceCoordinator.ThemeStyle.EmberNight)
            {
                for (int i = 0; i < 8; i++)
                {
                    double seed = i * 1.37;
                    double speed = 16.0 + (i % 3) * 6.5;
                    double cycleH = h + 24.0;
                    double rawY = cycleH - ((time * speed + seed * 47.0) % cycleH);
                    double normY = rawY / Math.Max(1.0, h);
                    double baseX = (0.10 + 0.80 * ((i * 0.6180339) % 1.0)) * w;
                    double px = baseX + Math.Sin(time * 1.3 + seed * 2.1) * 11.0;
                    double py = rawY - 12.0;
                    double alpha = Math.Clamp(normY * 1.35, 0.0, 1.0) * (1.0 - Math.Max(0.0, (1.0 - normY) * 0.85));
                    double r = (i % 2 == 0) ? 2.1 : 1.5;
                    Color col = (i % 2 == 0) ? OrchardTheme.Hex("#FFB85C") : OrchardTheme.Hex("#EF7A63");

                    dc.DrawEllipse(OrchardTheme.Brush(col, 0.11 * alpha), null, new Point(px, py), r * 2.8, r * 2.8);
                    dc.DrawEllipse(OrchardTheme.Brush(col, 0.48 * alpha), null, new Point(px, py), r, r);
                }
                return;
            }

            switch (_particleKind)
            {
                case SeasonalSealEngine.AtmosphericParticleKind.WinterSnow:
                    var snowPen = new Pen(OrchardTheme.HexBrush("#7F99A8", 0.25), 0.95)
                    {
                        StartLineCap = PenLineCap.Round,
                        EndLineCap = PenLineCap.Round
                    };
                    snowPen.Freeze();
                    var snowCore = OrchardTheme.Brush(Colors.White, 0.70);
                    for (int i = 0; i < 7; i++)
                    {
                        double seed = i * 1.71;
                        double speed = 13.0 + (i % 3) * 4.5;
                        double cycleH = h + 28.0;
                        double py = ((time * speed + seed * 53.0) % cycleH) - 14.0;
                        double fracX = 0.08 + 0.84 * ((i * 0.381966 + 0.13) % 1.0);
                        double px = fracX * w + Math.Sin(time * 0.9 + seed) * 10.0;
                        double r = (i % 3 == 0) ? 4.2 : 3.2;
                        double spin = time * 0.45 + seed;

                        for (int k = 0; k < 3; k++)
                        {
                            double ang = spin + k * (Math.PI / 3.0);
                            double dx = Math.Cos(ang) * r;
                            double dy = Math.Sin(ang) * r;
                            dc.DrawLine(snowPen, new Point(px - dx, py - dy), new Point(px + dx, py + dy));
                        }
                        dc.DrawEllipse(snowCore, null, new Point(px, py), 1.1, 1.1);
                    }
                    break;

                case SeasonalSealEngine.AtmosphericParticleKind.SpringPetalRain:
                    var rainPen = new Pen(OrchardTheme.HexBrush("#7D959C", 0.18), 0.9);
                    rainPen.Freeze();
                    var petalBrush = OrchardTheme.HexBrush("#E3978F", 0.22);
                    for (int i = 0; i < 6; i++)
                    {
                        double seed = i * 1.53;
                        double py = ((time * 28.0 + seed * 61.0) % (h + 30.0)) - 15.0;
                        double px = (0.12 + 0.76 * ((i * 0.47 + 0.09) % 1.0)) * w;
                        if (i % 2 == 0)
                            dc.DrawLine(rainPen, new Point(px, py), new Point(px - 4.5, py + 13.0));
                        else
                            dc.DrawEllipse(petalBrush, null, new Point(px, py), 3.2, 2.0);
                    }
                    break;

                case SeasonalSealEngine.AtmosphericParticleKind.SummerSunMote:
                    for (int i = 0; i < 8; i++)
                    {
                        double seed = i * 1.29;
                        double px = (0.12 + 0.78 * ((i * 0.618) % 1.0)) * w + Math.Sin(time * 0.7 + seed) * 9.0;
                        double py = (0.14 + 0.72 * ((i * 0.414) % 1.0)) * h + Math.Cos(time * 0.6 + seed) * 8.0;
                        double pulse = 0.5 + 0.5 * Math.Sin(time * 1.8 + seed);
                        double r = 1.6 + pulse * 1.1;
                        dc.DrawEllipse(OrchardTheme.HexBrush("#D9A129", 0.12 + 0.14 * pulse), null, new Point(px, py), r, r);
                    }
                    break;

                case SeasonalSealEngine.AtmosphericParticleKind.AutumnGinkgo:
                    var ginkgoBrush = OrchardTheme.HexBrush("#D69A28", 0.22);
                    for (int i = 0; i < 5; i++)
                    {
                        double seed = i * 1.93;
                        double py = ((time * 14.5 + seed * 57.0) % (h + 30.0)) - 15.0;
                        double px = (0.14 + 0.74 * ((i * 0.53 + 0.11) % 1.0)) * w + Math.Sin(time * 1.1 + seed) * 12.0;
                        dc.DrawEllipse(ginkgoBrush, null, new Point(px, py), 4.0, 2.6);
                    }
                    break;
            }
        }
    }

    /// <summary>
    /// 「生宣入水」18 瓣极坐标谐波有机水彩/朱砂洇染波纹层。
    /// </summary>
    public sealed class InkBloomCanvasControl : FrameworkElement
    {
        private readonly IReadOnlyList<WorkspaceCoordinator.InkBloomBurst> _bursts;
        private DispatcherTimer? _timer;

        public InkBloomCanvasControl(IReadOnlyList<WorkspaceCoordinator.InkBloomBurst> bursts)
        {
            _bursts = bursts;
            IsHitTestVisible = false;
            ClipToBounds = true;

            if (_bursts.Count > 0 && !OrchardTheme.ReduceMotion)
            {
                Loaded += (_, _) =>
                {
                    _timer = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(16) };
                    _timer.Tick += (_, _) =>
                    {
                        InvalidateVisual();
                        if (_bursts.Count == 0) _timer?.Stop();
                    };
                    _timer.Start();
                };
                Unloaded += (_, _) => _timer?.Stop();
            }
        }

        public static double PolarHarmonicRadius(double baseRadius, double angle, double phase, double progress)
        {
            double wobble = 1.0
                + 0.13 * Math.Sin(5.0 * angle + phase)
                + 0.08 * Math.Cos(9.0 * angle - phase * 1.3)
                + 0.04 * Math.Sin(13.0 * angle + progress * 4.0);
            return Math.Max(1.0, baseRadius * wobble);
        }

        protected override void OnRender(DrawingContext dc)
        {
            if (_bursts.Count == 0 || OrchardTheme.ReduceMotion) return;
            double w = ActualWidth;
            double h = ActualHeight;
            if (w <= 10 || h <= 10) return;

            var now = DateTimeOffset.UtcNow;
            foreach (var burst in _bursts)
            {
                double elapsed = (now - burst.CreatedAt).TotalSeconds;
                if (elapsed < 0 || elapsed > 0.48) continue;

                double t = Math.Clamp(elapsed / 0.45, 0.0, 1.0);
                double easeOut = 1.0 - Math.Pow(1.0 - t, 3.0);
                double cx = burst.NormX * w;
                double cy = burst.NormY * h;
                double baseR = 12.0 + 88.0 * easeOut;
                double phase = (Math.Abs(burst.Id.GetHashCode()) % 360) * (Math.PI / 180.0);
                Color inkCol = OrchardTheme.Hex(burst.ColorHex);

                var geo = new StreamGeometry();
                const int steps = 54;
                using (var ctx = geo.Open())
                {
                    for (int i = 0; i <= steps; i++)
                    {
                        double angle = (i / (double)steps) * Math.PI * 2.0;
                        double r = PolarHarmonicRadius(baseR, angle, phase, t);
                        var pt = new Point(cx + Math.Cos(angle) * r, cy + Math.Sin(angle) * r);
                        if (i == 0)
                            ctx.BeginFigure(pt, isFilled: true, isClosed: true);
                        else
                            ctx.LineTo(pt, isStroked: true, isSmoothJoin: true);
                    }
                }
                geo.Freeze();

                double fillAlpha = (1.0 - t) * 0.22;
                double rimAlpha = Math.Pow(1.0 - t, 1.25) * 0.44;
                var fillBrush = OrchardTheme.Brush(inkCol, fillAlpha);
                var rimPen = new Pen(OrchardTheme.Brush(inkCol, rimAlpha), 1.35);
                dc.DrawGeometry(fillBrush, rimPen, geo);

                var spatterBrush = OrchardTheme.Brush(inkCol, rimAlpha * 0.85);
                for (int sp = 0; sp < 6; sp++)
                {
                    double ang = phase + sp * (Math.PI / 3.0) + 0.28;
                    double dist = baseR * (0.75 + 0.48 * easeOut) + (sp % 2) * 7.0;
                    double sx = cx + Math.Cos(ang) * dist;
                    double sy = cy + Math.Sin(ang) * dist;
                    double sr = ((sp % 2 == 0) ? 2.0 : 1.3) * (1.0 - t * 0.65);
                    dc.DrawEllipse(spatterBrush, null, new Point(sx, sy), sr, sr);
                }
            }
        }
    }

    /// <summary>
    /// 昼夜圆形扩散切场帷幕（Circular Iris Theme Curtain）。
    /// </summary>
    public sealed class CircularThemeRevealControl : FrameworkElement
    {
        private readonly WorkspaceCoordinator.ThemeRevealTransition? _reveal;
        private readonly OrchardPalette _currentPalette;
        private DispatcherTimer? _timer;

        public CircularThemeRevealControl(
            WorkspaceCoordinator.ThemeRevealTransition? reveal,
            OrchardPalette currentPalette)
        {
            _reveal = reveal;
            _currentPalette = currentPalette;
            IsHitTestVisible = false;
            ClipToBounds = true;

            if (_reveal != null && !OrchardTheme.ReduceMotion)
            {
                Loaded += (_, _) =>
                {
                    _timer = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(16) };
                    _timer.Tick += (_, _) => InvalidateVisual();
                    _timer.Start();
                };
                Unloaded += (_, _) => _timer?.Stop();
            }
        }

        protected override void OnRender(DrawingContext dc)
        {
            if (_reveal == null || OrchardTheme.ReduceMotion) return;
            double w = ActualWidth;
            double h = ActualHeight;
            if (w <= 10 || h <= 10) return;

            double elapsed = (DateTimeOffset.UtcNow - _reveal.StartedAt).TotalSeconds;
            double t = Math.Clamp(elapsed / 0.38, 0.0, 1.0);
            if (t >= 1.0)
            {
                _timer?.Stop();
                return;
            }

            var oldPalette = OrchardPalette.Resolve(_reveal.PreviousTheme);
            double maxDiag = Math.Sqrt(w * w + h * h) * 1.08;
            double eased = 1.0 - Math.Pow(1.0 - t, 2.6);
            double radius = Math.Max(4.0, maxDiag * eased);
            var center = new Point(_reveal.OriginNormX * w, _reveal.OriginNormY * h);

            var fullRect = new RectangleGeometry(new Rect(0, 0, w, h));
            var irisHole = new EllipseGeometry(center, radius, radius);
            var curtainGeo = new CombinedGeometry(GeometryCombineMode.Exclude, fullRect, irisHole);
            curtainGeo.Freeze();

            dc.DrawGeometry(OrchardTheme.Brush(oldPalette.Bg, 0.94 * (1.0 - t * 0.25)), null, curtainGeo);
            dc.DrawEllipse(null, new Pen(OrchardTheme.Brush(_currentPalette.Brand, (1.0 - t) * 0.55), 2.2), center, radius, radius);
        }
    }

    /// <summary>
    /// 磁吸指针重力牵引与 3D 鎏金扫光交互增强器。
    /// </summary>
    public static class OrchardMotionHelpers
    {
        public static T AttachMagneticPull<T>(T element, double strength = 0.22, double maxOffset = 2.8)
            where T : FrameworkElement
        {
            if (OrchardTheme.ReduceMotion) return element;

            var translate = new TranslateTransform(0, 0);
            element.RenderTransform = translate;

            element.MouseMove += (_, e) =>
            {
                if (element.ActualWidth <= 1 || element.ActualHeight <= 1) return;
                var pos = e.GetPosition(element);
                double dx = Math.Clamp((pos.X - element.ActualWidth * 0.5) * strength, -maxOffset, maxOffset);
                double dy = Math.Clamp((pos.Y - element.ActualHeight * 0.5) * strength, -maxOffset, maxOffset);
                translate.BeginAnimation(TranslateTransform.XProperty, null);
                translate.BeginAnimation(TranslateTransform.YProperty, null);
                translate.X = dx;
                translate.Y = dy;
            };

            element.MouseLeave += (_, _) =>
            {
                var ease = new ElasticEase { Oscillations = 1, Springiness = 5, EasingMode = EasingMode.EaseOut };
                var animX = new DoubleAnimation(0, TimeSpan.FromMilliseconds(280)) { EasingFunction = ease };
                var animY = new DoubleAnimation(0, TimeSpan.FromMilliseconds(280)) { EasingFunction = ease };
                translate.BeginAnimation(TranslateTransform.XProperty, animX);
                translate.BeginAnimation(TranslateTransform.YProperty, animY);
            };

            return element;
        }
    }
}
