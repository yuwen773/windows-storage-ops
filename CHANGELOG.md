# Changelog

All notable changes to `windows-storage-ops` are documented in this file.
Every release explains **why** changes were made, not just what changed.

## [1.1.2] - 2026-12-02

### Why These Changes Were Made
The sibling skill `windows-network-ops` ships a `.skill` package as a release
asset, so it can be installed in offline or air-gapped environments without
`git clone` or a working `npx`. `windows-storage-ops` had no equivalent: its
v1.1.1 release was notes-only, which made it the one distribution channel the
skill could not reach. This release closes that gap without changing a single
line of the skill's behaviour.

### Added
- **`scripts/build_skill.py`**: validates the payload (required scripts and
  references, frontmatter name and trigger/boundary text) and builds
  `dist/windows-storage-ops.skill` - a zip containing only the runtime payload
  (`SKILL.md`, `references/`, `scripts/`), never the README, CHANGELOG, demo
  assets or test files. Mirrors the sibling repo's builder so both skills are
  packaged the same way.
- **`package` CI job**: runs the builder on Ubuntu for every push and uploads
  the `.skill` file as a workflow artifact, so the package can be reproduced
  from the repository without a Windows machine.
- **Offline install instructions** in both READMEs (option 3: unzip the release
  `.skill` into your Skills directory).

### Changed
- `.gitignore` now excludes `dist/` and `*.skill` - the package is a release
  asset, not a tracked file.
- `README.md` / `README.en.md` file maps list `scripts/build_skill.py`.

## [1.1.1] - 2026-12-02

### Why These Changes Were Made
The v1.1.0 release notes mention that the `skills.sh` badge was **temporarily
removed** because the skill was not indexed yet - a badge pointing at a page
that does not exist renders as a red "resource not found" and looks like a
broken link. That removal was correct at the time, but it left the skill
invisible to the one directory it is installable from: `npx skills add
yuwen773/windows-storage-ops` had never actually been run against the
published repo, so the install telemetry that drives the index had never been
emitted.

### Changed
- **Restored the `skills.sh` badge** in `README.md` and `README.en.md`, now that
  the skill has been installed through the skills CLI and picked up by the
  directory index. The badge reads `Skills: <install count>` - it counts
  installs, not skills - and links to the skill page
  `https://skills.sh/yuwen773/windows-storage-ops`.
- **Triggered the indexing install** with telemetry enabled. Two things
  silently prevent the index from ever learning about a repo: the
  `DISABLE_TELEMETRY` environment variable that Claude Code's own harness
  exports into every `npx` child process, and the CLI's anonymous
  `api.github.com` privacy check, whose 60-per-hour budget is easy to exhaust
  on a shared egress IP - when that check fails, the CLI drops the install
  event without a word.

## [1.1.0] - 2026-11-30

