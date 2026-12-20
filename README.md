# BoseCtl

macOS 27+ menu bar control for Bose headphones — battery, profiles, noise cancellation, Spatial Audio, and 3-band EQ.

<img src="docs/screenshot.png" width="336" alt="BoseCtl">

## Install

Download the latest signed Apple Silicon build from [Releases](https://github.com/jborkowski/bosectl/releases).

## Build

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig  # set DEVELOPMENT_TEAM
make generate && open BoseCtl.xcodeproj
```

## Credits

BMAP protocol reverse-engineering based on [aaronsb/bosectl](https://github.com/aaronsb/bosectl) by Aaron.
