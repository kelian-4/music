# CI status

- workflow: Build desktop
- run: 48549075651
- branch: feat/desktop
- commit: 6f3cb259c78c58e0d5b3d83383b40b4409304ab9
- event: push
- written: 2026-12-10T13:10:53Z

| job | result |
| --- | --- |
| macOS · dmg, pkg, zip (x64) | success |
| Linux · AppImage, deb, rpm | success |
| macOS · dmg, pkg, zip (arm64) | success |
| Arch Linux · build from source | success |
| Windows · installer, msi, portable | success |
| Arch Linux · pkg.tar.zst | failure |
| Publish | success |

## Arch Linux · pkg.tar.zst

- failed step: Check the packaging files

```
    perl-cgi: gitweb (web interface) support
    python: git svn & git p4 [installed]
    subversion: git svn
    org.freedesktop.secrets: keyring credential helper
    libsecret: libsecret credential helper [installed]
    less: the default pager for git
installing unzip...
installing numactl...
installing ghc-libs...
installing haskell-character-ps...
installing haskell-os-string...
installing haskell-hashable...
installing haskell-data-fix...
installing haskell-dlist...
installing haskell-indexed-traversable...
installing haskell-primitive...
installing haskell-integer-conversion...
installing haskell-integer-logarithms...
installing haskell-th-compat...
installing haskell-network-uri...
installing haskell-onetuple...
installing haskell-erf...
installing haskell-splitmix...
installing haskell-random...
installing haskell-quickcheck...
installing haskell-scientific...
installing haskell-tagged...
installing haskell-unordered-containers...
installing haskell-colour...
installing haskell-ansi-terminal-types...
installing haskell-ansi-terminal...
installing haskell-prettyprinter...
installing haskell-prettyprinter-ansi-terminal...
installing haskell-transformers-compat...
installing haskell-optparse-applicative...
installing haskell-terminal-size...
installing haskell-tasty...
installing haskell-vector-stream...
installing haskell-vector...
installing haskell-indexed-traversable-instances...
installing haskell-base-orphans...
installing haskell-assoc...
installing haskell-distributive...
installing haskell-comonad...
installing haskell-th-abstraction...
installing haskell-bifunctors...
installing haskell-statevar...
installing haskell-contravariant...
installing haskell-semigroupoids...
installing haskell-these...
installing haskell-semialign...
installing haskell-strict...
installing haskell-time-compat...
installing haskell-text-iso8601...
installing haskell-text-short...
installing haskell-uuid-types...
installing haskell-witherable...
installing haskell-aeson...
installing haskell-diff...
installing haskell-fgl...
installing haskell-regex-base...
installing haskell-regex-tdfa...
installing shellcheck...
installing desktop-file-utils...
:: Running post-transaction hooks...
( 1/10) Generating the configured locale...
Generating locales...
Generation complete.
( 2/10) Configuring dynamic linker run-time bindings...
( 3/10) Creating iconv module configuration cache...
( 4/10) Creating system user accounts...
Creating group 'git' with GID 969.
Creating user 'git' (git daemon user) with UID 969 and GID 969.
( 5/10) Creating temporary files...
/usr/lib/tmpfiles.d/journal-nocow.conf:26: Failed to resolve specifier: uninitialized /etc/ detected, skipping.
All rules containing unresolvable specifiers will be skipped.
( 6/10) Reloading system manager configuration...
  Skipped: Current root is not booted.
( 7/10) Reloading user manager configuration...
  Skipped: Current root is not booted.
( 8/10) Enqueuing marked services...
  Skipped: Current root is not booted.
( 9/10) Arming ConditionNeedsUpdate...
(10/10) Checking for old perl modules...
##[group]Run actions/checkout@v4
with:
  repository: kelian-4/music
  token: ***
  ssh-strict: true
  ssh-user: git
  persist-credentials: true
  clean: true
  sparse-checkout-cone-mode: true
  fetch-depth: 1
  fetch-tags: false
  show-progress: true
  lfs: false
  submodules: false
  set-safe-directory: true
  allow-unsafe-pr-checkout: false
##[endgroup]
##[command]/usr/bin/docker exec  ed935cf7a78cedf412045780d2013391edaa4fcedb93f5800367abc93da8b727 sh -c "cat /etc/*release | grep ^ID"
Syncing repository: kelian-4/music
##[group]Getting Git version info
Working directory is '/__w/music/music'
[command]/usr/sbin/git version
git version 2.56.1
##[endgroup]
Temporarily overriding HOME='/__w/_temp/a8198c8c-9530-4757-b473-53ed471a6b65' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/usr/sbin/git config --global --add safe.directory /__w/music/music
Deleting the contents of '/__w/music/music'
##[group]Initializing the repository
[command]/usr/sbin/git init /__w/music/music
hint: Using 'master' as the name for the initial branch. This default branch name
hint: will change to "main" in Git 3.0. To configure the initial branch name
hint: to use in all of your new repositories, which will suppress this warning,
hint: call:
hint:
hint: 	git config --global init.defaultBranch <name>
hint:
hint: Names commonly chosen instead of 'master' are 'main', 'trunk' and
hint: 'development'. The just-created branch can be renamed via this command:
hint:
hint: 	git branch -m <name>
hint:
hint: Disable this message with "git config set advice.defaultBranchName false"
Initialized empty Git repository in /__w/music/music/.git/
[command]/usr/sbin/git remote add origin https://github.com/kelian-4/music
##[endgroup]
##[group]Disabling automatic garbage collection
[command]/usr/sbin/git config --local gc.auto 0
##[endgroup]
##[group]Setting up auth
[command]/usr/sbin/git config --local --name-only --get-regexp core\.sshCommand
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
[command]/usr/sbin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/sbin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/sbin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
[command]/usr/sbin/git config --local http.https://github.com/.extraheader AUTHORIZATION: basic ***
##[endgroup]
##[group]Fetching the repository
[command]/usr/sbin/git -c protocol.version=2 fetch --no-tags --prune --no-recurse-submodules --depth=1 origin +6f3cb259c78c58e0d5b3d83383b40b4409304ab9:refs/remotes/origin/feat/desktop
From https://github.com/kelian-4/music
 * [new ref]         6f3cb259c78c58e0d5b3d83383b40b4409304ab9 -> origin/feat/desktop
##[endgroup]
##[group]Determining the checkout info
##[endgroup]
[command]/usr/sbin/git sparse-checkout disable
[command]/usr/sbin/git config --local --unset-all extensions.worktreeConfig
##[group]Checking out the ref
[command]/usr/sbin/git checkout --progress --force -B feat/desktop refs/remotes/origin/feat/desktop
Switched to a new branch 'feat/desktop'
branch 'feat/desktop' set up to track 'origin/feat/desktop'.
##[endgroup]
[command]/usr/sbin/git log -1 --format=%H
6f3cb259c78c58e0d5b3d83383b40b4409304ab9
##[group]Run bash desktopApp/packaging/arch/check.sh
bash desktopApp/packaging/arch/check.sh
shell: sh -e {0}
##[endgroup]
ok   PKGBUILD parses
ok   PKGBUILD shellcheck
ok   source PKGBUILD parses
ok   source PKGBUILD shellcheck

In /__w/music/music/desktopApp/packaging/arch/verify-libs.sh line 14:
  readelf -h "$1" 2>/dev/null | grep -q 'Advanced Micro Devices X86-64'
                                ^-- SC2337 (warning): In pipefail mode, the exit code of grep -q/-m/-L is subject to a race. Use a non-pipe input like '< <(cmd)' or '<<<' instead.

For more information:
  https://www.shellcheck.net/wiki/SC2337 -- In pipefail mode, the exit code o...
FAIL verify-libs shellcheck
ok   desktop entry
skip workflow: actionlint is not installed
##[error]Process completed with exit code 1.
Post job cleanup.
##[command]/usr/bin/docker exec  ed935cf7a78cedf412045780d2013391edaa4fcedb93f5800367abc93da8b727 sh -c "cat /etc/*release | grep ^ID"
[command]/usr/sbin/git version
git version 2.56.1
Temporarily overriding HOME='/__w/_temp/6699169c-17ce-49b2-8448-13f4cbd1a0e8' before making global git config changes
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
Stop and remove container: e324f050aa9a42b392ea43fd84620fba_archlinuxlatest_e76e0d
##[command]/usr/bin/docker rm --force ed935cf7a78cedf412045780d2013391edaa4fcedb93f5800367abc93da8b727
ed935cf7a78cedf412045780d2013391edaa4fcedb93f5800367abc93da8b727
Remove container network: github_network_95cc9ee9955248d0af8606823479e297
##[command]/usr/bin/docker network rm github_network_95cc9ee9955248d0af8606823479e297
github_network_95cc9ee9955248d0af8606823479e297
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

## Last lines of the other jobs

<details><summary>macOS · dmg, pkg, zip (x64) (success)</summary>

```
Temporarily overriding HOME='/Users/runner/work/_temp/d8953c34-9f21-4974-b616-328db3994789' before making global git config changes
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
Terminate orphan process: pid (10710) (java)
Terminate orphan process: pid (7408) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>Linux · AppImage, deb, rpm (success)</summary>

