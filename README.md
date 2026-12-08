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

## Install

1. Download `AIUsageBar-<version>.dmg` from [Releases](https://github.com/junoh-moon/ai-usage-bar/releases).
2. Drag `AIUsageBar.app` into `Applications`.
3. The app is self-signed (not notarized), so on first launch right-click it → **Open**,
   or run `xattr -dr com.apple.quarantine /Applications/AIUsageBar.app`.

To build from source (macOS 13+, Swift 5.9+): `scripts/build-app.sh` → `dist/AIUsageBar.app`.

## Releasing

Push a `v*` tag (or run the *Release DMG* workflow manually). CI signs every release with the
single certificate pinned in `scripts/build-app.sh` (`RELEASE_CERT_SHA1`), so macOS keeps
treating updates as the same app and previously granted permissions stay valid.
Never replace this certificate.

Plan labels (e.g. `Ultra ($200)`) are hardcoded in `Sources/AIUsageApp.swift`; edit them to match your subscriptions.
