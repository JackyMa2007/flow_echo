# Flow Echo Beta Internal Test Installation

## Package

- App name: Flow Echo / 心流回响
- Package: `cn.team.flow_echo`
- Version: `1.0.0+2`
- APK: `build/app/outputs/flutter-apk/app-release.apk`
- SHA-256: `dc450ac15cfa7c30ed0f8e4eb9fcdfc7b30aeebb6f8af452e6880efde213676d`

## Install With ADB

1. Enable Developer options and USB debugging on the Android phone.
2. Connect the phone and allow USB debugging.
3. Verify the device:

```powershell
adb devices -l
```

4. Install the APK:

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

5. Launch the app:

```powershell
adb shell am start -n cn.team.flow_echo/.MainActivity
```

If Android reports a signature conflict, uninstall the older build first:

```powershell
adb uninstall cn.team.flow_echo
adb install build\app\outputs\flutter-apk\app-release.apk
```

Uninstalling removes the local database, including user corrections and
simulated records.

## Install By File

1. Copy `app-release.apk` to the phone.
2. Open it through the file manager.
3. Allow installation from the current file manager when prompted.
4. Open Flow Echo and keep the “simulated data” banner visible.

## Delete App Data

- Android Settings > Apps > Flow Echo > Storage > Clear data.
- Or uninstall the app.
- Debug builds also provide “清理演示记录”, which removes only records with
  the `demo_` prefix.

## Offline Test

1. Enable airplane mode.
2. Force-stop and reopen the app.
3. Confirm the home state, map, task recommendation, review, and local export
   remain available.

## Support Information To Collect

- Phone model and Android version
- APK version and SHA-256
- Reproduction steps
- Screenshot or screen recording
- `adb logcat` lines containing `FATAL EXCEPTION` or `E/flutter`

## Release Checklist

- Build date: 2026-12-06
- Version: 1.0.0+2
- Source commit: current sixth-week release commit on `master`
- Known issues: see `RELEASE_NOTES.md`
