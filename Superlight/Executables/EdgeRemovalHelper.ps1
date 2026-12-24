[CmdletBinding()]
param(
    [switch]$LoadHelpersOnly
)

function Test-ShouldKeepWebView2 {
    param(
        [string]$AppGuidOrName
    )
    if ([string]::IsNullOrWhiteSpace($AppGuidOrName)) { return $true }
    if ($AppGuidOrName -match 'F3017226-FE2A-4295-8BDF-00C3A9A7E4C5') { return $true }
    if ($AppGuidOrName -match 'EdgeWebView') { return $true }
    return $false
}

function Test-HasAlternativeBrowser {
    $candidates = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
        "$env:ProgramFiles\Mozilla Firefox\firefox.exe",
        "${env:ProgramFiles(x86)}\Mozilla Firefox\firefox.exe",
        "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe",
        "${env:ProgramFiles(x86)}\BraveSoftware\Brave-Browser\Application\brave.exe",
        "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\Application\brave.exe",
        "$env:LOCALAPPDATA\Programs\Opera\opera.exe",
        "$env:LOCALAPPDATA\Programs\Opera GX\opera.exe",
        "$env:ProgramFiles\Opera\opera.exe",
        "$env:LOCALAPPDATA\Vivaldi\Application\vivaldi.exe",
        "$env:ProgramFiles\Vivaldi\Application\vivaldi.exe",
        "$env:ProgramFiles\LibreWolf\librewolf.exe",
        "$env:ProgramFiles\Waterfox\waterfox.exe",
        "$env:ProgramFiles\Zen Browser\zen.exe"
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { return $true }
    }
    foreach ($root in @(
        'HKLM:\SOFTWARE\Clients\StartMenuInternet',
        'HKLM:\SOFTWARE\WOW6432Node\Clients\StartMenuInternet',
        'HKCU:\SOFTWARE\Clients\StartMenuInternet'
    )) {
        if (Test-Path -LiteralPath $root) {
            $other = Get-ChildItem -LiteralPath $root -ErrorAction Ignore | Where-Object {
                $_.PSChildName -notmatch '^(Microsoft Edge|IEXPLORE\.EXE)$'
            } | Select-Object -First 1
            if ($null -ne $other) { return $true }
        }
    }
    return $false
}

function Get-EdgeWin32UninstallArgs {
    param(
        [string]$ExistingArgs
    )
    $result = if ([string]::IsNullOrWhiteSpace($ExistingArgs)) { '' } else { $ExistingArgs.Trim() }
    foreach ($sw in @('--uninstall', '--msedge', '--system-level', '--verbose-logging', '--force-uninstall')) {
        $pat = '(?i)(^|\s)' + [regex]::Escape($sw) + '(\s|$)'
        if ($result -notmatch $pat) {
            $result = if ($result) { "$result $sw" } else { $sw }
        }
    }
    return $result
}

function Resolve-EdgeUninstallInvocation {
    param(
        [string]$UninstallString,
        [string]$UninstallArguments
    )
    $raw = if ([string]::IsNullOrWhiteSpace($UninstallString)) { '' } else { $UninstallString.Trim() }
    $filePath = ''
    $embeddedArgs = ''

    if ($raw -match '^\s*"([^"]+)"(.*)$') {
        $filePath = $matches[1].Trim()
        $embeddedArgs = $matches[2].Trim()
    } elseif ($raw -match '^(?i)(.+?\.exe)(?:\s+(.*))?$') {
        $filePath = $matches[1].Trim()
        if ($matches.Count -gt 2 -and $matches[2]) { $embeddedArgs = $matches[2].Trim() }
    } else {
        $filePath = $raw.Trim('"')
    }

    $combinedArgs = ($embeddedArgs + ' ' + $UninstallArguments).Trim()
    $finalArgs = Get-EdgeWin32UninstallArgs -ExistingArgs $combinedArgs
    return [pscustomobject]@{
        FilePath  = $filePath
        Arguments = $finalArgs
    }
}

