# CI status

- workflow: Build desktop
- run: 53117081588
- branch: feat/desktop
- commit: 5632cbcd78efee45a7a61acfcc52535e259ba888
- event: push
- written: 2027-01-01T09:16:53Z

| job | result |
| --- | --- |
| Linux · AppImage, deb, rpm | success |
| Arch Linux · build from source | skipped |
| macOS · dmg, pkg, zip (${{ matrix.arch }}) | skipped |
| Windows · installer, msi, portable | skipped |
| Screenshots | failure |
| Arch Linux · pkg.tar.zst | success |
| Publish | skipped |

## Screenshots

- failed step: Install the deb and the virtual screen

```
Get:3 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 libid3tag0 amd64 0.15.1b-14 [31.3 kB]
Get:4 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 libimlib2 amd64 1.7.4-1build1 [195 kB]
Get:5 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 liblept5 amd64 1.82.0-3build1 [1107 kB]
Get:6 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 libobt2v5 amd64 3.6.1-10 [35.5 kB]
Get:7 http://azure.archive.ubuntu.com/ubuntu jammy-updates/main amd64 libpango-1.0-0 amd64 1.50.6+ds-2ubuntu1.1 [230 kB]
Get:8 http://azure.archive.ubuntu.com/ubuntu jammy-updates/main amd64 libpangocairo-1.0-0 amd64 1.50.6+ds-2ubuntu1.1 [39.8 kB]
Get:9 http://azure.archive.ubuntu.com/ubuntu jammy-updates/main amd64 libpangoft2-1.0-0 amd64 1.50.6+ds-2ubuntu1.1 [54.0 kB]
Get:10 http://azure.archive.ubuntu.com/ubuntu jammy-updates/main amd64 libpangoxft-1.0-0 amd64 1.50.6+ds-2ubuntu1.1 [31.0 kB]
Get:11 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 libobrender32v5 amd64 3.6.1-10 [42.4 kB]
Get:12 http://azure.archive.ubuntu.com/ubuntu jammy/main amd64 libxcb-util1 amd64 0.4.0-1build2 [11.4 kB]
Get:13 http://azure.archive.ubuntu.com/ubuntu jammy/main amd64 libstartup-notification0 amd64 0.12-6build2 [19.5 kB]
Get:14 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 libtesseract4 amd64 4.1.1-2.1build1 [1308 kB]
Get:15 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 obconf amd64 1:2.0.4+git20150213-2build1 [141 kB]
Get:16 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 openbox amd64 3.6.1-10 [311 kB]
Get:17 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 scrot amd64 1.7-1 [60.5 kB]
Get:18 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 tesseract-ocr-eng all 1:4.00~git30-7274cfa-1.1 [1591 kB]
Get:19 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 tesseract-ocr-osd all 1:4.00~git30-7274cfa-1.1 [2990 kB]
Get:20 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 tesseract-ocr amd64 4.1.1-2.1build1 [236 kB]
Get:21 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 libxdo3 amd64 1:3.20160805.1-4 [21.0 kB]
Get:22 http://azure.archive.ubuntu.com/ubuntu jammy/universe amd64 xdotool amd64 1:3.20160805.1-4 [41.5 kB]
Fetched 8519 kB in 1s (12.9 MB/s)
Selecting previously unselected package dbus-x11.
(Reading database ... 
(Reading database ... 5%
(Reading database ... 10%
(Reading database ... 15%
(Reading database ... 20%
(Reading database ... 25%
(Reading database ... 30%
(Reading database ... 35%
(Reading database ... 40%
(Reading database ... 45%
(Reading database ... 50%
(Reading database ... 55%
(Reading database ... 60%
(Reading database ... 65%
(Reading database ... 70%
(Reading database ... 75%
(Reading database ... 80%
(Reading database ... 85%
(Reading database ... 90%
(Reading database ... 95%
(Reading database ... 100%
(Reading database ... 263965 files and directories currently installed.)
Preparing to unpack .../00-dbus-x11_1.12.20-2ubuntu4.3_amd64.deb ...
Unpacking dbus-x11 (1.12.20-2ubuntu4.3) ...
Selecting previously unselected package libid3tag0:amd64.
Preparing to unpack .../01-libid3tag0_0.15.1b-14_amd64.deb ...
Unpacking libid3tag0:amd64 (0.15.1b-14) ...
Selecting previously unselected package libimlib2:amd64.
Preparing to unpack .../02-libimlib2_1.7.4-1build1_amd64.deb ...
Unpacking libimlib2:amd64 (1.7.4-1build1) ...
Selecting previously unselected package liblept5:amd64.
Preparing to unpack .../03-liblept5_1.82.0-3build1_amd64.deb ...
Unpacking liblept5:amd64 (1.82.0-3build1) ...
Selecting previously unselected package libobt2v5.
Preparing to unpack .../04-libobt2v5_3.6.1-10_amd64.deb ...
Unpacking libobt2v5 (3.6.1-10) ...
Preparing to unpack .../05-libpango-1.0-0_1.50.6+ds-2ubuntu1.1_amd64.deb ...
Unpacking libpango-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) over (1.50.6+ds-2ubuntu1) ...
Preparing to unpack .../06-libpangocairo-1.0-0_1.50.6+ds-2ubuntu1.1_amd64.deb ...
Unpacking libpangocairo-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) over (1.50.6+ds-2ubuntu1) ...
Preparing to unpack .../07-libpangoft2-1.0-0_1.50.6+ds-2ubuntu1.1_amd64.deb ...
Unpacking libpangoft2-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) over (1.50.6+ds-2ubuntu1) ...
Selecting previously unselected package libpangoxft-1.0-0:amd64.
Preparing to unpack .../08-libpangoxft-1.0-0_1.50.6+ds-2ubuntu1.1_amd64.deb ...
Unpacking libpangoxft-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) ...
Selecting previously unselected package libobrender32v5.
Preparing to unpack .../09-libobrender32v5_3.6.1-10_amd64.deb ...
Unpacking libobrender32v5 (3.6.1-10) ...
Selecting previously unselected package libxcb-util1:amd64.
Preparing to unpack .../10-libxcb-util1_0.4.0-1build2_amd64.deb ...
Unpacking libxcb-util1:amd64 (0.4.0-1build2) ...
Selecting previously unselected package libstartup-notification0:amd64.
Preparing to unpack .../11-libstartup-notification0_0.12-6build2_amd64.deb ...
Unpacking libstartup-notification0:amd64 (0.12-6build2) ...
Selecting previously unselected package libtesseract4:amd64.
Preparing to unpack .../12-libtesseract4_4.1.1-2.1build1_amd64.deb ...
Unpacking libtesseract4:amd64 (4.1.1-2.1build1) ...
Selecting previously unselected package obconf.
Preparing to unpack .../13-obconf_1%3a2.0.4+git20150213-2build1_amd64.deb ...
Unpacking obconf (1:2.0.4+git20150213-2build1) ...
Selecting previously unselected package openbox.
Preparing to unpack .../14-openbox_3.6.1-10_amd64.deb ...
Unpacking openbox (3.6.1-10) ...
Selecting previously unselected package scrot.
Preparing to unpack .../15-scrot_1.7-1_amd64.deb ...
Unpacking scrot (1.7-1) ...
Selecting previously unselected package tesseract-ocr-eng.
Preparing to unpack .../16-tesseract-ocr-eng_1%3a4.00~git30-7274cfa-1.1_all.deb ...
Unpacking tesseract-ocr-eng (1:4.00~git30-7274cfa-1.1) ...
Selecting previously unselected package tesseract-ocr-osd.
Preparing to unpack .../17-tesseract-ocr-osd_1%3a4.00~git30-7274cfa-1.1_all.deb ...
Unpacking tesseract-ocr-osd (1:4.00~git30-7274cfa-1.1) ...
Selecting previously unselected package tesseract-ocr.
Preparing to unpack .../18-tesseract-ocr_4.1.1-2.1build1_amd64.deb ...
Unpacking tesseract-ocr (4.1.1-2.1build1) ...
Selecting previously unselected package libxdo3:amd64.
Preparing to unpack .../19-libxdo3_1%3a3.20160805.1-4_amd64.deb ...
Unpacking libxdo3:amd64 (1:3.20160805.1-4) ...
Selecting previously unselected package xdotool.
Preparing to unpack .../20-xdotool_1%3a3.20160805.1-4_amd64.deb ...
Unpacking xdotool (1:3.20160805.1-4) ...
Setting up libpango-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) ...
Setting up tesseract-ocr-eng (1:4.00~git30-7274cfa-1.1) ...
Setting up liblept5:amd64 (1.82.0-3build1) ...
Setting up libxcb-util1:amd64 (0.4.0-1build2) ...
Setting up libxdo3:amd64 (1:3.20160805.1-4) ...
Setting up libid3tag0:amd64 (0.15.1b-14) ...
Setting up libobt2v5 (3.6.1-10) ...
Setting up libimlib2:amd64 (1.7.4-1build1) ...
Setting up libtesseract4:amd64 (4.1.1-2.1build1) ...
Setting up dbus-x11 (1.12.20-2ubuntu4.3) ...
Setting up tesseract-ocr-osd (1:4.00~git30-7274cfa-1.1) ...
Setting up libpangoft2-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) ...
Setting up scrot (1.7-1) ...
Setting up libpangocairo-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) ...
Setting up libstartup-notification0:amd64 (0.12-6build2) ...
Setting up libpangoxft-1.0-0:amd64 (1.50.6+ds-2ubuntu1.1) ...
Setting up xdotool (1:3.20160805.1-4) ...
Setting up tesseract-ocr (4.1.1-2.1build1) ...
Setting up libobrender32v5 (3.6.1-10) ...
Setting up obconf (1:2.0.4+git20150213-2build1) ...
Setting up openbox (3.6.1-10) ...
update-alternatives: using /usr/bin/openbox to provide /usr/bin/x-window-manager (x-window-manager) in auto mode
update-alternatives: using /usr/bin/openbox-session to provide /usr/bin/x-session-manager (x-session-manager) in auto mode
Processing triggers for mailcap (3.70+nmu1ubuntu1.22.04.1) ...
Processing triggers for libc-bin (2.35-0ubuntu3.19) ...
Processing triggers for man-db (2.10.2-1) ...
Not building database; man-db/auto-update is not 'true'.
Processing triggers for shared-mime-info (2.1-2) ...

Running kernel seems to be up-to-date.

No services need to be restarted.

No containers need to be restarted.

No user sessions are running outdated binaries.

No VM guests are running outdated hypervisor (qemu) binaries on this host.
Reading package lists...
Building dependency tree...
Reading state information...
The following NEW packages will be installed:
  amber
0 upgraded, 1 newly installed, 0 to remove and 150 not upgraded.
Need to get 0 B/327 MB of archives.
After this operation, 497 MB of additional disk space will be used.
Get:1 /home/runner/work/music/music/dist/Amber-1.0.26-linux-amd64.deb amber amd64 1.0.29 [327 MB]
Selecting previously unselected package amber.
(Reading database ... 
(Reading database ... 5%
(Reading database ... 10%
(Reading database ... 15%
(Reading database ... 20%
(Reading database ... 25%
(Reading database ... 30%
(Reading database ... 35%
(Reading database ... 40%
(Reading database ... 45%
(Reading database ... 50%
(Reading database ... 55%
(Reading database ... 60%
(Reading database ... 65%
(Reading database ... 70%
(Reading database ... 75%
(Reading database ... 80%
(Reading database ... 85%
(Reading database ... 90%
(Reading database ... 95%
(Reading database ... 100%
(Reading database ... 264436 files and directories currently installed.)
Preparing to unpack .../Amber-1.0.26-linux-amd64.deb ...
Unpacking amber (1.0.29) ...
Setting up amber (1.0.29) ...
xdg-desktop-menu: No writable system menu directory found.
dpkg: error processing package amber (--configure):
 installed amber package post-installation script subprocess returned error exit status 3
Errors were encountered while processing:
 amber
needrestart is being skipped since dpkg has failed
E: Sub-process /usr/bin/dpkg returned an error code (1)
##[error]Process completed with exit code 100.
Post job cleanup.
[command]/usr/bin/git version
git version 2.56.1
Temporarily overriding HOME='/home/runner/work/_temp/275e87e5-3f73-423a-9f6b-668b45b54947' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/usr/bin/git config --global --add safe.directory /home/runner/work/music/music
[command]/usr/bin/git config --local --name-only --get-regexp core\.sshCommand
[command]/usr/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/bin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/bin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/bin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/bin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/download-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

### Compiler errors

```
```

## Last lines of the other jobs

<details><summary>Linux · AppImage, deb, rpm (success)</summary>

```
Temporarily overriding HOME='/home/runner/work/_temp/4de3fda6-6d49-4b17-a34a-bd82f5764eed' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/usr/bin/git config --global --add safe.directory /home/runner/work/music/music
[command]/usr/bin/git config --local --name-only --get-regexp core\.sshCommand
[command]/usr/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/bin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/bin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/bin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/bin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Cleaning up orphan processes
Terminate orphan process: pid (2523) (java)
Terminate orphan process: pid (2952) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Arch Linux · build from source (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:9902219f-201e-007a-0cd0-99faa1000000
Time:2027-01-01T09:16:55.5154709Z</Message></Error>gh: HTTP 404
```

</details>

<details><summary>macOS · dmg, pkg, zip (${{ matrix.arch }}) (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:1605f2ec-201e-001c-0ad0-99e5be000000
Time:2027-01-01T09:16:56.0335519Z</Message></Error>gh: HTTP 404
```

</details>

<details><summary>Windows · installer, msi, portable (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:83c9ab4b-001e-001b-57d0-9989dd000000
Time:2027-01-01T09:16:56.5539685Z</Message></Error>gh: HTTP 404
```

</details>

<details><summary>Arch Linux · pkg.tar.zst (success)</summary>

```
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/sbin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/sbin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Stop and remove container: a698dca821734ccca78cc16c87c1390b_archlinuxlatest_e6ce30
##[command]/usr/bin/docker rm --force 7e3e034227a138c88af4115efb73f2f06d5a6916359c7ecd0f5c9ec2b6dc737b
7e3e034227a138c88af4115efb73f2f06d5a6916359c7ecd0f5c9ec2b6dc737b
Remove container network: github_network_83855d75e4564d98b25641f08efc64ee
##[command]/usr/bin/docker network rm github_network_83855d75e4564d98b25641f08efc64ee
github_network_83855d75e4564d98b25641f08efc64ee
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/download-artifact@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Publish (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:db91c397-d01e-000c-2fd0-997b78000000
Time:2027-01-01T09:16:57.7966799Z</Message></Error>gh: HTTP 404
```

</details>
