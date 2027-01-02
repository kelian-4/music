# CI status

- workflow: Build Android (release)
- run: 53286287625
- branch: feat/amber
- commit: 072b08ad97d90f03a84bfc6246bf9eaed659ae9c
- event: push
- written: 2027-01-02T10:56:00Z

| job | result |
| --- | --- |
| android | success |

## Last lines of the other jobs

<details><summary>android (success)</summary>

```
> Task :app:mergeProdReleaseGeneratedProguardFiles
> Task :app:processProdReleaseJavaRes
> Task :app:expandProdReleaseArtProfileWildcards
> Task :app:mergeProdReleaseJavaResource
> Task :app:generateProdReleaseLintVitalReportModel

> Task :app:compileDevDebugUnitTestKotlin
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/EqualizerProcessorTest.kt:184:19 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/EqualizerProcessorTest.kt:282:19 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/QueueCoordinatorTest.kt:529:44 Unchecked cast of 'Any!' to 'List<MediaItem>'.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/AudioPipelineTelemetryTest.kt:270:43 Condition is always 'true'.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/AudioPipelineTelemetryTest.kt:272:13 Condition is always 'true'.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:41:12 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:70:12 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:108:12 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:136:12 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:160:12 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:189:12 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:264:20 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:293:20 'fun flush(): Unit' is deprecated. Deprecated in Java.
w: file:///home/runner/work/music/music/app/src/test/java/com/music/amber/playback/audio/FloatDspChainTest.kt:321:20 'fun flush(): Unit' is deprecated. Deprecated in Java.

> Task :app:compileDevDebugUnitTestJavaWithJavac NO-SOURCE
> Task :app:processDevDebugUnitTestJavaRes
> Task :app:produceProdReleaseComposeMapping
> Task :app:testDevDebugUnitTest
> Task :app:reportProdReleaseComposeMappingErrors
> Task :app:minifyProdReleaseWithR8
> Task :app:lintVitalAnalyzeProdRelease

> Task :app:minifyProdReleaseWithR8
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions
WARNING: R8: An error occurred when parsing kotlin metadata. This normally happens when using a newer version of kotlin than the kotlin version released when this version of R8 was created. To find compatible kotlin versions, please see: https://developer.android.com/studio/build/kotlin-d8-r8-versions

> Task :app:lintVitalReportProdRelease
> Task :app:lintVitalProdRelease
> Task :app:mergeProdReleaseComposeMapping
> Task :app:compileProdReleaseArtProfile
> Task :app:convertShrunkResourcesToBinaryProdRelease
> Task :app:optimizeProdReleaseResources
> Task :app:packageProdRelease
> Task :app:createProdReleaseApkListingFileRedirect
> Task :app:assembleProdRelease
gradle/actions: Writing build results to /home/runner/work/_temp/.gradle-actions/build-results/__run_5-1798886683434.json

BUILD SUCCESSFUL in 10m 57s
242 actionable tasks: 242 executed
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-arm64
  path: app/build/outputs/apk/prod/release/*arm64-v8a*.apk
  if-no-files-found: error
  compression-level: 6
  overwrite: false
  include-hidden-files: false
env:
  JAVA_HOME: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  JAVA_HOME_17_X64: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  GRADLE_ACTION_ID: gradle/actions/setup-gradle
  GRADLE_USER_HOME: /home/runner/.gradle
  GRADLE_BUILD_ACTION_SETUP_COMPLETED: true
  GRADLE_BUILD_ACTION_CACHE_RESTORED: true
  DEVELOCITY_INJECTION_INIT_SCRIPT_NAME: gradle-actions.inject-develocity.init.gradle
  DEVELOCITY_INJECTION_CUSTOM_VALUE: gradle-actions
  GITHUB_DEPENDENCY_GRAPH_ENABLED: false
##[endgroup]
(node:4112) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4112) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 66341684
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 915d8603b9448ee0a931263f5b2229cf35ca410df473199ae08fd034383ebf6a
Finalizing artifact upload
Artifact amber-android-arm64.zip successfully finalized. Artifact ID 18461109378
Artifact amber-android-arm64 has been successfully uploaded! Final size is 66341684 bytes. Artifact ID is 18461109378
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53286287625/artifacts/18461109378
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-armv7
  path: app/build/outputs/apk/prod/release/*armeabi-v7a*.apk
  if-no-files-found: error
  compression-level: 6
  overwrite: false
  include-hidden-files: false
env:
  JAVA_HOME: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  JAVA_HOME_17_X64: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  GRADLE_ACTION_ID: gradle/actions/setup-gradle
  GRADLE_USER_HOME: /home/runner/.gradle
  GRADLE_BUILD_ACTION_SETUP_COMPLETED: true
  GRADLE_BUILD_ACTION_CACHE_RESTORED: true
  DEVELOCITY_INJECTION_INIT_SCRIPT_NAME: gradle-actions.inject-develocity.init.gradle
  DEVELOCITY_INJECTION_CUSTOM_VALUE: gradle-actions
  GITHUB_DEPENDENCY_GRAPH_ENABLED: false
##[endgroup]
(node:4125) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4125) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 64759710
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is f60b4a360ceb7dbf739e3078d984c0e7adad2861e3d86297b231468274785249
Finalizing artifact upload
Artifact amber-android-armv7.zip successfully finalized. Artifact ID 18462010869
Artifact amber-android-armv7 has been successfully uploaded! Final size is 64759710 bytes. Artifact ID is 18462010869
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53286287625/artifacts/18462010869
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-x86_64
  path: app/build/outputs/apk/prod/release/*x86_64*.apk
  if-no-files-found: error
  compression-level: 6
  overwrite: false
  include-hidden-files: false
env:
  JAVA_HOME: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  JAVA_HOME_17_X64: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  GRADLE_ACTION_ID: gradle/actions/setup-gradle
  GRADLE_USER_HOME: /home/runner/.gradle
  GRADLE_BUILD_ACTION_SETUP_COMPLETED: true
  GRADLE_BUILD_ACTION_CACHE_RESTORED: true
  DEVELOCITY_INJECTION_INIT_SCRIPT_NAME: gradle-actions.inject-develocity.init.gradle
  DEVELOCITY_INJECTION_CUSTOM_VALUE: gradle-actions
  GITHUB_DEPENDENCY_GRAPH_ENABLED: false
##[endgroup]
(node:4138) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4138) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 67108864
Uploaded bytes 68174935
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 693df0f197d8a8bb4bc188664043c58c4797db207e10b73ac2c9b7b46d9b5ba7
Finalizing artifact upload
Artifact amber-android-x86_64.zip successfully finalized. Artifact ID 18461831003
Artifact amber-android-x86_64 has been successfully uploaded! Final size is 68174935 bytes. Artifact ID is 18461831003
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53286287625/artifacts/18461831003
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-universal
  path: app/build/outputs/apk/prod/release/*universal*.apk
  if-no-files-found: error
  compression-level: 6
  overwrite: false
  include-hidden-files: false
env:
  JAVA_HOME: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  JAVA_HOME_17_X64: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  GRADLE_ACTION_ID: gradle/actions/setup-gradle
  GRADLE_USER_HOME: /home/runner/.gradle
  GRADLE_BUILD_ACTION_SETUP_COMPLETED: true
  GRADLE_BUILD_ACTION_CACHE_RESTORED: true
  DEVELOCITY_INJECTION_INIT_SCRIPT_NAME: gradle-actions.inject-develocity.init.gradle
  DEVELOCITY_INJECTION_CUSTOM_VALUE: gradle-actions
  GITHUB_DEPENDENCY_GRAPH_ENABLED: false
##[endgroup]
(node:4151) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4151) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 67108864
Uploaded bytes 75497472
Uploaded bytes 83886080
Uploaded bytes 92274688
Uploaded bytes 100663296
Uploaded bytes 109051904
Uploaded bytes 109199351
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 549b952d781740cc90c4f47eb19092b14344465a7fa78c15cbb1919e0f53eddb
Finalizing artifact upload
Artifact amber-android-universal.zip successfully finalized. Artifact ID 18461871476
Artifact amber-android-universal has been successfully uploaded! Final size is 109199351 bytes. Artifact ID is 18461871476
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53286287625/artifacts/18461871476
##[group]Run ls -l app/build/outputs/apk/prod/release/*.apk | awk '{printf "APKSIZE %.1f MB %s\n", $5/1048576, $9}' | tee -a "$GITHUB_STEP_SUMMARY"
ls -l app/build/outputs/apk/prod/release/*.apk | awk '{printf "APKSIZE %.1f MB %s\n", $5/1048576, $9}' | tee -a "$GITHUB_STEP_SUMMARY"
shell: /usr/bin/bash -e {0}
env:
  JAVA_HOME: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  JAVA_HOME_17_X64: /opt/hostedtoolcache/Java_Temurin-Hotspot_jdk/17.0.21-2/x64
  GRADLE_ACTION_ID: gradle/actions/setup-gradle
  GRADLE_USER_HOME: /home/runner/.gradle
  GRADLE_BUILD_ACTION_SETUP_COMPLETED: true
  GRADLE_BUILD_ACTION_CACHE_RESTORED: true
  DEVELOCITY_INJECTION_INIT_SCRIPT_NAME: gradle-actions.inject-develocity.init.gradle
  DEVELOCITY_INJECTION_CUSTOM_VALUE: gradle-actions
  GITHUB_DEPENDENCY_GRAPH_ENABLED: false
##[endgroup]
APKSIZE 99.3 MB app/build/outputs/apk/prod/release/app-prod-arm64-v8a-release.apk
APKSIZE 89.5 MB app/build/outputs/apk/prod/release/app-prod-armeabi-v7a-release.apk
APKSIZE 200.4 MB app/build/outputs/apk/prod/release/app-prod-universal-release.apk
APKSIZE 105.7 MB app/build/outputs/apk/prod/release/app-prod-x86_64-release.apk
Post job cleanup.
Cache hit occurred on the primary key amber-debug-keystore-v1, not saving cache.
(node:4168) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Post job cleanup.
In post-action step
Cache is read-only: will not save state for use in subsequent builds.
Generating Job Summary
Completed post-action step
Post job cleanup.
(node:4188) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Post job cleanup.
[command]/usr/bin/git version
git version 2.56.1
Temporarily overriding HOME='/home/runner/work/_temp/ae4af663-e832-4a73-95b4-e1e6b74752a6' before making global git config changes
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
Terminate orphan process: pid (2504) (java)
Terminate orphan process: pid (2714) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/cache@v4, actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
