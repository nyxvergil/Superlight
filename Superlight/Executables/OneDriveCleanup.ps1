param(
    [switch]$LoadHelpersOnly
)

function Test-OneDriveCloudOnlyAttributes {
    param([int]$Attributes)
    return (($Attributes -band 0x1000) -ne 0) -or (($Attributes -band 0x00400000) -ne 0)
}

function Resolve-OneDriveMultiUserPlan {
    param([object[]]$ProfileScans)
    $allMoves = New-Object System.Collections.Generic.List[object]
    foreach ($scan in @($ProfileScans)) {
        if ($null -eq $scan) { continue }
        if ($scan.HasCloudOnly) {
            return [pscustomobject]@{
                SkipOneDriveRemoval = $true
                MoveItems           = @()
            }
        }
        foreach ($m in @($scan.MoveItems)) {
            if ($null -ne $m) { [void]$allMoves.Add($m) }
        }
    }
    return [pscustomobject]@{
        SkipOneDriveRemoval = $false
        MoveItems           = $allMoves.ToArray()
    }
}

if ($LoadHelpersOnly) { return }

$ErrorActionPreference = 'SilentlyContinue'

$logDir = 'C:\ProgramData\Superlight\Logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -Path $logDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null }
$logFile = Join-Path $logDir 'OneDriveRescue.log'
function Write-OdLog([string]$Message) {
    try { "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message" | Out-File -LiteralPath $logFile -Append -Encoding utf8 } catch { }
}

$folderPairs = @(
    @{ Name = 'Desktop'; Guid = '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}'; Target = 'Desktop' },
    @{ Name = 'Personal'; Guid = '{F42EE2D3-909F-4907-8871-4C22FC0BF756}'; Target = 'Documents' },
    @{ Name = 'My Pictures'; Guid = '{0DDD015D-B06C-45D5-8C4C-F59713854639}'; Target = 'Pictures' },
    @{ Name = 'My Music'; Guid = '{A0C69A99-21C8-4671-8703-7934162FCF1D}'; Target = 'Music' },
    @{ Name = 'My Video'; Guid = '{35286A68-3C57-41A1-BBB1-0EAE73D76C95}'; Target = 'Videos' }
)

if (-not (Get-PSDrive -Name HKU -ErrorAction SilentlyContinue)) {
    New-PSDrive -Name HKU -PSProvider Registry -Root HKEY_USERS -ErrorAction SilentlyContinue | Out-Null
}

