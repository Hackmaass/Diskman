# Moves installed programs from the Windows drive to another internal drive without reinstalling them.
# The folder is copied, verified, and replaced by a directory junction at the old path, so the registry, shortcuts,
# uninstallers and updaters keep using the old path. Any failure before the old copy is deleted rolls everything back.

function Get-AppMoveRoots {
    [CmdletBinding()]
    param()
    $drive = if ($env:SystemDrive) { $env:SystemDrive.TrimEnd('\') } else { 'C:' }
    $local = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::LocalApplicationData).TrimEnd('\')
    return @(
        $(if ($env:ProgramFiles) { $env:ProgramFiles.TrimEnd('\') } else { "$drive\Program Files" }),
        $(if (${env:ProgramFiles(x86)}) { ${env:ProgramFiles(x86)}.TrimEnd('\') } else { "$drive\Program Files (x86)" }),
        "$local\Programs"
    ) | Select-Object -Unique
}

# A drive a program can live on: fixed, ready, NTFS, not the Windows drive, and physically inside the PC.
# Windows reports most USB disks and mounted VHDs as "Fixed" too, so the disk's bus is checked; unknown means no.
function Test-InternalMoveDrive {
    param([System.IO.DriveInfo]$Drive)
    $sys = if ($env:SystemDrive) { $env:SystemDrive.TrimEnd('\') + '\' } else { 'C:\' }
    if (-not $Drive -or $Drive.DriveType -ne 'Fixed' -or -not $Drive.IsReady -or $Drive.DriveFormat -ne 'NTFS' -or $Drive.Name -ieq $sys) { return $false }
    try { $bus = [string](Get-Partition -DriveLetter $Drive.Name[0] -ErrorAction Stop | Get-Disk -ErrorAction Stop | Select-Object -First 1).BusType }
    catch { return $false }
    return (Test-InternalBusType -BusType $bus)
}

# Only buses that are inside the PC. Anything else (USB, SD, iSCSI network disks, virtual disks, an unknown or numeric
# value) is refused.
function Test-InternalBusType {
    param([string]$BusType)
    return ($BusType -match '^(SATA|SAS|NVMe|RAID|ATA|SCSI|Spaces|Storage Spaces)$')
}

function Get-MoveTargetDrives {
    [CmdletBinding()]
    param()
    return @([System.IO.DriveInfo]::GetDrives() | Where-Object { Test-InternalMoveDrive -Drive $_ } |
        ForEach-Object { [PSCustomObject]@{ Root = $_.Name; Label = $_.VolumeLabel; FreeBytes = [long]$_.AvailableFreeSpace } })
}

# Without Windows' long-path support, files deeper than 259 characters cannot be checked or removed: refuse up front
function Test-MovePathLength {
    param([string]$Path, [int]$Extra, [bool]$LongPathsEnabled = ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name LongPathsEnabled -ErrorAction SilentlyContinue).LongPathsEnabled -eq 1))
    if ($LongPathsEnabled) { return $true }
    $longest = [int](([System.IO.Directory]::EnumerateFileSystemEntries($Path, '*', 'AllDirectories') | Measure-Object -Property Length -Maximum).Maximum)
    return ($longest + $Extra -lt 260)
}

function Get-MovedAppsRecordPath {
    return (Join-Path ([System.Environment]::GetFolderPath('LocalApplicationData')) 'Diskman\moved-apps.json')
}

function Get-MovedApps {
    [CmdletBinding()]
    param([string]$RecordPath = (Get-MovedAppsRecordPath))
    if (-not (Test-Path -LiteralPath $RecordPath)) { return @() }
    # Piping unrolls the array; PowerShell 5.1 turns '[]' into one empty item otherwise
    try { return @(Get-Content -LiteralPath $RecordPath -Raw -ErrorAction Stop | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.OriginalPath }) } catch { return @() }
}

function Save-MovedApps {
    param($Records, [string]$RecordPath)
    $dir = Split-Path -Parent $RecordPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($RecordPath, (ConvertTo-Json -InputObject @($Records) -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
}

# Path of every Windows service and driver binary, read once per call site (Get-MovableApps checks many folders)
function Get-ServiceBinaryPaths {
    $paths = New-Object System.Collections.Generic.List[string]
    foreach ($cls in 'Win32_Service', 'Win32_SystemDriver') {
        try { foreach ($s in (Get-CimInstance -ClassName $cls -ErrorAction Stop)) { if ($s.PathName) { $paths.Add(([string]$s.PathName).Replace('"', '').ToLowerInvariant()) } } } catch {}
    }
    return $paths.ToArray()
}

# First junction or symlink inside a folder, or $null. Robocopy would not reproduce links, so such folders are not moved.
function Find-ReparseInside {
    param([string]$Path)
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($Path)
    while ($stack.Count -gt 0) {
        try {
            foreach ($e in (New-Object System.IO.DirectoryInfo $stack.Pop()).EnumerateFileSystemInfos()) {
                if ($e.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $e.FullName }
                if ($e -is [System.IO.DirectoryInfo]) { $stack.Push($e.FullName) }
            }
        } catch { return $Path }   # unreadable: fail closed
    }
    return $null
}

function Test-AppMoveSource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Path,
        [string[]]$AllowedRoots = (Get-AppMoveRoots),
        [string[]]$ServicePaths = $null
    )
    $no = { param($r) @{ Ok = $false; Reason = $r } }
    if ([string]::IsNullOrWhiteSpace($Path)) { return & $no 'No folder given.' }
    try { $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { return & $no 'Invalid path.' }

    $root = $AllowedRoots | Where-Object { $full.StartsWith($_.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
    if (-not $root) { return & $no 'Only programs in Program Files or AppData\Local\Programs can be moved.' }
    $relative = $full.Substring($root.TrimEnd('\').Length + 1)
    # Same keep-list as Diskman's advice. A local on purpose: the background worker gets functions, not script variables.
    $keepList = '^(Windows|Microsoft|Common Files|WindowsApps|ModifiableWindowsApps|Internet Explorer|Reference Assemblies|MSBuild|dotnet|WindowsPowerShell|PowerShell|Uninstall Information|NVIDIA|Intel|AMD|Advanced Micro Devices|Realtek|Qualcomm|Synaptics|Dolby|Waves|MediaTek)'
    if ($relative.Split('\')[0] -match $keepList) { return & $no 'Windows, Microsoft or driver software: keep it on the Windows drive.' }
    if ($full -match '\\(steamapps|SteamLibrary|Epic Games|XboxGames|WindowsApps|GOG Games)(\\|$)') { return & $no 'Game library: move games from their launcher (Steam, Epic, Xbox).' }
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { return & $no 'Folder not found.' }
    $rp = Test-ReparsePoint -Path $full
    if ($rp.IsReparsePoint) { return & $no 'Already a link to another location (moved before).' }

    if ($null -eq $ServicePaths) { $ServicePaths = Get-ServiceBinaryPaths }
    $prefix = $full.ToLowerInvariant() + '\'
    if (@($ServicePaths | Where-Object { $_.Contains($prefix) }).Count -gt 0) { return & $no 'Runs a Windows service or driver: moving it is not supported.' }

    $link = Find-ReparseInside -Path $full
    if ($link) { return & $no "Contains a linked folder ($link): moving it is not supported." }
    return @{ Ok = $true; Reason = 'Ready to move'; FullPath = $full; Root = $root }
}

# Robocopy with Windows' own copy engine. Exit codes 0-7 are success; 8 and above mean files could not be copied.
function Invoke-AppCopy {
    param([string]$From, [string]$To, [bool]$Elevated)
    $copyFlags = if ($Elevated) { '/COPY:DATS' } else { '/COPY:DAT' }   # ACLs need administrator; per-user apps inherit their folder's
    $null = & robocopy.exe $From $To /E $copyFlags /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP 2>&1
    return $LASTEXITCODE
}

# The moved-apps container gets the permissions of the place the app came from, never the other drive's defaults
# (a D:\ root lets every signed-in user change files: an app from Program Files would become writable by non-admins)
function Set-MirroredAccess {
    param([string]$Container, [string]$From)
    if (-not (Test-Path -LiteralPath $Container)) { New-Item -ItemType Directory -Path $Container -Force | Out-Null }
    $sec = New-Object System.Security.AccessControl.DirectorySecurity
    $sec.SetSecurityDescriptorSddlForm((Get-Acl -LiteralPath $From).GetSecurityDescriptorSddlForm('Access'), 'Access')
    $sec.SetAccessRuleProtection($true, $true)
    # Whoever owns a folder can rewrite its permissions later: as administrator, take ownership for Administrators,
    # so a standard user who created this folder in advance cannot reopen it to non-admins
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) { $sec.SetOwner((New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-544')) }
    # Only the sections changed above are written (the audit section would need a privilege)
    (New-Object System.IO.DirectoryInfo $Container).SetAccessControl($sec)
}

# Permissions for "<drive>\Diskman Moved Apps" and its "Users" folder. A new folder on a second drive lets every
# signed-in user modify, rename and delete it, so anyone could swap a moved Program Files app for their own files.
# Here: Administrators and SYSTEM full, Users read; signed-in users may only create a folder (which they then own),
# so per-user apps can still be moved by each person without reaching anyone else's.
function New-MovedAppsSecurity {
    param([switch]$AllowCreate)
    $sec = New-Object System.Security.AccessControl.DirectorySecurity
    $sec.SetAccessRuleProtection($true, $false)
    $sec.SetOwner((New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-544'))
    $all = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $none = [System.Security.AccessControl.InheritanceFlags]::None
    $np = [System.Security.AccessControl.PropagationFlags]::None
    $rule = { param($sid, $rights, $inh, $prop) New-Object System.Security.AccessControl.FileSystemAccessRule((New-Object System.Security.Principal.SecurityIdentifier $sid), [System.Security.AccessControl.FileSystemRights]$rights, $inh, $prop, 'Allow') }
    $sec.AddAccessRule((& $rule 'S-1-5-32-544' 'FullControl' $all $np))      # Administrators
    $sec.AddAccessRule((& $rule 'S-1-5-18' 'FullControl' $all $np))          # SYSTEM
    $sec.AddAccessRule((& $rule 'S-1-5-32-545' 'ReadAndExecute' $all $np))   # Users
    if ($AllowCreate) {
        $sec.AddAccessRule((& $rule 'S-1-5-11' 'CreateDirectories, ReadAndExecute' $none $np))                                       # Authenticated Users: this folder only
        $sec.AddAccessRule((& $rule 'S-1-3-0' 'FullControl' $all ([System.Security.AccessControl.PropagationFlags]::InheritOnly)))   # CREATOR OWNER: what each user creates is theirs
    }
    return $sec
}

# Run as administrator before each move: lock down the moved-apps folder (and create its Users folder the same way)
function Protect-MovedAppsBase {
    param([string]$Base)
    foreach ($dir in @($Base, (Join-Path $Base 'Users'))) {
        if ((Test-ReparsePoint -Path $dir).IsReparsePoint) { throw "$dir is a link to another location; remove it first" }
        $fresh = -not (Test-Path -LiteralPath $dir)
        if ($fresh) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        # The Users folder is set only when Diskman creates it: by then it may hold other people's own folders
        if ($fresh -or $dir -eq $Base) { (New-Object System.IO.DirectoryInfo $dir).SetAccessControl((New-MovedAppsSecurity -AllowCreate:($dir -ne $Base))) }
    }
}

# Owned by Administrators, SYSTEM or TrustedInstaller: nobody else can change the folder's permissions
function Test-TrustedOwner {
    param([string]$Path)
    try { $owner = (New-Object System.IO.DirectoryInfo $Path).GetAccessControl('Owner').GetOwner([System.Security.Principal.SecurityIdentifier]).Value } catch { return $false }
    return $owner -in @('S-1-5-32-544', 'S-1-5-18', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
}

# Program Files needs administrator rights to change; per-user installs (AppData\Local\Programs) do not
function Test-NeedsAdminToMove {
    param([string]$Path)
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }) {
        if ($Path.StartsWith($pf.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Get-RunningFrom {
    param([string]$Folder)
    return @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($Folder.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase) } |
        ForEach-Object { $_.ProcessName } | Select-Object -Unique)
}

function Invoke-AppMove {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$DriveRoot,
        [string]$Name = '',
        [string[]]$AllowedRoots = (Get-AppMoveRoots),
        [string]$RecordPath = (Get-MovedAppsRecordPath),
        [scriptblock]$OnLine = $null
    )
    $say = { param($t) if ($null -ne $OnLine) { & $OnLine $t } }
    $fail = { param($m) & $say $m; return @{ Success = $false; Message = $m } }

    $check = Test-AppMoveSource -Path $Path -AllowedRoots $AllowedRoots
    if (-not $check.Ok) { return & $fail "Not moved: $($check.Reason)" }
    $src = $check.FullPath
    $name = if ($Name) { $Name } else { Split-Path -Path $src -Leaf }   # the program's display name when the list gives one

    $drive = [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.Name -ieq ($DriveRoot.TrimEnd('\') + '\') } | Select-Object -First 1
    if (-not (Test-InternalMoveDrive -Drive $drive)) {
        return & $fail "Not moved: $DriveRoot is not an NTFS drive inside this PC (USB, network and virtual drives are not used, because the program would break when the drive is gone)."
    }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin -and (Test-NeedsAdminToMove -Path $src)) {
        return & $fail "Not moved: programs in Program Files can only be moved as administrator. Use Restart as Administrator."
    }

    $running = Get-RunningFrom -Folder $src
    if ($running.Count -gt 0) { return & $fail "Not moved: close $($running -join ', ') first, then try again." }

    $size = Get-FolderSizeFast -Path $src
    if ($drive.AvailableFreeSpace -lt [long]($size.RawBytes * 1.1) + 64MB) {
        return & $fail "Not moved: $($drive.Name) has $(Format-Bytes $drive.AvailableFreeSpace) free, $name needs $(Format-Bytes $size.RawBytes) plus room to spare."
    }

    $relRoot = $check.Root.Substring($check.Root.IndexOf(':') + 2)                 # e.g. "Program Files"
    $relApp = $src.Substring($src.IndexOf(':') + 2)                                 # e.g. "Program Files\VideoLAN\VLC"
    $base = Join-Path $drive.RootDirectory.FullName 'Diskman Moved Apps'
    $dest = Join-Path $base $relApp
    if (Test-Path -LiteralPath $dest) { return & $fail "Not moved: $dest already exists. Remove or rename it first." }
    if (-not (Test-MovePathLength -Path $src -Extra ($dest.Length - $src.Length))) {
        return & $fail "Not moved: some files in $name have very long paths that would pass Windows' 260-character limit on $($drive.Name.TrimEnd('\'))."
    }
    if ($isAdmin) {
        try { Protect-MovedAppsBase -Base $base } catch { return & $fail "Not moved: could not set permissions on $base ($($_.Exception.Message))." }
    }
    # Every folder from the moved-apps root down must be a real folder: a planted link would send the program somewhere else.
    # For Program Files apps each existing folder must also be owned by Administrators or the system: whoever owns a
    # folder can change its permissions, and so could swap the program's files later.
    $systemWide = Test-NeedsAdminToMove -Path $src
    $walk = $drive.RootDirectory.FullName.TrimEnd('\')
    foreach ($part in ('Diskman Moved Apps\' + $relApp).Split('\')) {
        $walk = "$walk\$part"
        if (-not (Test-Path -LiteralPath $walk)) { break }
        if ((Test-ReparsePoint -Path $walk).IsReparsePoint) { return & $fail "Not moved: $walk is a link to another location. Remove it first." }
        if ($systemWide -and -not (Test-TrustedOwner -Path $walk)) { return & $fail "Not moved: $walk was created by another user account, so it cannot hold a program for everyone. Remove that folder first." }
    }

    $moving = "$src.diskman-moving"
    $copied = $false; $renamed = $false; $linked = $false
    try {
        Set-MirroredAccess -Container (Join-Path $base $relRoot) -From $check.Root
        & $say "Copying $name ($(Format-Bytes $size.RawBytes), $($size.FileCount) files) to $dest..."
        $code = Invoke-AppCopy -From $src -To $dest -Elevated $isAdmin
        $copied = $true
        if ($code -ge 8) { throw "the copy did not complete (robocopy exit code $code)." }

        $after = Get-FolderSizeFast -Path $dest
        if ($after.RawBytes -ne $size.RawBytes -or $after.FileCount -ne $size.FileCount) {
            throw "the copy does not match ($($after.FileCount) of $($size.FileCount) files, $(Format-Bytes $after.RawBytes) of $(Format-Bytes $size.RawBytes))."
        }
        & $say "Copy verified: $($after.FileCount) files, $(Format-Bytes $after.RawBytes)."

        # Renaming fails if any file inside is still open: the safest possible check that the app is closed
        try { [System.IO.Directory]::Move($src, $moving); $renamed = $true }
        catch { throw "a file in $name is in use. Close the program (and its tray icon) and try again." }

        New-Item -ItemType Junction -Path $src -Value $dest -ErrorAction Stop | Out-Null
        $linked = $true
        if (-not (Test-ReparsePoint -Path $src).IsReparsePoint -or @(Get-ChildItem -LiteralPath $src -Force -ErrorAction Stop).Count -ne @(Get-ChildItem -LiteralPath $dest -Force).Count) {
            throw "the link at $src does not lead to the copy."
        }

        $records = @(Get-MovedApps -RecordPath $RecordPath | Where-Object { $_.OriginalPath -ine $src })
        $records += [PSCustomObject]@{ Name = $name; OriginalPath = $src; NewPath = $dest; Bytes = [long]$size.RawBytes; MovedAt = (Get-Date).ToString('s') }
        Save-MovedApps -Records $records -RecordPath $RecordPath
    } catch {
        $why = $_.Exception.Message
        & $say "Not moved: $why Undoing..."
        $stuck = $false
        if ($linked) { try { [System.IO.Directory]::Delete($src, $false) } catch {} }
        if ($renamed) { try { [System.IO.Directory]::Move($moving, $src) } catch { $stuck = $true } }
        if ($stuck) {
            # Keep the copy: with the original folder renamed, it may be the only working one
            $m = "Not moved: $why Undo was incomplete: rename the folder $moving back to $(Split-Path -Path $src -Leaf) by hand (in File Explorer). Nothing was deleted; a full copy is also at $dest."
            & $say $m
            return @{ Success = $false; Message = $m }
        }
        if ($copied -and (Test-Path -LiteralPath $dest)) { try { [System.IO.Directory]::Delete($dest, $true) } catch { & $say "The partial copy at $dest could not be fully removed; delete it to free that space." } }
        return @{ Success = $false; Message = "Not moved: $why Nothing was changed." }
    }

    # The app now runs from the new drive; only the old copy is left to remove
    try { [System.IO.Directory]::Delete($moving, $true) }
    catch { & $say "Moved, but part of the old copy at $moving could not be deleted ($($_.Exception.Message)). The app works; delete that folder later to free the rest." }
    $msg = "Moved $name to $dest. $(Format-Bytes $size.RawBytes) freed on the Windows drive. The old path still works, so shortcuts and updates are unaffected."
    & $say $msg
    return @{ Success = $true; Message = $msg; NewPath = $dest; Bytes = [long]$size.RawBytes }
}

function Invoke-AppMoveBack {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$RecordPath = (Get-MovedAppsRecordPath),
        [scriptblock]$OnLine = $null
    )
    $say = { param($t) if ($null -ne $OnLine) { & $OnLine $t } }
    $fail = { param($m) & $say $m; return @{ Success = $false; Message = $m } }

    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $rec = Get-MovedApps -RecordPath $RecordPath | Where-Object { $_.OriginalPath -ieq $full } | Select-Object -First 1
    if (-not $rec) { return & $fail "Not moved back: Diskman has no record of moving $full." }
    if (-not (Test-ReparsePoint -Path $full).IsReparsePoint) {
        return & $fail "Not moved back: $full is a normal folder again (the program may have been reinstalled). Nothing was changed; the copy at $($rec.NewPath) was kept."
    }
    if (-not (Test-Path -LiteralPath $rec.NewPath -PathType Container)) { return & $fail "Not moved back: the moved copy at $($rec.NewPath) is missing. Is that drive connected?" }

    # A program started through the link can report either path
    $running = @(Get-RunningFrom -Folder $rec.NewPath) + @(Get-RunningFrom -Folder $full) | Select-Object -Unique
    if ($running.Count -gt 0) { return & $fail "Not moved back: close $($running -join ', ') first, then try again." }
    $size = Get-FolderSizeFast -Path $rec.NewPath
    $sys = New-Object System.IO.DriveInfo ($full.Substring(0, 3))
    if ($sys.AvailableFreeSpace -lt [long]($size.RawBytes * 1.1) + 64MB) {
        return & $fail "Not moved back: $($sys.Name) has $(Format-Bytes $sys.AvailableFreeSpace) free, $($rec.Name) needs $(Format-Bytes $size.RawBytes) plus room to spare."
    }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $back = "$full.diskman-returning"
    $leaving = "$($rec.NewPath).diskman-leaving"
    $unlinked = $false; $parked = $false
    try {
        & $say "Copying $($rec.Name) ($(Format-Bytes $size.RawBytes)) back to $full..."
        $code = Invoke-AppCopy -From $rec.NewPath -To $back -Elevated $isAdmin
        if ($code -ge 8) { throw "the copy did not complete (robocopy exit code $code)." }
        $after = Get-FolderSizeFast -Path $back
        if ($after.RawBytes -ne $size.RawBytes -or $after.FileCount -ne $size.FileCount) { throw "the copy does not match." }

        # Renaming fails if any file in the moved copy is still open: nothing has changed yet at that point
        try { [System.IO.Directory]::Move($rec.NewPath, $leaving); $parked = $true }
        catch { throw "a file in $($rec.Name) is in use. Close the program (and its tray icon) and try again." }

        [System.IO.Directory]::Delete($full, $false)   # removes only the link, never what it points to
        $unlinked = $true
        [System.IO.Directory]::Move($back, $full)
    } catch {
        $why = $_.Exception.Message
        $restored = $true
        if ($parked) { try { [System.IO.Directory]::Move($leaving, $rec.NewPath) } catch { $restored = $false } }
        if ($unlinked -and -not (Test-Path -LiteralPath $full)) { try { New-Item -ItemType Junction -Path $full -Value $rec.NewPath -ErrorAction Stop | Out-Null } catch { $restored = $false } }
        if (-not $restored) {
            $m = "Not moved back: $why Undo was incomplete. Nothing was deleted. In File Explorer, make sure the folder $leaving is named $(Split-Path -Path $rec.NewPath -Leaf) again, then run in a Command Prompt: mklink /J `"$full`" `"$($rec.NewPath)`""
            & $say $m
            return @{ Success = $false; Message = $m }
        }
        if (Test-Path -LiteralPath $back) { try { [System.IO.Directory]::Delete($back, $true) } catch {} }
        return & $fail "Not moved back: $why Nothing was changed; the program still runs from $($rec.NewPath)."
    }

    Save-MovedApps -Records @(Get-MovedApps -RecordPath $RecordPath | Where-Object { $_.OriginalPath -ine $full }) -RecordPath $RecordPath
    try { [System.IO.Directory]::Delete($leaving, $true) }
    catch { & $say "Moved back, but the old copy at $leaving could not be fully deleted. Delete it later to free that space." }
    $msg = "Moved $($rec.Name) back to $full."
    & $say $msg
    return @{ Success = $true; Message = $msg }
}

# Installed programs (from Windows' list of installed apps) with whether each can be moved, plus everything moved before
function Get-MovableApps {
    [CmdletBinding()]
    param([string]$RecordPath = (Get-MovedAppsRecordPath))

    $roots = Get-AppMoveRoots
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $moved = @(Get-MovedApps -RecordPath $RecordPath)
    $services = Get-ServiceBinaryPaths

    $entries = @(Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and $_.InstallLocation -and -not $_.SystemComponent -and -not $_.ParentKeyName } |
        ForEach-Object {
            $loc = ([string]$_.InstallLocation).Trim().Trim('"').TrimEnd('\')
            try { $loc = [System.IO.Path]::GetFullPath($loc).TrimEnd('\') } catch { $loc = $null }
            if ($loc -and ($roots | Where-Object { $loc.StartsWith($_ + '\', [System.StringComparison]::OrdinalIgnoreCase) })) { [PSCustomObject]@{ Name = [string]$_.DisplayName; Path = $loc } }
        })

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($group in ($entries | Group-Object -Property { $_.Path.ToLowerInvariant() })) {
        $path = $group.Group[0].Path
        $names = @($group.Group | ForEach-Object { $_.Name } | Select-Object -Unique)
        $rec = $moved | Where-Object { $_.OriginalPath -ieq $path } | Select-Object -First 1
        if ($rec) { continue }   # listed from the records below
        if (-not (Test-Path -LiteralPath $path -PathType Container)) { continue }
        $status = $null
        if ($names.Count -gt 1) { $status = "Shared by several programs ($($names -join ', ')): not moved." }
        elseif (@($entries | Where-Object { $_.Path.StartsWith($path + '\', [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) { $status = 'Contains other programs: not moved.' }
        else {
            $check = Test-AppMoveSource -Path $path -AllowedRoots $roots -ServicePaths $services
            if (-not $check.Ok) { $status = $check.Reason }
        }
        $needsAdmin = -not $isAdmin -and (Test-NeedsAdminToMove -Path $path)
        $bytes = [long](Get-FolderSizeFast -Path $path).RawBytes
        $rows.Add([PSCustomObject]@{
            Name = $names[0]; Path = $path; Bytes = $bytes; DisplaySize = Format-Bytes $bytes
            CanMove = (-not $status); NeedsAdmin = [bool]$needsAdmin; IsMoved = $false; LinkOk = $false; NewPath = $null
            Status = $(if ($status) { $status } elseif ($needsAdmin) { 'Can move as administrator' } else { 'Can move' })
        })
    }
    foreach ($rec in $moved) {
        $ok = (Test-ReparsePoint -Path $rec.OriginalPath).IsReparsePoint
        $rows.Add([PSCustomObject]@{
            Name = $rec.Name; Path = $rec.OriginalPath; Bytes = [long]$rec.Bytes; DisplaySize = Format-Bytes ([long]$rec.Bytes)
            CanMove = $false; NeedsAdmin = (-not $isAdmin -and (Test-NeedsAdminToMove -Path $rec.OriginalPath)); IsMoved = $true; LinkOk = [bool]$ok; NewPath = $rec.NewPath
            Status = $(if ($ok) { "Moved to $($rec.NewPath.Substring(0, 2))" } else { 'Back on {0}: an update or reinstall replaced it. The old copy on {1} can be deleted (Open folder).' -f $rec.OriginalPath.Substring(0, 2), $rec.NewPath.Substring(0, 2) })
        })
    }
    return @($rows | Sort-Object -Property @{ Expression = { $_.IsMoved }; Descending = $true }, @{ Expression = { $_.CanMove }; Descending = $true }, @{ Expression = { $_.Bytes }; Descending = $true })
}
