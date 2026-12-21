# CI status

- workflow: Build iOS (unsigned IPA)
- run: 50808221145
- branch: feat/ios-amber
- commit: 008c2c938b07c188a2d81e148e8a3819d9c824ba
- event: push
- written: 2026-12-21T13:22:06Z

| job | result |
| --- | --- |
| ios | success |

## Last lines of the other jobs

<details><summary>ios (success)</summary>

```
Copying '/Users/runner/.gitconfig' to '/Users/runner/work/_temp/ccbaf3dc-9ddf-4886-bf3e-6518fc12ac34/.gitconfig'
Temporarily overriding HOME='/Users/runner/work/_temp/ccbaf3dc-9ddf-4886-bf3e-6518fc12ac34' before making global git config changes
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
Terminate orphan process: pid (2411) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/cache@v4, actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
