# CI status

- workflow: Build desktop
- run: 48736882429
- branch: feat/desktop
- commit: 740f2949935cc9a7b126affaa73a3aca3045b6f1
- event: push
- written: 2026-12-11T07:49:36Z

| job | result |
| --- | --- |
| Windows · installer, msi, portable | success |
| macOS · dmg, pkg, zip (arm64) | success |
| Arch Linux · build from source | success |
| macOS · dmg, pkg, zip (x64) | success |
| Linux · AppImage, deb, rpm | success |
| Arch Linux · pkg.tar.zst | success |
| Publish | success |

## Last lines of the other jobs

<details><summary>Windows · installer, msi, portable (success)</summary>

```
Adding repository directory to the temporary git global config as a safe directory
[command]"C:\Program Files\Git\bin\git.exe" config --global --add safe.directory D:\a\music\music
[command]"C:\Program Files\Git\bin\git.exe" config --local --name-only --get-regexp core\.sshCommand
[command]"C:\Program Files\Git\bin\git.exe" submodule foreach --recursive "sh -c \"git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :\""
[command]"C:\Program Files\Git\bin\git.exe" config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]"C:\Program Files\Git\bin\git.exe" config --local --unset-all http.https://github.com/.extraheader
[command]"C:\Program Files\Git\bin\git.exe" submodule foreach --recursive "sh -c \"git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :\""
[command]"C:\Program Files\Git\bin\git.exe" config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]"C:\Program Files\Git\bin\git.exe" submodule foreach --recursive "git config --local --show-origin --name-only --get-regexp remote.origin.url"
Cleaning up orphan processes
Terminate orphan process: pid (1284) (java)
Terminate orphan process: pid (7500) (java)
Terminate orphan process: pid (6384) (conhost)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>macOS · dmg, pkg, zip (arm64) (success)</summary>

```
Temporarily overriding HOME='/Users/runner/work/_temp/18ce1e3d-dbc4-4638-91e7-f4bd821c8766' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/opt/homebrew/bin/git config --global --add safe.directory /Users/runner/work/music/music
[command]/opt/homebrew/bin/git config --local --name-only --get-regexp core\.sshCommand
[command]/opt/homebrew/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/opt/homebrew/bin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/opt/homebrew/bin/git config --local --unset-all http.https://github.com/.extraheader
[command]/opt/homebrew/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/opt/homebrew/bin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/opt/homebrew/bin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Cleaning up orphan processes
Terminate orphan process: pid (3038) (java)
Terminate orphan process: pid (1887) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Arch Linux · build from source (success)</summary>

```
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/sbin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/sbin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Stop and remove container: 65c903907cd340c489dc765a5a64c496_archlinuxlatest_87e7e5
##[command]/usr/bin/docker rm --force cb57a0e940bb2886fcdeeffebfd39fbdd0ab0388552bc4a8b5d2eb8727b5a765
cb57a0e940bb2886fcdeeffebfd39fbdd0ab0388552bc4a8b5d2eb8727b5a765
Remove container network: github_network_1ccdd04ff6ef410c9014aa2ff956a36f
##[command]/usr/bin/docker network rm github_network_1ccdd04ff6ef410c9014aa2ff956a36f
github_network_1ccdd04ff6ef410c9014aa2ff956a36f
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>macOS · dmg, pkg, zip (x64) (success)</summary>

```
Temporarily overriding HOME='/Users/runner/work/_temp/d6d1a712-46ca-4430-a485-b9ea87942fba' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/usr/local/bin/git config --global --add safe.directory /Users/runner/work/music/music
[command]/usr/local/bin/git config --local --name-only --get-regexp core\.sshCommand
[command]/usr/local/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/local/bin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/local/bin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/local/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/local/bin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/local/bin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Cleaning up orphan processes
Terminate orphan process: pid (8926) (java)
Terminate orphan process: pid (4837) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Linux · AppImage, deb, rpm (success)</summary>

```
Temporarily overriding HOME='/home/runner/work/_temp/1bb8ff96-e924-47fe-a6a3-05ae70ae49a1' before making global git config changes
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
Terminate orphan process: pid (2580) (java)
Terminate orphan process: pid (2950) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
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
Stop and remove container: 9abb270341234616a1518dc686ed0b36_archlinuxlatest_2a1697
##[command]/usr/bin/docker rm --force 857e73931140016cf2556bc9fdb190d7c6875e4c654f57024b1d83f98849dc62
857e73931140016cf2556bc9fdb190d7c6875e4c654f57024b1d83f98849dc62
Remove container network: github_network_efdf69615a9d439c8a927e7fa49a042e
##[command]/usr/bin/docker network rm github_network_efdf69615a9d439c8a927e7fa49a042e
github_network_efdf69615a9d439c8a927e7fa49a042e
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/download-artifact@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Publish (success)</summary>

```
  gh release delete-asset "$tag" "$old" --repo "$GITHUB_REPOSITORY" --yes
done
gh release upload "$tag" dist/* --repo "$GITHUB_REPOSITORY" --clobber
v="$(ls dist/*.AppImage | head -1 | sed -E 's/.*Amber-([0-9.]+)-linux.*/\1/')"
gh release view "desktop-v$v" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1 || \
  gh release create "desktop-v$v" --repo "$GITHUB_REPOSITORY" --prerelease \
    --title "Amber desktop $v" --notes "Desktop build $v, kept as is."
gh release upload "desktop-v$v" dist/* --repo "$GITHUB_REPOSITORY" --clobber
shell: /usr/bin/bash -e {0}
env:
  GH_TOKEN: ***
##[endgroup]
https://github.com/kelian-4/music/releases/tag/desktop-v1.0.21
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/download-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
