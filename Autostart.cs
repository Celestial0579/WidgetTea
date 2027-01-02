using System;
#if STORE
using System.ComponentModel;
using System.Diagnostics;
using System.Threading.Tasks;
using Windows.ApplicationModel;
#else
using Microsoft.Win32;
#endif

namespace ForgeGlance;

public static class Autostart
{
#if STORE
    /// <summary>Muss zur TaskId in store/AppxManifest.xml passen.</summary>
    private const string TaskId = "ForgeGlanceAutostart";

    /// <summary>
    /// Im Store-Paket führt Windows den Autostart selbst; ein Run-Wert aus dem Paket heraus bliebe wirkungslos.
    /// Hat der Nutzer ihn im Task-Manager abgeschaltet, darf die App ihn nicht wieder einschalten. Dann öffnet sich
    /// die Windows-Seite „Autostart-Apps“, auf der er das selbst tun kann.
    /// </summary>
    public static bool Enabled
    {
        // Über Task.Run, damit das Warten den UI-Thread nicht mit sich selbst blockiert.
        get => Task.Run(async () => IsOn((await StartupTask.GetAsync(TaskId)).State)).GetAwaiter().GetResult();
        set
        {
            var state = Task.Run(async () =>
            {
                var task = await StartupTask.GetAsync(TaskId);
                if (value && !IsOn(task.State))
                    return await task.RequestEnableAsync();
                if (!value && IsOn(task.State))
                    task.Disable();
                return task.State;
            }).GetAwaiter().GetResult();

            if (!value || IsOn(state))
                return;
            try
            {
                Process.Start(new ProcessStartInfo("ms-settings:startupapps") { UseShellExecute = true });
            }
            catch (Win32Exception)
            {
                // Die Einstellungen sind gesperrt; das Häkchen zeigt beim nächsten Öffnen den wahren Stand.
            }
        }
    }

    private static bool IsOn(StartupTaskState state) =>
        state is StartupTaskState.Enabled or StartupTaskState.EnabledByPolicy;
#else
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    /// <summary>Der alte Name bleibt, sonst stünden nach dem Update zwei Einträge da oder der Autostart wäre weg.</summary>
    private const string ValueName = "WidgetTea";

    /// <summary>
    /// Hier merkt sich Windows den Schalter unter „Autostart-Apps“ bzw. im Task-Manager. Der Run-Wert bleibt dabei
    /// stehen; ob er gilt, steht im ersten Byte dieses Werts (gerade: an, ungerade: abgeschaltet).
    /// </summary>
    private const string StartupApprovedKey = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";

    /// <summary>
    /// An ist der Autostart nur, wenn der Run-Wert da ist und Windows ihn nicht abgeschaltet hat. Wer ihn im
    /// Task-Manager abschaltet, sieht ihn deshalb auch im Einstellungsfenster als aus (Issue 43, C12).
    /// </summary>
    public static bool Enabled
    {
        get
        {
            using var run = Registry.CurrentUser.OpenSubKey(RunKey);
            if (run?.GetValue(ValueName) is not string)
                return false;
            using var approved = Registry.CurrentUser.OpenSubKey(StartupApprovedKey);
            return !IsDisabledByWindows(approved?.GetValue(ValueName) as byte[]);
        }
        set
        {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey);
            if (value)
            {
                key.SetValue(ValueName, $"\"{Environment.ProcessPath}\"");
                // Schaltet der Nutzer den Autostart hier ausdrücklich ein, gilt das auch gegenüber einem früheren
                // Abschalten im Task-Manager. Ohne Vermerk behandelt Windows den Eintrag als eingeschaltet.
                using var approved = Registry.CurrentUser.OpenSubKey(StartupApprovedKey, writable: true);
                if (IsDisabledByWindows(approved?.GetValue(ValueName) as byte[]))
                    approved!.DeleteValue(ValueName, throwOnMissingValue: false);
            }
            else
                key.DeleteValue(ValueName, throwOnMissingValue: false);
        }
    }
#endif

    /// <summary>Hat Windows den Autostart abgeschaltet? (erstes Byte ungerade, z.B. 03 statt 02)</summary>
    internal static bool IsDisabledByWindows(byte[]? approved) => approved is { Length: > 0 } && (approved[0] & 1) == 1;
}
