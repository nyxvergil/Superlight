[CmdletBinding()]
param(
    [ValidateSet('Debloat', 'DebloatGameBarGuard', 'Shell', 'Finalize')]
    [string]$Stage = 'Debloat',
    [switch]$LoadHelpersOnly
)

$script:Unicode = [Text.Encoding]::Unicode

function Get-FreeOptionalFeaturePlan {
    param([hashtable]$CurrentStates)
    if ($null -eq $CurrentStates) { return @() }
    $actions = @()
    foreach ($df in @('MicrosoftWindowsPowerShellV2', 'MicrosoftWindowsPowerShellV2Root', 'MSRDC-Infrastructure', 'WorkFolders-Client')) {
        if ($df -match '^Microsoft-Hyper-V' -or $df -match '^Printing-') { continue }
        if ($CurrentStates.ContainsKey($df) -and ([string]$CurrentStates[$df] -eq 'Enabled')) {
            $actions += [pscustomobject]@{ FeatureName = $df; Action = 'Disable' }
        }
    }
    return $actions
}

function Get-FreeCapabilityTargets {
    return @(
        'App.StepsRecorder~~~~0.0.1.0',
        'App.Support.QuickAssist~~~~0.0.1.0'
    )
}

function Read-PolString([byte[]]$Bytes, [ref]$Pos) {
    $start = $Pos.Value
    while ($Pos.Value + 1 -lt $Bytes.Length -and [BitConverter]::ToUInt16($Bytes, $Pos.Value) -ne 0) { $Pos.Value += 2 }
    if ($Pos.Value + 1 -ge $Bytes.Length) { throw "unterminated string at offset $start" }
    $text = $script:Unicode.GetString($Bytes, $start, $Pos.Value - $start)
    $Pos.Value += 2
    return $text
}

function Skip-PolChar([byte[]]$Bytes, [ref]$Pos, [char]$Expected) {
    if ($Pos.Value + 1 -ge $Bytes.Length -or [BitConverter]::ToUInt16($Bytes, $Pos.Value) -ne [int]$Expected) { throw "expected '$Expected'" }
    $Pos.Value += 2
}

function Read-PolEntries([byte[]]$Bytes) {
    $entries = New-Object System.Collections.ArrayList
    if ($Bytes.Length -lt 8 -or [BitConverter]::ToUInt32($Bytes, 0) -ne 0x67655250 -or [BitConverter]::ToUInt32($Bytes, 4) -ne 1) {
        throw 'invalid PReg header'
    }
    $pos = 8
    while ($pos -lt $Bytes.Length) {
        $start = $pos
        Skip-PolChar $Bytes ([ref]$pos) '['
        $key = Read-PolString $Bytes ([ref]$pos)
        Skip-PolChar $Bytes ([ref]$pos) ';'
        $name = Read-PolString $Bytes ([ref]$pos)
        Skip-PolChar $Bytes ([ref]$pos) ';'
        if ($pos + 4 -gt $Bytes.Length) { throw 'truncated type' }
        $pos += 4
        Skip-PolChar $Bytes ([ref]$pos) ';'
        if ($pos + 4 -gt $Bytes.Length) { throw 'truncated size' }
        $size = [BitConverter]::ToUInt32($Bytes, $pos)
        $pos += 4
        Skip-PolChar $Bytes ([ref]$pos) ';'
        if ($pos + $size -gt $Bytes.Length) { throw 'truncated data' }
        $pos += $size
        Skip-PolChar $Bytes ([ref]$pos) ']'
        $raw = New-Object byte[] ($pos - $start)
        [Array]::Copy($Bytes, $start, $raw, 0, $raw.Length)
        $null = $entries.Add(@{ Key = $key; Name = $name; Raw = $raw })
    }
    return ,$entries
}

function New-PolDwordEntry([string]$Key, [string]$Name, [uint32]$Value) {
    $stream = New-Object IO.MemoryStream
    foreach ($part in @(
        $script:Unicode.GetBytes('[' + $Key + [char]0 + ';' + $Name + [char]0 + ';'),
        [BitConverter]::GetBytes([uint32]4),
        $script:Unicode.GetBytes(';'),
        [BitConverter]::GetBytes([uint32]4),
        $script:Unicode.GetBytes(';'),
        [BitConverter]::GetBytes($Value),
        $script:Unicode.GetBytes(']'))) {
        $stream.Write($part, 0, $part.Length)
    }
    return ,$stream.ToArray()
}

