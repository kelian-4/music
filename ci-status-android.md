# CI status

- workflow: Build Android (release)
- run: 53290723416
- branch: feat/amber
- commit: c0ec2862f83af50788aa036676559acbd2cbc226
- event: push
- written: 2027-01-02T11:43:16Z

| job | result |
| --- | --- |
| android | success |

## Last lines of the other jobs

<details><summary>android (success)</summary>

```
> Task :shared:mergeReleaseConsumerProguardFiles UP-TO-DATE
> Task :shared:mergeReleaseJavaResource UP-TO-DATE
> Task :shared:syncReleaseLibJars UP-TO-DATE
> Task :shared:bundleReleaseLocalLintAar UP-TO-DATE
> Task :shared:lintVitalAnalyzeRelease UP-TO-DATE
> Task :shared:writeReleaseLintModelMetadata UP-TO-DATE
> Task :sharedUi:lintVitalAnalyzeRelease UP-TO-DATE
> Task :sharedUi:writeReleaseLintModelMetadata UP-TO-DATE
> Task :shared:generateReleaseLintVitalModel UP-TO-DATE
> Task :sharedUi:generateReleaseLintVitalModel UP-TO-DATE
> Task :app:collectProdReleaseDependencies UP-TO-DATE
> Task :app:sdkProdReleaseDependencyData UP-TO-DATE
> Task :app:validateSigningProdRelease UP-TO-DATE
> Task :app:writeProdReleaseAppMetadata UP-TO-DATE
> Task :app:writeProdReleaseSigningConfigVersions UP-TO-DATE
> Task :app:processProdReleaseResources
> Task :app:compileProdReleaseKotlin UP-TO-DATE
> Task :app:compileProdReleaseJavaWithJavac UP-TO-DATE
> Task :app:expandProdReleaseArtProfileWildcards UP-TO-DATE
> Task :app:mergeProdReleaseGeneratedProguardFiles UP-TO-DATE
> Task :app:processProdReleaseJavaRes UP-TO-DATE
> Task :app:mergeProdReleaseJavaResource UP-TO-DATE
> Task :app:produceProdReleaseComposeMapping UP-TO-DATE
> Task :app:reportProdReleaseComposeMappingErrors
> Task :app:generateProdReleaseLintVitalReportModel UP-TO-DATE
> Task :app:lintVitalAnalyzeProdRelease UP-TO-DATE
> Task :app:lintVitalReportProdRelease UP-TO-DATE
> Task :app:lintVitalProdRelease
> Task :app:mergeProdReleaseNativeDebugMetadata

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

> Task :app:mergeProdReleaseComposeMapping
> Task :app:compileProdReleaseArtProfile UP-TO-DATE
> Task :app:convertShrunkResourcesToBinaryProdRelease
> Task :app:optimizeProdReleaseResources
> Task :app:packageProdRelease
> Task :app:createProdReleaseApkListingFileRedirect
> Task :app:assembleProdRelease
gradle/actions: Writing build results to /home/runner/work/_temp/.gradle-actions/build-results/__run_5-1798889913085.json

BUILD SUCCESSFUL in 3m 53s
185 actionable tasks: 22 executed, 163 up-to-date
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-arm64
  path: dist/*arm64-v8a*.apk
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
(node:4468) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4468) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 66342665
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 58418d78d1de35b429848edc43ac092948c1f404d39138b3a738c7394e155e61
Finalizing artifact upload
Artifact amber-android-arm64.zip successfully finalized. Artifact ID 18463004671
Artifact amber-android-arm64 has been successfully uploaded! Final size is 66342665 bytes. Artifact ID is 18463004671
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53290723416/artifacts/18463004671
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-armv7
  path: dist/*armeabi-v7a*.apk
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
(node:4481) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4481) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 64760629
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 97514950f64762f14eaddddeae02946170ecb1414f664e3c4e5a0fda2a215079
Finalizing artifact upload
Artifact amber-android-armv7.zip successfully finalized. Artifact ID 18462584196
Artifact amber-android-armv7 has been successfully uploaded! Final size is 64760629 bytes. Artifact ID is 18462584196
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53290723416/artifacts/18462584196
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-x86_64
  path: dist/*x86_64*.apk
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
(node:4493) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4493) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
Uploaded bytes 8388608
Uploaded bytes 16777216
Uploaded bytes 25165824
Uploaded bytes 33554432
Uploaded bytes 41943040
Uploaded bytes 50331648
Uploaded bytes 58720256
Uploaded bytes 67108864
Uploaded bytes 68176887
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is 85dd55f3f1b864c236fbc2a2c50ec9207e0c10940a7b1b510a21c5b83eea85f0
Finalizing artifact upload
Artifact amber-android-x86_64.zip successfully finalized. Artifact ID 18464090381
Artifact amber-android-x86_64 has been successfully uploaded! Final size is 68176887 bytes. Artifact ID is 18464090381
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53290723416/artifacts/18464090381
##[group]Run actions/upload-artifact@v4
with:
  name: amber-android-telephones
  path: dist/*universal*.apk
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
(node:4507) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
With the provided path, there will be 1 file uploaded
Artifact name is valid!
Root directory input is valid!
Beginning upload of artifact content to blob storage
(node:4507) [DEP0169] DeprecationWarning: `url.parse()` behavior is not standardized and prone to errors that have security implications. Use the WHATWG URL API instead. CVEs are not issued for `url.parse()` vulnerabilities.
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
Uploaded bytes 108438655
Finished uploading artifact content to blob storage!
SHA256 digest of uploaded artifact zip is ea11acbdd17d565aadb609a1a39151678d6cb0f86f8aa918414ff5222334c1f7
Finalizing artifact upload
Artifact amber-android-telephones.zip successfully finalized. Artifact ID 18462957986
Artifact amber-android-telephones has been successfully uploaded! Final size is 108438655 bytes. Artifact ID is 18462957986
Artifact download URL: https://github.com/kelian-4/music/actions/runs/53290723416/artifacts/18462957986
##[group]Run for apk in dist/*.apk; do
for apk in dist/*.apk; do
  abis=$(unzip -Z1 "$apk" | awk -F/ '$1=="lib" {print $2}' | sort -u | tr '\n' ' ')
  echo "APKSIZE $(( $(stat -c %s "$apk") / 1048576 )) MB $(basename "$apk") : $abis" | tee -a "$GITHUB_STEP_SUMMARY"
done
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
APKSIZE 99 MB app-prod-arm64-v8a-release.apk : arm64-v8a 
APKSIZE 89 MB app-prod-armeabi-v7a-release.apk : armeabi-v7a 
APKSIZE 198 MB app-prod-universal-release.apk : arm64-v8a armeabi-v7a x86 x86_64 
APKSIZE 105 MB app-prod-x86_64-release.apk : x86_64 
Post job cleanup.
Cache hit occurred on the primary key amber-debug-keystore-v1, not saving cache.
(node:4578) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Post job cleanup.
In post-action step
Cache is read-only: will not save state for use in subsequent builds.
Generating Job Summary
Completed post-action step
Post job cleanup.
(node:4598) [DEP0040] DeprecationWarning: The `punycode` module is deprecated. Please use a userland alternative instead.
(Use `node --trace-deprecation ...` to show where the warning was created)
Post job cleanup.
[command]/usr/bin/git version
git version 2.56.1
Temporarily overriding HOME='/home/runner/work/_temp/f0a29a45-d31f-4f20-93ee-4b17b7d1a162' before making global git config changes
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
Terminate orphan process: pid (2708) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/cache@v4, actions/checkout@v4, actions/setup-java@v4, actions/upload-artifact@v4, gradle/actions/setup-gradle@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
```

</details>
