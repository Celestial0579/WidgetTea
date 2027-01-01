<#
.SYNOPSIS
  Prüft das Setup still und ohne Zuschauer: Neuinstallation, Update von 1.0.0 und 1.1.5, Abbruch ohne
  passende .NET-Laufzeit und das abgelehnte Selbst-Update.

.DESCRIPTION
  Gedacht für die CI (windows-latest). Voraussetzung ist ein Lauf von build\release.ps1 ohne -Publish:
  Das Skript nimmt artifacts\<Version>\publish und das fertige Setup von dort.

  ACHTUNG: Das Skript installiert und deinstalliert ForgeGlance für den angemeldeten Benutzer und schreibt
  dessen %LOCALAPPDATA%\WidgetTea\settings.json. Auf einem Rechner, auf dem ForgeGlance benutzt wird, zerstört
  es Einstellungen. Außerhalb der CI läuft es deshalb nur mit -Force.

  Was geprüft wird:
    1  Neuinstallation mit /S, App startet mit der installierten .NET-Laufzeit, Deinstallation räumt auf.
    2  Das veröffentlichte Setup 1.0.0 (bringt die Laufzeit selbst mit) als Ausgangslage für das Update.
    3  /S ohne passende Laufzeit: Exitcode 3, an der vorhandenen Installation ändert sich kein Byte.
    4  /S /RESTART ohne passende Laufzeit, Nachfrage abgelehnt: Exitcode 3, Installation unberührt,
       „Updates automatisch installieren“ ist aus (sonst lüde die alte Version das Setup im Minutentakt neu).
    5  Update 1.0.0 → neu wie vom Updater (/S /RESTART): mitgebrachte Laufzeit entfernt, fremde Dateien im
       Ordner bleiben, App startet, automatische Updates sind wieder an.
    6  Dasselbe Ablehnen auf der neuen Fassung, danach hat „die App“ die Einstellungen neu gespeichert.
    7  Update neu → neu: nichts wird aufgeräumt, automatische Updates sind wieder an.
    8  /S /RESTART ohne passende Laufzeit, und niemand antwortet: Nach dem Zeitablauf läuft das Widget wieder,
       während der Hinweis noch auf dem Schirm steht; automatische Updates sind aus wie bei „Nein“.
    9  Deinstallation mit fremden Dateien im Ordner: Weg ist nur, was das Setup installiert hat.
   10  Fremde Programme neben dem Setup, die wie Hilfsprogramme von Windows heißen (cmd.exe, taskkill.exe, …),
       werden nicht ausgeführt. Als Gegenprobe startet das veröffentlichte 1.0.0 sie noch.
   11  Das Setup erkennt die laufende App an ihr selbst und nicht am Programmnamen: Ein fremdes Programm, das nur
       so heißt, läuft weiter; ein ForgeGlance aus einem anderen Ordner wird beendet; lässt sich die App nicht
       beenden, gibt das Setup auf; die Deinstallation beendet die laufende App.
   12  Dateien, die in einer neuen Fassung wegfallen, verschwinden beim Update; fremde Dateien bleiben, und eine
       Dateiliste, die aus dem Installationsordner hinausweist, wird nicht befolgt.
   13  Scheitert die Installation beim Selbst-Update (/S /RESTART), startet das Setup die App trotzdem wieder.
   14  „Ja" auf die Nachfrage nach der Laufzeit: ohne winget führt der Weg zu „Wiederholen/Abbrechen", das im
       stillen Modus nicht ewig wartet; mit winget ruft das Setup es auf, und scheitert die Installation
       (Paket, das es nicht gibt), geht es ebenfalls dorthin – auch von Hand gestartet. „Wiederholen/Abbrechen“
       ist dabei „immer im Vordergrund“ und bleibt sichtbar, wenn ein anderes Programm davor aufgeht. Beim
       Selbst-Update ohne winget gilt das auch für den Hinweis, der nach dem Zeitablauf von „Wiederholen/Abbrechen“
       kommt.
   15  Ein Installationsordner außerhalb des Benutzerprofils erbt keine Rechte mehr: Zugriff haben nur der Benutzer,
       SYSTEM und die Administratoren, auch auf Dateien, die schon darin lagen. Ein fremder Eintrag am Ordner selbst
       fällt weg, und der Ordner samt Inhalt gehört danach dem Benutzer. Im Profil bleibt alles wie bisher.
   16  Installation, Start und Deinstallation in einem Ordner mit Leerzeichen, Umlauten und langem Namen; ein
       abgeschalteter Autostart bleibt aus, wenn man das Setup von Hand noch einmal ausführt.
   17  Update von 1.1.5, der letzten Fassung unter dem Namen WidgetTea: gleicher Ordner, Einstellungen und Autostart
       unverändert, im Startmenü und unter „Apps“ steht nur noch ForgeGlance.

  Für 3, 4, 6 und 8 wird das Setup ein zweites Mal gebaut, mit einer Mindestversion der Laufzeit, die es nicht
  gibt (/DDOTNET_MINPATCH=999), und mit kurzem Zeitablauf der Nachfrage. So lässt sich „Laufzeit fehlt“ auf
  einem Rechner prüfen, der sie hat.

.PARAMETER Force
  Läuft auch außerhalb der CI. Nur auf einem Wegwerf-Rechner benutzen.

.PARAMETER OutsideProfile
  Legt den Arbeitsordner wie in der CI außerhalb des Benutzerprofils an (direkt unter der Laufwerkswurzel), sodass die
  Stufen den Weg außerhalb des Profils nehmen. In der CI gilt das immer.
