# Sentinelle

Sentinelle is a Mac menu-bar app. It watches the laptop while the Mac is locked or the lid is closed. If the Mac moves, Sentinelle sends a Telegram alert to the owner. If you unlock the Mac in time, it skips the alert.

## Requirements

- An Apple silicon laptop with the motion sensor and lid sensor this app uses
- macOS 14 or later
- Xcode or the Command Line Tools, to build from source
- A Telegram account, and a bot token that you create
- A network connection, so the app can reach Telegram

## Setup

1. In the source folder, run `./Scripts/build-app.sh`. The script builds Sentinelle and installs `/Applications/Sentinelle.app`.
2. Open Sentinelle. Click the shield in the menu bar, then choose Settings.
3. In Telegram, create a bot and copy the token it gives you.
4. On the Setup tab, paste that token into Bot token. From the Telegram account that should receive alerts, send a message to the bot, then click Connect. Setup shows Chat connected when that works. Send test alert sends the current alert text without turning guard on.
5. On the Settings tab, set the alert message text and the waits, then click Save. Each wait must be from 1 to 300 seconds.
6. Choose Turn Guard Mode On from the shield menu or the Guard card. After the arming wait, close the lid or start the screensaver.

The bot token and chat id stay in `~/Library/Application Support/Sentinelle/`. Do not commit those files.

## License

MIT. See [LICENSE](LICENSE).
