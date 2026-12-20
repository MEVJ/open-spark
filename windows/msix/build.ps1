# Builds dist\open-spark.msix for the Microsoft Store, which signs it.
# Run "flutter build windows --release" first. -Test also installs, opens and
# removes a copy signed with a throwaway certificate. Only use it on a test
# machine, as it needs administrator rights and trusts that certificate.
param(
  # These must match Product identity in Partner Center exactly.
  [string]$IdentityName = 'OpenSpark.Openspark',
  [string]$Publisher = 'CN=F8A19429-4ED9-4743-89E9-DFB4C3CE8C5E',
  [string]$PublisherDisplayName = 'Open Spark',
  [string]$DisplayName = 'Open spark',
  [switch]$Test
)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path "$PSScriptRoot\..\.."
$layout = "$root\build\msix"
$package = "$root\dist\open-spark.msix"

$sdk = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\makeappx.exe" |
  Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
if (-not $sdk) { throw 'Install the Windows SDK first.' }
function Invoke-Sdk($tool) {
  & "$($sdk.DirectoryName)\$tool.exe" @args | Out-Host
  if ($LASTEXITCODE) { throw "$tool failed: $LASTEXITCODE" }
}

if (Test-Path $layout) { Remove-Item $layout -Recurse -Force }
New-Item -ItemType Directory -Force $layout, "$root\dist" | Out-Null
Copy-Item "$root\build\windows\x64\runner\Release\*" $layout -Recurse -Exclude *.lib, *.exp, *.pdb
Copy-Item "$PSScriptRoot\Assets" $layout -Recurse

$version = (Select-String -Path "$root\pubspec.yaml" -Pattern '^version:\s*(\d+\.\d+\.\d+)').Matches[0].Groups[1].Value
$values = @{
  IdentityName = $IdentityName; Publisher = $Publisher; DisplayName = $DisplayName
  PublisherDisplayName = $PublisherDisplayName; Version = "$version.0"
}
$manifest = Get-Content "$PSScriptRoot\AppxManifest.xml" -Raw
foreach ($key in $values.Keys) {
  $manifest = $manifest.Replace("{$key}", [Security.SecurityElement]::Escape($values[$key]))
}
[IO.File]::WriteAllText("$layout\AppxManifest.xml", $manifest)

# Lets Windows pick the icon size that fits.
$config = "$root\build\priconfig.xml"
Invoke-Sdk makepri createconfig /cf $config /dq en-US /o
# Keep every size in one file. By default large sizes go to a separate package.
$xml = [xml](Get-Content $config -Raw)
$xml.resources.RemoveChild($xml.resources.SelectSingleNode('packaging')) | Out-Null
$xml.Save($config)
Invoke-Sdk makepri new /pr $layout /cf $config /mn "$layout\AppxManifest.xml" /of "$layout\resources.pri" /o
Invoke-Sdk makeappx pack /d $layout /p $package /o

if (-not $Test) { return }
$signed = "$root\build\test.msix"
Copy-Item $package $signed -Force
$certificate = New-SelfSignedCertificate -Type Custom -Subject $Publisher -KeyUsage DigitalSignature `
  -CertStoreLocation Cert:\CurrentUser\My -TextExtension '2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}'
Export-Certificate -Cert $certificate -FilePath "$root\build\test.cer" | Out-Null
Import-Certificate "$root\build\test.cer" -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
Invoke-Sdk signtool sign /fd SHA256 /sha1 $certificate.Thumbprint $signed
Add-AppxPackage $signed
$installed = Get-AppxPackage $IdentityName
Start-Process "shell:AppsFolder\$($installed.PackageFamilyName)!App"
Start-Sleep 12
$app = Get-Process open_spark -ErrorAction SilentlyContinue
if (-not $app) { throw 'The Store version did not stay open.' }
"Running $($installed.PackageFullName): $($app.MainWindowTitle) from $($app.Path)"
Stop-Process $app
Start-Sleep 2
Remove-AppxPackage $installed.PackageFullName
