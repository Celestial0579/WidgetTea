using System;
using System.IO;
using System.Net.Http;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;

namespace ForgeGlance;

/// <summary>
/// Sucht kurz nach dem Start und danach alle 6 Stunden nach Updates – nur wenn der Update-Server erreichbar ist,
/// sonst still beim nächsten Mal. Installiert automatisch, wenn in den Einstellungen aktiviert.
/// </summary>
public sealed class UpdateController
{
    private static readonly TimeSpan FirstCheck = TimeSpan.FromMinutes(1);
    private static readonly TimeSpan Interval = TimeSpan.FromHours(6);

    private readonly AppSettings _settings;
    private readonly DispatcherTimer _timer = new();
    private bool _busy;

    public UpdateInfo? Available { get; private set; }

    /// <summary>Neues Update gefunden, das nicht automatisch installiert wird.</summary>
    public event Action<UpdateInfo>? UpdateAvailable;

    /// <summary>
    /// Update gefunden, dessen Installation schon einmal begonnen wurde und nicht durchgelaufen ist. Es wird
    /// vorerst nicht noch einmal von selbst installiert (siehe <see cref="UpdateAttempt"/>).
    /// </summary>
    public event Action<UpdateInfo>? UpdateStalled;

    /// <summary>Hinweis für den Nutzer (Tray-Sprechblase).</summary>
    public event Action<string>? Message;

    public UpdateController(AppSettings settings)
    {
        _settings = settings;
        _timer.Tick += (_, _) =>
        {
            _timer.Interval = Interval;
            _ = CheckAsync(manual: false);
        };
    }

    public void Start()
    {
        UpdateService.CleanupAfterUpdate();

        // Läuft inzwischen die Version, deren Installation zuletzt begonnen wurde, ist der Vermerk erledigt.
        var attempt = UpdateAttempt.Load();
        if (attempt != null && UpdateAttempt.IsSettled(attempt, UpdateService.CurrentVersion))
            UpdateAttempt.Clear();

        if (!UpdateService.IsConfigured)
            return;
        _timer.Interval = FirstCheck;
        _timer.Start();
    }

    public async Task CheckAsync(bool manual)
    {
        if (!UpdateService.IsConfigured)
        {
            if (manual)
                Message?.Invoke("In diesem Build ist keine Update-Quelle hinterlegt.");
            return;
        }
        if (_busy)
            return;

        _busy = true;
        try
        {
            var info = await new UpdateService(UpdateService.TokenFor(_settings)).CheckAsync();
            if (info == null)
            {
                if (manual)
                    Message?.Invoke($"ForgeGlance {UpdateService.CurrentVersion.ToString(3)} ist aktuell.");
                return;
            }

            bool isNew = Available?.Version != info.Version;
            Available = info;
            if (manual)
                await InstallCoreAsync();
            else if (!_settings.AutoUpdate)
            {
                if (isNew)
                    UpdateAvailable?.Invoke(info);
            }
            else if (UpdateAttempt.AllowsAutomatic(UpdateAttempt.Load(), info.Version, DateTimeOffset.Now))
                await InstallCoreAsync();
            else if (isNew)
                UpdateStalled?.Invoke(info);   // nicht noch einmal von selbst: Das Widget schlösse sich nach jedem Start
        }
        // Auch eine unvollständige oder unsinnige Antwort (ungültige Adresse, falscher Inhaltstyp) ist nur ein
        // gescheiterter Versuch. Die Aufgabe läuft ohne Beobachter (_ = CheckAsync): Was hier nicht gefangen wird,
        // verschwindet still, auch bei der Suche von Hand.
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or System.Text.Json.JsonException
                                       or InvalidOperationException or UriFormatException or NotSupportedException)
        {
            if (manual)
                Message?.Invoke("Update-Server nicht erreichbar – später erneut versuchen.");
        }
        finally
        {
            _busy = false;
        }
    }

    public async Task InstallAsync()
    {
        if (_busy || Available == null)
            return;
        _busy = true;
        try
        {
            await InstallCoreAsync();
        }
        finally
        {
            _busy = false;
        }
    }

    private async Task InstallCoreAsync()
    {
        try
        {
            var update = Available!;
            Message?.Invoke($"Update auf {update.Version.ToString(3)} wird installiert …");
            var setup = await new UpdateService(UpdateService.TokenFor(_settings)).DownloadAsync(update);
            // Vermerken, bevor das Setup startet: Danach beendet sich die App und erfährt nicht mehr, wie es ausgeht.
            UpdateAttempt.Next(UpdateAttempt.Load(), update.Version, DateTimeOffset.Now).Save();
            UpdateService.LaunchInstaller(setup);
            Application.Current.Shutdown();
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or InvalidOperationException or IOException
                                       or System.ComponentModel.Win32Exception or UriFormatException or NotSupportedException
                                       or UnauthorizedAccessException)
        {
            Message?.Invoke("Update fehlgeschlagen: " + ex.Message);
        }
    }
}