function Update-GptIniText([string[]]$ExistingLines) {
    $cse = '{35378EAC-683F-11D2-A89A-00C04FBBCFA2}'
    $tool = '{D02B1F72-3407-48AE-BA88-E8213C6761F1}'
    $lines = New-Object System.Collections.ArrayList
    if ($ExistingLines) { foreach ($l in $ExistingLines) { $null = $lines.Add($l) } }
    if (-not ($lines | Where-Object { $_ -match '^\s*\[General\]\s*$' })) { $lines.Insert(0, '[General]') }
    $generalAt = 0
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*\[General\]\s*$') { $generalAt = $i; break } }
    $versionAt = -1; $extAt = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*Version\s*=') { $versionAt = $i }
        elseif ($lines[$i] -match '^\s*gPCMachineExtensionNames\s*=') { $extAt = $i }
    }
    $version = [int64]0
    if ($versionAt -ge 0) { $null = [int64]::TryParse(($lines[$versionAt] -replace '^\s*Version\s*=\s*', '').Trim(), [ref]$version) }
    $machine = (($version -band 0xFFFF) + 1) -band 0xFFFF
    if ($machine -eq 0) { $machine = 1 }
    $newVersion = 'Version=' + (($version -band [int64]4294901760) -bor $machine)
    if ($versionAt -ge 0) { $lines[$versionAt] = $newVersion } else { $lines.Insert($generalAt + 1, $newVersion) }

    $groups = New-Object System.Collections.ArrayList
    if ($extAt -ge 0) {
        foreach ($m in [regex]::Matches(($lines[$extAt] -replace '^\s*gPCMachineExtensionNames\s*=', ''), '\[[^\]]*\]')) { $null = $groups.Add($m.Value) }
    }
    $found = $false
    for ($i = 0; $i -lt $groups.Count; $i++) {
        $guids = @([regex]::Matches($groups[$i], '\{[^}]*\}') | ForEach-Object { $_.Value })
        if ($guids.Count -gt 0 -and $guids[0] -ieq $cse) {
            $found = $true
            if (-not ($guids | Where-Object { $_ -ieq $tool })) {
                $tools = @($guids | Select-Object -Skip 1) + $tool | Sort-Object
                $groups[$i] = '[' + $cse + ($tools -join '') + ']'
            }
        }
    }
    if (-not $found) { $null = $groups.Add('[' + $cse + $tool + ']') }
    $extLine = 'gPCMachineExtensionNames=' + (($groups | Sort-Object) -join '')
    if ($extAt -ge 0) { $lines[$extAt] = $extLine } else { $lines.Insert($generalAt + 1, $extLine) }
    return (([string[]]$lines) -join "`r`n") + "`r`n"
}

function Test-ShouldDeferHomeFeeds {
    param([string]$EditionId, [int]$CurrentBuild, [bool]$AccessDenied, [bool]$UcpdRunning, [object]$UcpdStart)
    $startNum = if ($null -ne $UcpdStart) { [int]$UcpdStart } else { -1 }
    return ($AccessDenied -and ($EditionId -like 'Core*') -and ($CurrentBuild -lt 22000) -and $UcpdRunning -and ($startNum -eq 4))
}

function Get-StartMenuCleanupMode {
    param([int]$BuildNumber)
    if ($BuildNumber -gt 0 -and $BuildNumber -le 19045) { return 'Win10' }
    if ($BuildNumber -ge 22000) { return 'Win11' }
    return 'Skip'
}

