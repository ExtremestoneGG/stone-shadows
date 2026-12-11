param([string]$Launcher,[string]$GameDir=(Join-Path $env:APPDATA 'horizon'),[switch]$VerifyOnly)
$ErrorActionPreference='Stop'
$testedBases = @('nightly-2026-12-03-8c40222-mirror.1', 'nightly-2026-11-22-f1bb66f')
$versions = Join-Path $env:APPDATA 'horizon-launcher/versions'
$base = $testedBases | Where-Object {
    Test-Path -LiteralPath (Join-Path $versions "$_/.local/horizon-client/26.3/assets") -PathType Container
} | Select-Object -First 1
foreach($line in (Get-Content "$PSScriptRoot/SHA256SUMS.txt")){
 $hash,$file=$line -split '  ',2
 if((Get-FileHash -LiteralPath (Join-Path $PSScriptRoot $file)).Hash -ne $hash){throw "Damaged file: $file"}
}
if($VerifyOnly){Write-Host 'Package verified.';return}
if (!$base) { throw "Prepare one of the tested Horizon versions: $($testedBases -join ', ')." }
Write-Host "Using prepared Horizon base $base."
if(!$Launcher){
 Add-Type -AssemblyName System.Windows.Forms
 $dialog=New-Object Windows.Forms.OpenFileDialog
 $dialog.Title='Select your installed Horizon Launcher'
 $dialog.Filter='Horizon Launcher|horizon-launcher.exe'
 if($dialog.ShowDialog() -ne 'OK'){return}
 $Launcher=$dialog.FileName
}
$packs=Join-Path $GameDir 'shaderpacks'
$files=@{'Stone-Shader-0.5.0.hshader'="$packs/Stone-Shader-0.5.0.hshader";'vanilla.hshader'="$packs/.stone-shadows/vanilla.hshader"}
foreach($file in $files.Keys){
 $dst=$files[$file]
 if((Test-Path -LiteralPath $dst) -and (Get-FileHash $dst).Hash -ne (Get-FileHash "$PSScriptRoot/$file").Hash){throw "Back up the existing pack before installing: $dst"}
}
Write-Host 'This installs an unsigned native client as a separate Horizon version.'
if((Read-Host 'Type INSTALL to continue') -ne 'INSTALL'){return}
$proc=Start-Process -FilePath $Launcher -ArgumentList @('import-build',('"{0}/horizon-client.exe"' -f $PSScriptRoot),'--version',$base,'--trust-unsigned') -PassThru -Wait
if($proc.ExitCode -ne 0){throw "Launcher import failed ($($proc.ExitCode))"}
New-Item -ItemType Directory -Path "$packs/.stone-shadows" -Force|Out-Null
foreach($file in $files.Keys){if(!(Test-Path -LiteralPath $files[$file])){[IO.File]::Copy("$PSScriptRoot/$file",$files[$file],$false)}}
Write-Host 'Installed. Open Horizon Launcher, play the selected imported build and enable Vanilla shadows under Graphics > Shaders.'

