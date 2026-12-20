# WebGL Export Status — Godot 4.8.stable (Single-Threaded)

`export_presets.cfg` (`preset.0` `"Web"`, `variant/thread_support=false`, `gl_compatibility`) and texture `.import` downscaling (`154` textures re-imported via `--headless --import`) are configured and verified.

## Missing Export Templates

Godot 4.8 WebGL export templates are not yet installed at:
- `%APPDATA%\Godot\export_templates\4.8.stable\web_nothreads_release.zip`
- `%APPDATA%\Godot\export_templates\4.8.stable\web_nothreads_debug.zip`

Checked directory: `C:\Users\princ\AppData\Roaming\Godot\export_templates\4.8.stable\` (absent).

## Install & Export Command

1. In Godot 4.8 Editor: **Editor -> Manage Export Templates -> Download and Install** (or extract `Godot_v4.8-stable_export_templates.tpz` into `%APPDATA%\Godot\export_templates\4.8.stable\`).
2. Run the headless release export:

```powershell
& "C:\Users\princ\Downloads\Godot_v4.8-stable_win64.exe(1)\Godot_v4.8-stable_win64_console.exe" --headless --path "C:\Users\princ\.gemini\antigravity\scratch\godot_menu_system" --export-release "Web" "build/web/index.html"
```

3. Verify the generated files (`index.html`, `index.js`, `index.wasm`, `index.pck`) and deploy `build/web/` using `aws/amplify.yml`.