function Get-FreeShellUserSettings {
    return @(
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'SearchboxTaskbarMode'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'BingSearchEnabled'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'ShowTaskViewButton'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarDa'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_IrisRecommendations'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_AccountNotifications'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_Layout'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'UseCompactMode'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'HideFileExt'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Hidden'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'LaunchTo'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarMn'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'ListviewShadow'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\OperationStatusManager'; Name = 'EnthusiastMode'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel'; Name = '{20D04FE0-3AEA-1069-A2D8-08002B30309D}'; Value = 0 },
        @{ Path = 'Software\Policies\Microsoft\Windows\Explorer'; Name = 'NoBalloonFeatureAdvertisements'; Value = 1 },
        @{ Path = 'Software\Policies\Microsoft\Windows\Explorer'; Name = 'NoAutoTrayNotify'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'NoResolveSearch'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'NoLowDiskSpaceChecks'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement'; Name = 'ScoobeSystemSettingEnabled'; Value = 0 },
        @{ Path = 'Software\Microsoft\Multimedia\Audio'; Name = 'UserDuckingPreference'; Value = 3 },
        @{ Path = 'Software\Microsoft\Input'; Name = 'IsInputAppPreloadEnabled'; Value = 0 },
        @{ Path = 'Software\Microsoft\Input\Settings'; Name = 'InsightsEnabled'; Value = 0 },
        @{ Path = 'Software\Microsoft\Input\Settings'; Name = 'EnableHwkbTextPrediction'; Value = 0 },
        @{ Path = 'Software\Microsoft\Input\Settings'; Name = 'EnableHwkbAutocorrection'; Value = 0 },
        @{ Path = 'Software\Microsoft\Input\Settings'; Name = 'MultilingualEnabled'; Value = 0 },
        @{ Path = 'Software\Microsoft\Input\Settings'; Name = 'IsVoiceTypingKeyEnabled'; Value = 0 },
        @{ Path = 'Software\Policies\Microsoft\office\16.0\common'; Name = 'sendcustomerdata'; Value = 0 },
        @{ Path = 'Software\Policies\Microsoft\office\16.0\common'; Name = 'qmenable'; Value = 0 },
        @{ Path = 'Software\Policies\Microsoft\office\common\clienttelemetry'; Name = 'sendtelemetry'; Value = 3 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\AppManagement\AppSettings'; Name = 'ArchiveAppsEnabled'; Value = 0 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\CloudStore'; Name = 'DisableRoamingSync'; Value = 1 },
        @{ Path = 'Software\Microsoft\Windows\CurrentVersion\PenWorkspace'; Name = 'PenWorkspaceAppSuggestionsEnabled'; Value = 0 }
    )
}

function Test-IsDualCcdX3dSystem {
    param(
        [string]$Manufacturer,
        [string]$CpuName,
        [int]$PhysCores = 0,
        [bool]$HasAsymmetricL3 = $false
    )
    if (-not (($Manufacturer -match 'AMD') -and ($CpuName -match 'Ryzen'))) { return $false }
    if ($HasAsymmetricL3) { return $true }
    if (($CpuName -match 'X3D') -and (($CpuName -match '7900X3D|7950X3D|9900X3D|9950X3D|7945HX3D|9955HX3D') -or ($PhysCores -ge 12))) { return $true }
    return $false
}

function Get-CurrentIsDualCcdX3dSystem {
    try {
        if (-not ([System.Management.Automation.PSTypeName]'SuperlightTopo').Type) {
            Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class SuperlightTopo {
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetLogicalProcessorInformationEx(int r, IntPtr b, ref int l);
    public static bool HasAsymmetricL3() {
        int len = 0;
        GetLogicalProcessorInformationEx(2, IntPtr.Zero, ref len);
        if (len <= 0) return false;
        IntPtr ptr = Marshal.AllocHGlobal(len);
        try {
            if (!GetLogicalProcessorInformationEx(2, ptr, ref len)) return false;
            var s = new HashSet<uint>();
            int off = 0;
            while (off < len) {
                int rel = Marshal.ReadInt32(ptr, off);
                int sz = Marshal.ReadInt32(ptr, off + 4);
                if (sz <= 0) break;
                if (rel == 2 && Marshal.ReadByte(ptr, off + 8) == 3) s.Add((uint)Marshal.ReadInt32(ptr, off + 12));
                off += sz;
            }
            return s.Count > 1;
        } finally { Marshal.FreeHGlobal(ptr); }
    }
}
"@ -ErrorAction SilentlyContinue
        }
        $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cpu) { return $false }
        $asymL3 = $false
        try { $asymL3 = [SuperlightTopo]::HasAsymmetricL3() } catch { $asymL3 = $false }
        return (Test-IsDualCcdX3dSystem -Manufacturer ([string]$cpu.Manufacturer) -CpuName ([string]$cpu.Name) -PhysCores ([int]$cpu.NumberOfCores) -HasAsymmetricL3 $asymL3)
    } catch {
        return $false
    }
}

if ($LoadHelpersOnly) { return }

$ErrorActionPreference = 'SilentlyContinue'

function Write-FileReplace([string]$Path, [byte[]]$Bytes) {
    $temp = $Path + '.ss-tmp'
    try {
        [IO.File]::WriteAllBytes($temp, $Bytes)
        if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($temp, $Path, [NullString]::Value) } else { [IO.File]::Move($temp, $Path) }
    } catch {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
}

