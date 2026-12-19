#if DRYDOCK_UPDATES
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Layout;
using Avalonia.Media;
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Json;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json.Serialization;
using System.Threading.Tasks;

namespace RawImage.Services;

/// <summary>
/// In-app updates from Drydock (https://registry.dodd.rocks), macOS only.
/// Compiled only into the Drydock release build (dotnet publish -p:DrydockUpdates=true).
/// </summary>
public static class DrydockUpdater
{
    private const string UpdateUrl = "https://registry.dodd.rocks/api/v1/projects/rawimage/update";

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromMinutes(10) };

    /// <summary>Checks for a newer release and, if the user agrees, installs it and relaunches.</summary>
    public static async Task CheckAtLaunchAsync(Window owner, IClassicDesktopStyleApplicationLifetime desktop)
    {
        if (!OperatingSystem.IsMacOS())
            return;

        var bundlePath = FindBundlePath();
        if (bundlePath == null)
            return; // Not running from an .app bundle (e.g. dotnet run).

        try
        {
            var arch = RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? "arm64" : "x64";
            var url = $"{UpdateUrl}?version={Uri.EscapeDataString(GetVersion())}&platform=macos&arch={arch}&ext=zip";
            var check = await Http.GetFromJsonAsync(url, UpdateJsonContext.Default.UpdateCheck);
            if (check is not { UpdateAvailable: true, Asset: not null })
                return;

            if (!await AskAsync(owner, check))
                return;

            var newApp = await DownloadAsync(check.Asset);
            StartSwapScript(newApp, bundlePath);
            desktop.TryShutdown();
        }
        catch (Exception ex)
        {
            Trace.WriteLine($"Drydock update failed: {ex}");
        }
    }

    private static string GetVersion()
    {
        var asm = Assembly.GetEntryAssembly() ?? Assembly.GetExecutingAssembly();
        var info = asm.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (!string.IsNullOrEmpty(info))
        {
            var plus = info.IndexOf('+');
            return plus >= 0 ? info[..plus] : info;
        }
        return asm.GetName().Version?.ToString(3) ?? "0";
    }

    /// <summary>The enclosing RawImage.app, from .../RawImage.app/Contents/MacOS/.</summary>
    private static string? FindBundlePath()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir != null && !dir.Name.EndsWith(".app", StringComparison.OrdinalIgnoreCase))
            dir = dir.Parent;
        return dir?.FullName;
    }

    /// <summary>Downloads the zipped .app, checks its sha256 and unpacks it. Returns the new .app path.</summary>
    private static async Task<string> DownloadAsync(UpdateAsset asset)
    {
        var work = Path.Combine(Path.GetTempPath(), $"rawimage-update-{Guid.NewGuid():N}");
        Directory.CreateDirectory(work);
        var zip = Path.Combine(work, "update.zip");

        await using (var response = await Http.GetStreamAsync(asset.Url))
        await using (var file = File.Create(zip))
            await response.CopyToAsync(file);

        string actual;
        await using (var file = File.OpenRead(zip))
            actual = Convert.ToHexStringLower(await SHA256.HashDataAsync(file));
        if (!string.Equals(actual, asset.Sha256, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException($"Checksum mismatch for {asset.Name}: expected {asset.Sha256}, got {actual}");

        var unpacked = Path.Combine(work, "unpacked");
        using (var ditto = Process.Start("/usr/bin/ditto", ["-x", "-k", zip, unpacked]))
        {
            await ditto.WaitForExitAsync();
            if (ditto.ExitCode != 0)
                throw new InvalidOperationException($"ditto exited with {ditto.ExitCode}");
        }

        return Directory.EnumerateDirectories(unpacked, "*.app").FirstOrDefault()
            ?? throw new InvalidOperationException("The update has no .app bundle");
    }

    /// <summary>
    /// Starts a detached script that waits for this process to exit, swaps the bundle and relaunches it.
    /// </summary>
    private static void StartSwapScript(string newApp, string bundlePath)
    {
        var work = Path.GetDirectoryName(Path.GetDirectoryName(newApp))!;
        var script = Path.Combine(work, "install.sh");
        // Run with /bin/sh; no shebang line, which the C# lexer rejects even inside a disabled #if.
        File.WriteAllText(script, $$"""
            exec >"{{work}}/install.log" 2>&1
            PID={{Environment.ProcessId}}
            TARGET='{{Quote(bundlePath)}}'
            NEW='{{Quote(newApp)}}'
            while kill -0 "$PID" 2>/dev/null; do sleep 0.5; done
            rm -rf "$TARGET.old"
            mv "$TARGET" "$TARGET.old" || exit 1
            if ditto "$NEW" "$TARGET"; then
              rm -rf "$TARGET.old"
            else
              rm -rf "$TARGET"; mv "$TARGET.old" "$TARGET"
            fi
            xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
            open "$TARGET"
            rm -rf "{{work}}/unpacked" "{{work}}/update.zip"
            """);

        Process.Start(new ProcessStartInfo("/usr/bin/nohup", ["/bin/sh", script])
        {
            UseShellExecute = false,
        });
    }

    /// <summary>Escapes a path for use inside single quotes in sh.</summary>
    private static string Quote(string path) => path.Replace("'", "'\\''");

    private static async Task<bool> AskAsync(Window owner, UpdateCheck check)
    {
        var dialog = new Window
        {
            Title = "Update available",
            Width = 440,
            Height = 340,
            CanResize = false,
            Background = new SolidColorBrush(Color.Parse("#282a36")),
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
        };

        var install = new Button { Content = "Install and Relaunch", Padding = new(20, 8), CornerRadius = new(6) };
        var later = new Button { Content = "Later", Padding = new(20, 8), CornerRadius = new(6) };
        install.Click += (_, _) => dialog.Close(true);
        later.Click += (_, _) => dialog.Close(false);

        var notes = check.Release?.Notes;
        var content = new Grid { RowDefinitions = new("Auto,*,Auto"), Margin = new(24) };
        var header = new StackPanel
        {
            Spacing = 6,
            Margin = new(0, 0, 0, 12),
            Children =
            {
                new TextBlock
                {
                    Text = $"RawImage {check.LatestVersion} is available",
                    FontWeight = FontWeight.SemiBold,
                    FontSize = 16,
                    Foreground = new SolidColorBrush(Color.Parse("#f8f8f2")),
                },
                new TextBlock
                {
                    Text = $"You have {GetVersion()}. RawImage will close, update and reopen.",
                    FontSize = 12,
                    Foreground = new SolidColorBrush(Color.Parse("#6272a4")),
                    TextWrapping = TextWrapping.Wrap,
                },
            },
        };
        var notesView = new ScrollViewer
        {
            Content = new TextBlock
            {
                Text = string.IsNullOrWhiteSpace(notes) ? "" : notes.Trim(),
                FontSize = 12,
                Foreground = new SolidColorBrush(Color.Parse("#f8f8f2")),
                TextWrapping = TextWrapping.Wrap,
            },
        };
        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right,
            Spacing = 8,
            Margin = new(0, 12, 0, 0),
            Children = { later, install },
        };
        Grid.SetRow(header, 0);
        Grid.SetRow(notesView, 1);
        Grid.SetRow(buttons, 2);
        content.Children.Add(header);
        content.Children.Add(notesView);
        content.Children.Add(buttons);
        dialog.Content = content;

        return await dialog.ShowDialog<bool>(owner);
    }
}

public sealed record UpdateCheck(bool UpdateAvailable, string? LatestVersion, UpdateRelease? Release, UpdateAsset? Asset);

public sealed record UpdateRelease(string? Version, string? Notes);

public sealed record UpdateAsset(string Name, string Sha256, string Url);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, PropertyNameCaseInsensitive = true)]
[JsonSerializable(typeof(UpdateCheck))]
internal partial class UpdateJsonContext : JsonSerializerContext;
#endif
