using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using RawImage.Services;
using RawImage.ViewModels;
using RawImage.Views;
using System;
using System.Collections.Generic;

namespace RawImage;

public partial class App : Application
{
    public static MainWindow? MainWindow { get; private set; }
    public static MainWindowViewModel? MainViewModel { get; private set; }

    /// <summary>Whether this build can update itself: only the Drydock build, on macOS.</summary>
#if DRYDOCK_UPDATES
    public static bool UpdatesEnabled => OperatingSystem.IsMacOS();
#else
    public static bool UpdatesEnabled => false;
#endif

    /// <summary>Check for Updates… (the Ri menu and the macOS app menu): reports the result either way.</summary>
    public static async void CheckForUpdates()
    {
#if DRYDOCK_UPDATES
        if (MainWindow != null && Current?.ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
            await DrydockUpdater.CheckAsync(MainWindow, desktop, quiet: false);
#else
        await System.Threading.Tasks.Task.CompletedTask;
#endif
    }

    public override void Initialize()
    {
        AvaloniaXamlLoader.Load(this);
    }

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            // Load settings
            SettingsService.Load();

            // Create main view model
            MainViewModel = new MainWindowViewModel();

            // Create and show main window
            MainWindow = new MainWindow
            {
                DataContext = MainViewModel
            };
            desktop.MainWindow = MainWindow;

            // Handle command line args or show browse overlay
            if (desktop.Args != null && desktop.Args.Length > 0)
            {
                MainViewModel.LoadFromPath(desktop.Args[0]);
            }
            else
            {
                // No image provided, show browse overlay after window opens
                MainWindow.Opened += OnMainWindowOpened;
            }

            // Subscribe to single instance events
            if (SingleInstanceService.Instance != null)
            {
                SingleInstanceService.Instance.ArgsReceived += OnSecondInstanceArgs;
            }

            desktop.ShutdownRequested += OnShutdown;

#if DRYDOCK_UPDATES
            MainWindow.Opened += OnMainWindowOpenedCheckForUpdate;
            if (UpdatesEnabled)
                SetMacAppMenu();
#endif
        }

        base.OnFrameworkInitializationCompleted();
    }

    private void OnMainWindowOpened(object? sender, EventArgs e)
    {
        if (MainWindow == null || MainViewModel == null)
            return;

        // Unsubscribe to prevent multiple calls
        MainWindow.Opened -= OnMainWindowOpened;

        // Show browse overlay
        MainViewModel.ShowBrowseOverlay = true;
    }

#if DRYDOCK_UPDATES
    private async void OnMainWindowOpenedCheckForUpdate(object? sender, EventArgs e)
    {
        if (MainWindow == null || ApplicationLifetime is not IClassicDesktopStyleApplicationLifetime desktop)
            return;

        MainWindow.Opened -= OnMainWindowOpenedCheckForUpdate;
        await DrydockUpdater.CheckAtLaunchAsync(MainWindow, desktop);
    }

    /// <summary>
    /// The macOS app menu: About, then Check for Updates…. Avalonia adds Services, Hide and Quit after these.
    /// </summary>
    private void SetMacAppMenu()
    {
        var about = new NativeMenuItem("About RawImage");
        about.Click += async (_, _) =>
        {
            if (MainWindow != null)
                await new AboutWindow().ShowDialog(MainWindow);
        };
        var update = new NativeMenuItem("Check for Updates…");
        update.Click += (_, _) => CheckForUpdates();
        NativeMenu.SetMenu(this, new NativeMenu { Items = { about, update } });
    }
#endif

    private void OnSecondInstanceArgs(IList<string> args)
    {
        if (args.Count > 0 && MainViewModel != null)
        {
            Avalonia.Threading.Dispatcher.UIThread.Post(() =>
            {
                MainViewModel.LoadFromPath(args[0]);
                MainWindow?.Activate();
            });
        }
    }

    private void OnShutdown(object? sender, ShutdownRequestedEventArgs e)
    {
        // Save settings on exit
        SettingsService.Save();
    }
}
