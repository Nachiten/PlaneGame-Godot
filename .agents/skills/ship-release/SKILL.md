---
name: ship-release
description: >-
  Use this skill when the user asks to export, package, release, or ship a new
  version of PlaneGame for Windows.
---

# PlaneGame Ship & Release Workflow

Follow these steps to export, package, tag, and push a new version of PlaneGame.

## Steps

1. **Determine the next version**
   * Check `config/version` in `project.godot` and recent tags with `git tag -l`.
   * Confirm or bump to the target semantic version (e.g., `1.2.0` -> `1.3.0`).

2. **Bump version in both config files**
   * `project.godot`: update `config/version="<version>"`.
   * `export_presets.cfg`: update `application/file_version="<version>.0"` and `application/product_version="<version>"`.

3. **Export the Windows release build**
   * Run with `BypassSandbox: true` (export templates are in `%APPDATA%\Godot\export_templates\`):
     ```powershell
     & "C:\Program Files\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path "C:\Repos Godot\PlaneGame" --export-release "Windows Desktop" "build/windows/PlaneGame.exe"
     ```
   * Verify exit code `0` and `[ DONE ] savepack`.

4. **Package the release `.zip` (Mandatory)**
   * Always package the exported `build/windows/PlaneGame.exe` into `build/windows/PlaneGame_v<version>.zip` using the repo's packaging script (`scripts/package_release.py`):
     ```powershell
     python scripts/package_release.py <version>
     ```
   * Note: `build/` is gitignored and may require `BypassSandbox: true`. If the `python` command is unavailable in the environment, use PowerShell `Compress-Archive` as a fallback to produce `build/windows/PlaneGame_v<version>.zip`.
   * Verify `build/windows/PlaneGame_v<version>.zip` exists and check its size.

5. **Commit, tag, and push**
   * Stage modified project files (`git add ...`), commit (`Release v<version>: ...`), create an annotated tag (`git tag -a v<version> -m "PlaneGame v<version>"`), and push (`git push origin main v<version>`).
