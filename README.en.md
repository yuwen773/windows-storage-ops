<sub>🌐 <a href="README.md">中文</a> · <b>English</b></sub>

<div align="center">

# Windows Storage Master | windows-storage-ops

> *"Generic disk cleaners only sweep Temp files. What truly drags down a Windows dev workstation are bloated WSL/Docker VHDXs, duplicate Git worktree `node_modules`, RAM-hungry full-text indexers, and fragile directory coupling."*

[![Agent Skills](https://img.shields.io/badge/Agent%20Skills-windows--storage--ops-blueviolet)](SKILL.md)
[![skills.sh](https://skills.sh/b/yuwen773/windows-storage-ops)](https://skills.sh/yuwen773/windows-storage-ops)
[![Windows CI](https://github.com/yuwen773/windows-storage-ops/actions/workflows/ci.yml/badge.svg)](https://github.com/yuwen773/windows-storage-ops/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-blue)](SKILL.md)
[![Runtime](https://img.shields.io/badge/Runtime-Antigravity%20%7C%20Claude%20Code%20%7C%20Codex%20%7C%20Cursor-10b981)](SKILL.md)
[![Zero API](https://img.shields.io/badge/API%20Key-Zero%20Required-brightgreen)](SKILL.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

**An end-to-end Windows 10/11 storage governance skill for developers: fast read-only auditing, structured `AskUserQuestion` decisions, and logged, authorization-gated, reversible PowerShell cleanup & migration.**

[Verified Results](#verified-real-world-results) · [Quick Start](#quick-start) · [Comparison](#how-it-differs-from-generic-cleaners) · [Safety Boundaries](#safety-boundaries) · [Tests](tests/test-prompts.json)

</div>

---

<img src="assets/demo.gif" alt="windows-storage-ops live demo" width="100%" />
<sub>Live sandbox replay (Pre-Flight Probe → Auth Gate Block → Dry-Run Preview → Authorized Execute + Auto LIFO Undo), reproducible via <a href="demo/capture-real-demo.ps1">demo/capture-real-demo.ps1</a> and <a href="demo/render_demo_gif.py">demo/render_demo_gif.py</a>.</sub>

---

## Why This Skill Exists

Most cleanup skills stop at deleting `%TEMP%` and browser caches. On a real Windows developer workstation running Java/Node/Python, Docker, WSL2, MySQL, and multiple AI coding agents, the real risks lie in **migration and hidden coupling**:
- Raw `Move-Item` silently **half-splits** multi-GB folders on a single ACL or lock error;
- PowerShell 5.1 `Remove-Item -Recurse` silently fails on deep `node_modules` (>260-char `MAX_PATH`), while naive `robocopy /MIR` can follow destination NTFS Directory Junctions (such as `pnpm` workspace links) into external folders;
- Moving repos breaks Git worktree pointers, `.venv` shims, and AI agent path-keyed session history;
- Moving caches without auditing cross-tool env vars (like `GRADLE_USER_HOME`) causes deleted folders to resurrect.

`windows-storage-ops` encodes these hard-won engineering safeguards into **zero-API, native PowerShell 5.1 automation** with interactive `AskUserQuestion` checkpoints, transcript logs, and CI-verified LIFO undo scripts.

---

## Verified Real-World Results

Measured before and after running the full 4-stage workflow on a 1 TB NVMe + 16 GB RAM full-stack & AI Windows 11 laptop (see [examples/real-workstation-case.md](examples/real-workstation-case.md)):

| Verified Metric | Before | After | Delta |
|---|---:|---:|---|
| **C: Free Space (300 GB)** | 66.00 GB (22.0%) | **137.39 GB (45.8%)** | **+71.39 GB** (free space doubled) |
| **D: Free Space (653 GB)** | 267.34 GB (40.9%) | **349.07 GB (53.5%)** | **+81.73 GB** (after absorbing 23 GB WSL/Docker VHDXs) |
| **Combined Net Reclaimed** | 333.34 GB free | **486.46 GB free** | **+153.12 GB** |
| **Everything Index DB** | 7.54 GB (2× 3.77 GB) | **59.6 MB** | **126x smaller** (`include_file_content=1` root cause) |
| **Host RAM Utilization (16 GB)** | 96.2% (0.5 GB free) | **69.3% (4.67 GB free)** | **~4 GB RAM reclaimed** |
| **Full C: + D: Read-Only Audit** | 91 min (naive recursion) | **3.8 min (228.5 s)** | **24x faster** across 4.3M+ files |
| **DB & Toolchain Hygiene** | Dual MySQL, 17 dead `PATH`s | **Unified MySQL 8.0 (3306), 0 dead `PATH`s** | 331 leftover CI schemas + 115 archive artifacts cleared |

---

## Quick Start

```bash
# Option 1: Install via skills CLI
npx skills add yuwen773/windows-storage-ops

# Option 2: Clone directly for your Agent runtime
# Claude Code: ~/.claude/skills/windows-storage-ops
# Antigravity: ~/.gemini/config/skills/windows-storage-ops
# Project-local: .agents/skills/windows-storage-ops
git clone https://github.com/yuwen773/windows-storage-ops ~/.claude/skills/windows-storage-ops

# Option 3: Download the .skill package attached to the release
# (offline / air-gapped distribution). Unzip windows-storage-ops.skill into
# your Skills directory.
```

First prompt after installing:

```text
Run a read-only deep disk audit of my Windows drives first without modifying anything, then use interactive choices to let me select cleanup and relocation actions.
```

---

## How It Differs From Generic Cleaners

| Capability | Generic Cleanup Skills | `windows-storage-ops` |
|---|---|---|
| **Scope** | `%TEMP%` and browser caches | **Read-only audit + cleanup + atomic drive/directory/service relocation** |
| **Junction & Long-Path Safety** | Raw `Move-Item` / `Remove-Item` | **Unlinks Directory Junctions before `robocopy /MIR`** (`Remove-LongPathDir`) + **`Move-DirAtomic`** (no half-splits) |
| **Hidden GUI Handle Locks** | Fails with `Access Denied` | **Windows Restart Manager (`rstrtmgr.dll`)** pinpoints exact locking PID & desktop app |
| **Developer Coupling** | Rarely checks cross-tool state | Audits **Git worktree `DirtyFiles` & bidirectional repair**, MySQL `data/` schemas & `sc.exe config`, `GRADLE_USER_HOME` + `Sync-ProcessEnv` |
| **Over-Engineering Guardrails** | Suggests global symlinks | Explicitly forbids risky cross-volume Junctions for Electron/AI agent dirs & IDE-managed JDKs |
| **Agent UX & Rollback** | Free-text confirmation | Enforces **`AskUserQuestion` / `ask_question`**, defaults to `-DryRun`, and verifies **LIFO `undo_*.ps1`** in Windows CI |

---

## Architecture & Plan Schema

- [SKILL.md](SKILL.md): Master 4-stage workflow, `AskUserQuestion` protocol, hard authorization gate, and blacklist.
- [references/deep-audit-protocol.md](references/deep-audit-protocol.md): Phase 0–8 read-only audit rules & 4-bucket reclaimable classification.
- [references/directory-governance.md](references/directory-governance.md): 5-pillar data drive layout & second-order coupling traps.
- [references/plan-schema.md](references/plan-schema.md): Complete JSON schema & example for all 9 `invoke-storage-plan.ps1` actions.
- [scripts/](scripts/): Native PowerShell 5.1 automation (`fast-audit.ps1`, `preflight-check.ps1`, `safe-fs.ps1`, `invoke-storage-plan.ps1`, `new-admin-task.ps1`, `quarterly-audit.ps1`, `verify-skill.ps1`) plus `build_skill.py`, which validates the payload and builds the distributable `.skill` package.

---

## Safety Boundaries

- Read-only discovery modifies zero files, never starts stopped Docker/WSL/DB services, and never reads secrets or database business rows.
- `invoke-storage-plan.ps1` defaults to `-DryRun` and exits with code `2` unless both `-Execute` and `-ConfirmedByUser` are explicitly passed after approval.
- Never treats `WinSxS`, `Windows\Installer`, active databases, or dirty Git worktrees as trash, and never mixes irreplaceable user data into directories named `Cache`.

## License

[MIT](LICENSE)