#>
[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$OutsideProfile
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version Latest

if ($env:CI -ne 'true' -and -not $Force) {
    throw 'Dieses Skript verändert die ForgeGlance-Installation des angemeldeten Benutzers. Außerhalb der CI nur mit -Force.'
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
[xml]$proj = Get-Content (Join-Path $root 'ForgeGlance.csproj')
$version = $proj.Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
$out = Join-Path $root "artifacts\$version"
$publishDir = Join-Path $out 'publish'
$setup = Join-Path $out "ForgeGlance-$version-setup.exe"
$logs = Join-Path $root 'artifacts\test-logs'
# In der CI liegt der Arbeitsordner außerhalb jedes Profils, damit die Stufen den Weg außerhalb des Profils nehmen. Dort
# prüft das Setup auch jeden Ordner darüber (GHSA-39vg-vcch-v4vj). Er liegt deshalb direkt unter der Laufwerkswurzel und
# bekommt feste Rechte, statt zu erben, was der Runner unter RUNNER_TEMP vorgibt. Sonst liegt er unter %TEMP%.
$outsideProfile = [bool]$env:RUNNER_TEMP -or $OutsideProfile
$work = Join-Path $(if ($outsideProfile) { "$env:SystemDrive\" } else { $env:TEMP }) 'widgettea-installertest'
$me = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$settingsDir = Join-Path $env:LOCALAPPDATA 'WidgetTea'
$settingsFile = Join-Path $settingsDir 'settings.json'
$regKey = 'HKCU:\Software\Celestial0579\WidgetTea'   # seit 1.1.3 unter dem Herstellerschlüssel
$oldRegKey = 'HKCU:\Software\WidgetTea'             # bis 1.1.2
$vendorKey = 'HKCU:\Software\Celestial0579'
$startupApprovedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$oldVersion = '1.0.0'
$askTimeout = 10   # Sekunden, die die Nachfrage der Testfassung auf eine Antwort wartet (im echten Setup 120)
$oldSetupUrl = "https://github.com/Celestial0579/WidgetTea/releases/download/v$oldVersion/WidgetTea-$oldVersion-setup.exe"

if (-not (Test-Path $setup)) { throw "Setup fehlt: $setup – erst build\release.ps1 laufen lassen." }
if (((Test-Path $regKey) -or (Test-Path $oldRegKey)) -and -not $Force) { throw "ForgeGlance ist auf diesem Rechner schon installiert ($regKey oder $oldRegKey). Abbruch." }

# Ein Ordner mit festen Rechten: Vollzugriff nur für den Benutzer, SYSTEM und die Administratoren, nichts geerbt.
# So hängt nicht von den Vorgaben des Systems ab, ob das Setup einen Ordner darüber annimmt.
# Besitzer ist, wer ihn anlegt: der Benutzer, mit Administrator-Token die Gruppe der Administratoren; beides nimmt das
# Setup an. Über icacls, nicht Set-Acl: Set-Acl schriebe mit eingeschränktem Token auch die SACL und scheiterte an
# SeSecurityPrivilege.
# Auf dem ARM64-Runner lehnte das Setup einen so vorbereiteten Ordner ab, weil Authenticated Users ihn ändern durfte.
# Deshalb entfernt der Helfer nach icacls jeden Eintrag eines anderen Kontos einzeln, und zum Schluss muss die Liste
# genau so aussehen. Musste er etwas entfernen, stehen im Protokoll die Rechte beim Anlegen und nach icacls.
function New-ClosedDir([string]$Path) {
    New-Item -ItemType Directory -Force $Path | Out-Null
    $keep = @($me, 'S-1-5-18', 'S-1-5-32-544')
    $sidType = [System.Security.Principal.SecurityIdentifier]
    $icacls = "$env:SystemRoot\System32\icacls.exe"
    $created = (Get-Acl -LiteralPath $Path).Sddl
    & $icacls $Path /inheritance:r /grant:r "*${me}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /Q | Out-Null
    if ($LASTEXITCODE) { throw "icacls /grant:r für $Path fehlgeschlagen ($LASTEXITCODE)" }
    $afterIcacls = Get-Acl -LiteralPath $Path
    $others = @($afterIcacls.GetAccessRules($true, $true, $sidType) |
        ForEach-Object { $_.IdentityReference.Value } | Where-Object { $_ -notin $keep } | Select-Object -Unique)
    foreach ($sid in $others) {
        & $icacls $Path /remove "*$sid" /Q | Out-Null
        if ($LASTEXITCODE) { throw "icacls /remove für $sid an $Path fehlgeschlagen ($LASTEXITCODE)" }
    }
    if ($others.Count) { Write-Host "  ${Path}: Einträge anderer Konten entfernt ($($others -join ', ')); angelegt mit $created, nach icacls $($afterIcacls.Sddl)" }
    $acl = Get-Acl -LiteralPath $Path
    $left = @($acl.GetAccessRules($true, $true, $sidType) | Where-Object { $_.IdentityReference.Value -notin $keep })
    if (-not $acl.AreAccessRulesProtected -or $left.Count) { throw "$Path hat nicht die festen Rechte: $($acl.Sddl)" }
}

Remove-Item -Recurse -Force $work, $logs -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $logs | Out-Null
if ($outsideProfile) {
    New-ClosedDir $work
    # Die Rechte der Wurzel stehen im Protokoll: Lehnt das Setup sie als Ordner darüber ab, zeigt sich hier, warum.
    Write-Host "Arbeitsordner außerhalb des Profils: $work, darüber $env:SystemDrive\"
    & "$env:SystemRoot\System32\icacls.exe" "$env:SystemDrive\" | ForEach-Object { Write-Host "  $_" }
} else {
    New-Item -ItemType Directory -Force $work | Out-Null
}

# ---------------------------------------------------------------- Hilfen

# Fenster eines Prozesses finden, lesen und beantworten. Das Setup zeigt seine Nachfragen als gewöhnliche
# Windows-Meldungsfenster (Klasse #32770); WM_COMMAND für den passenden Knopf schließt sie.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class WtDialogs
{
    private delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr hWnd, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr hWnd, StringBuilder s, int n);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr hWnd, int index);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] private static extern IntPtr GetAncestor(IntPtr hWnd, uint flags);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }

    // „Immer im Vordergrund“ (WS_EX_TOPMOST)
    public static bool IsTopmost(long hWnd)
    {
        return (GetWindowLong(new IntPtr(hWnd), -20 /* GWL_EXSTYLE */) & 0x8) != 0;
    }

    // Liegt das Fenster in seiner Mitte zuoberst, oder verdeckt es dort ein anderes?
    public static bool VisibleAtCenter(long hWnd)
    {
        RECT r;
        if (!GetWindowRect(new IntPtr(hWnd), out r)) return false;
        POINT p; p.X = (r.Left + r.Right) / 2; p.Y = (r.Top + r.Bottom) / 2;
        IntPtr top = WindowFromPoint(p);
        return top != IntPtr.Zero && GetAncestor(top, 2 /* GA_ROOT */).ToInt64() == hWnd;
    }

    public static long[] Find(int pid)
    {
        var found = new List<long>();
        EnumWindows((h, l) =>
        {
            uint p;
            GetWindowThreadProcessId(h, out p);
            if (p == (uint)pid && IsWindowVisible(h))
            {
                var cls = new StringBuilder(64);
                GetClassName(h, cls, cls.Capacity);
                if (cls.ToString() == "#32770") found.Add(h.ToInt64());
            }
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }

    public static string Text(long hWnd)
    {
        var sb = new StringBuilder();
        var title = new StringBuilder(4096);
        GetWindowText(new IntPtr(hWnd), title, title.Capacity);
        sb.Append(title).Append(" | ");
        EnumChildWindows(new IntPtr(hWnd), (h, l) =>
        {
            var c = new StringBuilder(4096);
            GetWindowText(h, c, c.Capacity);
            if (c.Length > 0) sb.Append(c).Append(" | ");
            return true;
        }, IntPtr.Zero);
        return sb.ToString();
    }

    // Drückt den Knopf mit einer der Beschriftungen. Über die Beschriftung und nicht über eine feste Kennung:
    // In einem Fenster, das nur „OK“ hat, trägt der Knopf nicht IDOK, und WM_COMMAND mit IDOK verpufft.
    public static bool PressButton(long hWnd, string[] captions)
    {
        IntPtr dialog = new IntPtr(hWnd);
        IntPtr button = IntPtr.Zero;
        EnumChildWindows(dialog, (h, l) =>
        {
            var cls = new StringBuilder(64);
            GetClassName(h, cls, cls.Capacity);
            if (cls.ToString() != "Button") return true;
            var text = new StringBuilder(256);
            GetWindowText(h, text, text.Capacity);
            string label = text.ToString().Replace("&", "");
            foreach (var caption in captions)
            {
                if (string.Equals(label, caption, StringComparison.OrdinalIgnoreCase)) { button = h; return false; }
            }
            return true;
        }, IntPtr.Zero);
        if (button == IntPtr.Zero) return false;
        PostMessage(dialog, 0x0111 /* WM_COMMAND */, new IntPtr(GetDlgCtrlID(button)), button);
        return true;
    }
}
'@

$script:stage = ''
function Step([string]$text) { $script:stage = $text; Write-Host "`n== $text" -ForegroundColor Cyan }
function Ok([string]$text) { Write-Host "   ok  $text" -ForegroundColor Green }
function Note([string]$text) { Write-Host "   --  $text" -ForegroundColor Yellow }
function Check([bool]$condition, [string]$text) {
    if (-not $condition) { throw "[$script:stage] FEHLGESCHLAGEN: $text" }
    Ok $text
}

function Stop-App {
    Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 800
}

# Startet ein Setup und wartet. Nachfragen werden laut $Answers beantwortet: Schlüssel = Text, der im Fenster
# stehen muss, Wert = Beschriftungen des Knopfes. Eine leere Liste lässt das Fenster unbeantwortet stehen;
# ein Skriptblock wird erst ausgeführt und liefert dann die Beschriftungen (für Prüfungen, solange das Fenster
# noch offen ist). Ein unerwartetes Fenster oder eine Zeitüberschreitung ist ein Fehler.
function Invoke-Setup {
    param(
        [string]$Exe,
        [string[]]$Arguments,
        [System.Collections.Specialized.OrderedDictionary]$Answers = [ordered]@{},
        [int]$TimeoutSec = 300,
        [string]$WorkingDirectory   # aktueller Ordner des Setups; beim Doppelklick ist es der Ordner der Setup-Datei
    )
    Write-Host "   >   $(Split-Path $Exe -Leaf) $($Arguments -join ' ')"
    $start = @{ FilePath = $Exe; ArgumentList = $Arguments; PassThru = $true }
    if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
    $p = Start-Process @start
    $null = $p.Handle   # sonst ist ExitCode nach dem Ende leer
    $seen = [System.Collections.Generic.List[string]]::new()
    $seenAt = @{}
    $done = @{}
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while (-not $p.WaitForExit(250)) {
        foreach ($h in [WtDialogs]::Find($p.Id)) {
            $text = [WtDialogs]::Text($h)
            $id = "$h|$text"   # Fensterkennungen werden wiederverwendet, der Text gehört deshalb dazu
            if ($done.ContainsKey($id)) { continue }
            $key = $Answers.Keys | Where-Object { $text -like "*$_*" } | Select-Object -First 1
            if (-not $key) {
                Stop-Process -Id $p.Id -Force
                throw "[$script:stage] Unerwartete Nachfrage des Setups: $text"
            }
            $done[$id] = $true
            $seen.Add($key)
            $seenAt[$key] = Get-Date
            # Keine typografischen Anführungszeichen in doppelt begrenzten Zeichenketten: PowerShell liest sie als Begrenzer.
            $shown = $text.Substring(0, [Math]::Min(150, $text.Length)).Replace("`r`n", ' ')
            $answer = $Answers[$key]
            if ($answer -is [scriptblock]) { $answer = & $answer }
            $captions = [string[]]@($answer)
            if ($captions.Count -eq 0) {
                Write-Host "   ?   $shown ...  ->  bleibt unbeantwortet"
                continue
            }
            Write-Host "   ?   $shown ...  ->  Knopf $($captions[0])"
            if (-not [WtDialogs]::PressButton($h, $captions)) {
                Stop-Process -Id $p.Id -Force
                throw "[$script:stage] Kein Knopf $($captions -join ' / ') in der Nachfrage: $text"
            }
        }
        if ((Get-Date) -gt $deadline) {
            $open = ([WtDialogs]::Find($p.Id) | ForEach-Object { [WtDialogs]::Text($_) }) -join ' || '
            Stop-Process -Id $p.Id -Force
            throw "[$script:stage] Setup lief nach $TimeoutSec s noch. Offene Fenster: $open"
        }
    }
    [pscustomobject]@{ ExitCode = $p.ExitCode; Seen = $seen; SeenAt = $seenAt }
}

# Relativer Pfad, Größe und SHA-256 jeder Datei – für „hat sich nichts geändert“.
function Get-Snapshot([string]$Dir) {
    Get-ChildItem -LiteralPath $Dir -Recurse -File | Sort-Object FullName | ForEach-Object {
        '{0}|{1}|{2}' -f $_.FullName.Substring($Dir.Length), $_.Length, (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    }
}

function Test-SameSnapshot($a, $b) { -not (Compare-Object -ReferenceObject @($a) -DifferenceObject @($b)) }

# Startet die App und stellt fest, woher sie die .NET-Laufzeit lädt. Ein Starter, der keine Laufzeit findet,
# zeigt nur ein Meldungsfenster – der Prozess lebt dann zwar, lädt aber nie coreclr.dll.
function Get-RuntimeOfApp([string]$Exe, [string]$Label) {
    Stop-App
    $trace = Join-Path $logs "corehost-$Label.log"
    $env:COREHOST_TRACE = '1'
    $env:COREHOST_TRACEFILE = $trace
    try { $p = Start-Process -FilePath $Exe -PassThru } finally {
        Remove-Item Env:COREHOST_TRACE, Env:COREHOST_TRACEFILE -ErrorAction SilentlyContinue
    }
    $coreclr = $null
    $deadline = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $deadline -and -not $p.HasExited -and -not $coreclr) {
        Start-Sleep -Milliseconds 250
        try {
            $p.Refresh()
            $coreclr = ($p.Modules | Where-Object { $_.ModuleName -eq 'coreclr.dll' } | Select-Object -First 1).FileName
        } catch { }
    }
    if (-not $coreclr -and (Test-Path $trace)) {
        # Die App kann sich auf einem Rechner ohne Desktop sofort wieder beenden. Dann zählt das Protokoll des Starters.
        $hit = Select-String -LiteralPath $trace -Pattern '[A-Za-z]:\\[^\r\n\]]*\\coreclr\.dll' -AllMatches | Select-Object -First 1
        if ($hit) { $coreclr = $hit.Matches[0].Value }
    }
    if ($p.HasExited) { Note "App hat sich selbst beendet (Exitcode $($p.ExitCode))" }
    Stop-App
    if (-not $coreclr) {
        if (Test-Path $trace) { Get-Content -LiteralPath $trace -Tail 25 | ForEach-Object { Write-Host "       $_" } }
        throw "[$script:stage] Die App hat keine .NET-Laufzeit geladen: $Exe"
    }
    Write-Host "       Laufzeit: $coreclr"
    $coreclr
}

function Test-Marker { Test-Path -LiteralPath (Join-Path $settingsDir 'autoupdate-paused') }
function Get-AutoUpdate { (Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json).autoUpdate }
function Read-Settings { [System.IO.File]::ReadAllText($settingsFile, [System.Text.Encoding]::UTF8) }
function Write-Settings([string]$text) {
    New-Item -ItemType Directory -Force $settingsDir | Out-Null
    [System.IO.File]::WriteAllText($settingsFile, $text, [System.Text.UTF8Encoding]::new($false))
}

# Text im Fenster → Beschriftung des Knopfes (englisches oder deutsches Windows).
$declineAnswers = [ordered]@{
    'Jetzt installieren?'              = @('No', 'Nein')   # Nachfrage aus DotnetRuntime.nsh
    'bleibt in der bisherigen Version' = @('OK')           # Bescheid aus UpdateDeclined
}

# ---------------------------------------------------------------- 0 Vorbereitung

Step '0 Vorbereitung'
$expected = ((Get-Content -LiteralPath "$setup.sha256" -Raw) -split '\s+')[0]
Check ((Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash -eq $expected) 'Die .sha256 passt zum Setup'

$makensis = @("${env:ProgramFiles(x86)}\NSIS\makensis.exe", "$env:ProgramFiles\NSIS\makensis.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $makensis) { throw 'NSIS nicht gefunden' }
$setupNoRuntime = Join-Path $work 'ForgeGlance-ohne-passende-Laufzeit-setup.exe'
& $makensis /V2 /INPUTCHARSET UTF8 "/DVERSION=$version" "/DSRCDIR=$publishDir" "/DOUTFILE=$setupNoRuntime" `
    '/DDOTNET_MINPATCH=999' "/DDOTNET_ASK_TIMEOUT=$askTimeout" (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (Testfassung) fehlgeschlagen' }
Ok 'Testfassung des Setups gebaut (verlangt eine Laufzeit, die es nicht gibt)'

# ---------------------------------------------------------------- 1 Neuinstallation

Step '1 Neuinstallation, still'
$fresh = Join-Path $work 'frisch'
$r = Invoke-Setup $setup @('/S', "/D=$fresh")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
foreach ($f in 'WidgetTea.exe', 'WidgetTea.dll', 'WidgetTea.runtimeconfig.json', 'LICENSE.txt', 'uninstall.exe') {
    Check (Test-Path (Join-Path $fresh $f)) "$f ist da"
}
Check (-not (Test-Path (Join-Path $fresh 'coreclr.dll'))) 'Das Setup bringt keine .NET-Laufzeit mehr mit'
Check ((Get-ItemProperty $regKey).InstallDir -eq $fresh) 'Installationsort ist vermerkt'
Check ((Get-Item (Join-Path $fresh 'WidgetTea.exe')).VersionInfo.ProductVersion -like "$version*") "Installiert ist Version $version"
$runtime = Get-RuntimeOfApp (Join-Path $fresh 'WidgetTea.exe') 'neuinstallation'
Check ($runtime -match '\\shared\\Microsoft\.NETCore\.App\\10\.0\.\d+\\coreclr\.dll$') 'Die App startet mit der installierten Laufzeit'

Check (-not (Test-Path $oldRegKey)) 'Unter dem alten Schlüssel ohne Hersteller steht nichts'

# So sieht es aus, wenn jemand den Autostart im Task-Manager abgeschaltet hat: Windows legt dafür einen Wert an.
if (-not (Test-Path $startupApprovedKey)) { New-Item -Path $startupApprovedKey -Force | Out-Null }
New-ItemProperty -Path $startupApprovedKey -Name 'WidgetTea' -PropertyType Binary -Value ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) -Force | Out-Null

Start-Process -FilePath (Join-Path $fresh 'uninstall.exe') -ArgumentList '/S' -Wait
$deadline = (Get-Date).AddSeconds(60)
while ((Test-Path $fresh) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
Check (-not (Test-Path $fresh)) 'Deinstallation entfernt den Ordner'
Check (-not (Test-Path $regKey)) 'Deinstallation entfernt die Registry-Einträge'
Check (-not (Test-Path $vendorKey)) 'Der leere Herstellerschlüssel ist auch weg'
Check (-not (Get-ItemProperty -Path $startupApprovedKey -Name 'WidgetTea' -ErrorAction SilentlyContinue)) 'Deinstallation entfernt den Vermerk des Task-Managers zum Autostart'
Check (-not (Get-ItemProperty -Path $runKey -Name 'WidgetTea' -ErrorAction SilentlyContinue)) 'Deinstallation entfernt den Autostart'

# ---------------------------------------------------------------- 2 Ausgangslage 1.0.0

Step "2 Ausgangslage: veröffentlichtes Setup $oldVersion"
$oldSetup = Join-Path $work "WidgetTea-$oldVersion-setup.exe"
Invoke-WebRequest -Uri $oldSetupUrl -OutFile $oldSetup
Invoke-WebRequest -Uri "$oldSetupUrl.sha256" -OutFile "$oldSetup.sha256"
$expected = ((Get-Content -LiteralPath "$oldSetup.sha256" -Raw) -split '\s+')[0]
Check ((Get-FileHash -LiteralPath $oldSetup -Algorithm SHA256).Hash -eq $expected) "Setup $oldVersion geladen, Prüfsumme stimmt"

$dir = Join-Path $work 'update'
$r = Invoke-Setup $oldSetup @('/S', "/D=$dir")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (Test-Path (Join-Path $dir 'coreclr.dll')) "$oldVersion bringt die .NET-Laufzeit selbst mit"
Check ((Get-ItemProperty $oldRegKey).InstallDir -eq $dir) "$oldVersion vermerkt den Installationsort unter dem alten Schlüssel"
Write-Host "       $((Get-ChildItem $dir -Recurse -File).Count) Dateien, $((Get-ChildItem $dir -Directory).Count) Unterordner"

# Beim Update entfernt das Setup genau die Dateien von $oldVersion (installer\Bundled-1.0.0.nsh). Die Liste dort muss
# deshalb mit dem übereinstimmen, was das veröffentlichte Setup wirklich installiert. Die tatsächliche Liste liegt
# bei den Protokollen des Laufs, Ordner mit „\" am Ende.
$oldFiles = @(Get-ChildItem -LiteralPath $dir -Recurse -File | ForEach-Object { $_.FullName.Substring($dir.Length + 1) })
$oldDirs = @(Get-ChildItem -LiteralPath $dir -Recurse -Directory | ForEach-Object { $_.FullName.Substring($dir.Length + 1) })
Set-Content -LiteralPath (Join-Path $logs "dateien-$oldVersion.txt") -Encoding ascii -Value (@($oldFiles | Sort-Object) + @($oldDirs | Sort-Object | ForEach-Object { "$_\" }))
$bundled = Get-Content -LiteralPath (Join-Path $root 'installer\Bundled-1.0.0.nsh')
$listedFiles = @($bundled | ForEach-Object { if ($_ -match '^Delete "\$INSTDIR\\(.+)"$') { $Matches[1] } })
$listedDirs = @($bundled | ForEach-Object { if ($_ -match '^RMDir "\$INSTDIR\\(.+)"$') { $Matches[1] } })
$diff = @(Compare-Object -ReferenceObject $oldFiles -DifferenceObject $listedFiles | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
Check ($diff.Count -eq 0) "Die hinterlegte Liste nennt genau die $($oldFiles.Count) Dateien von $oldVersion (Abweichung: $(($diff | Select-Object -First 5) -join ', '))"
$diff = @(Compare-Object -ReferenceObject $oldDirs -DifferenceObject $listedDirs | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
Check ($diff.Count -eq 0) "und genau die $($oldDirs.Count) Unterordner (Abweichung: $(($diff | Select-Object -First 5) -join ', '))"

# Fremde Dateien: Wer in einen Ordner mit eigenen Dingen installiert hat, darf sie beim Update nicht verlieren.
# Auch keine eigenen DLLs, weder im Hauptordner noch in einem Ordner, der so heißt wie ein Sprachordner der Laufzeit.
Set-Content -LiteralPath (Join-Path $dir 'meine-notizen.txt') -Value 'gehört nicht zu ForgeGlance' -Encoding utf8
Set-Content -LiteralPath (Join-Path $dir 'eigene-bibliothek.dll') -Value 'auch eine DLL kann fremd sein' -Encoding utf8
Set-Content -LiteralPath (Join-Path $dir 'de\fremd.resources.dll') -Value 'und eine im Sprachordner' -Encoding utf8
New-Item -ItemType Directory -Force (Join-Path $dir 'eigener-ordner') | Out-Null
Set-Content -LiteralPath (Join-Path $dir 'eigener-ordner\daten.txt') -Value 'auch nicht' -Encoding utf8

# Einstellungen, wie die App sie schreibt: eingerückt, CRLF, UTF-8 ohne BOM. Der Umlaut steht vor der Stelle,
# die das Setup ändert – käme die Datei dabei durch eine Zeichensatz-Umwandlung, fiele es hier auf.
$settingsOriginal = @(
    '{'
    '  "baseUrl": "https://gitea.example.com",'
    '  "username": "Jörg Müller",'
    '  "refreshMinutes": 15,'
    '  "timeoutSeconds": 10,'
    '  "ignoreCertificateErrors": false,'
    '  "autoUpdate": true,'
    '  "left": 1200.5,'
    '  "top": null,'
    '  "locked": false'
    '}'
) -join "`r`n"
Write-Settings $settingsOriginal
Ok 'Fremde Dateien und Einstellungen angelegt'

# ---------------------------------------------------------------- 3 Still, Laufzeit fehlt

Step '3 /S ohne passende Laufzeit'
$before = Get-Snapshot $dir
$r = Invoke-Setup $setupNoRuntime @('/S') -TimeoutSec 120
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
Check ($r.Seen.Count -eq 0) 'Keine Nachfrage'
Check (Test-SameSnapshot $before (Get-Snapshot $dir)) 'Die vorhandene Installation ist Byte für Byte unverändert'
Check ((Read-Settings) -ceq $settingsOriginal) 'Die Einstellungen sind unverändert'

# ---------------------------------------------------------------- 4 Selbst-Update abgelehnt

Step "4 /S /RESTART ohne passende Laufzeit, Nachfrage abgelehnt (installiert: $oldVersion)"
$r = Invoke-Setup $setupNoRuntime @('/S', '/RESTART') -Answers $declineAnswers -TimeoutSec 180
$settingsNow = Read-Settings   # sofort lesen, bevor eine wieder gestartete App etwas schreiben könnte
$relaunched = $false
$deadline = (Get-Date).AddSeconds(20)
while (-not $relaunched -and (Get-Date) -lt $deadline) {
    $relaunched = [bool](Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue)
    if (-not $relaunched) { Start-Sleep -Milliseconds 500 }
}
Stop-App
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
Check ($r.Seen -contains 'Jetzt installieren?') 'Das Setup hat trotz /S nachgefragt'
Check ($r.Seen -contains 'bleibt in der bisherigen Version') 'Das Setup hat gesagt, wie es weitergeht'
Check (Test-SameSnapshot $before (Get-Snapshot $dir)) 'Die vorhandene Installation ist Byte für Byte unverändert'
Check ($settingsNow -ceq $settingsOriginal.Replace('"autoUpdate": true', '"autoUpdate":false')) 'In den Einstellungen ist genau diese eine Stelle geändert'
Check ((Get-AutoUpdate) -eq $false) 'Automatische Updates sind aus, die Datei ist gültiges JSON'
Check (Test-Marker) 'Der Merker für die Rücknahme liegt neben den Einstellungen'
if ($relaunched) { Ok 'Die alte Version wurde wieder gestartet' } else { Note 'Wiederstart der alten Version hier nicht beobachtet (explorer.exe startet in dieser Sitzung nichts?)' }

# ---------------------------------------------------------------- 5 Update 1.0.0 → neu

Step "5 Update $oldVersion → $version wie vom Updater (/S /RESTART)"
$foreignBefore = Get-Snapshot (Join-Path $dir 'eigener-ordner')
$autostartBefore = (Get-ItemProperty -Path $runKey -Name 'WidgetTea' -ErrorAction SilentlyContinue).WidgetTea
$r = Invoke-Setup $setup @('/S', '/RESTART')
$relaunched = $false
$deadline = (Get-Date).AddSeconds(20)
while (-not $relaunched -and (Get-Date) -lt $deadline) {
    $relaunched = [bool](Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue)
    if (-not $relaunched) { Start-Sleep -Milliseconds 500 }
}
Stop-App
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check ($r.Seen.Count -eq 0) 'Keine Nachfrage'
foreach ($f in 'coreclr.dll', 'hostfxr.dll', 'hostpolicy.dll', 'clrjit.dll', 'createdump.exe', 'System.Private.CoreLib.dll', 'PresentationFramework.dll') {
    Check (-not (Test-Path (Join-Path $dir $f))) "$f ist weg"
}
# Nichts darf liegen bleiben: Im Hauptordner steht genau das, was das neue Setup mitbringt, plus die fremde Datei.
$expectedFiles = @(@(Get-ChildItem -LiteralPath $publishDir -File | ForEach-Object Name) + 'LICENSE.txt', 'uninstall.exe', 'WidgetTea-installed-files.txt', 'meine-notizen.txt', 'eigene-bibliothek.dll' | Sort-Object)
$actualFiles = @(Get-ChildItem -LiteralPath $dir -File | ForEach-Object Name | Sort-Object)
Write-Host "       Hauptordner: $($actualFiles -join ', ')"
$unexpected = @(Compare-Object -ReferenceObject $expectedFiles -DifferenceObject $actualFiles | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
Check ($unexpected.Count -eq 0) "Im Hauptordner liegt genau das neue Programm, seine Dateiliste und die fremden Dateien (Abweichung: $($unexpected -join ', '))"
$subdirs = @(Get-ChildItem -LiteralPath $dir -Directory | ForEach-Object Name | Sort-Object)
Check (($subdirs -join '|') -eq 'de|eigener-ordner') "Die Sprachordner der Laufzeit sind weg, bis auf den mit der fremden Datei (übrig: $($subdirs -join ', '))"
$inDe = @(Get-ChildItem -LiteralPath (Join-Path $dir 'de') -File | ForEach-Object Name)
Check (($inDe -join '|') -eq 'fremd.resources.dll') "Dort liegt nur noch die fremde Datei (übrig: $($inDe -join ', '))"
Check (Test-Path (Join-Path $dir 'meine-notizen.txt')) 'Die fremde Datei im Hauptordner ist noch da'
Check (Test-Path (Join-Path $dir 'eigene-bibliothek.dll')) 'Die fremde DLL im Hauptordner ist noch da'
Check (Test-SameSnapshot $foreignBefore (Get-Snapshot (Join-Path $dir 'eigener-ordner'))) 'Der fremde Unterordner ist unverändert'
Check ((Get-Item (Join-Path $dir 'WidgetTea.exe')).VersionInfo.ProductVersion -like "$version*") "Installiert ist Version $version"
# Der Updater ruft ohne /D= auf: Das Setup fand den Ordner unter dem alten Schlüssel und zieht den Eintrag um.
Check ((Get-ItemProperty $regKey -ErrorAction SilentlyContinue).InstallDir -eq $dir) 'Der Installationsort steht jetzt unter dem Herstellerschlüssel'
Check (-not (Test-Path $oldRegKey)) 'Der alte Schlüssel ohne Hersteller ist weg'
# Der neue Name: ein Eintrag im Startmenü und unter „Apps“, keine zweite Installation daneben, der Autostart bleibt.
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
Check ((Test-Path (Join-Path $startMenu 'ForgeGlance.lnk')) -and -not (Test-Path (Join-Path $startMenu 'WidgetTea.lnk'))) 'Im Startmenü steht nur noch ForgeGlance'
$uninstallKeys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
Check ((Get-ItemProperty "$uninstallKeys\WidgetTea").DisplayName -like 'ForgeGlance*') 'Der vorhandene Eintrag unter „Apps“ trägt den neuen Namen'
Check (-not (Test-Path "$uninstallKeys\ForgeGlance")) 'Ein zweiter Eintrag unter „Apps“ ist nicht entstanden'
$autostartAfter = (Get-ItemProperty -Path $runKey -Name 'WidgetTea' -ErrorAction SilentlyContinue).WidgetTea
Check ([bool]$autostartAfter -eq [bool]$autostartBefore) "Der Autostart ist wie vorher (vorher: '$autostartBefore', nachher: '$autostartAfter')"
if ($autostartAfter) { Check (Test-Path -LiteralPath $autostartAfter.Trim('"')) 'Der Autostart zeigt auf eine vorhandene EXE' }
Check (-not (Get-ItemProperty -Path $runKey -Name 'ForgeGlance' -ErrorAction SilentlyContinue)) 'Ein zweiter Autostart ist nicht entstanden'
Check ((Read-Settings) -ceq $settingsOriginal) 'Die Einstellungen sind wieder genau wie vorher, automatische Updates an'
Check (-not (Test-Marker)) 'Der Merker ist gelöscht'
if ($relaunched) { Ok 'Das Setup hat die neue Version gestartet' } else { Note 'Start durch das Setup hier nicht beobachtet (explorer.exe startet in dieser Sitzung nichts?)' }
$runtime = Get-RuntimeOfApp (Join-Path $dir 'WidgetTea.exe') 'nach-update'
Check ($runtime -match '\\shared\\Microsoft\.NETCore\.App\\10\.0\.\d+\\coreclr\.dll$') 'Die App startet nach dem Update mit der installierten Laufzeit'

# ---------------------------------------------------------------- 6 Ablehnen auf der neuen Fassung

Step "6 /S /RESTART ohne passende Laufzeit, abgelehnt (installiert: $version)"
$before = Get-Snapshot $dir
$r = Invoke-Setup $setupNoRuntime @('/S', '/RESTART') -Answers $declineAnswers -TimeoutSec 180
$settingsNow = Read-Settings
Stop-App
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
Check (Test-SameSnapshot $before (Get-Snapshot $dir)) 'Die vorhandene Installation ist Byte für Byte unverändert'
Check ($settingsNow -ceq $settingsOriginal.Replace('"autoUpdate": true', '"autoUpdate":false')) 'Automatische Updates sind aus'
Check (Test-Marker) 'Der Merker ist gesetzt'
# Die App speichert ihre Einstellungen neu (etwa nach dem Verschieben des Fensters) und schreibt dabei „: false“.
Write-Settings $settingsOriginal.Replace('"autoUpdate": true', '"autoUpdate": false')

# ---------------------------------------------------------------- 7 Update neu → neu

Step "7 Update $version → $version (/S /RESTART)"
$r = Invoke-Setup $setup @('/S', '/RESTART')
Start-Sleep -Seconds 3
Stop-App
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (Test-Path (Join-Path $dir 'meine-notizen.txt')) 'Die fremde Datei im Hauptordner ist noch da'
Check (Test-SameSnapshot $foreignBefore (Get-Snapshot (Join-Path $dir 'eigener-ordner'))) 'Der fremde Unterordner ist unverändert'
Check ((Read-Settings) -ceq $settingsOriginal.Replace('"autoUpdate": true', '"autoUpdate": true ')) 'Automatische Updates sind wieder an, sonst ist nichts geändert'
Check ((Get-AutoUpdate) -eq $true) 'Die Datei ist gültiges JSON'
Check (-not (Test-Marker)) 'Der Merker ist gelöscht'

# ---------------------------------------------------------------- 8 Niemand antwortet

Step "8 /S /RESTART ohne passende Laufzeit, niemand antwortet (Zeitablauf $askTimeout s)"
Write-Settings $settingsOriginal
$before = Get-Snapshot $dir
$script:runningWhileHintOpen = $false
$timeoutAnswers = [ordered]@{
    'Auf die Nachfrage kam keine Antwort' = {
        # Der Hinweis steht noch auf dem Schirm. Das Widget muss trotzdem schon wieder laufen – sonst bliebe es
        # geschlossen, bis jemand zurückkommt.
        $limit = (Get-Date).AddSeconds(30)
        while (-not (Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue) -and (Get-Date) -lt $limit) { Start-Sleep -Milliseconds 500 }
        $script:runningWhileHintOpen = [bool](Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue)
        @('OK')
    }
    'Jetzt installieren?'                 = @()   # niemand antwortet
}
$r = Invoke-Setup $setupNoRuntime @('/S', '/RESTART') -Answers $timeoutAnswers -TimeoutSec 180
$settingsNow = Read-Settings
Stop-App
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
Check ($r.Seen -contains 'Jetzt installieren?') 'Das Setup hat nachgefragt'
Check ($r.Seen -contains 'Auf die Nachfrage kam keine Antwort') 'Nach dem Zeitablauf sagt das Setup, was geschehen ist'
$waited = ($r.SeenAt['Auf die Nachfrage kam keine Antwort'] - $r.SeenAt['Jetzt installieren?']).TotalSeconds
Check ($waited -ge ($askTimeout - 2) -and $waited -le ($askTimeout + 20)) "Die Nachfrage blieb etwa $askTimeout s stehen (gemessen: $([int]$waited) s)"
Check $script:runningWhileHintOpen 'Das Widget lief schon wieder, während der Hinweis noch offen war'
Check (Test-SameSnapshot $before (Get-Snapshot $dir)) 'Die vorhandene Installation ist Byte für Byte unverändert'
Check ($settingsNow -ceq $settingsOriginal.Replace('"autoUpdate": true', '"autoUpdate":false')) 'Automatische Updates sind ausgesetzt wie bei Nein'
Check (Test-Marker) 'Der Merker ist gesetzt'

# ---------------------------------------------------------------- 9 Deinstallation, fremde Dateien bleiben

Step '9 Deinstallation mit fremden Dateien im Ordner'
Start-Process -FilePath (Join-Path $dir 'uninstall.exe') -ArgumentList '/S' -Wait
$deadline = (Get-Date).AddSeconds(60)
while ((Test-Path (Join-Path $dir 'uninstall.exe')) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
$left = @(Get-ChildItem -LiteralPath $dir -Recurse -File | ForEach-Object { $_.FullName.Substring($dir.Length + 1) } | Sort-Object)
Write-Host "       Übrig: $($left -join ', ')"
$foreign = @('de\fremd.resources.dll', 'eigene-bibliothek.dll', 'eigener-ordner\daten.txt', 'meine-notizen.txt')
Check (-not (Compare-Object -ReferenceObject $foreign -DifferenceObject $left)) 'Im Ordner liegen nur noch die fremden Dateien'
Check (Test-SameSnapshot $foreignBefore (Get-Snapshot (Join-Path $dir 'eigener-ordner'))) 'Der fremde Unterordner ist unverändert'
Check (-not (Test-Path $regKey)) 'Die Registry-Einträge sind weg'
Check (-not (Get-ItemProperty -Path $runKey -Name 'WidgetTea' -ErrorAction SilentlyContinue)) 'Der Autostart ist weg'
Check (-not (Test-Path (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\ForgeGlance.lnk'))) 'Die Verknüpfung im Startmenü ist weg'
Check (Test-Path -LiteralPath $settingsFile) 'Die Einstellungen des Nutzers bleiben liegen (Benutzerdaten nicht abgewählt)'

# ---------------------------------------------------------------- 10 Fremde Programme neben dem Setup

Step '10 Fremde Programme neben dem Setup werden nicht ausgeführt'
# Das Setup ruft Hilfsprogramme von Windows auf. Nennt es sie nur beim Namen, sucht Windows zuerst im Ordner des
# Setups und im aktuellen Ordner, und beim Doppelklick ist das der Ordner, in dem die Setup-Datei liegt. Die Köder
# hier sind harmlose Programme mit den Namen dieser Hilfsprogramme: Sie schreiben nur auf, dass sie gestartet wurden.
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw 'csc.exe von .NET Framework 4 fehlt, die Köder lassen sich nicht bauen' }
$baitLog = Join-Path $work 'koeder-gelaufen.txt'
$baitExe = Join-Path $work 'koeder.exe'
$sleeperExe = Join-Path $work 'schlaefer.exe'
Set-Content -LiteralPath (Join-Path $work 'koeder.cs') -Encoding ascii -Value @'
using System;
using System.Diagnostics;
using System.IO;
public static class Koeder
{
    public static int Main(string[] args)
    {
        try
        {
            File.AppendAllText(Environment.GetEnvironmentVariable("WIDGETTEA_KOEDER"),
                Process.GetCurrentProcess().MainModule.FileName + " " + string.Join(" ", args) + Environment.NewLine);
        }
        catch { }
        return 1;
    }
}
'@
Set-Content -LiteralPath (Join-Path $work 'schlaefer.cs') -Encoding ascii -Value @'
public static class Schlaefer
{
    public static void Main() { System.Threading.Thread.Sleep(600000); }
}
'@
& $csc /nologo "/out:$baitExe" (Join-Path $work 'koeder.cs') | Out-Null
if ($LASTEXITCODE) { throw 'Der Köder ließ sich nicht übersetzen' }
& $csc /nologo "/out:$sleeperExe" (Join-Path $work 'schlaefer.cs') | Out-Null
if ($LASTEXITCODE) { throw 'Der Schläfer ließ sich nicht übersetzen' }

# Ordner mit einer Kopie des Setups und den Ködern daneben; liefert den Pfad der Kopie.
function New-BaitFolder([string]$Name, [string]$SetupFile) {
    $folder = Join-Path $work $Name
    New-Item -ItemType Directory -Force $folder | Out-Null
    Copy-Item -LiteralPath $SetupFile -Destination $folder
    foreach ($n in 'cmd.exe', 'tasklist.exe', 'find.exe', 'taskkill.exe', 'where.exe', 'winget.exe') {
        Copy-Item -LiteralPath $baitExe -Destination (Join-Path $folder $n)
    }
    Join-Path $folder (Split-Path $SetupFile -Leaf)
}

function Show-BaitLog {
    if (Test-Path -LiteralPath $baitLog) { Get-Content -LiteralPath $baitLog | ForEach-Object { Write-Host "       Köder: $_" } }
}

function Wait-Gone([string]$Path) {
    $deadline = (Get-Date).AddSeconds(60)
    while ((Test-Path -LiteralPath $Path) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
}

$env:WIDGETTEA_KOEDER = $baitLog
$sleeper = $null
try {
    Start-Process -FilePath $baitExe -ArgumentList 'Selbsttest' -Wait -WindowStyle Hidden
    Check ((Test-Path -LiteralPath $baitLog) -and (Get-Content -LiteralPath $baitLog -Raw) -like '*Selbsttest*') 'Der Köder meldet sich, wenn er gestartet wird'
    Remove-Item -LiteralPath $baitLog

    # Gegenprobe: Das veröffentlichte Setup ruft cmd.exe und taskkill noch ohne Pfad auf. Schlägt der Köder dort
    # nicht an, taugt diese Stufe nicht als Prüfung.
    $oldBait = New-BaitFolder 'koeder-alt' $oldSetup
    $oldTarget = Join-Path $work 'koeder-alt-ziel'
    $r = Invoke-Setup $oldBait @('/S', "/D=$oldTarget") -WorkingDirectory (Split-Path $oldBait)
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    Show-BaitLog
    Check (Test-Path -LiteralPath $baitLog) "Gegenprobe: Das veröffentlichte Setup $oldVersion startet einen Köder"
    Remove-Item -LiteralPath $baitLog
    Start-Process -FilePath (Join-Path $oldTarget 'uninstall.exe') -ArgumentList '/S' -Wait
    Wait-Gone $oldTarget

    # Das gebaute Setup, frische Installation.
    $newBait = New-BaitFolder 'koeder-neu' $setup
    $target = Join-Path $work 'koeder-neu-ziel'
    $r = Invoke-Setup $newBait @('/S', "/D=$target") -WorkingDirectory (Split-Path $newBait)
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    Check (Test-Path (Join-Path $target 'WidgetTea.exe')) 'Die Installation ist vollständig'
    Show-BaitLog
    Check (-not (Test-Path -LiteralPath $baitLog)) 'Das Setup hat keinen Köder gestartet'

    # Dasselbe, während im Zielordner ein Programm namens WidgetTea.exe läuft. Jetzt muss das Setup es beenden,
    # ruft also auch taskkill auf.
    Copy-Item -LiteralPath $sleeperExe -Destination (Join-Path $target 'WidgetTea.exe') -Force
    $sleeper = Start-Process -FilePath (Join-Path $target 'WidgetTea.exe') -PassThru -WindowStyle Hidden
    $null = $sleeper.Handle
    Start-Sleep -Seconds 1
    Check (-not $sleeper.HasExited) 'Im Zielordner läuft ein Programm namens WidgetTea.exe'
    $r = Invoke-Setup $newBait @('/S', "/D=$target") -WorkingDirectory (Split-Path $newBait)
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    Check ($sleeper.WaitForExit(5000)) 'Das Setup hat das laufende Programm beendet'
    Check ((Get-Item (Join-Path $target 'WidgetTea.exe')).VersionInfo.ProductVersion -like "$version*") 'Im Zielordner liegt wieder das echte Programm'
    Show-BaitLog
    Check (-not (Test-Path -LiteralPath $baitLog)) 'Auch dabei hat das Setup keinen Köder gestartet'

    Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
    Wait-Gone $target
    Check (-not (Test-Path $target)) 'Die Deinstallation entfernt den Ordner'
    Check (-not (Test-Path $regKey)) 'Die Registry-Einträge sind weg'
}
finally {
    Remove-Item Env:WIDGETTEA_KOEDER -ErrorAction SilentlyContinue
    if ($sleeper -and -not $sleeper.HasExited) { Stop-Process -Id $sleeper.Id -Force -ErrorAction SilentlyContinue }
}

# Und im Quelltext: Jeder Aufruf eines Programms nennt es mit vollem Pfad.
$calls = @(Get-ChildItem -LiteralPath (Join-Path $root 'installer') -Recurse -File -Include '*.nsi', '*.nsh' |
    Select-String -Pattern '^\s*(nsExec::\w+|Exec|ExecWait)\s+''(.+)''\s*$')
Check ($calls.Count -ge 4) "Aufrufe von Programmen im Quelltext des Setups gefunden: $($calls.Count)"
$bare = @($calls | Where-Object { $_.Matches[0].Groups[2].Value -notmatch '^"(\$(SYSDIR|WINDIR|LOCALAPPDATA)\\|\$\{DOTNET_WINGET_EXE\}")' })
foreach ($b in $bare) { Write-Host "       $($b.Filename):$($b.LineNumber): $($b.Line.Trim())" }
Check ($bare.Count -eq 0) 'Jeder davon nennt das Programm mit vollem Pfad'
$wingetDefault = Select-String -LiteralPath (Join-Path $root 'installer\DotnetRuntime.nsh') -Pattern '^\s*!define DOTNET_WINGET_EXE "(.+)"' | Select-Object -First 1
Check ($wingetDefault -and $wingetDefault.Matches[0].Groups[1].Value -like '$LOCALAPPDATA\*') 'winget steht in der Vorgabe mit vollem Pfad'

# winget ruft das Setup über seinen festen Ort im Benutzerprofil auf. Ob nsExec es von dort starten kann, zeigt ein
# Probe-Setup mit genau diesem Aufruf. Gibt es winget auf diesem Rechner nicht, muss nsExec das als "error" melden
# und trotzdem zwei Werte auf den Stapel legen, denn das Setup holt zwei herunter.
$probeNsi = Join-Path $work 'winget-probe.nsi'
$probeExe = Join-Path $work 'winget-probe.exe'
$probeOut = Join-Path $work 'winget-probe.txt'
Set-Content -LiteralPath $probeNsi -Encoding ascii -Value @'
Unicode true
RequestExecutionLevel user
SilentInstall silent
OutFile "${OUTFILE}"
Section
  Push "unten"
  nsExec::ExecToStack '"$LOCALAPPDATA\Microsoft\WindowsApps\winget.exe" --version'
  Pop $1
  Pop $0
  Pop $3
  FileOpen $2 "${RESULT}" w
  FileWrite $2 "$1|$0|$3"
  FileClose $2
SectionEnd
'@
& $makensis /V2 "/DOUTFILE=$probeExe" "/DRESULT=$probeOut" $probeNsi | Out-Null
if ($LASTEXITCODE) { throw 'makensis (winget-Probe) fehlgeschlagen' }
Start-Process -FilePath $probeExe -Wait
$probe = ((Get-Content -LiteralPath $probeOut -Raw) -replace '\s+', ' ').Trim()
if (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe')) {
    Check ($probe -match '^0\|v?\d+\.\d+.*\|unten$') "winget ist vorhanden und antwortet über den festen Pfad: $probe"
} else {
    Check ($probe -match '^error\|\|unten$') "winget fehlt auf diesem Rechner, und nsExec meldet das als error: $probe"
}

# ---------------------------------------------------------------- 11 Laufende App gezielt erkennen

Step '11 Das Setup erkennt die laufende App an ihr selbst, nicht am Programmnamen'
# Zwei Stellvertreter: Der Schläfer aus Stufe 10 heißt nur WidgetTea.exe. Der Halter hält zusätzlich den Mutex,
# mit dem die App eine zweite Instanz verhindert, und gilt dem Setup deshalb als laufendes ForgeGlance.
$holderExe = Join-Path $work 'halter.exe'
Set-Content -LiteralPath (Join-Path $work 'halter.cs') -Encoding ascii -Value @'
public static class Halter
{
    public static void Main()
    {
        bool created;
        using (new System.Threading.Mutex(true, @"Local\WidgetTea.SingleInstance", out created))
        {
            System.Threading.Thread.Sleep(600000);
        }
    }
}
'@
& $csc /nologo "/out:$holderExe" (Join-Path $work 'halter.cs') | Out-Null
if ($LASTEXITCODE) { throw 'Der Halter ließ sich nicht übersetzen' }

# Testfassung des Setups, die nichts beendet: An ihr zeigt sich, dass das Setup aufgibt.
$setupNoKill = Join-Path $work 'ForgeGlance-beendet-nichts-setup.exe'
& $makensis /V2 /INPUTCHARSET UTF8 "/DVERSION=$version" "/DSRCDIR=$publishDir" "/DOUTFILE=$setupNoKill" `
    '/DCLOSE_APP_NO_KILL=1' (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (Testfassung ohne Beenden) fehlgeschlagen' }

# Startet einen Stellvertreter unter dem Namen WidgetTea.exe aus dem angegebenen Ordner.
function Start-StandIn([string]$Program, [string]$Folder) {
    New-Item -ItemType Directory -Force $Folder | Out-Null
    Copy-Item -LiteralPath $Program -Destination (Join-Path $Folder 'WidgetTea.exe') -Force
    $p = Start-Process -FilePath (Join-Path $Folder 'WidgetTea.exe') -PassThru -WindowStyle Hidden
    $null = $p.Handle
    Start-Sleep -Seconds 1
    if ($p.HasExited) { throw "[$script:stage] Der Stellvertreter in $Folder hat sich sofort beendet" }
    $p
}

$target = Join-Path $work 'gezielt'
$standIns = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
try {
    # a) Ein fremdes Programm gleichen Namens in einem anderen Ordner geht das Setup nichts an.
    $stranger = Start-StandIn $sleeperExe (Join-Path $work 'fremdes-programm')
    $standIns.Add($stranger)
    $r = Invoke-Setup $setup @('/S', "/D=$target") -TimeoutSec 120
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    Check ((Get-Item (Join-Path $target 'WidgetTea.exe')).VersionInfo.ProductVersion -like "$version*") 'Die Installation ist vollständig'
    Check (-not $stranger.HasExited) 'Das fremde Programm gleichen Namens läuft weiter'
    Stop-Process -Id $stranger.Id -Force

    # b) Ein ForgeGlance aus einem anderen Ordner (zweite Installation) hält den Mutex der App und wird beendet.
    $second = Start-StandIn $holderExe (Join-Path $work 'zweite-installation')
    $standIns.Add($second)
    $r = Invoke-Setup $setup @('/S', "/D=$target") -TimeoutSec 120
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    Check ($second.WaitForExit(5000)) 'Das laufende ForgeGlance aus dem anderen Ordner wurde beendet'

    # c) Lässt sich die App nicht beenden, gibt das Setup auf, statt endlos zu wiederholen.
    $blocker = Start-StandIn $sleeperExe $target
    $standIns.Add($blocker)
    $before = Get-Snapshot $target
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-Setup $setupNoKill @('/S', "/D=$target") -TimeoutSec 120
    $watch.Stop()
    Check ($r.ExitCode -eq 2) "Exitcode 2, abgebrochen (war $($r.ExitCode))"
    Write-Host "       aufgegeben nach $([int]$watch.Elapsed.TotalSeconds) s"
    Check (-not $blocker.HasExited) 'Das Programm im Zielordner läuft noch'
    Check (Test-SameSnapshot $before (Get-Snapshot $target)) 'Am Installationsordner hat sich nichts geändert'
    Stop-Process -Id $blocker.Id -Force
    $blocker.WaitForExit(5000) | Out-Null

    # d) Die Deinstallation beendet die laufende App und räumt auf.
    $r = Invoke-Setup $setup @('/S', "/D=$target") -TimeoutSec 120
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    $running = Start-StandIn $holderExe $target
    $standIns.Add($running)
    Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
    Wait-Gone $target
    Check ($running.WaitForExit(5000)) 'Die Deinstallation hat die laufende App beendet'
    Check (-not (Test-Path $target)) 'Die Deinstallation entfernt den Ordner'
    Check (-not (Test-Path $regKey)) 'Die Registry-Einträge sind weg'
}
finally {
    foreach ($p in $standIns) {
        if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
}

# ---------------------------------------------------------------- 12 Wegfallende Dateien

Step '12 Dateien, die in der neuen Fassung wegfallen, verschwinden beim Update'
# Als „frühere Fassung" dient dasselbe Programm mit drei Dateien mehr. Das gebaute Setup kennt sie nicht; es
# erfährt von ihnen nur aus der Dateiliste, die das frühere Setup im Installationsordner hinterlassen hat.
$earlierPayload = Join-Path $work 'programm-frueher'
Copy-Item -LiteralPath $publishDir -Destination $earlierPayload -Recurse
Set-Content -LiteralPath (Join-Path $earlierPayload 'alte-bibliothek.dll') -Value 'fällt später weg' -Encoding utf8
New-Item -ItemType Directory -Force (Join-Path $earlierPayload 'alt'), (Join-Path $earlierPayload 'alt-leer') | Out-Null
Set-Content -LiteralPath (Join-Path $earlierPayload 'alt\daten.bin') -Value 'auch' -Encoding utf8
Set-Content -LiteralPath (Join-Path $earlierPayload 'alt-leer\rest.bin') -Value 'auch' -Encoding utf8
$setupEarlier = Join-Path $work 'ForgeGlance-frueher-setup.exe'
& $makensis /V2 /INPUTCHARSET UTF8 "/DVERSION=$version" "/DSRCDIR=$earlierPayload" "/DOUTFILE=$setupEarlier" (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (frühere Fassung) fehlgeschlagen' }

$target = Join-Path $work 'wegfall'
$manifest = Join-Path $target 'WidgetTea-installed-files.txt'
$r = Invoke-Setup $setupEarlier @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
$listed = @(Get-Content -LiteralPath $manifest)
Write-Host "       Dateiliste der früheren Fassung: $($listed -join ', ')"
Check ($listed[0] -ceq 'WidgetTea installed files 1') 'Die Liste beginnt mit der Kennzeile'
foreach ($entry in 'WidgetTea.exe', 'alte-bibliothek.dll', 'alt\daten.bin', 'alt-leer\rest.bin', 'LICENSE.txt', 'alt\', 'alt-leer\') {
    Check ($listed -contains $entry) "Die Liste nennt $entry"
}
# Fremdes dazu: eine DLL im Hauptordner und eine Datei in einem Ordner, den die frühere Fassung angelegt hat.
Set-Content -LiteralPath (Join-Path $target 'meine.dll') -Value 'fremd' -Encoding utf8
Set-Content -LiteralPath (Join-Path $target 'alt\meins.txt') -Value 'fremd' -Encoding utf8

$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (-not (Test-Path (Join-Path $target 'alte-bibliothek.dll'))) 'Die weggefallene Datei im Hauptordner ist weg'
Check (-not (Test-Path (Join-Path $target 'alt\daten.bin'))) 'Die weggefallene Datei im Unterordner ist weg'
Check (-not (Test-Path (Join-Path $target 'alt-leer'))) 'Der Ordner, der danach leer war, ist weg'
Check (Test-Path (Join-Path $target 'alt\meins.txt')) 'Die fremde Datei im Unterordner ist noch da, der Ordner also auch'
Check (Test-Path (Join-Path $target 'meine.dll')) 'Die fremde DLL im Hauptordner ist noch da'
Check ((Get-Item (Join-Path $target 'WidgetTea.exe')).VersionInfo.ProductVersion -like "$version*") 'Das Programm ist vollständig installiert'
$listed = @(Get-Content -LiteralPath $manifest)
Check (-not ($listed -contains 'alte-bibliothek.dll')) 'Die neue Dateiliste nennt die weggefallene Datei nicht mehr'

# Eine Liste, die aus dem Ordner hinausweist oder mehr als eine Datei meint, wird an diesen Stellen nicht befolgt.
$outside = Join-Path $work 'draussen.txt'
Set-Content -LiteralPath $outside -Value 'liegt außerhalb' -Encoding utf8
Add-Content -LiteralPath $manifest -Encoding ascii -Value '..\draussen.txt', $outside, '*.dll', '\draussen.txt', 'alt\..\..\draussen.txt'
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (Test-Path -LiteralPath $outside) 'Die Datei außerhalb des Installationsordners ist noch da'
Check (Test-Path (Join-Path $target 'meine.dll')) 'Der Platzhalter *.dll hat die fremde DLL nicht getroffen'

# Eine Datei dieses Namens ohne die Kennzeile stammt nicht vom Setup, etwa von einem anderen Programm im selben
# Ordner. Sie wird gar nicht befolgt, auch nicht für schlichte Pfade.
Set-Content -LiteralPath $manifest -Encoding ascii -Value 'meine.dll', 'alt\meins.txt'
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check ((Test-Path (Join-Path $target 'meine.dll')) -and (Test-Path (Join-Path $target 'alt\meins.txt'))) 'Eine Liste ohne Kennzeile wird nicht befolgt'
Check ((Get-Content -LiteralPath $manifest -TotalCount 1) -ceq 'WidgetTea installed files 1') 'Danach liegt dort wieder die Liste des Setups'

Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone (Join-Path $target 'uninstall.exe')
$left = @(Get-ChildItem -LiteralPath $target -Recurse -File | ForEach-Object { $_.FullName.Substring($target.Length + 1) })
Write-Host "       Übrig: $($left -join ', ')"
Check (-not (Compare-Object -ReferenceObject @('alt\meins.txt', 'meine.dll') -DifferenceObject $left)) 'Nach der Deinstallation liegen dort nur noch die fremden Dateien'
Check (-not (Test-Path $regKey)) 'Die Registry-Einträge sind weg'

# ---------------------------------------------------------------- 13 Gescheitertes Selbst-Update

Step '13 Scheitert die Installation beim Selbst-Update, startet das Setup die App wieder'
# Die Testfassung aus Stufe 11, die nichts beendet, scheitert an der laufenden App. Mit /RESTART muss das Setup
# danach die App starten. Der Aufruf trifft hier den Stellvertreter: Von ihm läuft dann eine zweite Instanz.
$target = Join-Path $work 'neustart'
$targetExe = Join-Path $target 'WidgetTea.exe'
# Beim Aufruf in @( ) setzen: Eine Funktion gibt ein einzelnes Ergebnis nicht als Liste zurück.
function Get-TargetProcesses { Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $targetExe } }
try {
    $r = Invoke-Setup $setup @('/S', "/D=$target")
    Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
    Start-StandIn $sleeperExe $target | Out-Null
    Check (@(Get-TargetProcesses).Count -eq 1) 'Im Zielordner läuft die App (ein Stellvertreter)'

    $r = Invoke-Setup $setupNoKill @('/S', '/RESTART', "/D=$target") -TimeoutSec 180
    Check ($r.ExitCode -eq 2) "Exitcode 2, abgebrochen (war $($r.ExitCode))"
    $deadline = (Get-Date).AddSeconds(30)
    while (@(Get-TargetProcesses).Count -lt 2 -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
    Check (@(Get-TargetProcesses).Count -ge 2) 'Das Setup hat die App nach dem Scheitern wieder gestartet'
}
finally {
    Get-TargetProcesses | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
}
Start-Sleep -Seconds 1
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $target
Check (-not (Test-Path $target)) 'Die Deinstallation entfernt den Ordner'

# ---------------------------------------------------------------- 14 Der Weg nach „Ja"

Step '14 Laufzeit fehlt, Antwort Ja: winget oder der Ausweichweg'
# Zwei weitere Testfassungen. Beide verlangen eine Laufzeit, die es nicht gibt, warten kurz und öffnen keinen
# Browser. Der einen fehlt winget (sie sucht es an einem Ort, den es nicht gibt), die andere soll über winget ein
# Paket installieren, das es nicht gibt. Am Rechner ändert sich dabei nichts.
$retryTimeout = 10
$common = @('/V2', '/INPUTCHARSET', 'UTF8', "/DVERSION=$version", "/DSRCDIR=$publishDir", '/DDOTNET_MINPATCH=999',
    "/DDOTNET_ASK_TIMEOUT=$askTimeout", "/DDOTNET_RETRY_TIMEOUT=$retryTimeout", '/DDOTNET_URL=')
$setupNoWinget = Join-Path $work 'ForgeGlance-ohne-winget-setup.exe'
& $makensis @common "/DOUTFILE=$setupNoWinget" '/DDOTNET_WINGET_EXE=C:\gibt-es-nicht\winget.exe' (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (Testfassung ohne winget) fehlgeschlagen' }
$setupWingetFails = Join-Path $work 'ForgeGlance-winget-scheitert-setup.exe'
& $makensis @common "/DOUTFILE=$setupWingetFails" '/DDOTNET_WINGET=ForgeGlance.Pruefung.GibtEsNicht' (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (Testfassung mit unbekanntem Paket) fehlgeschlagen' }

$nowhere = Join-Path $work 'nirgends'

# „Wiederholen/Abbrechen“ erscheint, während sich der Browser mit dem Download öffnet. Es muss vor ihm liegen,
# sonst findet der Nutzer nach der Installation der Laufzeit das Fenster nicht, in dem es weitergeht (Issue 11).
# Geprüft wird, solange es offen ist: „immer im Vordergrund“ und, wenn $Cover, auch dann noch zuoberst, wenn ein
# anderes Programm maximiert davor aufgeht (hier der Editor statt des Browsers).
$script:front = $null
function Test-RetryFront([switch]$Cover, [string[]]$Answer = @('Cancel', 'Abbrechen')) {
    # $h ist das Fenster, das Invoke-Setup gerade beantwortet (der Skriptblock läuft in dessen Bereich)
    $result = [ordered]@{ Topmost = [WtDialogs]::IsTopmost($h); Covered = $false; Visible = $null }
    if ($Cover) {
        Start-Process -FilePath "$env:WINDIR\System32\notepad.exe" -WindowStyle Maximized
        $until = (Get-Date).AddSeconds(15)
        do {
            Start-Sleep -Milliseconds 250
            $editor = @(Get-Process -Name 'notepad' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
        } while (-not $editor -and (Get-Date) -lt $until)
        $result.Covered = [bool]$editor
        Start-Sleep -Seconds 1
        $result.Visible = [WtDialogs]::VisibleAtCenter($h)
        Get-Process -Name 'notepad' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    $script:front = [pscustomobject]$result
    $Answer
}
function Check-RetryFront([switch]$Cover, [string]$What = '„Wiederholen/Abbrechen“') {
    Check ($null -ne $script:front) "$What wurde geprüft, solange es offen war"
    Check $script:front.Topmost "$What ist immer im Vordergrund"
    if ($Cover) {
        Check $script:front.Covered 'Der Editor ging maximiert auf'
        Check $script:front.Visible "$What bleibt sichtbar, wenn ein anderes Programm maximiert davor aufgeht"
    }
    $script:front = $null
}
$ask = 'Jetzt installieren?'
$banner = 'Windows-Abfrage bitte'
$retry = 'wird von Microsoft heruntergeladen'

# a) Ohne winget: kein Hinweis auf die Windows-Abfrage, gleich „Wiederholen/Abbrechen".
$r = Invoke-Setup $setupNoWinget @('/S', '/RESTART', "/D=$nowhere") ([ordered]@{
    $ask    = @('Yes', 'Ja')
    $banner = @()
    $retry  = { Test-RetryFront }
})
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
Check ($r.Seen -contains $retry) 'Nach Ja kam „Wiederholen/Abbrechen"'
Check-RetryFront
Check (-not ($r.Seen -contains $banner)) 'winget wurde nicht aufgerufen (es fehlt)'
Check (-not (Test-Path $nowhere)) 'Installiert wurde nichts'

# b) Dasselbe, und niemand antwortet auf „Wiederholen/Abbrechen": Es wartet nicht ewig.
$r = Invoke-Setup $setupNoWinget @('/S', '/RESTART', "/D=$nowhere") ([ordered]@{
    $ask   = @('Yes', 'Ja')
    $retry = @()
}) -TimeoutSec 120
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
$stood = [int]((Get-Date) - $r.SeenAt[$retry]).TotalSeconds
Check ($stood -ge ($retryTimeout - 2) -and $stood -le ($retryTimeout + 20)) "Wiederholen/Abbrechen verschwand nach dem Zeitablauf von selbst (stand etwa $stood s, eingestellt $retryTimeout s)"
Check (-not (Test-Path $nowhere)) 'Installiert wurde nichts'

# c) Mit winget: Das Setup ruft es auf (der Hinweis auf die Windows-Abfrage steht währenddessen da). Das Paket gibt
#    es nicht, also geht es danach zu „Wiederholen/Abbrechen".
if (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe')) {
    $r = Invoke-Setup $setupWingetFails @('/S', '/RESTART', "/D=$nowhere") ([ordered]@{
        $ask    = @('Yes', 'Ja')
        $banner = @()
        $retry  = { Test-RetryFront }
    }) -TimeoutSec 600
    Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
    Check ($r.Seen -contains $banner) 'Das Setup hat winget aufgerufen und währenddessen den Hinweis gezeigt'
    Check ($r.Seen -contains $retry) 'Nach dem Scheitern von winget kam „Wiederholen/Abbrechen"'
    Check-RetryFront
    Write-Host "       winget lief etwa $([int]($r.SeenAt[$retry] - $r.SeenAt[$banner]).TotalSeconds) s"
    Check (-not (Test-Path $nowhere)) 'Installiert wurde nichts'

    # d) Derselbe Weg von Hand gestartet (ohne /S), wie in der Test-VM bei Issue 11: Dort lag „Wiederholen/Abbrechen“
    #    hinter dem Browser und war nicht „immer im Vordergrund“.
    $r = Invoke-Setup $setupWingetFails @("/D=$nowhere") ([ordered]@{
        $ask    = @('Yes', 'Ja')
        $banner = @()
        $retry  = { Test-RetryFront -Cover }
    }) -TimeoutSec 600
    Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
    Check ($r.Seen -contains $retry) 'Von Hand gestartet: Nach dem Scheitern von winget kam „Wiederholen/Abbrechen"'
    Check-RetryFront -Cover
    Check (-not (Test-Path $nowhere)) 'Installiert wurde nichts'
} else {
    Note 'winget fehlt auf diesem Rechner, der Aufruf über winget ist hier nicht zu prüfen'
}

# e) Selbst-Update auf einem Rechner ohne winget, „Wiederholen/Abbrechen“ bleibt unbeantwortet (Issue 30): Nach dem
#    Zeitablauf startet die alte Version wieder, und der Hinweis dazu muss vor anderen Fenstern liegen. In der
#    Test-VM lag er hinter dem Browser.
#    Wie dort öffnet das Setup ein anderes Programm, das den Vordergrund übernimmt: statt des Browsers den Editor
#    mit einer Textdatei (DOTNET_URL zeigt auf sie, ExecShell öffnet sie wie die Adresse).
$browserStandIn = Join-Path $work 'statt-browser.txt'
Set-Content -LiteralPath $browserStandIn -Value 'Steht für den Browser mit dem Download der Laufzeit.'
$setupOpensEditor = Join-Path $work 'ForgeGlance-ohne-winget-mit-editor-setup.exe'
& $makensis @($common | Where-Object { $_ -ne '/DDOTNET_URL=' }) "/DDOTNET_URL=$browserStandIn" "/DOUTFILE=$setupOpensEditor" `
    '/DDOTNET_WINGET_EXE=C:\gibt-es-nicht\winget.exe' (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (Testfassung ohne winget, öffnet den Editor) fehlgeschlagen' }
$target = Join-Path $work 'ohne-winget'
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Write-Settings $settingsOriginal
$hint = 'Auf die Nachfrage kam keine Antwort'
$r = Invoke-Setup $setupOpensEditor @('/S', '/RESTART', "/D=$target") ([ordered]@{
    $ask   = @('Yes', 'Ja')
    $retry = @()
    $hint  = { Test-RetryFront -Cover -Answer @('OK') }
}) -TimeoutSec 180
Stop-App
Get-Process -Name 'notepad' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Check ($r.ExitCode -eq 3) "Exitcode 3 (war $($r.ExitCode))"
Check ($r.Seen -contains $hint) 'Nach dem Zeitablauf von „Wiederholen/Abbrechen" kam der Hinweis'
Check-RetryFront -Cover -What 'Der Hinweis nach dem Zeitablauf'
Check ((Get-AutoUpdate) -eq $false) 'Automatische Updates sind ausgesetzt'
Write-Settings $settingsOriginal
Remove-Item -LiteralPath (Join-Path $settingsDir 'autoupdate-paused') -Force -ErrorAction SilentlyContinue
Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $target
Check (-not (Test-Path $target)) 'Die Deinstallation entfernt den Ordner'

# ---------------------------------------------------------------- 15 Rechte des Installationsordners

Step '15 Installationsordner außerhalb des Benutzerprofils: Zugriff nur für den Benutzer'
# Issue 34. Ein Ordner direkt unter der Laufwerkswurzel liegt außerhalb jedes Benutzerprofils und erbt Rechte, mit
# denen alle Benutzer dort schreiben dürfen. (Nicht der Arbeitsordner: Außerhalb der CI liegt der unter %TEMP%, also im
# Profil. Und nicht C:\Users\Public: Dort dürfen andere Konten oft löschen, das Setup lehnt ihn als Ordner darüber ab,
# siehe 15c.) Ein Unterordner mit einer Datei liegt schon da, wie Reste eines anderen.
function Get-Sids([string]$Path) {
    @((Get-Acl -LiteralPath $Path).Access | ForEach-Object {
        try { $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value } catch { "$($_.IdentityReference)" }
    } | Sort-Object -Unique)
}
$allowed = @($me, 'S-1-5-18', 'S-1-5-32-544')
$target = Join-Path "$env:SystemDrive\" 'widgettea-rechtepruefung'
Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force (Join-Path $target 'vorher') | Out-Null
Set-Content -LiteralPath (Join-Path $target 'vorher\alt.txt') -Value 'lag schon da'
$fileAcl = Get-Acl -LiteralPath (Join-Path $target 'vorher\alt.txt')
$fileAcl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule((New-Object System.Security.Principal.SecurityIdentifier('S-1-1-0')), 'Modify', 'Allow')))
Set-Acl -LiteralPath (Join-Path $target 'vorher\alt.txt') -AclObject $fileAcl
# GHSA-76j3-2xmj-v25h: Ein ausdrücklicher Eintrag „Jeder: Vollzugriff“ am Ordner selbst muss wegfallen; /grant:r allein
# ließ ihn stehen. Besitzer des Ordners ist hier nicht der Benutzer (in der CI legt ein Administrator ihn an, Besitzer
# ist dann die Gruppe der Administratoren); danach muss er es sein, sonst dürfte der alte Besitzer die Rechte neu setzen.
$dirAcl = Get-Acl -LiteralPath $target
$dirAcl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule((New-Object System.Security.Principal.SecurityIdentifier('S-1-1-0')), 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow')))
Set-Acl -LiteralPath $target -AclObject $dirAcl
Check ((Get-Sids $target) -contains 'S-1-1-0') 'Ausgangslage: Am Ordner steht ein Eintrag für Jeder'
Check (-not (Get-Acl -LiteralPath $target).AreAccessRulesProtected) 'Ausgangslage: Der Ordner erbt die Rechte seines Elternordners'
# Wie in einer SSH-Sitzung steht in USERDOMAIN nicht der Rechnername (Issue 47). Das Setup erbt die Umgebung.
$savedDomain = $env:USERDOMAIN
$env:USERDOMAIN = 'WORKGROUP'
try { $r = Invoke-Setup $setup @('/S', "/D=$target") } finally { $env:USERDOMAIN = $savedDomain }
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (Get-Acl -LiteralPath $target).AreAccessRulesProtected 'Der Installationsordner erbt keine Rechte mehr'
$sids = Get-Sids $target
Check ($sids -contains $me) 'Der Benutzer hat Zugriff'
Check (-not ($sids | Where-Object { $_ -notin $allowed })) "Sonst nur SYSTEM und die Administratoren ($($sids -join ', '))"
foreach ($file in 'WidgetTea.exe', 'vorher\alt.txt') {
    $fileSids = Get-Sids (Join-Path $target $file)
    Check (-not ($fileSids | Where-Object { $_ -notin $allowed })) "$file erbt nur diese Rechte ($($fileSids -join ', '))"
}
# Was vor dem Setup schon da war, muss danach dem Benutzer gehören. Was das Setup erst anlegt, gehört dem, mit dessen
# Token es läuft: mit vollem Administrator-Token (so auf den Windows-Runnern von GitHub) der Gruppe der Administratoren,
# die ohnehin Vollzugriff hat, sonst dem Benutzer. Beides lässt keinem Fremden das Recht, die Rechte neu zu setzen.
foreach ($item in @($target) + @('vorher', 'vorher\alt.txt' | ForEach-Object { Join-Path $target $_ })) {
    $owner = (Get-Acl -LiteralPath $item).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
    Check ($owner -eq $me) "$item gehört dem Benutzer (Besitzer: $owner)"
}
$item = Join-Path $target 'WidgetTea.exe'
$owner = (Get-Acl -LiteralPath $item).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
Check ($owner -in @($me, 'S-1-5-32-544')) "$item gehört dem Benutzer oder den Administratoren (Besitzer: $owner)"
Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue

# Im Benutzerprofil bleibt es bei den geerbten Rechten.
$target = Join-Path $env:LOCALAPPDATA 'Programs\ForgeGlance-Rechtepruefung'
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (-not (Get-Acl -LiteralPath $target).AreAccessRulesProtected) 'Im Benutzerprofil erbt der Ordner seine Rechte wie bisher'
Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $target
Check (-not (Test-Path $target)) 'Die Deinstallation entfernt den Ordner'

# ---------------------------------------------------------------- 15b Verweis im Installationsordner

Step '15b Installationsordner mit Junction: Abbruch, bevor etwas umgestellt ist'
# Issue 52. icacls /setowner /T läuft nicht durch eine Junction. Bisher hatte das Setup den Ordner selbst da schon
# umgestellt und ließ ihn halb umgestellt zurück. Jetzt prüft es vorher und ändert nichts, auch nicht am Ziel des
# Verweises. Dasselbe gilt, wenn der gewählte Ordner selbst eine Junction ist.
function Remove-Junction([string]$Path) {
    # Nur den Verweis löschen, nie den Inhalt des Ziels.
    if (Test-Path -LiteralPath $Path) { [System.IO.Directory]::Delete($Path) }
}
$target = Join-Path "$env:SystemDrive\" 'widgettea-sprungpruefung'
$elsewhere = Join-Path "$env:SystemDrive\" 'widgettea-sprungziel'
$jump = Join-Path $target 'vorher\sprung'
$link = Join-Path "$env:SystemDrive\" 'widgettea-sprung-als-ordner'
Remove-Junction $jump
Remove-Junction $link
Remove-Item -LiteralPath $target, $elsewhere -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force (Join-Path $target 'vorher') | Out-Null
Set-Content -LiteralPath (Join-Path $target 'vorher\alt.txt') -Value 'lag schon da'
New-Item -ItemType Directory -Force $elsewhere | Out-Null
Set-Content -LiteralPath (Join-Path $elsewhere 'fremd.txt') -Value 'gehört woanders hin'
New-Item -ItemType Junction -Path $jump -Target $elsewhere | Out-Null
$watched = @($target, (Join-Path $target 'vorher'), (Join-Path $target 'vorher\alt.txt'), $elsewhere, (Join-Path $elsewhere 'fremd.txt'))
$before = @{}
foreach ($item in $watched) { $before[$item] = (Get-Acl -LiteralPath $item).Sddl }
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 2) "Exitcode 2 (war $($r.ExitCode))"
Check (-not (Test-Path -LiteralPath (Join-Path $target 'WidgetTea.exe'))) 'Es ist nichts installiert'
foreach ($item in $watched) {
    Check ((Get-Acl -LiteralPath $item).Sddl -eq $before[$item]) "${item}: Besitz und Rechte unverändert"
}

# Der gewählte Ordner ist selbst eine Junction.
Remove-Junction $jump
New-Item -ItemType Junction -Path $link -Target $elsewhere | Out-Null
$before = (Get-Acl -LiteralPath $elsewhere).Sddl
$r = Invoke-Setup $setup @('/S', "/D=$link")
Check ($r.ExitCode -eq 2) "Exitcode 2 (war $($r.ExitCode))"
Check (-not (Test-Path -LiteralPath (Join-Path $elsewhere 'WidgetTea.exe'))) 'Im Ziel der Junction ist nichts installiert'
Check ((Get-Acl -LiteralPath $elsewhere).Sddl -eq $before) 'Besitz und Rechte des Ziels unverändert'
Remove-Junction $link
Remove-Item -LiteralPath $target, $elsewhere -Recurse -Force -ErrorAction SilentlyContinue

# Issue 54. Zwischen der Suche nach Verweisen und der Umstellung des Ordners bleibt ein Zeitfenster, in dem ein anderes
# Konto, das im Ordner schreiben darf, noch eine Junction anlegen kann. Eine Testfassung hält genau dort an
# (/DHALT_VOR_SCHUTZ=1), und der Test legt die Junction in diesem Moment an. Die zweite Suche nach der Umstellung des
# Ordners muss sie finden, bevor icacls den Inhalt übernimmt.
$haltDir = Join-Path $work 'haltepunkt'
$setupHalt = Join-Path $haltDir 'ForgeGlance-mit-Haltepunkt-setup.exe'
Remove-Item -LiteralPath $haltDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $haltDir | Out-Null
& $makensis /V2 /INPUTCHARSET UTF8 "/DVERSION=$version" "/DSRCDIR=$publishDir" "/DOUTFILE=$setupHalt" `
    '/DHALT_VOR_SCHUTZ=1' (Join-Path $root 'installer\ForgeGlance.nsi')
if ($LASTEXITCODE) { throw 'makensis (Testfassung mit Haltepunkt) fehlgeschlagen' }
$haltWaits = Join-Path $haltDir 'wartet'
$haltGo = Join-Path $haltDir 'weiter'
$jump = Join-Path $target 'sprung'
# Feste Rechte mit Vollzugriff für den Benutzer: Mit eingeschränktem Token brach das Setup an einem einfach angelegten
# Ordner unter C:\ schon vor der zweiten Suche ab (Lauf vom 24.11.2026). Geprüft wird hier nur die zweite Suche.
New-ClosedDir $target
New-Item -ItemType Directory -Force $elsewhere | Out-Null
Set-Content -LiteralPath (Join-Path $target 'alt.txt') -Value 'lag schon da'
Set-Content -LiteralPath (Join-Path $elsewhere 'fremd.txt') -Value 'gehört woanders hin'
$sidType = [System.Security.Principal.SecurityIdentifier]
$oldOwner = (Get-Acl -LiteralPath (Join-Path $target 'alt.txt')).GetOwner($sidType).Value
$setupLog = Join-Path $env:TEMP 'ForgeGlance-Setup.log'
Remove-Item -LiteralPath $setupLog -Force -ErrorAction SilentlyContinue
Write-Host "   >   $(Split-Path $setupHalt -Leaf) /S /D=$target"
$p = Start-Process -FilePath $setupHalt -ArgumentList @('/S', "/D=$target") -PassThru
$null = $p.Handle   # sonst ist ExitCode nach dem Ende leer
$deadline = (Get-Date).AddSeconds(120)
while (-not (Test-Path -LiteralPath $haltWaits) -and -not $p.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
Check (Test-Path -LiteralPath $haltWaits) 'Die Testfassung hält zwischen der Suche und der Umstellung an'
New-Item -ItemType Junction -Path $jump -Target $elsewhere | Out-Null
New-Item -ItemType File -Path $haltGo | Out-Null
if (-not $p.WaitForExit(120000)) {
    Stop-Process -Id $p.Id -Force
    throw "[$script:stage] Die Testfassung lief nach 120 s noch"
}
Check ($p.ExitCode -eq 2) "Junction während der Installation: Exitcode 2 (war $($p.ExitCode))"
Check (-not (Test-Path -LiteralPath (Join-Path $target 'WidgetTea.exe'))) 'Junction während der Installation: Es ist nichts installiert'
Check (-not (Test-Path -LiteralPath (Join-Path $elsewhere 'WidgetTea.exe'))) 'Junction während der Installation: Im Ziel der Junction ist nichts installiert'
$log = if (Test-Path -LiteralPath $setupLog) { Get-Content -LiteralPath $setupLog -Raw -Encoding Unicode } else { '' }
if ($log -notlike "*während der Installation*$jump*") { Write-Host "   Setup-Protokoll: $(($log -replace '\s+', ' ').Trim())" }
Check ($log -like "*während der Installation*$jump*") 'Junction während der Installation: Das Protokoll nennt den Grund und den Verweis'
# Wie die Meldung sagt: Der Ordner selbst ist umgestellt, sein Inhalt noch nicht (icacls /setowner /T lief nicht).
$acl = Get-Acl -LiteralPath $target
Check ($acl.AreAccessRulesProtected -and $acl.GetOwner($sidType).Value -eq $me) 'Junction während der Installation: Der Ordner selbst ist umgestellt'
$owner = (Get-Acl -LiteralPath (Join-Path $target 'alt.txt')).GetOwner($sidType).Value
Check ($owner -eq $oldOwner) "Junction während der Installation: Der Inhalt ist nicht übernommen (Besitzer von alt.txt: $owner)"
Remove-Junction $jump
Remove-Item -LiteralPath $target, $elsewhere, $haltDir -Recurse -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------- 15c Ordner über dem Installationsordner

Step '15c Ordner über dem Installationsordner: Abbruch, wenn ein anderes Konto ihn ändern darf'
# GHSA-39vg-vcch-v4vj. ProtectInstDir schützt nur den Installationsordner selbst. Darf ein anderes Konto einen Ordner
# darüber umbenennen, darin löschen oder seine Rechte ändern, oder gehört er ihm, könnte es den geschützten Ordner samt
# Programm austauschen. Dann bricht das Setup ab, bevor es etwas anlegt oder ändert. Die Ordner darüber legt die Stufe
# mit festen Rechten an (nur der Benutzer, SYSTEM und die Administratoren), damit das Ergebnis nicht von den
# Vorgaben des Systems abhängt; jeder Fall ändert genau eine Sache daran.
function Test-Refused([string]$Parent, [string]$What) {
    $dir = Join-Path $Parent 'WidgetTea'
    $before = if (Test-Path -LiteralPath $Parent) { (Get-Acl -LiteralPath $Parent).Sddl } else { $null }
    $r = Invoke-Setup $setup @('/S', "/D=$dir")
    Check ($r.ExitCode -eq 2) "${What}: Exitcode 2 (war $($r.ExitCode))"
    Check (-not (Test-Path -LiteralPath $dir)) "${What}: Der Installationsordner ist nicht angelegt"
    if ($null -ne $before) {
        Check ((Get-Acl -LiteralPath $Parent).Sddl -eq $before) "${What}: Besitz und Rechte des Ordners darüber unverändert"
    } else {
        Check (-not (Test-Path -LiteralPath $Parent)) "${What}: Auch der fehlende Ordner darüber ist nicht angelegt"
    }
}
$root = "$env:SystemDrive\"
$closed = Join-Path $root 'widgettea-eltern-sicher'
$foreignRight = Join-Path $root 'widgettea-eltern-fremdrecht'
$foreignOwner = Join-Path $root 'widgettea-eltern-fremdbesitz'
$parentJump = Join-Path $root 'widgettea-eltern-sprung'
$jumpTarget = Join-Path $root 'widgettea-eltern-sprungziel'
$missing = Join-Path $root 'widgettea-eltern-fehlt'
$inheritOnly = Join-Path $root 'widgettea-eltern-nur-vererbt'
# Rechte, die ein anderes Konto am Ordner darüber jeweils allein nicht haben darf (Kürzel von icacls).
$singleRights = [ordered]@{
    DC   = 'Unterordner und Dateien löschen'   # FILE_DELETE_CHILD
    WDAC = 'Berechtigungen ändern'             # WRITE_DAC
    WO   = 'Besitz übernehmen'                 # WRITE_OWNER
}
$singleDirs = @($singleRights.Keys | ForEach-Object { Join-Path $root "widgettea-eltern-nur-$($_.ToLowerInvariant())" })
function Clear-ParentTest {
    Remove-Junction $parentJump
    foreach ($p in @($closed, $foreignRight, $foreignOwner, $jumpTarget, $missing, $inheritOnly) + $singleDirs) {
        if (Test-Path -LiteralPath $p) {
            & "$env:SystemRoot\System32\icacls.exe" $p /setowner "*$me" /T /C /Q 2>&1 | Out-Null
            Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
Clear-ParentTest

# Gegenstück: Ein Ordner darüber, den nur der Benutzer, SYSTEM und die Administratoren ändern dürfen, ist in Ordnung.
New-ClosedDir $closed
$dir = Join-Path $closed 'WidgetTea'
$r = Invoke-Setup $setup @('/S', "/D=$dir")
Check ($r.ExitCode -eq 0) "Sicherer Ordner darüber: Exitcode 0 (war $($r.ExitCode))"
Check (Test-Path -LiteralPath (Join-Path $dir 'WidgetTea.exe')) 'Sicherer Ordner darüber: installiert'
Start-Process -FilePath (Join-Path $dir 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $dir

# Ein anderes Konto darf den Ordner darüber ändern (hier: alle angemeldeten Benutzer, „Ändern“ schließt Löschen ein).
New-ClosedDir $foreignRight
# icacls statt Set-Acl: Set-Acl schriebe mit eingeschränktem Token auch die SACL und scheiterte an SeSecurityPrivilege.
& "$env:SystemRoot\System32\icacls.exe" $foreignRight /grant '*S-1-5-11:(OI)(CI)M' /Q | Out-Null
Check ($LASTEXITCODE -eq 0) 'Fremdes Recht am Ordner darüber: Ausgangslage hergestellt'
Test-Refused $foreignRight 'Fremdes Recht am Ordner darüber'

# In „Ändern“ steckt DELETE, das allein schon zur Ablehnung führt. Die anderen Rechte, die das Setup prüft, muss es
# auch jeweils allein erkennen: ein Ordner darüber je Recht, und nur dieses eine hat ein anderes Konto daran.
foreach ($right in $singleRights.Keys) {
    $what = 'Nur „{0}“ ({1}) am Ordner darüber' -f $singleRights[$right], $right
    $parent = Join-Path $root "widgettea-eltern-nur-$($right.ToLowerInvariant())"
    New-ClosedDir $parent
    & "$env:SystemRoot\System32\icacls.exe" $parent /grant "*S-1-5-11:($right)" /Q | Out-Null
    Check ($LASTEXITCODE -eq 0) "${what}: Ausgangslage hergestellt"
    Test-Refused $parent $what
}

# Gegenstück: Ein Eintrag, der nur vererbt wird ((OI)(CI)(IO)), gilt nicht für den Ordner darüber selbst. Die
# Installation läuft durch, und am Installationsordner bleibt von dem Eintrag nichts stehen.
New-ClosedDir $inheritOnly
& "$env:SystemRoot\System32\icacls.exe" $inheritOnly /grant '*S-1-5-11:(OI)(CI)(IO)M' /Q | Out-Null
Check ($LASTEXITCODE -eq 0) 'Nur vererbter Eintrag am Ordner darüber: Ausgangslage hergestellt'
$dir = Join-Path $inheritOnly 'WidgetTea'
$r = Invoke-Setup $setup @('/S', "/D=$dir")
Check ($r.ExitCode -eq 0) "Nur vererbter Eintrag am Ordner darüber: Exitcode 0 (war $($r.ExitCode))"
Check (Test-Path -LiteralPath (Join-Path $dir 'WidgetTea.exe')) 'Nur vererbter Eintrag am Ordner darüber: installiert'
Check (Get-Acl -LiteralPath $dir).AreAccessRulesProtected 'Nur vererbter Eintrag am Ordner darüber: Der Installationsordner erbt nichts mehr'
# Der Eintrag gilt für Ordner und Dateien darin ((OI)(CI)): auch an den Programmdateien darf nichts davon ankommen.
foreach ($item in $dir, (Join-Path $dir 'WidgetTea.exe')) {
    $sids = Get-Sids $item
    Check (-not ($sids | Where-Object { $_ -notin $allowed })) "Nur vererbter Eintrag am Ordner darüber: $item nur für den Benutzer, SYSTEM und die Administratoren ($($sids -join ', '))"
}
Start-Process -FilePath (Join-Path $dir 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $dir

# Der Ordner darüber gehört einem anderen Konto (hier der Gruppe Benutzer). Einen fremden Besitzer setzen darf nur ein
# Administrator-Token; ohne wird der Fall übersprungen.
New-ClosedDir $foreignOwner
& "$env:SystemRoot\System32\icacls.exe" $foreignOwner /setowner '*S-1-5-32-545' /Q 2>&1 | Out-Null
$owner = (Get-Acl -LiteralPath $foreignOwner).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
if ($owner -eq 'S-1-5-32-545') {
    Test-Refused $foreignOwner 'Fremder Besitzer des Ordners darüber'
} else {
    Note 'Fremder Besitzer des Ordners darüber: übersprungen, einen fremden Besitzer setzt nur ein Administrator-Token'
}

# Der Ordner darüber ist eine Junction: Das Setup legt nichts an, auch nicht an ihrem Ziel.
New-ClosedDir $jumpTarget
New-Item -ItemType Junction -Path $parentJump -Target $jumpTarget | Out-Null
$before = (Get-Acl -LiteralPath $jumpTarget).Sddl
Test-Refused $parentJump 'Junction als Ordner darüber'
Check (-not (Test-Path -LiteralPath (Join-Path $jumpTarget 'WidgetTea'))) 'Junction als Ordner darüber: Am Ziel der Junction ist nichts angelegt'
Check ((Get-Acl -LiteralPath $jumpTarget).Sddl -eq $before) 'Junction als Ordner darüber: Besitz und Rechte des Ziels unverändert'

# Den Ordner darüber gibt es nicht: Das Setup legt keine Ordner dazwischen an, sie erbten die Rechte darüber.
Test-Refused $missing 'Fehlender Ordner darüber'

Clear-ParentTest

# ---------------------------------------------------------------- 15d Selbst-Update unter einem unsicheren Ordner

Step '15d Selbst-Update, wenn ein Ordner darüber unsicher ist: sichtbarer Hinweis, die alte Version läuft weiter'
# GHSA-39vg-vcch-v4vj. Ist ein Ordner darüber erst nach der Installation unsicher geworden, oder stammt die Installation
# aus einer Version ohne diese Prüfung, lehnt das Setup auch das Update ab. Beim Selbst-Update sagt es das sichtbar,
# startet die bisherige Version wieder und schaltet automatische Updates aus, damit der Hinweis nicht nach jedem Start
# erneut kommt.
$updParent = Join-Path $root 'widgettea-eltern-update'
$updDir = Join-Path $updParent 'WidgetTea'
$updExe = Join-Path $updDir 'WidgetTea.exe'
Remove-Item -LiteralPath $updParent -Recurse -Force -ErrorAction SilentlyContinue
New-ClosedDir $updParent
Write-Settings $settingsOriginal
Remove-Item -LiteralPath (Join-Path $settingsDir 'autoupdate-paused') -Force -ErrorAction SilentlyContinue
$r = Invoke-Setup $setup @('/S', "/D=$updDir")
Check ($r.ExitCode -eq 0) "Installiert unter einem sicheren Ordner: Exitcode 0 (war $($r.ExitCode))"
& "$env:SystemRoot\System32\icacls.exe" $updParent /grant '*S-1-5-11:(OI)(CI)M' /Q | Out-Null
Check ($LASTEXITCODE -eq 0) 'Ausgangslage: Alle angemeldeten Benutzer dürfen den Ordner darüber ändern'
$before = Get-Snapshot $updDir
$r = Invoke-Setup $setup @('/S', '/RESTART') ([ordered]@{ 'lässt sich an diesem Ort nicht installieren' = @('OK') })
Check ($r.ExitCode -eq 2) "Exitcode 2 (war $($r.ExitCode))"
Check (Test-SameSnapshot $before (Get-Snapshot $updDir)) 'Am Installationsordner hat sich nichts geändert'
Check (Test-Marker) 'Der Merker für die Rücknahme liegt neben den Einstellungen'
Check ((Get-AutoUpdate) -eq $false) 'Automatische Updates sind ausgeschaltet'
$deadline = (Get-Date).AddSeconds(30)
do {
    $running = @(Get-Process -Name 'WidgetTea' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $updExe })
    if ($running.Count) { break }
    Start-Sleep -Seconds 1
} while ((Get-Date) -lt $deadline)
Check ($running.Count -gt 0) 'Die bisherige Version läuft wieder'
Stop-App
& "$env:SystemRoot\System32\icacls.exe" $updParent /remove:g '*S-1-5-11' /Q | Out-Null
Start-Process -FilePath (Join-Path $updDir 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $updDir
Remove-Item -LiteralPath $updParent -Recurse -Force -ErrorAction SilentlyContinue
Write-Settings $settingsOriginal
Remove-Item -LiteralPath (Join-Path $settingsDir 'autoupdate-paused') -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------- 16 Ungewöhnliche Pfade, Autostart beim Update von Hand

Step '16 Ordner mit Leerzeichen, Umlauten und langem Namen; ein abgeschalteter Autostart bleibt aus'
# Issue 43 (C14, B9). Lang, aber unter 260 Zeichen samt Dateinamen: Darüber kämen NSIS und der Starter von .NET
# ohnehin nicht, und Windows legt solche Ordner ohne Freischaltung langer Pfade gar nicht erst an.
$target = Join-Path $work ('Ordner mit Leerzeichen – Ümläüte ß & Co\' + ('lang' * 20))
Write-Host "       Ordner: $target ($($target.Length) Zeichen)"
# Den Ordner darüber gibt es schon: Zwischenordner legt das Setup außerhalb des Profils nicht an (siehe 15c).
New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check ((Get-ItemProperty $regKey).InstallDir -eq $target) 'Der Installationsort ist richtig vermerkt'
Check ((Get-ItemProperty -Path $runKey -Name 'WidgetTea').WidgetTea -eq ('"' + (Join-Path $target 'WidgetTea.exe') + '"')) 'Der Autostart zeigt in Anführungszeichen auf die EXE'
$runtime = Get-RuntimeOfApp (Join-Path $target 'WidgetTea.exe') 'pfad-mit-umlauten'
Check ($runtime -match '\\shared\\Microsoft\.NETCore\.App\\10\.0\.\d+\\coreclr\.dll$') 'Die App startet aus diesem Ordner'

# Autostart im Einstellungsfenster abgeschaltet, dann das Setup von Hand (ohne /RESTART) noch einmal: Er bleibt aus.
Remove-ItemProperty -Path $runKey -Name 'WidgetTea'
$r = Invoke-Setup $setup @('/S', "/D=$target")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (-not (Get-ItemProperty -Path $runKey -Name 'WidgetTea' -ErrorAction SilentlyContinue)) 'Ein abgeschalteter Autostart bleibt beim Update von Hand aus'

Start-Process -FilePath (Join-Path $target 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $target
Check (-not (Test-Path $target)) 'Die Deinstallation entfernt den Ordner'
Check (-not (Test-Path $regKey)) 'Die Registry-Einträge sind weg'
Remove-Item -LiteralPath (Join-Path $work 'Ordner mit Leerzeichen – Ümläüte ß & Co') -Recurse -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------- 17 Update von der letzten Fassung unter dem alten Namen

$lastOldName = '1.1.5'
Step "17 Update $lastOldName (WidgetTea) → $version (ForgeGlance) wie vom Updater (/S /RESTART)"
$url = "https://github.com/Celestial0579/WidgetTea/releases/download/v$lastOldName/WidgetTea-$lastOldName-setup.exe"
$lastSetup = Join-Path $work "WidgetTea-$lastOldName-setup.exe"
Invoke-WebRequest -Uri $url -OutFile $lastSetup
Invoke-WebRequest -Uri "$url.sha256" -OutFile "$lastSetup.sha256"
$expected = ((Get-Content -LiteralPath "$lastSetup.sha256" -Raw) -split '\s+')[0]
Check ((Get-FileHash -LiteralPath $lastSetup -Algorithm SHA256).Hash -eq $expected) "Setup $lastOldName geladen, Prüfsumme stimmt"

$dir = Join-Path $work 'umbenannt'
Write-Settings $settingsOriginal
$r = Invoke-Setup $lastSetup @('/S', "/D=$dir")
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check (Test-Path (Join-Path $startMenu 'WidgetTea.lnk')) "Ausgangslage: $lastOldName steht als WidgetTea im Startmenü"
$autostartBefore = (Get-ItemProperty -Path $runKey -Name 'WidgetTea' -ErrorAction SilentlyContinue).WidgetTea
Check ([bool]$autostartBefore) "Ausgangslage: Autostart eingetragen ($autostartBefore)"

$r = Invoke-Setup $setup @('/S', '/RESTART')
Start-Sleep -Seconds 3
Stop-App
Check ($r.ExitCode -eq 0) "Exitcode 0 (war $($r.ExitCode))"
Check ($r.Seen.Count -eq 0) 'Keine Nachfrage'
Check ((Get-Item (Join-Path $dir 'WidgetTea.exe')).VersionInfo.ProductVersion -like "$version*") "Im selben Ordner liegt jetzt Version $version"
Check ((Get-ItemProperty $regKey).InstallDir -eq $dir) 'Der Installationsort ist unverändert vermerkt'
Check ((Test-Path (Join-Path $startMenu 'ForgeGlance.lnk')) -and -not (Test-Path (Join-Path $startMenu 'WidgetTea.lnk'))) 'Im Startmenü steht nur noch ForgeGlance'
Check ((Get-ItemProperty "$uninstallKeys\WidgetTea").DisplayName -like 'ForgeGlance*') 'Der Eintrag unter „Apps“ trägt den neuen Namen'
Check (-not (Test-Path "$uninstallKeys\ForgeGlance")) 'Ein zweiter Eintrag unter „Apps“ ist nicht entstanden'
Check ((Get-ItemProperty -Path $runKey -Name 'WidgetTea').WidgetTea -eq $autostartBefore) 'Der Autostart ist unverändert'
Check ((Read-Settings) -ceq $settingsOriginal) 'Die Einstellungen sind unverändert'
$runtime = Get-RuntimeOfApp (Join-Path $dir 'WidgetTea.exe') 'nach-umbenennung'
Check ($runtime -match '\\shared\\Microsoft\.NETCore\.App\\10\.0\.\d+\\coreclr\.dll$') 'Die App startet'

Start-Process -FilePath (Join-Path $dir 'uninstall.exe') -ArgumentList '/S' -Wait
Wait-Gone $dir
Check (-not (Test-Path $dir)) 'Die Deinstallation entfernt den Ordner'
Check (-not (Test-Path (Join-Path $startMenu 'ForgeGlance.lnk'))) 'Der Startmenü-Eintrag ist weg'

Write-Host "`nAlle Installer-Prüfungen bestanden." -ForegroundColor Green
