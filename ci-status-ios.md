# CI status

- workflow: Build iOS (unsigned IPA)
- run: 50470428787
- branch: feat/ios-amber
- commit: 72fba7f14f24535c6cdb223801d515b231f2daec
- event: push
- written: 2026-12-19T09:33:36Z

| job | result |
| --- | --- |
| ios | success |

## Last lines of the other jobs

<details><summary>ios (success)</summary>

```
Copying '/Users/runner/.gitconfig' to '/Users/runner/work/_temp/79524036-08d7-4579-a573-16a39b98fa6b/.gitconfig'
Temporarily overriding HOME='/Users/runner/work/_temp/79524036-08d7-4579-a573-16a39b98fa6b' before making global git config changes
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
Terminate orphan process: pid (2245) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/cache@v4, actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