$profileScans = New-Object System.Collections.Generic.List[object]
$profileSids = Get-ChildItem 'HKU:\' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' -and $_.PSChildName -notmatch '_Classes$' }
$abortCloudOnly = $false
foreach ($prof in $profileSids) {
    if ($abortCloudOnly) { break }
    $sid = $prof.PSChildName
    $profInfo = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -ErrorAction SilentlyContinue
    if (-not $profInfo -or -not $profInfo.ProfileImagePath) { continue }
    $userRoot = [Environment]::ExpandEnvironmentVariables([string]$profInfo.ProfileImagePath)
    if (-not (Test-Path -LiteralPath $userRoot)) { continue }
    $usfPath = "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
    $sfPath = "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders"
    $usfKey = [Microsoft.Win32.Registry]::Users.OpenSubKey("$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders", $false)
    if (-not $usfKey) { continue }
    $toMove = @()
    $sidHasCloud = $false
    try {
        foreach ($fp in $folderPairs) {
            $rawVal = [string]$usfKey.GetValue($fp.Name, '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $expVal = [Environment]::ExpandEnvironmentVariables($rawVal)
            if ($expVal -and ($expVal -match '(?i)\\OneDrive')) {
                $dest = Join-Path $userRoot $fp.Target
                if (Test-Path -LiteralPath $expVal) {
                    $cloudHit = Get-ChildItem -LiteralPath $expVal -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object {
                        Test-OneDriveCloudOnlyAttributes -Attributes ([int]$_.Attributes)
                    } | Select-Object -First 1
                    if ($null -ne $cloudHit) {
                        $sidHasCloud = $true
                        $abortCloudOnly = $true
                        Write-OdLog "CLOUD-ONLY FILES DETECTED in $expVal for $sid. Skipping OneDrive removal."
                        break
                    }
                }
                $toMove += [pscustomobject]@{ Sid = $sid; UsfPath = $usfPath; SfPath = $sfPath; Entry = $fp; Source = $expVal; Dest = $dest }
            }
        }
    } finally { $usfKey.Close() }
    [void]$profileScans.Add([pscustomobject]@{
        Sid          = $sid
        HasCloudOnly = $sidHasCloud
        MoveItems    = $toMove
    })
}

$odPlan = Resolve-OneDriveMultiUserPlan -ProfileScans $profileScans.ToArray()
if ($odPlan.SkipOneDriveRemoval) { exit 0 }

$copyFailed = $false
foreach ($item in $odPlan.MoveItems) {
    $src = $item.Source; $dst = $item.Dest
    if ((Test-Path -LiteralPath $src) -and ($src -ne $dst)) {
        if (-not (Test-Path -LiteralPath $dst)) { New-Item -Path $dst -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'robocopy.exe'; $psi.Arguments = "`"$src`" `"$dst`" /E /COPY:DAT /XJ /R:1 /W:1"
        $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden; $psi.CreateNoWindow = $true; $psi.UseShellExecute = $false
        $proc = [System.Diagnostics.Process]::Start($psi)
        $finished = $proc.WaitForExit(300000)
        if (-not $finished -or -not $proc.HasExited) {
            try { $proc.Kill() } catch { }
            Write-OdLog "TIMEOUT copying $src -> $dst. Aborting OneDrive removal to prevent data loss."
            $copyFailed = $true
            break
        }
        if ($proc.ExitCode -gt 7) {
            Write-OdLog "FAILED copying $src -> $dst (exit=$($proc.ExitCode)). Aborting OneDrive removal to prevent data loss."
            $copyFailed = $true
            break
        }
        Write-OdLog "Copied local Known Folder $src -> $dst (exit=$($proc.ExitCode))"
    }
}
if ($copyFailed) { exit 1 }

foreach ($item in $odPlan.MoveItems) {
    $dst = $item.Dest; $itemSid = $item.Sid
    if (Test-Path -LiteralPath $item.UsfPath) {
        [Microsoft.Win32.Registry]::SetValue("HKEY_USERS\$itemSid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders", $item.Entry.Name, $dst, [Microsoft.Win32.RegistryValueKind]::ExpandString)
        if ($item.Entry.Guid) { [Microsoft.Win32.Registry]::SetValue("HKEY_USERS\$itemSid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders", $item.Entry.Guid, $dst, [Microsoft.Win32.RegistryValueKind]::ExpandString) }
    }
    if (Test-Path -LiteralPath $item.SfPath) {
        [Microsoft.Win32.Registry]::SetValue("HKEY_USERS\$itemSid\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders", $item.Entry.Name, $dst, [Microsoft.Win32.RegistryValueKind]::String)
    }
}

function Stop-OneDriveProcesses {
    foreach ($p in @('OneDrive', 'OneDrive.App', 'OneDrive.Sync.Service', 'OneDriveStandaloneUpdater', 'OneDriveSetup', 'OneDriveLauncher', 'Microsoft.SharePoint', 'FileCoAuth')) {
        Stop-Process -Name $p -Force -ErrorAction SilentlyContinue
    }
}

Stop-OneDriveProcesses

Get-AppxPackage -Name '*OneDrive*' -AllUsers -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue
Get-AppxPackage -Name '*microsoftskydrive*' -AllUsers -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue
Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like '*OneDrive*' -or $_.DisplayName -like '*microsoftskydrive*' } | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue

$extraSetupDirs = New-Object System.Collections.Generic.List[string]
foreach ($prof in $profileSids) {
    $sid = $prof.PSChildName
    $odSetupReg = "Registry::HKEY_USERS\$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe"
    if (Test-Path -LiteralPath $odSetupReg) {
        $uStr = [string](Get-ItemProperty -LiteralPath $odSetupReg -Name 'UninstallString' -ErrorAction SilentlyContinue).UninstallString
        if ($uStr -match '^\s*"([^"]+)"') {
            $dirPart = Split-Path -Path $matches[1] -Parent
            if ($dirPart -and ($extraSetupDirs -notcontains $dirPart)) { $extraSetupDirs.Add($dirPart) }
        }
        Remove-Item -LiteralPath $odSetupReg -Recurse -Force -ErrorAction SilentlyContinue
    }
}

foreach ($uKey in @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OneDrive',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\OneDrive',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OneDrive'
)) {
    if (Test-Path -LiteralPath $uKey) {
        $us = [string](Get-ItemProperty -LiteralPath $uKey -Name 'UninstallString' -ErrorAction SilentlyContinue).UninstallString
        if ($us -match '^\s*"([^"]+)"(.*)$') {
            $exe = $matches[1].Trim(); $args = $matches[2].Trim()
            if (Test-Path -LiteralPath $exe) { Start-Process -FilePath $exe -ArgumentList $(if ($args) { $args } else { '/uninstall' }) -Wait -WindowStyle Hidden }
        } elseif ($us) {
            $parts = $us.Trim().Split(' ', 2)
            if (Test-Path -LiteralPath $parts[0]) { Start-Process -FilePath $parts[0] -ArgumentList $(if ($parts.Count -gt 1) { $parts[1] } else { '/uninstall' }) -Wait -WindowStyle Hidden }
        }
    }
}