function Merge-PendingFileRenameOperations {
    param(
        [object]$Existing,
        [string[]]$TargetsToDelete
    )
    $list = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Existing) {
        foreach ($entry in @($Existing)) {
            if ($null -ne $entry) { $list.Add([string]$entry) }
        }
    }
    if ($TargetsToDelete) {
        foreach ($t in $TargetsToDelete) {
            if ([string]::IsNullOrWhiteSpace($t)) { continue }
            $nt = if ($t.StartsWith('\??\')) { $t } else { "\??\$t" }
            if ($list -notcontains $nt) {
                $list.Add($nt)
                $list.Add('')
            }
        }
    }
    return [string[]]$list.ToArray()
}

function Save-AndSetTempGeoState {
    param(
        [string]$GeoRegPath,
        [string]$TempNation = '94',
        [string]$TempName = 'DE'
    )
    $curProp = Get-ItemProperty -LiteralPath $GeoRegPath -ErrorAction Ignore
    $nationExisted = ($null -ne $curProp) -and ($null -ne $curProp.PSObject.Properties['Nation'])
    $nameExisted = ($null -ne $curProp) -and ($null -ne $curProp.PSObject.Properties['Name'])
    $origNation = if ($nationExisted) { [string]$curProp.Nation } else { '' }
    $origName = if ($nameExisted) { [string]$curProp.Name } else { '' }

    if (-not (Test-Path -LiteralPath $GeoRegPath)) { New-Item -Path $GeoRegPath -Force | Out-Null }
    Set-ItemProperty -LiteralPath $GeoRegPath -Name 'Nation' -Value $TempNation -Type String -Force -ErrorAction Ignore
    Set-ItemProperty -LiteralPath $GeoRegPath -Name 'Name' -Value $TempName -Type String -Force -ErrorAction Ignore

    return [pscustomobject]@{
        NationExisted = $nationExisted
        OrigNation    = $origNation
        NameExisted   = $nameExisted
        OrigName      = $origName
    }
}

function Restore-GeoState {
    param(
        [string]$GeoRegPath,
        [pscustomobject]$Saved
    )
    if ($null -eq $Saved) { return }
    if (-not (Test-Path -LiteralPath $GeoRegPath)) { return }
    if ($Saved.NationExisted) {
        Set-ItemProperty -LiteralPath $GeoRegPath -Name 'Nation' -Value $Saved.OrigNation -Type String -Force -ErrorAction Ignore
    } else {
        Remove-ItemProperty -LiteralPath $GeoRegPath -Name 'Nation' -Force -ErrorAction Ignore
    }
    if ($Saved.NameExisted) {
        Set-ItemProperty -LiteralPath $GeoRegPath -Name 'Name' -Value $Saved.OrigName -Type String -Force -ErrorAction Ignore
    } else {
        Remove-ItemProperty -LiteralPath $GeoRegPath -Name 'Name' -Force -ErrorAction Ignore
    }
}

function Get-RegistryValueNamesSafe {
    param([string]$LiteralPath)
    if ([string]::IsNullOrWhiteSpace($LiteralPath) -or (-not (Test-Path -LiteralPath $LiteralPath))) { return @() }
    $item = Get-Item -LiteralPath $LiteralPath -ErrorAction Ignore
    if ($null -eq $item -or $null -eq $item.Property) { return @() }
    return @($item.Property | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

function Get-EdgeResidualKeyTargets {
    return @(
        'Registry::HKEY_CLASSES_ROOT\CLSID\{1FCBE96C-1697-43AF-9140-2897C7C69767}',
        'Registry::HKEY_CLASSES_ROOT\AppID\{1FCBE96C-1697-43AF-9140-2897C7C69767}',
        'Registry::HKEY_CLASSES_ROOT\Interface\{C9C2B807-7731-4F34-81B7-44FF7779522B}',
        'Registry::HKEY_CLASSES_ROOT\TypeLib\{C9C2B807-7731-4F34-81B7-44FF7779522B}',
        'Registry::HKEY_CLASSES_ROOT\MSEdgeHTM',
        'Registry::HKEY_CLASSES_ROOT\MSEdgePDF',
        'Registry::HKEY_CLASSES_ROOT\MSEdgeMHT',
        'Registry::HKEY_CLASSES_ROOT\AppID\{628ACE20-B77A-456F-A88D-547DB6CEEDD5}',
        'Registry::HKEY_CLASSES_ROOT\CLSID\{3A84F9C2-6164-485C-A7D9-4B27F8AC009E}',
        'Registry::HKEY_CLASSES_ROOT\WOW6432Node\CLSID\{3A84F9C2-6164-485C-A7D9-4B27F8AC009E}',
        'Registry::HKEY_CLASSES_ROOT\AppID\ie_to_edge_bho.dll',
        'Registry::HKEY_CLASSES_ROOT\AppID\{31575964-95F7-414B-85E4-0E9A93699E13}',
        'Registry::HKEY_CLASSES_ROOT\CLSID\{1FD49718-1D00-4B19-AF5F-070AF6D5D54C}',
        'Registry::HKEY_CLASSES_ROOT\WOW6432Node\CLSID\{1FD49718-1D00-4B19-AF5F-070AF6D5D54C}',
        'Registry::HKEY_CLASSES_ROOT\ie_to_edge_bho.IEToEdgeBHO',
        'Registry::HKEY_CLASSES_ROOT\ie_to_edge_bho.IEToEdgeBHO.1',
        'HKCU:\SOFTWARE\Microsoft\Active Setup\Installed Components\{9459C573-B17A-45AE-9F64-1857B5D58CEE}',
        'HKCU:\SOFTWARE\Microsoft\Edge',
        'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\{9459C573-B17A-45AE-9F64-1857B5D58CEE}',
        'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\Microsoft Edge',
        'HKLM:\SOFTWARE\Clients\StartMenuInternet\Microsoft Edge',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe',
        'HKLM:\SOFTWARE\Microsoft\Edge',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Edge',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge',
        'HKLM:\SYSTEM\CurrentControlSet\Services\EventLog\Application\Edge',
        'HKLM:\SOFTWARE\Microsoft\MediaPlayer\ShimInclusionList\msedge.exe',
        'HKLM:\SOFTWARE\Microsoft\Internet Explorer\Low Rights\ElevationPolicy\{c9abcf16-8dc2-4a95-bae3-24fd98f2ed29}',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Internet Explorer\Low Rights\ElevationPolicy\{c9abcf16-8dc2-4a95-bae3-24fd98f2ed29}',
        'HKLM:\SOFTWARE\Microsoft\Internet Explorer\ProtocolExecute\microsoft-edge',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Internet Explorer\ProtocolExecute\microsoft-edge',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Ext\PreApproved\{1FD49718-1D00-4B19-AF5F-070AF6D5D54C}'
    )
}

function Remove-EdgeRunStartupValues {
    foreach ($view in @([Microsoft.Win32.RegistryView]::Registry64, [Microsoft.Win32.RegistryView]::Registry32)) {
        foreach ($hive in @([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryHive]::Users)) {
            $base = $null
            try {
                $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
                $paths = if ($hive -eq [Microsoft.Win32.RegistryHive]::Users) {
                    @($base.GetSubKeyNames() | Where-Object { $_ -match '^S-1-\d+(?:-\d+)+$' } | ForEach-Object { $_ + '\Software\Microsoft\Windows\CurrentVersion\Run' })
                } else {
                    @('Software\Microsoft\Windows\CurrentVersion\Run')
                }
                foreach ($path in $paths) {
                    $key = $null
                    try {
                        $key = $base.OpenSubKey($path, $true)
                        if ($null -eq $key) { continue }
                        foreach ($name in @($key.GetValueNames() | Where-Object { $_ -match '^MicrosoftEdge(AutoLaunch|Update)' })) {
                            $key.DeleteValue($name, $false)
                        }
                    } catch { } finally { if ($null -ne $key) { $key.Dispose() } }
                }
            } catch { } finally { if ($null -ne $base) { $base.Dispose() } }
        }
    }
}

if ($LoadHelpersOnly) { return }

$ErrorActionPreference = 'SilentlyContinue'
$browserGuid = '{56EB18F8-B008-4CBD-B6D2-8C97FE7E9062}'
if (Test-ShouldKeepWebView2 -AppGuidOrName $browserGuid) { exit 0 }
if (-not (Test-HasAlternativeBrowser)) {
    Write-Warning 'No alternative browser detected; skipping Microsoft Edge removal.'
    exit 0
}

foreach ($svc in @('edgeupdate', 'edgeupdatem')) { & sc.exe stop $svc 2>$null | Out-Null }
foreach ($proc in @('msedge', 'MicrosoftEdgeUpdate')) { Stop-Process -Name $proc -Force -ErrorAction Ignore }

foreach ($uRoot in @(
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge'
)) {
    if (Test-Path -LiteralPath $uRoot) { Remove-ItemProperty -LiteralPath $uRoot -Name 'NoRemove' -Force -ErrorAction Ignore }
}

foreach ($devRoot in @(
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdateDev',
    'HKLM:\SOFTWARE\Microsoft\EdgeUpdateDev'
)) {
    if (-not (Test-Path -LiteralPath $devRoot)) { New-Item -Path $devRoot -Force | Out-Null }
    Set-ItemProperty -LiteralPath $devRoot -Name 'AllowUninstall' -Value 1 -Type DWord -Force -ErrorAction Ignore
}

$clientStatePath = $null
foreach ($csCand in @(
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\ClientState\$browserGuid",
    "HKLM:\SOFTWARE\Microsoft\EdgeUpdate\ClientState\$browserGuid"
)) {
    if (Test-Path -LiteralPath $csCand) { $clientStatePath = $csCand; break }
}

$inv = $null
if ($clientStatePath) {
    Remove-ItemProperty -LiteralPath $clientStatePath -Name 'experiment_control_labels' -Force -ErrorAction Ignore
    $csInfo = Get-ItemProperty -LiteralPath $clientStatePath -ErrorAction Ignore
    if ($csInfo -and $csInfo.UninstallString) {
        $candInv = Resolve-EdgeUninstallInvocation -UninstallString ([string]$csInfo.UninstallString) -UninstallArguments ([string]$csInfo.UninstallArguments)
        if ($candInv.FilePath -and (Test-Path -LiteralPath $candInv.FilePath)) { $inv = $candInv }
    }
}

if ($null -eq $inv) {
    foreach ($uKey in @(
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge'
    )) {
        if (Test-Path -LiteralPath $uKey) {
            $uInfo = Get-ItemProperty -LiteralPath $uKey -ErrorAction Ignore
            if ($uInfo -and $uInfo.UninstallString) {
                $candInv = Resolve-EdgeUninstallInvocation -UninstallString ([string]$uInfo.UninstallString) -UninstallArguments ''
                if ($candInv.FilePath -and (Test-Path -LiteralPath $candInv.FilePath)) { $inv = $candInv; break }
            }
        }
    }
}

if ($inv -and $inv.FilePath -and (Test-Path -LiteralPath $inv.FilePath)) {
    $stubDir = Join-Path $env:SystemRoot 'SystemApps\Microsoft.MicrosoftEdge_8wekyb3d8bbwe'
    $stubExe = Join-Path $stubDir 'MicrosoftEdge.exe'
    $createdStubDir = $false
    $createdStubExe = $false
    if (-not (Test-Path -LiteralPath $stubExe)) {
        if (-not (Test-Path -LiteralPath $stubDir)) { New-Item -Path $stubDir -ItemType Directory -Force | Out-Null; $createdStubDir = $true }
        New-Item -Path $stubExe -ItemType File -Force | Out-Null
        $createdStubExe = $true
    }

    $geoPath = 'Registry::HKEY_USERS\.DEFAULT\Control Panel\International\Geo'
    $savedGeo = $null
    $origWinDir = $env:windir
    try {
        $savedGeo = Save-AndSetTempGeoState -GeoRegPath $geoPath -TempNation '94' -TempName 'DE'
        if ([Environment]::OSVersion.Version.Build -lt 22000) { $env:windir = '' }
        $p = Start-Process -FilePath $inv.FilePath -ArgumentList $inv.Arguments -WorkingDirectory (Split-Path $inv.FilePath -Parent) -Wait -WindowStyle Hidden -PassThru
        $null = $p
    } finally {
        $env:windir = $origWinDir
        Restore-GeoState -GeoRegPath $geoPath -Saved $savedGeo
        if ($createdStubExe -and (Test-Path -LiteralPath $stubExe)) { Remove-Item -LiteralPath $stubExe -Force -ErrorAction Ignore }
        if ($createdStubDir -and (Test-Path -LiteralPath $stubDir)) {
            $rem = Get-ChildItem -LiteralPath $stubDir -Force -ErrorAction Ignore | Select-Object -First 1
            if ($null -eq $rem) { Remove-Item -LiteralPath $stubDir -Force -ErrorAction Ignore }
        }
    }
}

foreach ($pkgName in @('Microsoft.MicrosoftEdge', 'Microsoft.MicrosoftEdgeDevToolsClient', 'Microsoft.Edge.GameAssist')) {
    Get-AppxPackage -Name $pkgName -AllUsers -ErrorAction Ignore | Remove-AppxPackage -AllUsers -ErrorAction Ignore
}

foreach ($lnk in @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk", "$env:PUBLIC\Desktop\Microsoft Edge.lnk", "$env:USERPROFILE\Desktop\Microsoft Edge.lnk")) {
    if ($lnk -and (Test-Path -LiteralPath $lnk)) { Remove-Item -LiteralPath $lnk -Force -ErrorAction Ignore }
}

Get-ChildItem (Join-Path $env:SystemDrive 'Users\*\AppData\Roaming\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar') -Filter 'Microsoft Edge*.lnk' -ErrorAction Ignore | Where-Object { $_.Name -match '^Microsoft Edge(\s.*)?\.lnk$' } | Remove-Item -Force -ErrorAction Ignore
Get-ChildItem (Join-Path $env:SystemDrive 'Users\*\Desktop') -Filter 'Microsoft Edge*.lnk' -ErrorAction Ignore | Where-Object { $_.Name -match '^Microsoft Edge(\s.*)?\.lnk$' } | Remove-Item -Force -ErrorAction Ignore
Get-ChildItem (Join-Path $env:SystemDrive 'Users\Default\Desktop') -Filter 'Microsoft Edge*.lnk' -ErrorAction Ignore | Where-Object { $_.Name -match '^Microsoft Edge(\s.*)?\.lnk$' } | Remove-Item -Force -ErrorAction Ignore

Remove-EdgeRunStartupValues

$adapterRoot = 'HKLM:\SOFTWARE\Microsoft\Internet Explorer\EdgeIntegration\AdapterLocations'
if (Test-Path -LiteralPath $adapterRoot) {
    Get-ChildItem -LiteralPath $adapterRoot -ErrorAction Ignore | ForEach-Object {
        $appVal = (Get-ItemProperty -LiteralPath $_.PSPath -Name 'Application' -ErrorAction Ignore).Application
        if ($appVal -and $appVal -like '*\Microsoft\Edge*' -and (-not (Test-ShouldKeepWebView2 -AppGuidOrName $appVal))) {
            Remove-ItemProperty -LiteralPath $_.PSPath -Name 'Application' -Force -ErrorAction Ignore
        }
    }
}

foreach ($rk in (Get-EdgeResidualKeyTargets)) {
    if (-not (Test-ShouldKeepWebView2 -AppGuidOrName $rk)) { Remove-Item -LiteralPath $rk -Recurse -Force -ErrorAction Ignore }
}

foreach ($edgeFile in @("$env:SystemRoot\System32\MicrosoftEdgeBCHost.exe", "$env:SystemRoot\System32\MicrosoftEdgeCP.exe", "$env:SystemRoot\System32\MicrosoftEdgeDevTools.exe", "$env:SystemRoot\System32\MicrosoftEdgeSH.exe")) {
    if (Test-Path -LiteralPath $edgeFile) { Remove-Item -LiteralPath $edgeFile -Force -ErrorAction Ignore }
}

$pfroTargets = New-Object System.Collections.Generic.List[string]
foreach ($edgeAppDir in @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application", "$env:ProgramFiles\Microsoft\Edge\Application", "${env:ProgramFiles(x86)}\Microsoft\EdgeCore", "$env:ProgramFiles\Microsoft\EdgeCore", "$env:SystemRoot\SystemApps\Microsoft.MicrosoftEdgeDevToolsClient_8wekyb3d8bbwe")) {
    if (Test-ShouldKeepWebView2 -AppGuidOrName $edgeAppDir) { continue }
    if (Test-Path -LiteralPath $edgeAppDir) {
        Remove-Item -LiteralPath $edgeAppDir -Recurse -Force -ErrorAction Ignore
        if (Test-Path -LiteralPath $edgeAppDir) {
            Get-ChildItem -LiteralPath $edgeAppDir -File -Recurse -Force -ErrorAction Ignore | ForEach-Object { if (-not (Test-ShouldKeepWebView2 -AppGuidOrName $_.FullName)) { $pfroTargets.Add($_.FullName) } }
            Get-ChildItem -LiteralPath $edgeAppDir -Directory -Recurse -Force -ErrorAction Ignore | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { if (-not (Test-ShouldKeepWebView2 -AppGuidOrName $_.FullName)) { $pfroTargets.Add($_.FullName) } }
            $pfroTargets.Add($edgeAppDir)
        }
    }
}

if ($pfroTargets.Count -gt 0) {
    $smKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
    $rawPfro = (Get-ItemProperty -LiteralPath $smKey -Name 'PendingFileRenameOperations' -ErrorAction Ignore).PendingFileRenameOperations
    $newPfro = Merge-PendingFileRenameOperations -Existing $rawPfro -TargetsToDelete $pfroTargets.ToArray()
    if ($newPfro.Count -gt 0) { Set-ItemProperty -LiteralPath $smKey -Name 'PendingFileRenameOperations' -Value $newPfro -Type MultiString -Force -ErrorAction Ignore }
}

exit 0
