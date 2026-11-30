# Storage Plan JSON Schema (`invoke-storage-plan.ps1`)

Every cleanup or migration batch executed by [invoke-storage-plan.ps1](../scripts/invoke-storage-plan.ps1) reads a UTF-8 JSON file passed via `-PlanPath`:

```powershell
# 1. Default Dry-Run preview (modifies nothing)
powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\invoke-storage-plan.ps1" -PlanPath .\plan.json

# 2. Authorized execution (ONLY after explicit user approval)
powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\invoke-storage-plan.ps1" -PlanPath .\plan.json -Execute -ConfirmedByUser
```

---

## Top-Level Object

| Field | Type | Required | Description |
|---|---|---|---|
| `name` | `string` | Yes | Short plan identifier embedded in logs and generated `undo_<ts>.ps1` headers. |
| `actions` | `object[]` | Yes | Ordered array of action objects executed sequentially (and rolled back in reverse LIFO order). |

---

## Supported Action Types (`actions[].type`)

| `type` | Required Fields | Optional Fields | Reversible (`undo_*.ps1`) | Notes |
|---|---|---|---|---|
| `move_dir_atomic` | `source`, `destination` | `description` | Yes | All-or-nothing same-volume move via `[System.IO.Directory]::Move`. Diagnoses locks via `rstrtmgr.dll` on failure. |
| `move_dir_cross_volume` | `source`, `destination` | `description` | Yes | Uses `robocopy /E /MOVE /XJ` across volumes without traversing Directory Junctions. |
| `remove_longpath_dir` | `path` | `description` | No (Permanent) | Unlinks nested Directory Junctions/symlinks **before** purging `>260`-char trees (e.g. `node_modules`). |
| `clean_cache_best_effort` | `path` | `description` | No (Permanent) | Deletes unlocked leaf files one by one; skips active locked files instead of aborting. |
| `remove_file` | `path` | `description` | No (Permanent) | Deletes a single verified file (`-Force`). Skips cleanly if already absent. |
| `set_env_var` | `name`, `value` | `scope` (`"User"` \| `"Machine"`), `description` | Yes | Idempotent; `"Machine"` requires Admin. Undo restores previous value (or deletes via `$null` if newly created). |
| `update_path_replace` | `oldPattern` *(regex)* | `newValue`, `scope` (`"User"` \| `"Machine"`), `description` | Yes | Deduplicates entries and backs up raw `Path` verbatim (no BOM / no trailing newline). Omit `newValue` to drop matches. |
| `update_text_replace` | `path`, `find`, `replace` | `description` | Yes | Exact literal substring replacement (`String.Replace`). Preserves original UTF-8 BOM / no-BOM bytes and creates `.bak_<ts>`. |
| `repair_git_worktrees` | `repo`, `worktrees` (`string[]`) | `oldPrefixPattern`, `description` | N/A | Wraps `@(...)` to avoid PowerShell 5.1 single-item scalar collapse and verifies `StaleOldCount == 0`. |

---

## Complete Example (`plan.json`)

```json
{
  "name": "relocate-maven-and-clean-stale-cache",
  "actions": [
    {
      "type": "move_dir_atomic",
      "source": "D:\\LegacyCode\\old-demo",
      "destination": "D:\\Dev\\archive\\old-demo",
      "description": "Archive cold demo project atomically"
    },
    {
      "type": "remove_longpath_dir",
      "path": "D:\\Dev\\archive\\old-demo\\node_modules",
      "description": "Strip archived node_modules safely (junction-safe)"
    },
    {
      "type": "clean_cache_best_effort",
      "path": "C:\\Users\\dev\\AppData\\Local\\Temp",
      "description": "Sweep unlocked Windows Temp files"
    },
    {
      "type": "set_env_var",
      "scope": "User",
      "name": "NPM_CONFIG_CACHE",
      "value": "D:\\Cache\\npm",
      "description": "Redirect npm cache to D:\\Cache"
    },
    {
      "type": "update_text_replace",
      "path": "D:\\Env\\maven\\conf\\settings.xml",
      "find": "C:\\Users\\dev\\.m2\\repository",
      "replace": "D:\\Cache\\maven",
      "description": "Point Maven localRepository to D:\\Cache\\maven"
    }
  ]
}
```
