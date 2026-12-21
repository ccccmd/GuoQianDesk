using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using Drawing = System.Drawing;
using WinForms = System.Windows.Forms;

namespace GuoQianDesk.Windows.Interop
{
    /// <summary>
    /// Windows 原生系统托盘（NotifyIcon）、无冲突全局快捷键（Ctrl+Alt+G / Ctrl+Alt+K）与桌面壁纸层/置顶层 Z-Order 控制器。
    /// </summary>
    public sealed class TrayAndWin32Controller : IDisposable
    {
        private const int WM_HOTKEY = 0x0312;
        private const uint MOD_ALT = 0x0001;
        private const uint MOD_CONTROL = 0x0002;
        private const uint MOD_NOREPEAT = 0x4000;

        private const uint VK_G = 0x47;
        private const uint VK_K = 0x4B;

        private const int HOTKEY_ID_TOGGLE = 0x4751; // 'GQ'
        private const int HOTKEY_ID_CAPTURE = 0x4752;

        private const int GWL_EXSTYLE = -20;
        private const int WS_EX_TOOLWINDOW = 0x00000080;

        private static readonly IntPtr HWND_BOTTOM = new(1);
        private static readonly IntPtr HWND_TOPMOST = new(-1);
        private static readonly IntPtr HWND_NOTOPMOST = new(-2);
        private const uint SWP_NOSIZE = 0x0001;
        private const uint SWP_NOMOVE = 0x0002;
        private const uint SWP_NOACTIVATE = 0x0010;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtr", SetLastError = true)]
        private static extern IntPtr GetWindowLongPtr64(IntPtr hWnd, int nIndex);

        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtr", SetLastError = true)]
        private static extern IntPtr SetWindowLongPtr64(IntPtr hWnd, int nIndex, IntPtr dwNewLong);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int x, int y, int cx, int cy, uint uFlags);

        private readonly Window _window;
        private readonly WorkspaceCoordinator _store;
        private readonly Action _onToggleSticker;
        private readonly Action _onOpenSpotlightCapture;
        private readonly Action _onToggleExpand;
        private readonly Action _onDockRibbon;
        private readonly Action _onOpenSettings;
        private readonly Action _onExitApp;

        private IntPtr _hwnd;
        private HwndSource? _hwndSource;
        private bool _hotkeysRegistered;
        private WinForms.NotifyIcon? _notifyIcon;
        private Drawing.Icon? _trayIconHandle;

        private WinForms.ToolStripMenuItem? _pinWallpaperItem;
        private WinForms.ToolStripMenuItem? _pinTopItem;
        private WinForms.ToolStripMenuItem? _pinTrayOnlyItem;
        private WinForms.ToolStripMenuItem? _modeStandaloneItem;
        private WinForms.ToolStripMenuItem? _modeOnlineItem;
        private WinForms.ToolStripMenuItem? _syncNowItem;
        private WinForms.ToolStripMenuItem? _hotkeysToggleItem;

        public TrayAndWin32Controller(
            Window window,
            WorkspaceCoordinator store,
            Action onToggleSticker,
            Action onOpenSpotlightCapture,
            Action onToggleExpand,
            Action onDockRibbon,
            Action onOpenSettings,
            Action onExitApp)
        {
            _window = window;
            _store = store;
            _onToggleSticker = onToggleSticker;
            _onOpenSpotlightCapture = onOpenSpotlightCapture;
            _onToggleExpand = onToggleExpand;
            _onDockRibbon = onDockRibbon;
            _onOpenSettings = onOpenSettings;
            _onExitApp = onExitApp;
        }

        public void Initialize()
        {
            var helper = new WindowInteropHelper(_window);
            _hwnd = helper.EnsureHandle();

            // 设为 ToolWindow，不污染 Alt+Tab 切换器
            HideFromAltTab(_hwnd);

            _hwndSource = HwndSource.FromHwnd(_hwnd);
            _hwndSource?.AddHook(WndProc);

            ApplyHotkeysEnabled(_store.GlobalHotkeysEnabled);
            ApplyWindowPinLevel(_store.PinMode);
            SetupSystemTrayIcon();
            RefreshTrayState();
        }

