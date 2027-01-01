<#
.SYNOPSIS
  Baut das MSIX-Paket für den Microsoft Store: unsigniert zum Einreichen, auf Wunsch zusätzlich selbst signiert zum Testen.

.DESCRIPTION
    .\build\store-paket.ps1                                  # nur prüfen, ob alles zum Bauen da ist
    .\build\store-paket.ps1 -Modus anwenden                  # artifacts\store\ForgeGlance-<version>-store.msix
    .\build\store-paket.ps1 -Modus anwenden -Testsignatur    # zusätzlich …-test.msix und ForgeGlance-test.cer
    .\build\store-paket.ps1 -Modus zurueck                   # artifacts\store wieder löschen

  Gebraucht werden das .NET 10 SDK und das Windows SDK (makeappx, makepri, signtool). Geschrieben wird nur nach
  artifacts\store (und wie bei jedem Bau nach bin und obj). Hochgeladen wird nichts.

  Das Skript legt kein Zertifikat in einen Speicher von Windows. Das Testzertifikat entsteht im Arbeitsspeicher, sein
  Schlüssel liegt nur während des Signierens in einer Datei im Temp-Ordner und wird danach gelöscht. Damit sich das
  Testpaket installieren lässt, muss man ForgeGlance-test.cer selbst als vertrauenswürdig eintragen.
  Wie das geht und wie der Bau von Hand geht: docs\store\paket.md.
#>
[CmdletBinding()]
param(
    [ValidateSet('pruefen', 'anwenden', 'zurueck')][string]$Modus = 'pruefen',
    [switch]$Testsignatur
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$out = Join-Path $root 'artifacts\store'

if ($Modus -eq 'zurueck') {
    if (Test-Path $out) { Remove-Item -Recurse -Force $out; Write-Host "Gelöscht: $out" }
    else { Write-Host 'Nichts zu tun, artifacts\store gibt es nicht.' }
    return
}

function Find-SdkTool([string]$name) {
    $found = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\$name" -ErrorAction SilentlyContinue |
        Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
    if (-not $found) { throw "$name nicht gefunden. Es gehört zum Windows SDK (Visual Studio Installer oder Download von Microsoft)." }
    $found.FullName
}

# ---- Prüfen ----
$makeappx = Find-SdkTool 'makeappx.exe'
$makepri = Find-SdkTool 'makepri.exe'
if ($Testsignatur) { $signtool = Find-SdkTool 'signtool.exe' }
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw '.NET SDK nicht gefunden.' }

$csproj = Join-Path $root 'ForgeGlance.csproj'
$proj = New-Object System.Xml.XmlDocument
$proj.Load($csproj)
$version = $proj.Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
$repository = $proj.Project.PropertyGroup.UpdateRepository | Where-Object { $_ } | Select-Object -First 1
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "<Version> in ForgeGlance.csproj muss die Form 1.2.3 haben, nicht '$version'." }
$renamed = $proj.Project.PropertyGroup.RenamedRepository | Where-Object { $_ } | Select-Object -First 1
if (-not $repository) { throw '<UpdateRepository> fehlt in ForgeGlance.csproj.' }

$manifest = New-Object System.Xml.XmlDocument
$manifest.Load((Join-Path $root 'store\AppxManifest.xml'))
$identity = $manifest.Package.Identity
$name = $identity.GetAttribute('Name')
$publisher = $identity.GetAttribute('Publisher')
$visual = $manifest.Package.Applications.Application.VisualElements
foreach ($image in $manifest.Package.Properties.Logo, $visual.Square150x150Logo, $visual.Square44x44Logo) {
    # Das Manifest nennt den Namen ohne Größe, die Dateien heißen …scale-100.png und so weiter.
    $file = "store\$image" -replace '\.png$', '.scale-100.png'
    if (-not (Test-Path (Join-Path $root $file))) { throw "$file fehlt (python3 store/bilder.py anwenden)." }
}

Write-Host "== ForgeGlance $version, Paket für den Store" -ForegroundColor Cyan
Write-Host "   Name: $name   Publisher: $publisher"
if ("$name $publisher $($manifest.Package.Properties.PublisherDisplayName)" -match 'PLATZHALTER') {
    Write-Warning 'In store\AppxManifest.xml stehen noch Platzhalter. Zum Testen reicht das, zum Einreichen nicht.'
}
if ($Modus -eq 'pruefen') { Write-Host '   Alles da. Gebaut wird mit -Modus anwenden.'; return }

