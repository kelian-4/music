# CI status

- workflow: Build iOS (unsigned IPA)
- run: 47666906195
- branch: feat/ios-amber
- commit: 2b54f56ab6547bfecb6b6a8135370db9d9220370
- event: push
- written: 2026-12-06T15:40:22Z

| job | result |
| --- | --- |
| ios | failure |

## ios

- failed step: Build the unsigned IPA

```
   Compiling uniffi v0.32.0
   Compiling symphonia-adapter-libopus v0.3.0
   Compiling crossbeam-channel v0.5.16
   Compiling rtrb v0.3.5
warning: use of deprecated method `std::sync::atomic::Atomic::<u64>::fetch_update`: renamed to `try_update` for consistency
   --> src/mixer/render.rs:451:18
    |
451 |                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |                  ^^^^^^^^^^^^
    |
    = note: `#[warn(deprecated)]` on by default
help: replace the use of the deprecated method
    |
451 -                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
451 +                 .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |

warning: use of deprecated method `std::sync::atomic::Atomic::<u64>::fetch_update`: renamed to `try_update` for consistency
   --> src/mixer/render.rs:564:18
    |
564 |                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |                  ^^^^^^^^^^^^
    |
help: replace the use of the deprecated method
    |
564 -                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
564 +                 .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |

warning: method `land_frame` is never used
   --> src/mixer/fx.rs:269:19
    |