foreach ($exDir in $extraSetupDirs) {
    $exExe = Join-Path $exDir 'OneDriveSetup.exe'
    if (Test-Path -LiteralPath $exExe) { Start-Process -FilePath $exExe -ArgumentList '/uninstall' -Wait -WindowStyle Hidden }
}

foreach ($setupExe in @("$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe")) {
    if (Test-Path -LiteralPath $setupExe) { Start-Process -FilePath $setupExe -ArgumentList '/uninstall' -Wait -WindowStyle Hidden }
}

foreach ($odRoot in @("$env:ProgramFiles\Microsoft OneDrive", "${env:ProgramFiles(x86)}\Microsoft OneDrive", "$env:ProgramData\Microsoft OneDrive", "$env:LOCALAPPDATA\Microsoft\OneDrive")) {
    if (Test-Path -LiteralPath $odRoot) {
        Get-ChildItem -LiteralPath $odRoot -Filter 'OneDriveSetup.exe' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
            Start-Process -FilePath $_.FullName -ArgumentList '/uninstall' -Wait -WindowStyle Hidden
        }
    }
}

Stop-OneDriveProcesses

foreach ($dir in @("$env:ProgramData\Microsoft OneDrive", "$env:ProgramFiles\Microsoft OneDrive", "${env:ProgramFiles(x86)}\Microsoft OneDrive", "$env:LOCALAPPDATA\Microsoft\OneDrive", "$env:SystemDrive\OneDriveTemp")) {
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Get-ChildItem (Join-Path $env:SystemDrive 'Users') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $u = $_.FullName
    Remove-Item -LiteralPath (Join-Path $u 'AppData\Local\Microsoft\OneDrive') -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath (Join-Path $u 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs') -Filter 'OneDrive*.lnk' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath (Join-Path $u 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup') -Filter 'OneDrive*.lnk' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
}
Get-ChildItem -LiteralPath "$env:ProgramData\Microsoft\Windows\Start Menu\Programs" -Filter 'OneDrive*.lnk' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
Get-ChildItem -LiteralPath "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup" -Filter 'OneDrive*.lnk' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

Remove-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OneDrive' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\OneDrive' -Recurse -Force -ErrorAction SilentlyContinue

$syncRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager'
if (Test-Path -LiteralPath $syncRoot) {
    Get-ChildItem -LiteralPath $syncRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like '*OneDrive*' } | ForEach-Object {
        Remove-Item -LiteralPath $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like '*OneDrive*' } | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue

$policyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
if (-not (Test-Path -LiteralPath $policyKey)) { New-Item -Path $policyKey -Force | Out-Null }
Set-ItemProperty -LiteralPath $policyKey -Name 'DisableFileSyncNGSC' -Value 1 -Type DWord -Force

