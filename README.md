# AI Usage Bar

A macOS menu bar app that shows subscription usage for **Claude Code**, **Codex**, and **OpenCode Go** at a glance.

- Menu bar: one monochrome icon + highest usage percentage per tool (adapts to light/dark mode)
- Popover: every limit window (5-hour / weekly / monthly, per-model weekly) with reset times
- Refreshes every 5 minutes, or manually via the refresh button

## Data sources

| Tool | Source | Requirement |
|---|---|---|
| Claude Code | Output of `claude -p /usage` (answered locally, no model call or token cost) | `claude` CLI logged in with a Pro/Max subscription |
| Codex | `chatgpt.com/backend-api/wham/usage` using `~/.codex/auth.json` | `codex` CLI logged in |
| OpenCode Go | `opencode api GET /api/experimental/usage/limits` (local opencode service) | `opencode` CLI logged in (`opencode auth login`) |

> **Note:** These are unofficial/undocumented interfaces and may change or break without notice.

In the menu bar, Claude Code shows the all-models limits only; per-model weekly limits (e.g. Fable) are listed in the popover.

## Build & install

Requires macOS 13+ and Swift 5.9+.

```bash
swift build -c release

# Create an app bundle (first time only)
mkdir -p /Applications/AIUsageBar.app/Contents/MacOS
cat > /Applications/AIUsageBar.app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>AIUsageBar</string>
  <key>CFBundleIdentifier</key><string>com.local.AIUsageBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleName</key><string>AIUsageBar</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

cp .build/release/AIUsageBar /Applications/AIUsageBar.app/Contents/MacOS/
codesign --force -s - /Applications/AIUsageBar.app
open /Applications/AIUsageBar.app
```

Plan labels (e.g. `Ultra ($200)`) are hardcoded in `Sources/AIUsageApp.swift`; edit them to match your subscriptions.
