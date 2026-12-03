# CI status

- workflow: Build desktop
- run: 47093763581
- branch: feat/desktop
- commit: e795057f63ba2498171a6445937ad6b76f37671c
- event: push
- written: 2026-12-03T11:33:50Z

| job | result |
| --- | --- |
| Linux · AppImage, deb, rpm | success |
| Windows · installer, msi, portable | success |
| macOS · dmg, pkg, zip (x64) | success |
| macOS · dmg, pkg, zip (arm64) | success |
| Arch Linux · pkg.tar.zst | failure |
| Publish | success |

## Arch Linux · pkg.tar.zst

- failed step: Install the package and look for missing libraries

```
    pcmanfm: for LXDE support in xdg-open
    perl-file-mimeinfo: for generic support in xdg-open
    perl-net-dbus: Perl extension to dbus used in xdg-screensaver
    perl-x11-protocol: Perl X11 protocol used in xdg-screensaver
    xorg-xset: for X11 support in xdg-screensaver
    xorg-xprop: for X11 support in xdg-screensaver
installing amber-desktop...
:: Running post-transaction hooks...
(1/5) Reloading system manager configuration...
  Skipped: Current root is not booted.
(2/5) Arming ConditionNeedsUpdate...
(3/5) Updating fontconfig configuration...
(4/5) Updating fontconfig cache...
(5/5) Updating the desktop file MIME type cache...
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
caution: filename not matched:  *.so
	libatk-1.0.so.0 => not found
	libavcodec-ffmpeg.so.56 => not found
	libavcodec.so.54 => not found
	libavcodec.so.56 => not found
	libavcodec.so.57 => not found
	libavcodec.so.58 => not found
	libavcodec.so.59 => not found
	libavcodec.so.60 => not found
	libavcodec.so.61 => not found
	libavdevice.so.61 => not found
	libavfilter.so.10 => not found
	libavformat-ffmpeg.so.56 => not found
	libavformat.so.54 => not found
	libavformat.so.56 => not found
	libavformat.so.57 => not found
	libavformat.so.58 => not found
	libavformat.so.59 => not found
	libavformat.so.60 => not found
	libavformat.so.61 => not found
	libavutil.so.59 => not found
	libcairo-gobject.so.2 => not found
	libcairo.so.2 => not found
	libgdk-3.so.0 => not found
	libgdk_pixbuf-2.0.so.0 => not found
	libgstreamer-lite.so => not found
	libgtk-3.so.0 => not found
	libjvm.so => not found
	libonnxruntime.so.1 => not found
	libpango-1.0.so.0 => not found
	libpangocairo-1.0.so.0 => not found
	libpangoft2-1.0.so.0 => not found
	libswresample.so.5 => not found
	libswscale.so.8 => not found
	libva.so.2 => not found
##[error]Process completed with exit code 1.
Post job cleanup.
##[command]/usr/bin/docker exec  a9ed563008dce81725ba8c41654160664bac6f295a3b2b02d1f2a37cb23705b6 sh -c "cat /etc/*release | grep ^ID"
[command]/usr/sbin/git version
git version 2.56.1
Temporarily overriding HOME='/__w/_temp/54ac5b48-c7c4-42d5-962b-ca25ed4e0f0e' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/usr/sbin/git config --global --add safe.directory /__w/music/music
[command]/usr/sbin/git config --local --name-only --get-regexp core\.sshCommand
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/sbin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/sbin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Stop and remove container: 49b3545e62a744338502e1ca8eed4243_archlinuxlatest_d26bc3
##[command]/usr/bin/docker rm --force a9ed563008dce81725ba8c41654160664bac6f295a3b2b02d1f2a37cb23705b6
a9ed563008dce81725ba8c41654160664bac6f295a3b2b02d1f2a37cb23705b6
Remove container network: github_network_15a628790b924e3ab47b8e3e42a1ad54
##[command]/usr/bin/docker network rm github_network_15a628790b924e3ab47b8e3e42a1ad54
github_network_15a628790b924e3ab47b8e3e42a1ad54
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/download-artifact@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```
