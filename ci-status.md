# CI status

- workflow: Build desktop
- run: 47176903908
- branch: feat/desktop
- commit: 5e952d277afb12a0fd121ac579483572756d2600
- event: push
- written: 2026-12-03T19:37:10Z

| job | result |
| --- | --- |
| Linux · AppImage, deb, rpm | success |
| Windows · installer, msi, portable | success |
| macOS · dmg, pkg, zip (arm64) | cancelled |
| macOS · dmg, pkg, zip (x64) | failure |
| Arch Linux · pkg.tar.zst | success |
| Publish | success |

## macOS · dmg, pkg, zip (x64)


```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:1ba6446d-801e-003a-7f5d-8371eb000000
Time:2026-12-03T19:37:11.0456338Z</Message></Error>gh: HTTP 404
```
