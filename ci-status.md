# CI status

- workflow: Build desktop
- run: 53118208557
- branch: feat/desktop
- commit: e9bc33c1b16e68107dbf11ad4c26a302b37d3d62
- event: push
- written: 2027-01-01T09:30:53Z

| job | result |
| --- | --- |
| Linux · AppImage, deb, rpm | success |
| Windows · installer, msi, portable | skipped |
| Arch Linux · build from source | skipped |
| macOS · dmg, pkg, zip (${{ matrix.arch }}) | skipped |
| Arch Linux · pkg.tar.zst | success |
| Screenshots | success |
| Publish | skipped |

## Last lines of the other jobs

<details><summary>Linux · AppImage, deb, rpm (success)</summary>

```
Temporarily overriding HOME='/home/runner/work/_temp/6fe03da8-8a33-46d6-a3c4-e253c0988940' before making global git config changes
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
Terminate orphan process: pid (2552) (java)
Terminate orphan process: pid (2929) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Windows · installer, msi, portable (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:1a8cf996-101e-005e-67d2-99a60d000000
Time:2027-01-01T09:30:55.0804019Z</Message></Error>gh: HTTP 404
```

</details>

<details><summary>Arch Linux · build from source (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:edd262b4-801e-0012-7ad2-990e2d000000
Time:2027-01-01T09:30:55.7246551Z</Message></Error>gh: HTTP 404
```

</details>

<details><summary>macOS · dmg, pkg, zip (${{ matrix.arch }}) (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:10c3b88f-d01e-0057-1fd2-99be8a000000
Time:2027-01-01T09:30:56.3609859Z</Message></Error>gh: HTTP 404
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
Stop and remove container: 47e839f5a4124bf6a1e74d75bd58f50c_archlinuxlatest_c33ae3
##[command]/usr/bin/docker rm --force d125a0c718baaf89361a9e2a0f3e40f2002dfe0e3525faba827a5310da701190
d125a0c718baaf89361a9e2a0f3e40f2002dfe0e3525faba827a5310da701190
Remove container network: github_network_5f08d8014b31481c8b38a55a6cf6f120
##[command]/usr/bin/docker network rm github_network_5f08d8014b31481c8b38a55a6cf6f120
github_network_5f08d8014b31481c8b38a55a6cf6f120
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/download-artifact@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Screenshots (success)</summary>

```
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
Terminate orphan process: pid (3098) (Xvfb)
Terminate orphan process: pid (3102) (openbox)
Terminate orphan process: pid (3127) (dbus-run-session)
Terminate orphan process: pid (3129) (dbus-daemon)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/download-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Publish (skipped)</summary>

```
﻿<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound</Code><Message>The specified blob does not exist.
RequestId:0ac96cc0-b01e-0047-35d2-9926b6000000
Time:2027-01-01T09:30:58.4134245Z</Message></Error>gh: HTTP 404
```

</details>