function Get-UserHiveRoots {
    $roots = New-Object System.Collections.ArrayList
    $users = $null
    try {
        $users = [Microsoft.Win32.Registry]::Users
        foreach ($name in $users.GetSubKeyNames()) {
            if ($name -match '^S-1-5-21-[0-9-]+$') { try { $null = $roots.Add($users.OpenSubKey($name, $true)) } catch { } }
        }
        if ($roots.Count -eq 0) { try { $null = $roots.Add($users.OpenSubKey('.DEFAULT', $true)) } catch { } }
    } catch { } finally { if ($users) { $users.Close() } }
    return $roots
}

function Close-UserHiveRoots([System.Collections.IEnumerable]$Roots) {
    foreach ($root in @($Roots)) {
        if ($null -ne $root) { try { $root.Close() } catch { } }
    }
}

function Set-RegistryBatchMultiUser {
    param([object[]]$Settings, [System.Collections.IEnumerable]$Roots)
    $valueRights = [System.Security.AccessControl.RegistryRights]'SetValue, QueryValues'
    $byPath = @{}
    foreach ($s in $Settings) {
        if (-not $byPath.ContainsKey($s.Path)) { $byPath[$s.Path] = New-Object System.Collections.ArrayList }
        [void]$byPath[$s.Path].Add($s)
    }
    foreach ($root in @($Roots)) {
        if ($null -eq $root) { continue }
        foreach ($keyPath in $byPath.Keys) {
            $key = $null
            try {
                try { $key = $root.OpenSubKey($keyPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $valueRights) } catch { $key = $null }
                if ($null -eq $key) { $key = $root.CreateSubKey($keyPath) }
                if ($null -eq $key) { continue }
                foreach ($item in $byPath[$keyPath]) {
                    try {
                        if ($item.Value -is [string]) {
                            $key.SetValue($item.Name, [string]$item.Value, [Microsoft.Win32.RegistryValueKind]::String)
                        } else {
                            $key.SetValue($item.Name, [int]$item.Value, [Microsoft.Win32.RegistryValueKind]::DWord)
                        }
                    } catch { }
                }
            } catch { } finally { if ($key) { $key.Close() } }
        }
    }
}

if ($Stage -eq 'DebloatGameBarGuard') {
    if (-not (Get-CurrentIsDualCcdX3dSystem)) {
        $pBase = 'HKLM:\SOFTWARE\Classes\ms-gamebar'
        $pCmd = $pBase + '\shell\open\command'
        if (-not (Test-Path -LiteralPath $pCmd)) { New-Item -Path $pCmd -Force -ErrorAction SilentlyContinue | Out-Null }
        Set-ItemProperty -LiteralPath $pBase -Name '(default)' -Value 'URL:ms-gamebar' -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -LiteralPath $pBase -Name 'URL Protocol' -Value '' -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -LiteralPath $pCmd -Name '(default)' -Value '%SystemRoot%\System32\systray.exe' -Type ExpandString -Force -ErrorAction SilentlyContinue
    }
    exit 0
}

if ($Stage -eq 'Debloat') {
    & msiexec.exe /X '{43D501A5-E5E3-46EC-8F33-9E15D2A2CBD5}' /qn /norestart 2>&1 | Out-Null
    Remove-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\UpdateHealthTools' -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\rempl' -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\CloudManagedUpdate' -Recurse -Force -ErrorAction SilentlyContinue
    $uhtDir = Join-Path ${env:ProgramW6432} 'Microsoft Update Health Tools'
    if (Test-Path -LiteralPath $uhtDir) { Remove-Item -LiteralPath $uhtDir -Recurse -Force -ErrorAction SilentlyContinue }

    foreach ($msiCode in @('{804A0628-543B-4984-896C-F58BF6A54832}', '{B66EAEDD-A542-4C86-8C4D-6135868CC47F}', '{B5D9E156-6D3D-4925-B789-6B7DD1C6B059}')) {
        & msiexec.exe /X $msiCode /qn /norestart 2>&1 | Out-Null
    }
    foreach ($rootU in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        if (Test-Path -LiteralPath $rootU) {
            Get-ChildItem -LiteralPath $rootU -ErrorAction SilentlyContinue | Where-Object {
                (Get-ItemProperty -LiteralPath $_.PSPath -Name 'DisplayName' -ErrorAction SilentlyContinue).DisplayName -like '*PC Health Check*'
            } | ForEach-Object {
                & msiexec.exe /X $_.PSChildName /qn /norestart 2>&1 | Out-Null
            }
        }
    }
    $pchDir = Join-Path ${env:ProgramW6432} 'PCHealthCheck'
    if (Test-Path -LiteralPath $pchDir) { Remove-Item -LiteralPath $pchDir -Recurse -Force -ErrorAction SilentlyContinue }

    $wiaExe = Join-Path ${env:ProgramFiles(x86)} 'WindowsInstallationAssistant\Windows10UpgraderApp.exe'
    if (Test-Path -LiteralPath $wiaExe) { Start-Process -FilePath $wiaExe -ArgumentList '/SunValley /ForceUninstall' -Wait -WindowStyle Hidden }
    $wiaDir = Join-Path ${env:ProgramFiles(x86)} 'WindowsInstallationAssistant'
    if (Test-Path -LiteralPath $wiaDir) { Remove-Item -LiteralPath $wiaDir -Recurse -Force -ErrorAction SilentlyContinue }

    $curStates = @{}
    try {
        Get-WindowsOptionalFeature -Online -ErrorAction SilentlyContinue | ForEach-Object { $curStates[$_.FeatureName] = [string]$_.State }
        foreach ($act in (Get-FreeOptionalFeaturePlan -CurrentStates $curStates)) {
            if ($act.Action -eq 'Enable') {
                Enable-WindowsOptionalFeature -Online -FeatureName $act.FeatureName -NoRestart -All -ErrorAction SilentlyContinue | Out-Null
            } else {
                Disable-WindowsOptionalFeature -Online -FeatureName $act.FeatureName -NoRestart -ErrorAction SilentlyContinue | Out-Null
            }
        }
    } catch { }

    foreach ($cap in (Get-FreeCapabilityTargets)) {
        try {
            if (Get-Command Remove-WindowsCapability -ErrorAction SilentlyContinue) {
                Remove-WindowsCapability -Online -Name $cap -ErrorAction SilentlyContinue | Out-Null
            } else {
                & dism.exe /Online /Remove-Capability /CapabilityName:$cap /NoRestart 2>&1 | Out-Null
            }
        } catch { }
    }
    exit 0
}

