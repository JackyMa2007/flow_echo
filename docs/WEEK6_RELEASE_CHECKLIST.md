# Week 6 Release Checklist

Date: 2026-12-06

## P0/P1 Review

- No open P0 issues.
- No known open P1 issues after the checks below.
- Fixed demo scenario switching leaving the home page in a loading state.
- Fixed large-font truncation in the settings page.

## Regression And Rehearsals

- `flutter analyze`: no issues.
- Unit and Widget tests: 88 passed.
- Integration rehearsal 1: passed.
- Integration rehearsal 2: passed.
- Integration rehearsal 3: passed.
- Five demo scenarios enter their target states within 12 sensor windows.

## Physical Device Test

- Device: HUAWEI ELS-AN00
- Android: 12
- Gestures and correction sheet: passed.
- Large font at 1.5x: passed after fix.
- Offline restart and core screens: passed.
- Back navigation: passed.
- Landscape and portrait rotation: passed.
- Fatal/Flutter error logs: none.

## Release Artifact

- Package: `cn.team.flow_echo`
- Application label: `心流回响`
- versionName: `1.0.0`
- versionCode: `2`
- minSdk: 24
- targetSdk: 36
- APK size: 74,496,339 bytes
- SHA-256: `dc450ac15cfa7c30ed0f8e4eb9fcdfc7b30aeebb6f8af452e6880efde213676d`
- APK signature: v2 verified
- Signer DN: `CN=Flow Echo, OU=Beta, O=FlowEcho, L=Shanghai, ST=Shanghai, C=CN`
- Signer certificate SHA-256:
  `218689939c4c2aa47f12dbe7090a5782f0006cc6616e9c2dc0d047bbc1276575`

## Distribution

- APK: `outputs/FlowEcho-Beta-1.0.0+2.apk`
- Hash file: `outputs/FlowEcho-Beta-1.0.0+2.sha256.txt`
- Installation: `docs/INTERNAL_TEST_INSTALL.md`
- Release notes: `RELEASE_NOTES.md`
- Keystore and `key.properties` are excluded from Git and must be backed up
  privately by the project owner.
