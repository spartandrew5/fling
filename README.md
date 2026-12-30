# Fling

A dark, card-style scores app for iPhone. Every game has **Fling** buttons that start it on a TV through Home Assistant (`script.fling_game`).

- Scores: ESPN's public scoreboard feed.
- Streams: the game is matched to its Apple TV app listing, then sent to the Home Assistant webhook as an Apple Sports link. Home Assistant picks the Jellyfin channel (PVM) or the real streaming app (Living Room).

## Build

GitHub Actions builds an unsigned IPA on every push to `main` and attaches it to a release. The Home Assistant webhook ID comes from the `FLING_WEBHOOK_ID` repository secret.

## Install

Download `Fling.ipa` from the latest release on the iPhone, then open it with SideStore (SideStore signs it with your Apple ID and refreshes it every 7 days).
