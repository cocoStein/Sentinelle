# Sentinelle agent rules

Menu-bar Mac app. Bundle id `local.sentinelle.app`. Source lives in `/Users/corentinsteinhauser/Applications/Sentinelle`. Installed app is `/Applications/Sentinelle.app`.

Read this file before editing. The product spec is outside this tree, in the Sentinelle Project store: `docs/mac-motion-guard-spec.md`. Do not copy secrets into that spec or into any report.

## Module boundaries

- `Sources/SentinelleCore` — state machine, timing, movement detector, alert text, lock snapshot rules. No AppKit, no Telegram, no files.
- `Sources/Sentinelle` — menu, settings window, login item, and platform adapters.
- `Sources/Sentinelle/Platform` — accelerometer, lid, lock, awake hold, Telegram send.
- `Tests/SentinelleCoreTests` — core tests. They must not need hardware, the lid, sleep, or Telegram.
- `Scripts/build-app.sh` — release build, ad-hoc sign, install to `/Applications/Sentinelle.app`.

Keep the shield menu and the settings window split: a shield click opens the menu. The settings window opens only from Settings.

## Build and install

```sh
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
./Scripts/build-app.sh
```

If `/Applications/Xcode-27.2.app/Contents/Developer` exists, the script may use it when `DEVELOPER_DIR` is unset. Quit Sentinelle before replacing `/Applications/Sentinelle.app`. Launch `/Applications/Sentinelle.app`. Leave guard mode off unless the task says to arm it, and then turn it off immediately.

Core tests: `swift test`. They do not turn guard mode on. Command Line Tools may lack XCTest; use a full Xcode `DEVELOPER_DIR` for tests if needed.

Do not close the lid or sleep the Mac unless the task explicitly asks for that test.

## Secrets

Token and chat id live only in `~/Library/Application Support/Sentinelle/`:

- `telegram-bot-token` mode 600
- `telegram-chat-id` mode 600
- directory mode 700

Never commit, print, screenshot, log, or write the bot token or chat id into source, the spec, `AGENTS.md`, or a report. An empty token field keeps the saved token. The settings window must not show the saved token.

Telegram Bot API puts the token in the URL path. Do not log request URLs.

## Blockers

- Never commit or print the bot token.
- Never change alert timing or disarm rules without a spec update.
- Keep the shield menu and settings split.
- Keep guard awake while armed.
- Do not treat an unknown lock state as unlocked.
- Do not show `Alert sent` unless Telegram accepted the message.

## Current behavior to preserve

- Shield menu: status, Turn Guard Mode On or Off, Settings, Quit Sentinelle.
- Outline shield when guard is off; filled shield while armed, including the arming wait.
- Default waits: arming 10s, alert check 10s, repeat 30s. Saved settings are what the running app uses.
- One alert text: configured message plus the time. Default message is that the Mac is moving.
- Unlock during the alert check sends nothing and disarms. One repeat alert only if movement is still happening. No further alerts. No Mac sound.
- Launch at login defaults off and must register or remove the real login item.
- Closed-lid use depends on the awake hold. Do not remove it.
- Refuse to arm unless token, connected chat, accelerometer or lid sensor, and awake hold with lid-close override are present.
- Re-assert the awake hold while armed. Restore lid sleep on quit.
- Retry a failed Telegram send a few times while guard is on. Keep the guard state visible if delivery fails.
- Setup has Send test alert, and Tell my phone when guard starts defaults on.

## Out of scope unless the spec changes

iMessage, Bluetooth, Mac alarm sound, extra alerts beyond the chosen Setup test and guard-start notice, Keychain migration, and menu-bar disappearance hunts.
