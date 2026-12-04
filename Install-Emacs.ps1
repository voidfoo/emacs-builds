#requires -Version 5.1
<#
.SYNOPSIS
Installs the latest voidfoo/emacs-builds release and its dependencies.
.EXAMPLE
.\Install-Emacs.ps1 -DestDir 'D:\Emacs'
.NOTES
Creates DestDir\emacs-<commit>. Existing installations are not overwritten.
Dependencies are pinned to the 20261007 releases.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $DestDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$releaseRoot = 'https://github.com/voidfoo/emacs-builds/releases/download'
$nativeDepsUrl = "$releaseRoot/native-compilation-deps-20261007/native-compilation-deps-20261007.zip"
$runtimeDepsUrl = "$releaseRoot/ucrt64-deps-20261007/emacs-ucrt64-deps-20261007.zip"
$tempDir = $null
$originalTls = [Net.ServicePointManager]::SecurityProtocol

try {
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        [Net.ServicePointManager]::SecurityProtocol = $originalTls -bor [Net.SecurityProtocolType]::Tls12
    }

    $destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestDir)
    if ((Test-Path -LiteralPath $destination) -and
        -not (Test-Path -LiteralPath $destination -PathType Container)) {
        throw "Destination is not a directory: $destination"
    }

    Write-Host 'Finding the latest Emacs release...'
    $response = Invoke-WebRequest -UseBasicParsing -Method Head -Uri 'https://github.com/voidfoo/emacs-builds/releases/latest'
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        $releaseUri = $response.BaseResponse.ResponseUri
    }
    else {
        $releaseUri = $response.BaseResponse.RequestMessage.RequestUri
    }
    $directoryName = $releaseUri.Segments[-1]
    if ($directoryName -cnotmatch '^emacs-[0-9a-f]+$') {
        throw "Unexpected latest release URL: $releaseUri"
    }

    $emacsUrl = "$releaseRoot/$directoryName/$directoryName.zip"
    $installDir = Join-Path $destination $directoryName
    if (Test-Path -LiteralPath $installDir) {
        throw "Installation already exists; choose another destination or remove it first: $installDir"
    }

    if (-not (Test-Path -LiteralPath $destination -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $destination -Force
    }
    # Stage on the destination volume so the final directory rename is atomic.
    $tempDir = Join-Path $destination ('.install-emacs-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $tempDir
    $stagingDir = Join-Path $tempDir 'staging'
    $emacsZip = Join-Path $tempDir 'emacs.zip'
    $nativeZip = Join-Path $tempDir 'native-deps.zip'
    $runtimeZip = Join-Path $tempDir 'runtime-deps.zip'

    Write-Host "Downloading $directoryName.zip..."
    Invoke-WebRequest -UseBasicParsing -Uri $emacsUrl -OutFile $emacsZip
    Write-Host 'Downloading native-compilation dependencies...'
    Invoke-WebRequest -UseBasicParsing -Uri $nativeDepsUrl -OutFile $nativeZip
    Write-Host 'Downloading runtime dependencies...'
    Invoke-WebRequest -UseBasicParsing -Uri $runtimeDepsUrl -OutFile $runtimeZip

    Write-Host 'Extracting Emacs...'
    Expand-Archive -LiteralPath $emacsZip -DestinationPath $stagingDir
    $stagedInstall = Join-Path $stagingDir $directoryName
    $emacsExe = Join-Path $stagedInstall 'bin\emacs.exe'
    if (-not (Test-Path -LiteralPath $emacsExe -PathType Leaf)) {
        throw "Unexpected Emacs archive layout: missing $directoryName\bin\emacs.exe."
    }

    Write-Host 'Extracting dependencies into lib and bin...'
    Expand-Archive -LiteralPath $nativeZip -DestinationPath (Join-Path $stagedInstall 'lib') -Force
    Expand-Archive -LiteralPath $runtimeZip -DestinationPath (Join-Path $stagedInstall 'bin') -Force

    # Directory.Move rejects an existing target, including one created during download.
    [IO.Directory]::Move($stagedInstall, $installDir)
    Write-Host "Installed Emacs to $installDir"
    $installDir
}
finally {
    [Net.ServicePointManager]::SecurityProtocol = $originalTls
    if ($tempDir -and (Test-Path -LiteralPath $tempDir)) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force
    }
}