if ($Stage -eq 'Shell') {
    try {
        $policyRoot = Join-Path $env:SystemRoot 'System32\GroupPolicy'
        $polPath = Join-Path $policyRoot 'Machine\Registry.pol'
        $gptPath = Join-Path $policyRoot 'gpt.ini'
        $policies = @(
            @{ Key = 'SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests' },
            @{ Key = 'SOFTWARE\Policies\Microsoft\Windows\Windows Feeds'; Name = 'EnableFeeds' }
        )
        $entries = if (Test-Path -LiteralPath $polPath) { Read-PolEntries ([IO.File]::ReadAllBytes($polPath)) } else { $null = New-Item -Path (Split-Path -Path $polPath -Parent) -ItemType Directory -Force; New-Object System.Collections.ArrayList }
        $kept = New-Object System.Collections.ArrayList
        foreach ($entry in $entries) {
            $owned = $false
            foreach ($p in $policies) { if ($entry.Key -ieq $p.Key -and ($entry.Name -ieq $p.Name -or $entry.Name -ieq ('**del.' + $p.Name))) { $owned = $true } }
            if (-not $owned) { $null = $kept.Add($entry.Raw) }
        }
        foreach ($p in $policies) { $null = $kept.Add((New-PolDwordEntry $p.Key $p.Name 0)) }
        $out = New-Object IO.MemoryStream
        $header = [BitConverter]::GetBytes([uint32]0x67655250) + [BitConverter]::GetBytes([uint32]1)
        $out.Write([byte[]]$header, 0, 8)
        foreach ($raw in $kept) { $out.Write($raw, 0, $raw.Length) }
        $existingGptLines = if (Test-Path -LiteralPath $gptPath) { [IO.File]::ReadAllLines($gptPath) } else { @() }
        Write-FileReplace $gptPath ([Text.Encoding]::ASCII.GetBytes((Update-GptIniText -ExistingLines $existingGptLines)))
        Write-FileReplace $polPath ($out.ToArray())
        $null = 'N' | & (Join-Path $env:SystemRoot 'System32\gpupdate.exe') /target:computer /force 2>&1
    } catch { }

    $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $currentBuild = if ($cv -and $cv.CurrentBuildNumber) { [int]$cv.CurrentBuildNumber } else { 0 }
    $editionId = if ($cv -and $cv.EditionID) { [string]$cv.EditionID } else { '' }
    $isWin11 = $currentBuild -ge 22000

    $userShellSettings = Get-FreeShellUserSettings
    $wpSrc = @((Join-Path $PSScriptRoot 'assets\wallpaper.jpg'), 'C:\ProgramData\Superlight\wallpaper.jpg') | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    $wpDst = 'C:\ProgramData\Superlight\wallpaper.jpg'
    $wpStaged = $false
    if ($wpSrc) {
        try {
            $wpDir = Split-Path -Path $wpDst -Parent
            if (-not (Test-Path -LiteralPath $wpDir)) { New-Item -Path $wpDir -ItemType Directory -Force | Out-Null }
            if ($wpSrc -ne $wpDst) { Copy-Item -LiteralPath $wpSrc -Destination $wpDst -Force }
            $wpStaged = Test-Path -LiteralPath $wpDst -PathType Leaf
        } catch { $wpStaged = $false }
    }
    $desktopWallpaperSettings = if ($wpStaged) {
        @(
            @{ Path = 'Control Panel\Desktop'; Name = 'WallPaper'; Value = $wpDst },
            @{ Path = 'Control Panel\Desktop'; Name = 'WallpaperStyle'; Value = '10' },
            @{ Path = 'Control Panel\Desktop'; Name = 'TileWallpaper'; Value = '0' }
        )
    } else { @() }
    $hiveRoots = Get-UserHiveRoots
    try {
        if (-not $isWin11) {
            $feedsAccessDenied = $false
            foreach ($hive in $hiveRoots) {
                $k = $null
                try {
                    $k = $hive.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Feeds', $true)
                    if ($null -eq $k) { $k = $hive.CreateSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Feeds') }
                    if ($null -ne $k) { $k.SetValue('ShellFeedsTaskbarViewMode', 2, [Microsoft.Win32.RegistryValueKind]::DWord) }
                } catch [System.UnauthorizedAccessException] {
                    $feedsAccessDenied = $true
                } catch { } finally { if ($k) { $k.Close() } }
            }
            $ucpdStart = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\UCPD' -Name 'Start' -ErrorAction SilentlyContinue).Start
            $ucpdRunning = ((Get-Service -Name 'UCPD' -ErrorAction SilentlyContinue).Status -eq 'Running')
            if (Test-ShouldDeferHomeFeeds -EditionId $editionId -CurrentBuild $currentBuild -AccessDenied $feedsAccessDenied -UcpdRunning $ucpdRunning -UcpdStart $ucpdStart) {
                $feedsBat = "@echo off`r`nREG QUERY `"HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Feeds`" /v ShellFeedsTaskbarViewMode 2>nul | find /i `"0x2`" >nul`r`nif not errorlevel 1 goto :done`r`nREG ADD `"HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Feeds`" /v ShellFeedsTaskbarViewMode /t REG_DWORD /d 2 /f >nul 2>&1`r`ntasklist /fi `"imagename eq explorer.exe`" 2>nul | find /i `"explorer.exe`" >nul`r`nif not errorlevel 1 taskkill /f /im explorer.exe >nul 2>&1`r`nstart explorer.exe`r`n:done`r`nstart /b `"`" cmd /c del `"%~f0`"&exit /b`r`n"
                $defStartup = Join-Path ([Environment]::ExpandEnvironmentVariables((Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue).Default)) 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'
                if ($defStartup) {
                    if (-not (Test-Path -LiteralPath $defStartup)) { New-Item -Path $defStartup -ItemType Directory -Force | Out-Null }
                    Set-Content -LiteralPath (Join-Path $defStartup 'feeds-home.bat') -Value $feedsBat -Encoding ASCII -Force
                }
            }
        }

        Set-RegistryBatchMultiUser -Settings ($userShellSettings + $desktopWallpaperSettings) -Roots $hiveRoots
    } finally {
        Close-UserHiveRoots -Roots $hiveRoots
    }

    if ((Get-StartMenuCleanupMode -BuildNumber $currentBuild) -eq 'Win10') {
        $blankLayoutXml = @"
<LayoutModificationTemplate xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" Version="1" xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification">
  <LayoutOptions StartTileGroupCellWidth="6" />
  <DefaultLayoutOverride>
    <StartLayoutCollection>
      <defaultlayout:StartLayout GroupCellWidth="6">
      </defaultlayout:StartLayout>
    </StartLayoutCollection>
  </DefaultLayoutOverride>
</LayoutModificationTemplate>
"@
        $defShell = Join-Path $env:SystemDrive 'Users\Default\AppData\Local\Microsoft\Windows\Shell'
        if (Test-Path -LiteralPath $defShell) {
            Set-Content -LiteralPath (Join-Path $defShell 'LayoutModification.xml') -Value $blankLayoutXml -Encoding UTF8 -Force
        }
    }

    $sendToDirs = New-Object System.Collections.ArrayList
    $userSendTo = [Environment]::GetFolderPath('SendTo')
    if ($userSendTo -and (Test-Path -LiteralPath $userSendTo)) { $null = $sendToDirs.Add($userSendTo) }
    $defSendTo = Join-Path $env:SystemDrive 'Users\Default\AppData\Roaming\Microsoft\Windows\SendTo'
    if ((Test-Path -LiteralPath $defSendTo) -and ($sendToDirs -notcontains $defSendTo)) { $null = $sendToDirs.Add($defSendTo) }
    foreach ($sDir in $sendToDirs) {
        try {
            $shellCom = New-Object -ComObject WScript.Shell
            Get-ChildItem -LiteralPath $sDir -Force -ErrorAction SilentlyContinue | ForEach-Object {
                $hide = $false
                if ($_.Extension -in @('.mydocs', '.MAPIMail')) { $hide = $true }
                elseif ($_.Extension -eq '.lnk') {
                    try {
                        $tgt = $shellCom.CreateShortcut($_.FullName).TargetPath
                        if ($tgt -like '*\fsquirt.exe' -or $tgt -like '*\WFS.exe') { $hide = $true }
                    } catch { }
                }
                if ($hide) { $_.Attributes = $_.Attributes -bor [System.IO.FileAttributes]::Hidden }
            }
        } catch { }
    }

    $profileDir = [Environment]::ExpandEnvironmentVariables((Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue).Default)
    if ($profileDir) {
        $hive = Join-Path $profileDir 'NTUSER.DAT'
        if (Test-Path -LiteralPath $hive) {
            $mount = 'HKU\Superlight_Default'
            $null = reg.exe load $mount $hive 2>&1
            if ($LASTEXITCODE -eq 0) {
                try {
                    foreach ($s in $userShellSettings) { & reg.exe add ($mount + '\' + $s.Path) /v $s.Name /t REG_DWORD /d $s.Value /f 2>&1 | Out-Null }
                    foreach ($ws in $desktopWallpaperSettings) { & reg.exe add ($mount + '\' + $ws.Path) /v $ws.Name /t REG_SZ /d $ws.Value /f 2>&1 | Out-Null }
                    & reg.exe add ($mount + '\Software\Microsoft\Windows\CurrentVersion\Feeds') /v 'ShellFeedsTaskbarViewMode' /t REG_DWORD /d 2 /f 2>&1 | Out-Null
                } finally {
                    [gc]::Collect(); [gc]::WaitForPendingFinalizers()
                    $null = reg.exe unload $mount 2>&1
                    if ($LASTEXITCODE -ne 0) { Start-Sleep -Seconds 2; [gc]::Collect(); [gc]::WaitForPendingFinalizers(); $null = reg.exe unload $mount 2>&1 }
                }
            }
        }
    }

    & setx.exe DOTNET_CLI_TELEMETRY_OPTOUT 1 /M 2>$null | Out-Null
    & setx.exe POWERSHELL_TELEMETRY_OPTOUT 1 /M 2>$null | Out-Null

    $creativeRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI\Creative'
    if (Test-Path -LiteralPath $creativeRoot) {
        Get-ChildItem -LiteralPath $creativeRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^S-1-5-21-[0-9-]+$' } | ForEach-Object {
            Set-ItemProperty -LiteralPath $_.PSPath -Name 'RotatingLockScreenEnabled' -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        }
    }

    Get-ChildItem (Join-Path $env:SystemDrive 'Users') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @('Public', 'Default', 'Default User', 'All Users') } | ForEach-Object {
        $wgDir = Join-Path $_.FullName 'AppData\Local\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState'
        if (Test-Path -LiteralPath $wgDir) {
            $wgFile = Join-Path $wgDir 'settings.json'
            try {
                $obj = if (Test-Path -LiteralPath $wgFile) { Get-Content -LiteralPath $wgFile -Raw | ConvertFrom-Json } else { New-Object PSObject }
                if (-not $obj.PSObject.Properties['telemetry']) {
                    $obj | Add-Member -NotePropertyName 'telemetry' -NotePropertyValue ([pscustomobject]@{ disable = $true }) -Force
                } else {
                    $obj.telemetry = [pscustomobject]@{ disable = $true }
                }
                Set-Content -LiteralPath $wgFile -Value ($obj | ConvertTo-Json -Depth 5) -Encoding UTF8 -Force
            } catch { }
        }
    }

    foreach ($p in @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue)) {
        try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Milliseconds 600
    $started = $false
    $runasExe = Join-Path $env:SystemRoot 'System32\runas.exe'
    $explorerExe = Join-Path $env:SystemRoot 'explorer.exe'
    if (Test-Path -LiteralPath $runasExe) {
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $runasExe; $psi.Arguments = "/trustlevel:0x20000 `"$explorerExe`""
            $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden; $psi.CreateNoWindow = $true
            $proc = [System.Diagnostics.Process]::Start($psi)
            if ($proc) { $null = $proc.WaitForExit(3000) }
            Start-Sleep -Milliseconds 500
            if (Get-Process -Name 'explorer' -ErrorAction SilentlyContinue) { $started = $true }
        } catch { }
    }
    if (-not $started) {
        try {
            $taskName = 'Superlight-StartExplorer'
            Register-ScheduledTask -TaskName $taskName -Action (New-ScheduledTaskAction -Execute $explorerExe) -Principal (New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited) -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries) -Force | Out-Null
            Start-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 800
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
        } catch { }
    }
    if ($wpStaged) {
        if ([System.Diagnostics.Process]::GetCurrentProcess().SessionId -gt 0) {
            try {
                Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SuperlightWp { [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool SystemParametersInfo(uint a, uint p, string s, uint f); }' -ErrorAction SilentlyContinue
                [void][SuperlightWp]::SystemParametersInfo(0x0014, 0, $wpDst, 3)
            } catch { }
        } else {
            try {
                $wpCmd = "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SL_Wp { [DllImport(""user32.dll"", CharSet = CharSet.Unicode)] public static extern bool SystemParametersInfo(uint a, uint p, string s, uint f); }'; [void][SL_Wp]::SystemParametersInfo(0x0014, 0, '$wpDst', 3)"
                $wpEnc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($wpCmd))
                $wpTask = 'Superlight-ApplyWallpaper'
                Register-ScheduledTask -TaskName $wpTask -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -EncodedCommand $wpEnc") -Principal (New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited) -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries) -Force | Out-Null
                Start-ScheduledTask -TaskName $wpTask -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 800
                Unregister-ScheduledTask -TaskName $wpTask -Confirm:$false -ErrorAction SilentlyContinue
            } catch { }
        }
    }
    exit 0
}

if ($Stage -eq 'Finalize') {
    $volumeCache = @{
        'Active Setup Temp Folders'       = 2
        'BranchCache'                     = 2
        'Delivery Optimization Files'     = 2
        'Downloaded Program Files'        = 2
        'Internet Cache Files'            = 2
        'Offline Pages Files'             = 2
        'Old ChkDsk Files'                = 2
        'Setup Log Files'                 = 2
        'System error memory dump files'  = 2
        'System error minidump files'     = 2
        'Temporary Setup Files'           = 2
        'Temporary Sync Files'            = 2
        'Update Cleanup'                  = 2
        'Windows Error Reporting Files'   = 2
        'Windows Reset Log Files'         = 2
        'Windows Upgrade Log Files'       = 2
    }
    $vcReg = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    foreach ($item in $volumeCache.GetEnumerator()) {
        $kp = Join-Path $vcReg $item.Key
        if (Test-Path -LiteralPath $kp) { Set-ItemProperty -LiteralPath $kp -Name 'StateFlags1337' -Value $item.Value -Type DWord -Force -ErrorAction SilentlyContinue }
    }
    $cm = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cleanmgr.exe') -ArgumentList '/sagerun:1337' -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue
    if ($cm -and (-not $cm.WaitForExit(120000))) { try { $cm.Kill() } catch { } }

    try {
        if (Get-Command Set-WindowsReservedStorageState -ErrorAction SilentlyContinue) {
            Set-WindowsReservedStorageState -State Disabled -ErrorAction SilentlyContinue | Out-Null
        } else {
            & dism.exe /Online /Set-ReservedStorageState /State:Disabled 2>&1 | Out-Null
        }
    } catch { }

    try { Disable-WindowsErrorReporting -ErrorAction SilentlyContinue | Out-Null } catch { }
    & bcdedit.exe /deletevalue useplatformclock 2>$null | Out-Null
    & bcdedit.exe /deletevalue disabledynamictick 2>$null | Out-Null
    & netsh.exe interface Teredo set state type=default 2>$null | Out-Null
    & netsh.exe interface Teredo set state servername=default 2>$null | Out-Null

    foreach ($cleanPath in @("$env:TEMP\*", "$env:SystemRoot\Temp\*", "$env:SystemRoot\SoftwareDistribution\Download\*", "$env:SystemRoot\CbsTemp\*")) {
        Remove-Item -Path $cleanPath -Recurse -Force -ErrorAction SilentlyContinue
    }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    exit 0
}
