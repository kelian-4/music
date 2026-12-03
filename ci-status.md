# CI status

- workflow: Build desktop
- run: 47089806713
- branch: feat/desktop
- commit: 71131b5a0bbe357306d893d56c6eb5762a2bd312
- event: workflow_dispatch
- written: 2026-12-03T11:11:42Z

| job | result |
| --- | --- |
| Linux · AppImage, deb, rpm | success |
| macOS · dmg, pkg, zip (arm64) | success |
| Windows · installer, msi, portable | success |
| macOS · dmg, pkg, zip (x64) | success |
| Arch Linux · pkg.tar.zst | failure |
| Publish | success |

## Arch Linux · pkg.tar.zst

- failed step: Install the package and look for missing libraries

```
the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway
```
