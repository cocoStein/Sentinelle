# Sentinelle

Sentinelle is a Mac menu-bar app that watches the laptop while it is locked or the lid is closed, and sends one Telegram alert to the owner's phone if the Mac moves.

Click the shield in the menu bar to open the menu. The menu shows the current guard status, turns guard mode on or off, opens Settings, and quits Sentinelle. Settings holds the Telegram setup, the alert message, and the wait times.

Build and install with:

```sh
./Scripts/build-app.sh
```

The installed app is `/Applications/Sentinelle.app`.
