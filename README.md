# Firn

A ski tracker for iPhone. You press Start in the morning and Stop in the evening. No account, no feed, no subscription.

- Finds runs, lifts, climbs and breaks by itself, with GPS and barometer
- Knows the names of the pistes and lifts in the Alps, without signal
- Day, run and season statistics, records, map, 3D replay, live numbers on the lock screen
- Imports whole Ski Tracks backups and GPX, exports GPX and posters
- Backs up to a folder you choose, for example in iCloud Drive
- English and German, metric and imperial

## Install

Firn is not in the App Store. With [SideStore](https://sidestore.io), add this source, or open the IPA of the
[latest release](https://github.com/jkramer5103/firn/releases/latest):

    https://github.com/jkramer5103/firn/releases/latest/download/source.json

If SideStore asks, keep the app extension: it is the lock screen view. With a free Apple ID the app has to be refreshed every seven days.
Needs iOS 17.

## Code

| Folder | |
| --- | --- |
| `Core` | Swift package without Apple frameworks: detection, piste matching, file formats. `swift test` runs on Linux. |
| `ios` | The app and its Live Activity. `xcodegen generate` in `ios` writes the Xcode project. |
| `tools` | Builds the piste data and the made-up demo days. |

`swift run -c release firn-eval ../ios/App/Resources/pistes.bin Backup.zip -v` in `Core` compares the detection with what Ski Tracks found.

## Data

`pistes.bin` is made from [OpenSkiData](https://openskidata.org) / [OpenSkiMap.org](https://openskimap.org), © OpenStreetMap contributors,
and is available under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/). The typeface is Archivo, under the SIL Open Font License.
Piste data can be wrong or out of date; follow the signs on the mountain.