        public static void HideFromAltTab(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return;
            long exStyle = GetWindowLongPtr64(hwnd, GWL_EXSTYLE).ToInt64();
            exStyle |= WS_EX_TOOLWINDOW;
            SetWindowLongPtr64(hwnd, GWL_EXSTYLE, new IntPtr(exStyle));
        }

        public void ApplyHotkeysEnabled(bool enabled)
        {
            if (_hwnd == IntPtr.Zero) return;
            if (enabled && !_hotkeysRegistered)
            {
                RegisterHotKey(_hwnd, HOTKEY_ID_TOGGLE, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, VK_G);
                RegisterHotKey(_hwnd, HOTKEY_ID_CAPTURE, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, VK_K);
                _hotkeysRegistered = true;
            }
            else if (!enabled && _hotkeysRegistered)
            {
                UnregisterHotKey(_hwnd, HOTKEY_ID_TOGGLE);
                UnregisterHotKey(_hwnd, HOTKEY_ID_CAPTURE);
                _hotkeysRegistered = false;
            }
        }

        public void ApplyWindowPinLevel(WorkspaceCoordinator.WindowPinMode mode)
        {
            if (_hwnd == IntPtr.Zero) return;

            switch (mode)
            {
                case WorkspaceCoordinator.WindowPinMode.FloatingTop:
                    _window.Topmost = true;
                    SetWindowPos(_hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
                    if (_window.Visibility != Visibility.Visible)
                        _window.Show();
                    break;

                case WorkspaceCoordinator.WindowPinMode.DesktopWallpaper:
                    _window.Topmost = false;
                    if (_window.Visibility != Visibility.Visible)
                        _window.Show();
                    SendToDesktopBottom();
                    break;

                case WorkspaceCoordinator.WindowPinMode.TrayOnly:
                    _window.Topmost = false;
                    _window.Hide();
                    break;
            }
        }

        public void SendToDesktopBottom()
        {
            if (_hwnd == IntPtr.Zero) return;
            SetWindowPos(_hwnd, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            SetWindowPos(_hwnd, HWND_BOTTOM, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }

        /// <summary>
        /// 获取当前鼠标所在显示器的工作区（WPF DIP 逻辑像素坐标），支持多显示器高分屏。
        /// </summary>
        public Rect GetActiveMonitorWorkAreaDip()
        {
            var cursorPt = WinForms.Cursor.Position;
            var screen = WinForms.Screen.FromPoint(cursorPt);
            var wa = screen.WorkingArea;

            double scaleX = 1.0, scaleY = 1.0;
            if (_hwndSource?.CompositionTarget != null)
            {
                var m = _hwndSource.CompositionTarget.TransformFromDevice;
                scaleX = m.M11;
                scaleY = m.M22;
            }
            return new Rect(wa.Left * scaleX, wa.Top * scaleY, wa.Width * scaleX, wa.Height * scaleY);
        }

        public Rect GetWindowMonitorWorkAreaDip(double windowCenterX, double windowCenterY)
        {
            double scaleX = 1.0, scaleY = 1.0;
            if (_hwndSource?.CompositionTarget != null)
            {
                var m = _hwndSource.CompositionTarget.TransformtoDeviceSafe(out double sx, out double sy);
                scaleX = sx;
                scaleY = sy;
            }

            var ptPx = new Drawing.Point((int)Math.Round(windowCenterX * scaleX), (int)Math.Round(windowCenterY * scaleY));
            var screen = WinForms.Screen.FromPoint(ptPx);
            var wa = screen.WorkingArea;
            return new Rect(wa.Left / scaleX, wa.Top / scaleY, wa.Width / scaleX, wa.Height / scaleY);
        }

        private void SetupSystemTrayIcon()
        {
            _trayIconHandle = LoadEmbeddedAppIcon() ?? Drawing.SystemIcons.Application;

            var menu = new WinForms.ContextMenuStrip();
            menu.Items.Add("显示 / 隐藏桌面果签 (Ctrl+Alt+G)", null, (_, _) => _window.Dispatcher.Invoke(_onToggleSticker));
            menu.Items.Add("一句话速记浮窗 (Ctrl+Alt+K)", null, (_, _) => _window.Dispatcher.Invoke(_onOpenSpotlightCapture));
            menu.Items.Add("展卷 / 折叠节气月历 (Ctrl+E)", null, (_, _) => _window.Dispatcher.Invoke(_onToggleExpand));
            menu.Items.Add("贴边收合为 26pt 呼吸竹签", null, (_, _) => _window.Dispatcher.Invoke(_onDockRibbon));
            menu.Items.Add(new WinForms.ToolStripSeparator());

            var pinMenu = new WinForms.ToolStripMenuItem("窗口驻留层级");
            _pinWallpaperItem = new WinForms.ToolStripMenuItem("钉在桌面壁纸层（不挡窗口）", null, (_, _) =>
                _window.Dispatcher.Invoke(() => _store.SetPinMode(WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)));
            _pinTopItem = new WinForms.ToolStripMenuItem("全局悬浮置顶", null, (_, _) =>
                _window.Dispatcher.Invoke(() => _store.SetPinMode(WorkspaceCoordinator.WindowPinMode.FloatingTop)));
            _pinTrayOnlyItem = new WinForms.ToolStripMenuItem("仅系统托盘常驻", null, (_, _) =>
                _window.Dispatcher.Invoke(() => _store.SetPinMode(WorkspaceCoordinator.WindowPinMode.TrayOnly)));
            pinMenu.DropDownItems.Add(_pinWallpaperItem);
            pinMenu.DropDownItems.Add(_pinTopItem);
            pinMenu.DropDownItems.Add(_pinTrayOnlyItem);
            menu.Items.Add(pinMenu);

            var storageMenu = new WinForms.ToolStripMenuItem("数据存储模式");
            _modeStandaloneItem = new WinForms.ToolStripMenuItem("单机本地存储", null, (_, _) =>
                _window.Dispatcher.Invoke(() => _store.SwitchStorageMode(StorageMode.Standalone)));
            _modeOnlineItem = new WinForms.ToolStripMenuItem("联机网络同步", null, (_, _) =>
                _window.Dispatcher.Invoke(() =>
                {
                    if (_store.AuthSession != null)
                        _store.SwitchStorageMode(StorageMode.Online);
                    else
                        _onOpenSettings();
                }));
            _syncNowItem = new WinForms.ToolStripMenuItem("立即增量同步", null, (_, _) =>
                _window.Dispatcher.Invoke(async () => await _store.TriggerSyncNowAsync()));
            storageMenu.DropDownItems.Add(_modeStandaloneItem);
            storageMenu.DropDownItems.Add(_modeOnlineItem);
            storageMenu.DropDownItems.Add(new WinForms.ToolStripSeparator());
            storageMenu.DropDownItems.Add(_syncNowItem);
            menu.Items.Add(storageMenu);

            _hotkeysToggleItem = new WinForms.ToolStripMenuItem("启用全局快捷键 (Ctrl+Alt+G / K)", null, (_, _) =>
                _window.Dispatcher.Invoke(() => _store.SetGlobalHotkeysEnabled(!_store.GlobalHotkeysEnabled)));
            menu.Items.Add(_hotkeysToggleItem);

            menu.Items.Add(new WinForms.ToolStripSeparator());
            menu.Items.Add("存储与外观设置 (Ctrl+,)…", null, (_, _) => _window.Dispatcher.Invoke(_onOpenSettings));
            menu.Items.Add(new WinForms.ToolStripSeparator());
            menu.Items.Add("退出果签桌面端", null, (_, _) => _window.Dispatcher.Invoke(_onExitApp));

            _notifyIcon = new WinForms.NotifyIcon
            {
                Icon = _trayIconHandle,
                Text = "果签桌面端 GuoQianDesk",
                Visible = true,
                ContextMenuStrip = menu
            };

            _notifyIcon.MouseClick += (_, e) =>
            {
                if (e.Button == WinForms.MouseButtons.Left)
                {
                    _window.Dispatcher.Invoke(_onToggleSticker);
                }
            };

            _notifyIcon.BalloonTipClicked += (_, _) =>
            {
                _window.Dispatcher.Invoke(() =>
                {
                    if (_window.Visibility != Visibility.Visible)
                        _onToggleSticker();
                    else
                        _window.Activate();
                });
            };
        }

        public void ShowReminderBalloonToast(string title, string message)
        {
            if (_notifyIcon == null) return;
            try
            {
                string safeTitle = string.IsNullOrWhiteSpace(title) ? "果签准点提醒" : title;
                string safeBody = string.IsNullOrWhiteSpace(message) ? "您有一项果签待办已到提醒时刻" : message;
                _notifyIcon.ShowBalloonTip(6000, safeTitle, safeBody, WinForms.ToolTipIcon.None);
            }
            catch { }
        }

        public void RefreshTrayState()
        {
            ApplyHotkeysEnabled(_store.GlobalHotkeysEnabled);

            if (_notifyIcon != null)
            {
                string rawTip = $"果签桌面端 · {_store.TrayStatusTitle}";
                _notifyIcon.Text = rawTip.Length > 62 ? rawTip.Substring(0, 62) : rawTip;
            }

            if (_pinWallpaperItem != null) _pinWallpaperItem.Checked = _store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper;
            if (_pinTopItem != null) _pinTopItem.Checked = _store.PinMode == WorkspaceCoordinator.WindowPinMode.FloatingTop;
            if (_pinTrayOnlyItem != null) _pinTrayOnlyItem.Checked = _store.PinMode == WorkspaceCoordinator.WindowPinMode.TrayOnly;

            if (_modeStandaloneItem != null) _modeStandaloneItem.Checked = _store.StorageMode == StorageMode.Standalone;
            if (_modeOnlineItem != null) _modeOnlineItem.Checked = _store.StorageMode == StorageMode.Online;
            if (_syncNowItem != null) _syncNowItem.Enabled = _store.StorageMode == StorageMode.Online && _store.AuthSession != null;
            if (_hotkeysToggleItem != null) _hotkeysToggleItem.Checked = _store.GlobalHotkeysEnabled;
        }

        private static Drawing.Icon? LoadEmbeddedAppIcon()
        {
            try
            {
                var uri = new Uri("pack://application:,,,/Assets/AppIcon.ico", UriKind.Absolute);
                var streamInfo = Application.GetResourceStream(uri);
                if (streamInfo?.Stream != null)
                {
                    using var ms = new MemoryStream();
                    streamInfo.Stream.CopyTo(ms);
                    ms.Position = 0;
                    return new Drawing.Icon(ms);
                }
            }
            catch { }
            return null;
        }

        private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == WM_HOTKEY && _store.GlobalHotkeysEnabled)
            {
                int id = wParam.ToInt32();
                if (id == HOTKEY_ID_TOGGLE)
                {
                    handled = true;
                    _onToggleSticker();
                }
                else if (id == HOTKEY_ID_CAPTURE)
                {
                    handled = true;
                    _onOpenSpotlightCapture();
                }
            }
            return IntPtr.Zero;
        }

        public void Dispose()
        {
            ApplyHotkeysEnabled(false);
            if (_hwndSource != null)
            {
                _hwndSource.RemoveHook(WndProc);
                _hwndSource = null;
            }
            if (_notifyIcon != null)
            {
                _notifyIcon.Visible = false;
                _notifyIcon.Dispose();
                _notifyIcon = null;
            }
            _trayIconHandle?.Dispose();
            _trayIconHandle = null;
        }
    }

    internal static class CompositionTargetDpiExtensions
    {
        public static Matrix TransformtoDeviceSafe(this CompositionTarget target, out double scaleX, out double scaleY)
        {
            var m = target.TransformToDevice;
            scaleX = m.M11 > 0 ? m.M11 : 1.0;
            scaleY = m.M22 > 0 ? m.M22 : 1.0;
            return m;
        }
    }
}
