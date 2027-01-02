# Stengt tunnel

The iOS app for [stengttunnel.no](https://stengttunnel.no): is the tunnel open or closed right now?

- Status for every road tunnel in Norway, derived from Statens vegvesen's traffic messages.
- Save your tunnels and see their status at a glance, also in CarPlay.
- Ask Siri: "Ask Stengt tunnel about my tunnels", or about one tunnel by name. Also in Spotlight and the Shortcuts app.
- Search by name, road or municipality, sort by distance, or find tunnels on the map.
- Choose where you are going, and see the tunnels on the way in the order you pass them. Routes come from Apple Maps.
- Statens vegvesen's messages and the planned closures for each tunnel, with a reminder before a closure if you want one.
- How long each tunnel usually is closed, how often it closes and why, the planned detours and the tunnels nearby.
- Live on each tunnel's screen, as on the website: reactions, "In the queue here", and how many are watching. The position is only used on the device.
- Stengt tunnel+ (a subscription) removes the ads, shows all your saved tunnels at once and lists what is closed now. One saved tunnel is free.

## Getting started

### Prerequisites

- Xcode 16 or later.
- A device or simulator running iOS 17 or later.

### Installation

```bash
git clone https://github.com/olekenneth/stengttunnel-app-ios.git
```

Open `Stengttunnel.xcodeproj` in Xcode, select a device or simulator, then build and run.

## The code

| Folder | What it holds |
| --- | --- |
| `StengtTunnel/Core` | Models, the status rules, search, the tunnels along a route, the favourites rule and the rules for reminders. Foundation only. |
| `StengtTunnel/Data` | The API client, the stores for tunnels, favourites and reminders, the location, routes and places from Apple Maps. |
| `StengtTunnel/UI` | The screens and the components (SwiftUI). |
| `StengtTunnel/Store` | Stengt tunnel+ (StoreKit 2). |
| `StengtTunnel/Ads` | AdMob banners and the consent flow. |
| `StengtTunnel/CarPlay` | The CarPlay list. |
| `StengtTunnel/Siri` | What Siri and the Shortcuts app can ask (App Intents). The phrases are in `Resources/AppShortcuts.xcstrings`. |

The app reads `https://api.stengttunnel.no`: `/v3/tunnels` (the register), `/v3/now` (what is closed, about to close or reported closed) and `/{slug}/v2` (the message texts).

The history, the detours and the tunnels nearby come from files on `https://stengttunnel.no` that the website builds every hour: `/data/t/{slug}.json`, `/data/home.json` (`seriesStart`) and `/nedlasting/fylke/{county}/stenginger.csv`. If one of them moves or changes, the app leaves those cards out and the status is not affected.

### Tests

The logic in `StengtTunnel/Core` has unit tests that run without Xcode, also on Linux:

```bash
swift test
```

`Package.swift` exists only for these tests. The app itself is built from the Xcode project.

## Contributing

Contributions are welcome:

- Fork the repository and create a branch from `main`.
- Make your changes and test them.
- Open a pull request that explains what you changed and why.

Found a bug, or have an idea? Please open an issue.

## License

This project is licensed under the GPLv3 License.