# ---- Bauen ----
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
$package = Join-Path $out 'paket'
$images = Join-Path $out 'bilder'
New-Item -ItemType Directory -Force $package, $images | Out-Null

# Mit .NET-Laufzeit im Paket: Der Store kann die Desktop Runtime nicht nachinstallieren.
dotnet publish $csproj -c Release -r win-x64 --self-contained true -p:StorePackage=true -p:DebugType=none -o $package
if ($LASTEXITCODE) { throw 'dotnet publish fehlgeschlagen' }

# Im Store-Paket darf keine Update-Quelle stehen, sonst lüde die App am Store vorbei das Setup.
$dll = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes((Join-Path $package 'WidgetTea.dll')))
foreach ($source in @($repository, $renamed) | Where-Object { $_ }) {
    if ($dll.Contains($source)) { throw "WidgetTea.dll enthält noch die Update-Quelle $source. Das Selbst-Update wäre an." }
}

$identity.SetAttribute('Version', "$version.0")
$manifest.Save((Join-Path $package 'AppxManifest.xml'))
Copy-Item -Recurse (Join-Path $root 'store\Assets') $package

# resources.pri ordnet die Bildgrößen zu; ohne sie findet Windows die Bilder nicht. Erfasst werden nur die
# Bilder, sonst hielte makepri die Sprachordner der Laufzeit für Ressourcen der App.
Copy-Item -Recurse (Join-Path $root 'store\Assets') $images
$config = Join-Path $out 'priconfig.xml'
& $makepri createconfig /cf $config /dq de-DE /o
if ($LASTEXITCODE) { throw 'makepri createconfig fehlgeschlagen' }
# <packaging> verteilte die Größen auf mehrere Dateien für getrennte Ressourcenpakete. Hier gibt es nur ein Paket.
$pri = New-Object System.Xml.XmlDocument
$pri.Load($config)
$split = $pri.SelectSingleNode('/resources/packaging')
if ($split) { [void]$split.ParentNode.RemoveChild($split); $pri.Save($config) }
& $makepri new /pr $images /cf $config /in $name /of (Join-Path $package 'resources.pri') /o
if ($LASTEXITCODE) { throw 'makepri new fehlgeschlagen' }

$msix = Join-Path $out "ForgeGlance-$version-store.msix"
& $makeappx pack /d $package /p $msix /o
if ($LASTEXITCODE) { throw 'makeappx fehlgeschlagen' }
Write-Host "   Unsigniert, zum Einreichen: $msix ($([math]::Round((Get-Item $msix).Length / 1MB, 1)) MB)"

if (-not $Testsignatur) { return }

# ---- Testpaket selbst signieren ----
$test = Join-Path $out "ForgeGlance-$version-test.msix"
$cer = Join-Path $out 'ForgeGlance-test.cer'
$pfx = Join-Path ([System.IO.Path]::GetTempPath()) "ForgeGlance-$([guid]::NewGuid().ToString('N')).pfx"
Copy-Item $msix $test

# New-SelfSignedCertificate legte das Zertifikat immer in einen Speicher von Windows, deshalb hier direkt über .NET.
$rsa = [System.Security.Cryptography.RSACng]::new(2048)
$signed = $false
try {
    # Der Name im Zertifikat muss gleich dem Publisher im Manifest sein, sonst lehnt signtool ab.
    $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
        $publisher, $rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $usage = [System.Security.Cryptography.OidCollection]::new()
    [void]$usage.Add([System.Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))   # Codesignatur
    $request.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false, $false, 0, $true))
    $request.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new('DigitalSignature', $true))
    $request.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($usage, $false))
    $cert = $request.CreateSelfSigned([DateTimeOffset]::Now.AddDays(-1), [DateTimeOffset]::Now.AddDays(30))

    [System.IO.File]::WriteAllBytes($cer, $cert.Export('Cert'))
    # Ohne Kennwort: Als Argument von signtool stünde es sonst in der Prozessliste. Die Datei wird gleich gelöscht.
    [System.IO.File]::WriteAllBytes($pfx, $cert.Export('Pfx'))
    & $signtool sign /fd SHA256 /f $pfx $test
    if ($LASTEXITCODE) { throw 'signtool fehlgeschlagen' }
    $signed = $true
}
finally {
    if (Test-Path $pfx) { Remove-Item -Force $pfx }
    if (-not $signed) { Remove-Item -Force $test, $cer -ErrorAction SilentlyContinue }
    $rsa.Dispose()
}
Write-Host "   Selbst signiert, nur zum Testen: $test"
Write-Host "   Zertifikat dazu (30 Tage gültig, nirgends eingetragen): $cer"