$nsBases = New-Object System.Collections.Generic.List[string]
$nsBases.Add('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace')
$nsBases.Add('HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace')

foreach ($clsidPath in @(
    'HKLM:\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}',
    'HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}',
    'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
)) {
    if (-not (Test-Path -LiteralPath $clsidPath)) { New-Item -Path $clsidPath -Force | Out-Null }
    Set-ItemProperty -LiteralPath $clsidPath -Name 'System.IsPinnedToNameSpaceTree' -Value 0 -Type DWord -Force
}

$users = [Microsoft.Win32.Registry]::Users
if ($users) {
    foreach ($sid in $users.GetSubKeyNames()) {
        if ($sid -match '^S-1-5-21-[0-9-]+$') {
            $sidRoot = "Registry::HKEY_USERS\$sid"
            $nsBases.Add("$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace")
            foreach ($subScan in @(
                "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\BannerStore",
                "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers\Handlers",
                "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths",
                "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
                "$sidRoot\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
            )) {
                if (Test-Path -LiteralPath $subScan) {
                    Get-ChildItem -LiteralPath $subScan -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like '*OneDrive*' } | ForEach-Object {
                        Remove-Item -LiteralPath $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            }
            foreach ($uClsid in @(
                "$sidRoot\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}",
                "$sidRoot\SOFTWARE\Classes\WOW6432Node\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}"
            )) {
                if (-not (Test-Path -LiteralPath $uClsid)) { New-Item -Path $uClsid -Force | Out-Null }
                Set-ItemProperty -LiteralPath $uClsid -Name 'System.IsPinnedToNameSpaceTree' -Value 0 -Type DWord -Force
            }
            Remove-Item -LiteralPath "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace\{018D5C66-4533-4307-9B53-224DE2ED1FE6}" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath "$sidRoot\Environment" -Name 'OneDrive' -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" -Name 'OneDriveSetup' -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" -Name 'OneDrive' -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" -Name 'OneDriveSetup' -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath "$sidRoot\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" -Name 'OneDrive' -Force -ErrorAction SilentlyContinue
        }
    }
    $users.Close()
}

foreach ($nb in $nsBases) {
    if (Test-Path -LiteralPath $nb) {
        Get-ChildItem -LiteralPath $nb -ErrorAction SilentlyContinue | ForEach-Object {
            $d = (Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue).'(default)'
            if ($d -like '*OneDrive*') { Remove-Item -LiteralPath $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}

$defDir = [Environment]::ExpandEnvironmentVariables((Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue).Default)
if ($defDir) {
    $hive = Join-Path $defDir 'NTUSER.DAT'
    if (Test-Path -LiteralPath $hive) {
        $mount = 'HKU\Superlight_ODDefault'
        $null = reg.exe load $mount $hive 2>&1
        if ($LASTEXITCODE -eq 0) {
            try {
                & reg.exe delete "$mount\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v 'OneDriveSetup' /f 2>&1 | Out-Null
                & reg.exe delete "$mount\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v 'OneDrive' /f 2>&1 | Out-Null
                & reg.exe delete "$mount\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v 'OneDriveSetup' /f 2>&1 | Out-Null
                & reg.exe delete "$mount\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce" /v 'OneDrive' /f 2>&1 | Out-Null
                & reg.exe add "$mount\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}" /v 'System.IsPinnedToNameSpaceTree' /t REG_DWORD /d 0 /f 2>&1 | Out-Null
                & reg.exe add "$mount\SOFTWARE\Classes\WOW6432Node\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}" /v 'System.IsPinnedToNameSpaceTree' /t REG_DWORD /d 0 /f 2>&1 | Out-Null
                & reg.exe delete "$mount\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace\{018D5C66-4533-4307-9B53-224DE2ED1FE6}" /f 2>&1 | Out-Null
            } finally {
                [gc]::Collect()
                [gc]::WaitForPendingFinalizers()
                $null = reg.exe unload $mount 2>&1
            }
        }
    }
}
exit 0
