# Move Apps: shift installed programs off C: without reinstalling

## Intent
C: is often a small SSD while a second internal drive has room. After junk cleaning, moving big installed programs is the
biggest remaining win. Users must not reinstall, fix shortcuts, re-enter settings or hit update/uninstall problems.

## Goals
- A "Move Apps" tab lists installed programs on the Windows drive, with size, location and whether they can be moved (and why not).
- One confirmation moves a program to a chosen internal drive; the C: copy is deleted once the new copy is verified.
- One-click "Move back", which also works after Diskman restarts.
- Every step is in the audit log.

## Non-goals
- Store apps (Settings has a supported Move), Steam/Epic games (their launchers move them), drivers, Windows components.
- Programs that run a Windows service. Moving user data folders (Documents etc.).

## Anti-goals (failure even if it "works")
- A program left half-moved, or with no working copy anywhere.
- Anything moved to a removable/network drive (the app breaks when the drive is gone).

## Approaches
1. **Move + directory junction at the old path** (picked). Registry, shortcuts, services, uninstallers and updaters keep
   using the old path; Windows redirects it. No per-app knowledge needed.
2. Move + rewrite registry/shortcuts to the new path. Every app stores paths differently; misses cause exactly the
   "config issues" the user wants to avoid. Rejected.
3. Only use vendors' own move features. Covers few apps. Kept as advice for Store apps and game launchers.

## Design (approach 1)
- **Candidates:** Windows' installed-apps list (HKLM, WOW6432Node, HKCU Uninstall keys) with an InstallLocation strictly
  inside Program Files, Program Files (x86) or %LOCALAPPDATA%\Programs on the system drive. Shared folders (two apps with
  the same location) and parents of another app's location are not offered.
- **Refusal reasons (shown in the Status column):** driver/Windows/Microsoft keep-list (same list as Diskman's advice),
  game library or WindowsApps path, a Windows service binary inside the folder, the folder is or contains a junction/symlink,
  already moved.
- **Target drives:** fixed, ready, NTFS, not the system drive. Destination `<drive>\Diskman Moved Apps\<relative path from C:>`.
- **Move steps:** admin check (or per-user install), free space >= size + 10%, no running process from the folder →
  robocopy copy (/E /COPY:DATSO /DCOPY:DAT, ACLs and timestamps kept) → verify file count and bytes match → rename the
  C: folder to `<name>.diskman-moving` (fails if any file is locked: nothing has changed yet) → create the junction at the
  original path → check it resolves to the copy → delete the renamed C: folder. Any failure before the delete rolls back:
  remove junction, rename back, delete the copy.
- **Move back:** same steps in reverse (copy to C: beside the junction, verify, remove junction, rename into place, delete
  the copy on the other drive).
- **Records:** `%LOCALAPPDATA%\Diskman\moved-apps.json` (name, original path, new path, bytes, date) plus the audit log.
- **UI:** new tab "Move Apps": target-drive picker with free space, grid (App, Size, Location, Status), action bar with
  Open folder / Move back / Move to <drive>. Runs on the existing background job engine with live log lines.

## Decided by the user
- Delete the C: copy right after verification; offer Move back instead of keeping a second copy.

## Left to the builder
- Exact wording, column widths, robocopy retry flags, how candidates are sized (existing fast sizer).
