$ScriptName = 'Windows 11 Production Edition'
$ScriptVersion = '26.12.9.2'
Write-Host "$ScriptName $ScriptVersion" -ForegroundColor Green

# OSDCloud definitions
Import-Module OSD -ErrorAction Stop
$Product = Get-MyComputerProduct
$Model = Get-MyComputerModel
$Manufacturer = (Get-CimInstance Win32_ComputerSystem).Manufacturer
$OSVersion = 'Windows 11'
$OSReleaseID = '26H2'
$OSName = 'Windows 11 26H2 x64'
$OSEdition = 'Pro'
$OSActivation = 'Retail'
$OSLanguage = 'en-us'

$Global:MyOSDCloud = [ordered]@{
    Restart = $false
    RecoveryPartition = $true
    OEMActivation = $true
    WindowsUpdate = $true
    MSCatalogFirmware = $true
    WindowsUpdateDrivers = $true
    WindowsDefenderUpdate = $true
    SetTimeZone = $true
    SkipClearDisk = $false
    ClearDiskConfirm = $false
    ShutdownSetupComplete = $false
    SyncMSUpCatDriverUSB = $true
    CheckSHA1 = $true
}

function Get-OSDCloudDrive {
    $drive = Get-CimInstance Win32_LogicalDisk | Where-Object VolumeName -eq 'OSDCloudUSB' | Select-Object -First 1
    if ($drive) { return $drive.DeviceID }
    return $null
}

# Select newest 26H2 WIM by actual month/year rather than alphabetical name.
$UseLocalImage = $true
$OSDCloudDrive = Get-OSDCloudDrive
$monthMap = @{jan=1;feb=2;mar=3;apr=4;may=5;jun=6;jul=7;aug=8;sep=9;oct=10;okt=10;nov=11;dec=12}
$ImageFileItem = $null
if ($UseLocalImage -and $OSDCloudDrive) {
    $imagePath = Join-Path $OSDCloudDrive 'OSDCloud\OS'
    if (Test-Path $imagePath) {
        $candidates = @(Get-ChildItem -Path $imagePath -Filter '*.wim' -File -Recurse | Where-Object { $_.BaseName -match [regex]::Escape("$OSVersion $OSReleaseID") })
        $ranked = foreach ($wim in $candidates) {
            $month = 0
            $year = $wim.LastWriteTime.Year
            if ($wim.BaseName -match '(?i)(?:^|[\s_-])(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|okt|nov|dec)(?:$|[\s_-])') { $month = $monthMap[$Matches[1].ToLowerInvariant()] }
            if ($wim.BaseName -match '(?<!\d)(20\d{2})(?!\d)') { $year = [int]$Matches[1] }
            [pscustomobject]@{ File=$wim; Year=$year; Month=$month; Modified=$wim.LastWriteTime }
        }
        $selected = $ranked | Sort-Object Year, Month, Modified -Descending | Select-Object -First 1
        if ($selected) { $ImageFileItem = $selected.File }
    }
}
if ($ImageFileItem) {
    Write-Host "Local image: $($ImageFileItem.FullName)" -ForegroundColor Green
    $Global:MyOSDCloud.ImageFileItem = $ImageFileItem
    $Global:MyOSDCloud.ImageFileName = $ImageFileItem.Name
    $Global:MyOSDCloud.ImageFileFullName = $ImageFileItem.FullName
    $Global:MyOSDCloud.OSImageIndex = 6
    # Validate that index 6 exists and contains Pro before destructive deployment.
    $imageInfo = Get-WindowsImage -ImagePath $ImageFileItem.FullName -Index 6 -ErrorAction Stop
    if ($imageInfo.ImageName -notmatch 'Pro') { throw "WIM index 6 is '$($imageInfo.ImageName)', not Pro. Deployment stopped." }
} else {
    Write-Warning 'No local Windows 11 26H2 WIM found. Falling back to OSDCloud online image.'
}

# HP driver pack and HPIA settings
$DriverPack = Get-OSDCloudDriverPack -Product $Product -OSVersion $OSVersion -OSReleaseID $OSReleaseID
if ($DriverPack) { $Global:MyOSDCloud.DriverPackName = $DriverPack.Name }
$UseHPIA = $true
if ($Manufacturer -match 'HP' -and $UseHPIA) {
    $Global:MyOSDCloud.HPTPMUpdate = $true
    $Global:MyOSDCloud.HPIAALL = $true
    $Global:MyOSDCloud.HPBIOSUpdate = $true
    $Global:MyOSDCloud.HPCMSLDriverPackLatest = $true
    if (-not (Get-Module -ListAvailable HPCMSL)) {
        Install-Module -Name HPCMSL -Force -AcceptLicense -Scope AllUsers -SkipPublisherCheck -ErrorAction Stop
    }
}

Write-Output $Global:MyOSDCloud
Write-Host "Starting OSDCloud: $OSName / $OSEdition / $OSActivation / $OSLanguage" -ForegroundColor Green
Start-OSDCloud -OSName $OSName -OSEdition $OSEdition -OSActivation $OSActivation -OSLanguage $OSLanguage -ErrorAction Stop
Write-Host 'OSDCloud process complete. Restarting.' -ForegroundColor Green
Restart-Computer -Force
