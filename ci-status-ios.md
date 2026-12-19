# CI status

- workflow: Build iOS (unsigned IPA)
- run: 50476285025
- branch: feat/ios-amber
- commit: cf5420aceb2faef6e42f0d57c67c61416aeb5e7a
- event: push
- written: 2026-12-19T10:37:09Z

| job | result |
| --- | --- |
| ios | success |

## Last lines of the other jobs

<details><summary>ios (success)</summary>

```
Copying '/Users/runner/.gitconfig' to '/Users/runner/work/_temp/d0341d82-1e97-4647-8806-e81dcf5f164c/.gitconfig'
Temporarily overriding HOME='/Users/runner/work/_temp/d0341d82-1e97-4647-8806-e81dcf5f164c' before making global git config changes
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
Terminate orphan process: pid (3031) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/cache@v4, actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