182 | impl DeckFx {
    | ----------- method in this implementation
...
269 |     pub(crate) fn land_frame(&self) -> u64 {
    |                   ^^^^^^^^^^
    |
    = note: `#[warn(dead_code)]` (part of `#[warn(unused)]`) on by default

warning: `native-core` (lib) generated 3 warnings (run `cargo fix --lib -p native-core` to apply 2 suggestions)
    Finished `release` profile [optimized] target(s) in 3m 08s
warning: use of deprecated method `std::sync::atomic::Atomic::<u64>::fetch_update`: renamed to `try_update` for consistency
   --> src/mixer/render.rs:451:18
    |
451 |                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |                  ^^^^^^^^^^^^
    |
    = note: `#[warn(deprecated)]` on by default
help: replace the use of the deprecated method
    |
451 -                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
451 +                 .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |

warning: use of deprecated method `std::sync::atomic::Atomic::<u64>::fetch_update`: renamed to `try_update` for consistency
   --> src/mixer/render.rs:564:18
    |
564 |                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |                  ^^^^^^^^^^^^
    |
help: replace the use of the deprecated method
    |
564 -                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
564 +                 .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |

warning: method `land_frame` is never used
   --> src/mixer/fx.rs:269:19
    |
182 | impl DeckFx {
    | ----------- method in this implementation
...
269 |     pub(crate) fn land_frame(&self) -> u64 {
    |                   ^^^^^^^^^^
    |
    = note: `#[warn(dead_code)]` (part of `#[warn(unused)]`) on by default

warning: use of deprecated method `std::sync::atomic::Atomic::<u64>::fetch_update`: renamed to `try_update` for consistency
   --> src/mixer/render.rs:451:18
    |
451 |                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |                  ^^^^^^^^^^^^
    |
    = note: `#[warn(deprecated)]` on by default
help: replace the use of the deprecated method
    |
451 -                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
451 +                 .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |

warning: use of deprecated method `std::sync::atomic::Atomic::<u64>::fetch_update`: renamed to `try_update` for consistency
   --> src/mixer/render.rs:564:18
    |
564 |                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |                  ^^^^^^^^^^^^
    |
help: replace the use of the deprecated method
    |
564 -                 .fetch_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
564 +                 .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| {
    |

warning: method `land_frame` is never used
   --> src/mixer/fx.rs:269:19
    |
182 | impl DeckFx {
    | ----------- method in this implementation
...
269 |     pub(crate) fn land_frame(&self) -> u64 {
    |                   ^^^^^^^^^^
    |
    = note: `#[warn(dead_code)]` (part of `#[warn(unused)]`) on by default

Code generation complete, formatting with ktlint (use --no-format to disable)
Warning: Unable to auto-format native_core.kt using ktlint: Os { code: 2, kind: NotFound, message: "No such file or directory" }
File Doesn't Exist, Will Create: /Users/runner/work/music/music/native-core/build-xcframework/macos/NativeCoreFFI.framework/Versions/A/Resources/Info.plist
File Doesn't Exist, Will Create: /Users/runner/work/music/music/native-core/build-xcframework/ios/NativeCoreFFI.framework/Info.plist
xcframework successfully written out to: /Users/runner/work/music/music/AppleApp/Frameworks/NativeCoreFFI.xcframework
OK: AppleApp/Frameworks/NativeCoreFFI.xcframework + AppleApp/Generated/NativeCore.swift

Welcome to Gradle 9.7.1!

Here are the highlights of this release:
 - Isolated Projects graduates to incubating
 - Broader Configuration Cache compatibility
 - Resilient Sync helps you fix broken builds
 - More source locations in problem reports

For more details see https://docs.gradle.org/9.7.1/release-notes.html

Starting a Gradle Daemon (subsequent builds will be faster)
> Task :innertubex:kmpPartiallyResolvedDependenciesChecker
> Task :innertubex:checkKotlinGradlePluginConfigurationErrors SKIPPED
> Task :innertubex:downloadKotlinNativeDistribution
> Task :quackjs:kmpPartiallyResolvedDependenciesChecker
> Task :quackjs:checkKotlinGradlePluginConfigurationErrors SKIPPED
> Task :quackjs:downloadKotlinNativeDistribution
> Task :quackjs:compileKotlinIosArm64
> Task :quackjs:exportCrossCompilationMetadataForIosArm64ApiElements
w: file:///Users/runner/work/music/music/vendor/innertubex/src/commonMain/kotlin/com/metrolist/innertubex/InnerTube.kt:559:37 'suspend fun ByteReadChannel.readRemaining(max: Long): Source' is deprecated. Use readBuffer(Long).

w: file:///Users/runner/work/music/music/vendor/innertubex/src/commonMain/kotlin/com/metrolist/innertubex/InnerTube.kt:628:55 'typealias IOException = IOException' is deprecated. Use kotlinx.io.IOException instead.
> Task :innertubex:compileKotlinIosArm64

> Task :shared:kmpPartiallyResolvedDependenciesChecker
> Task :shared:checkKotlinGradlePluginConfigurationErrors SKIPPED
> Task :innertubex:exportCrossCompilationMetadataForIosArm64ApiElements
> Task :shared:downloadKotlinNativeDistribution
> Task :shared:generateDefaults
e: file:///Users/runner/work/music/music/shared/src/appleMain/kotlin/com/music/amber/data/innertube/ResponseStore.apple.kt:29:26 Unresolved reference 'timeIntervalSince1970'.

e: file:///Users/runner/work/music/music/shared/src/appleMain/kotlin/com/music/amber/data/innertube/ResponseStore.apple.kt:29:60 Unresolved reference 'times' for operator '*'.
> Task :shared:compileKotlinIosArm64 FAILED
e: file:///Users/runner/work/music/music/shared/src/appleMain/kotlin/com/music/amber/data/innertube/ResponseStore.apple.kt:45:11 Unresolved reference 'timeIntervalSince1970'.


[Incubating] Problems report is available at: file:///Users/runner/work/music/music/build/reports/problems/problems-report.html
FAILURE: Build failed with an exception.


Deprecated Gradle features were used in this build, making it incompatible with Gradle 10.
* What went wrong:

Execution failed for task ':shared:compileKotlinIosArm64' (registered in build file 'shared/build.gradle.kts').
You can use '--warning-mode all' to show the individual deprecation warnings and determine if they come from your own scripts or plugins.
> Compilation finished with errors


For more on this, please refer to https://docs.gradle.org/9.7.1/userguide/command_line_interface.html#sec:command_line_warnings in the Gradle documentation.
* Try:
12 actionable tasks: 12 executed
> Run with --stacktrace option to get the stack trace.
> Run with --info or --debug option to get more log output.
> Run with --scan to get full insights from a Build Scan (powered by Develocity).
> Get more help at https://help.gradle.org.

BUILD FAILED in 1m 1s
##[error]Process completed with exit code 1.
Post job cleanup.
(node:46027) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Post job cleanup.
[command]/opt/homebrew/bin/git version
git version 2.56.1
Copying '/Users/runner/.gitconfig' to '/Users/runner/work/_temp/ea007807-48f4-4a00-ad2c-2f36a570c20a/.gitconfig'
Temporarily overriding HOME='/Users/runner/work/_temp/ea007807-48f4-4a00-ad2c-2f36a570c20a' before making global git config changes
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
Terminate orphan process: pid (43825) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/cache@v4, actions/checkout@v4, actions/setup-java@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

## Last lines of the other jobs