### Why These Fixes Were Made
A live second-round audit on real Windows 11 environments uncovered several subtle edge cases masked by happy-path CI:
- `robocopy /MIR /XJ` can still traverse and purge inside **destination** NTFS Directory Junctions (common in `pnpm` workspaces), and `cmd rd /s /q` on `\\?\` paths follows junctions too.
- `verify-skill.ps1` previously hardcoded maintainer-specific denylist strings inside the public script itself, and missed regression assertions for `$`-containing paths, no-BOM configs, and `$null` env-var rollbacks.
- Several PowerShell 5.1 edge cases surfaced in live runs: `Set-EnvVarIdempotent -Value $null` binding error during undo, BOM injection on config edits, truncated quoted MySQL `--defaults-file` paths containing spaces, UTF-16 NUL bytes in `wsl --list --verbose`, and slow single-threaded `Get-ChildItem` recursion in `quarterly-audit.ps1`.

### Security & Bug Fixes
- **Junction-Safe Long-Path Deletion (`safe-fs.ps1`, `invoke-storage-plan.ps1`, `verify-skill.ps1`)**: Added a non-traversing `.NET` ReparsePoint walker to unlink all nested Junctions/symlinks **before** `robocopy /MIR /XJ /XJD`, added `/XJ` to cross-volume moves, and locked in an end-to-end Junction preservation test in CI.
- **Universal Privacy Scanner (`verify-skill.ps1`, `.gitignore`)**: Removed hardcoded maintainer strings from `verify-skill.ps1`, replaced them with generic public secret/user-path regexes plus optional `.privacy-denylist.local` support, and made `safe-fs.ps1` synopsis & README clone paths runtime-neutral.
- **Hardened Undo Rollback & UTF-8 No-BOM Preservation (`safe-fs.ps1`, `invoke-storage-plan.ps1`)**: Added `[AllowEmptyString()]` + empty-as-`$null` handling to `Set-EnvVarIdempotent`; switched all `undo_*.ps1` commands to single-quoted `ConvertTo-PsLiteral` escaping (`$`-safe); preserved original UTF-8 BOM/no-BOM bytes in `update_text_replace`; eliminated trailing `\r\n`/BOM in `PATH` backups and `result_*.json`.
- **Audit Parsing & 8x Faster Quarterly Check (`fast-audit.ps1`, `quarterly-audit.ps1`)**: Fixed quoted MySQL `--defaults-file` regex for paths with spaces, set `$env:WSL_UTF8='1'` + NUL stripping for `wsl --list --verbose`, and switched `quarterly-audit.ps1` to shared multi-threaded `Get-DirStatsFast`.
- **Docs & CI**: Added [references/plan-schema.md](references/plan-schema.md), upgraded [README.en.md](README.en.md), temporarily removed the unindexed `skills.sh` badge, and bumped CI `actions/checkout` to `v5`.

## [1.0.0] - 2026-11-26

### Why This Release Exists
Born out of a real Windows 11 developer workstation overhaul (153 GB reclaimed, Everything index shrunk 126x from 7.54 GB to 59.6 MB, 16 GB RAM usage cut from 96.2% to 69.3%), this release turns hard-won Windows storage failure modes into a zero-API, cross-runtime, verification-first Agent Skill.

### Added
- **Read-Only Fast Collector (`scripts/fast-audit.ps1`)**: Replaces slow recursive scans with multi-threaded native `robocopy /L /XJ`, checking RAM Top processes, Everything `include_file_content`, MySQL `data/` schema counts (zero row reads), cross-tool env vars, and Git secondary worktree `DirtyFiles`.
- **Pre-Flight Lock & Coupling Probe (`scripts/preflight-check.ps1`)**: Integrates Windows Restart Manager (`rstrtmgr.dll`) to catch hidden GUI file-handle locks before moving folders, with self-PID exclusion and cross-tool env/worktree/venv/Compose detection.
- **Safe PowerShell 5.1 Primitives (`scripts/safe-fs.ps1`)**: `Move-DirAtomic`, `Remove-LongPathDir`, `Remove-FilesBestEffort`, `Find-FileLockers`, `Disable-ConsoleQuickEdit`, `Set-EnvVarIdempotent`, `Sync-ProcessEnv`, and `Repair-GitWorktreesSafe`.
- **Logged & Reversible Execution Engine (`scripts/invoke-storage-plan.ps1` & `scripts/new-admin-task.ps1`)**: Defaults to Dry-Run, enforces hard `-Execute -ConfirmedByUser` authorization gate (exit code `2` if unconfirmed), records full `Start-Transcript` logs + JSON deltas, and auto-generates LIFO `undo_<timestamp>.ps1`.
- **Interactive Decision Protocol (`SKILL.md`)**: Enforces structured `AskUserQuestion` / `ask_question` UI choices at every decision checkpoint, with numbered-menu fallback for CLI runtimes.
- **Self-Verification & CI (`scripts/verify-skill.ps1`, `.github/workflows/ci.yml`)**: Automated privacy leak scan, PowerShell 5.1 AST parse check, JSON validation, and end-to-end AuthGate/DryRun/Execute/Undo sandbox verification on `windows-latest`.
- **Reproducible Demo Pipeline (`demo/`)**: Live sandbox capture + animated GIF renderer (`assets/demo.gif`) plus anonymized real case study (`examples/real-workstation-case.md`).