```
Temporarily overriding HOME='/home/runner/work/_temp/a90141a6-450c-46fa-ab19-843ff08948d4' before making global git config changes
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
Terminate orphan process: pid (3015) (java)
Terminate orphan process: pid (3366) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>macOS · dmg, pkg, zip (arm64) (success)</summary>

```
Temporarily overriding HOME='/Users/runner/work/_temp/2b75fad7-6053-4077-a333-073c9f917b41' before making global git config changes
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
Terminate orphan process: pid (2748) (java)
Terminate orphan process: pid (1249) (java)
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
Stop and remove container: f568dfe9851846a19eeb16ba0f953428_archlinuxlatest_82956e
##[command]/usr/bin/docker rm --force 0d720138d4270240b3e4d2dd6906f264e3d8cda856357466aa1e3eb086412448
0d720138d4270240b3e4d2dd6906f264e3d8cda856357466aa1e3eb086412448
Remove container network: github_network_a8a291ea905f483e9553c7aa0c34167d
##[command]/usr/bin/docker network rm github_network_a8a291ea905f483e9553c7aa0c34167d
github_network_a8a291ea905f483e9553c7aa0c34167d
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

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
Terminate orphan process: pid (9072) (java)
Terminate orphan process: pid (9588) (java)
Terminate orphan process: pid (8372) (conhost)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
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
https://github.com/kelian-4/music/releases/tag/desktop-v1.0.20
Cleaning up orphan processes
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/download-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
