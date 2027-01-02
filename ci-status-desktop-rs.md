# CI status

- workflow: Build desktop Rust
- run: 53280923850
- branch: feat/desktop
- commit: f9d96262edc4442b014f4a8963119c5423b58acb
- event: push
- written: 2027-01-02T10:03:15Z

| job | result |
| --- | --- |
| build (ubuntu-latest) | success |
| build (macos-latest) | success |
| build (windows-latest) | success |

## Last lines of the other jobs

<details><summary>build (ubuntu-latest) (success)</summary>

```
Uploaded bytes 3821476
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is bc86300218ae2387af10b239a4688f22405bba909dac9cfdf863d3741992c60b
Finalizing artifact upload
Artifact amber-rust-screenshots.zip successfully finalized. Artifact ID 18458558382
Artifact amber-rust-screenshots has been successfully uploaded! Final size is 3821476 bytes. Artifact ID is 18458558382
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53280923850/artifacts/18458558382
##[group]Run actions/upload-artifact@v4
with:
  name: amber-rust-Linux
  path: desktop-rs/target/release/amber
desktop-rs/target/release/amber.exe

  if-no-files-found: warn
  compression-level: 6
  overwrite: false
  include-hidden-files: false
##[endgroup]
(node:13185) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Multiple search paths detected. Calculating the least common ancestor of all paths
The least common ancestor is /home/runner/work/music/music/desktop-rs/target/release. This will be the root directory of the artifact
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:13185) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 11694780
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 2647fe97091996df972c539a41352704f22db530cd57cd0c41e478cd48dbcb53
Finalizing artifact upload
Artifact amber-rust-Linux.zip successfully finalized. Artifact ID 18458987498
Artifact amber-rust-Linux has been successfully uploaded! Final size is 11694780 bytes. Artifact ID is 18458987498
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53280923850/artifacts/18458987498
##[group]Run ./target/release/amber --smoke
./target/release/amber --smoke
shell: /usr/bin/bash --noprofile --norc -e -o pipefail {0}
##[endgroup]
home: 2 sections
search: 32 results
page: 5 tracks, 5 sections
Error: "video BMC8nTo5oJo not playable: LOGIN_REQUIRED (Sign in to confirm you’re not a bot)"
##[error]Process completed with exit code 1.
Post job cleanup.
[command]/usr/bin/git version
git version 2.56.1
Temporarily overriding HOME='/home/runner/work/_temp/572fed45-bd7a-4c99-9b5a-2c7cd5ff8dbb' before making global git config changes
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
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>build (macos-latest) (success)</summary>

```

running 1 test
test catalog::tests::reads_shelves_and_tracks ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

##[group]Run actions/upload-artifact@v4
with:
  name: amber-rust-macOS
  path: desktop-rs/target/release/amber
desktop-rs/target/release/amber.exe

  if-no-files-found: warn
  compression-level: 6
  overwrite: false
  include-hidden-files: false
##[endgroup]
(node:13373) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Multiple search paths detected. Calculating the least common ancestor of all paths
The least common ancestor is /Users/runner/work/music/music/desktop-rs/target/release. This will be the root directory of the artifact
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:13373) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 8661959
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 319f023f6204182d08a884c3b5f1e97632234ad7ff3964da4eeae97a32966dfe
Finalizing artifact upload
Artifact amber-rust-macOS.zip successfully finalized. Artifact ID 18459377605
Artifact amber-rust-macOS has been successfully uploaded! Final size is 8661959 bytes. Artifact ID is 18459377605
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53280923850/artifacts/18459377605
##[group]Run ./target/release/amber --smoke
./target/release/amber --smoke
shell: /bin/bash --noprofile --norc -e -o pipefail {0}
##[endgroup]
home: 2 sections
search: 23 results
page: 5 tracks, 5 sections
Error: "video BMC8nTo5oJo not playable: LOGIN_REQUIRED (Sign in to confirm you’re not a bot)"
##[error]Process completed with exit code 1.
Post job cleanup.
[command]/opt/homebrew/bin/git version
git version 2.56.1
Copying '/Users/runner/.gitconfig' to '/Users/runner/work/_temp/3cbb3b68-1342-47ca-89dc-a2f95d63fbd9/.gitconfig'
Temporarily overriding HOME='/Users/runner/work/_temp/3cbb3b68-1342-47ca-89dc-a2f95d63fbd9' before making global git config changes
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
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>

<details><summary>build (windows-latest) (success)</summary>

```

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s

##[group]Run actions/upload-artifact@v4
with:
  name: amber-rust-Windows
  path: desktop-rs/target/release/amber
desktop-rs/target/release/amber.exe

  if-no-files-found: warn
  compression-level: 6
  overwrite: false
  include-hidden-files: false
##[endgroup]
(node:6512) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Multiple search paths detected. Calculating the least common ancestor of all paths
The least common ancestor is D:\a\music\music\desktop-rs\target\release. This will be the root directory of the artifact
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:6512) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 9586242
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 71622214e1ab5148772f0e32d2ee7abda9fca8455e88d37dc3a8209fb6ed61e8
Finalizing artifact upload
Artifact amber-rust-Windows.zip successfully finalized. Artifact ID 18459511290
Artifact amber-rust-Windows has been successfully uploaded! Final size is 9586242 bytes. Artifact ID is 18459511290
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53280923850/artifacts/18459511290
##[group]Run ./target/release/amber --smoke
./target/release/amber --smoke
shell: C:\Program Files\Git\bin\bash.EXE --noprofile --norc -e -o pipefail {0}
##[endgroup]
home: 2 sections
search: 32 results
page: 5 tracks, 5 sections
Error: "video BMC8nTo5oJo not playable: LOGIN_REQUIRED (Sign in to confirm you’re not a bot)"
##[error]Process completed with exit code 1.
Post job cleanup.
[command]"C:\Program Files\Git\bin\git.exe" version
git version 2.56.1.windows.2
Temporarily overriding HOME='D:\a\_temp\345f6d70-c2c8-4fc9-bde2-5c514b295c8c' before making global git config changes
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
Terminate orphan process: pid (7888) (vctip)
Terminate orphan process: pid (1872) (mspdbsrv)
Terminate orphan process: pid (5640) (MSBuild)
Terminate orphan process: pid (1252) (conhost)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
