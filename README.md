# Sotto Authenticator

Sotto Authenticator is an open-source, project-aware authenticator for people who manage work and personal accounts across multiple projects and instances.

## Project status

This repository is at the native platform and shared-core proof stage. The Android shell calls the Rust library through generated UniFFI bindings, displays a fixed synthetic RFC 6238 vector, and hosts a disposable Android Keystore authentication experiment. The iOS shell hosts an experiment for authentication-gated Secure Enclave signing with a disposable key; it does not display the TOTP vector. The apps do not accept user-provided seeds or store accounts, synchronize data, or connect to a service. See the [TOTP core note](docs/engineering/totp-core.md), [native integration evidence](docs/engineering/native-totp-integration.md), [Android key-access findings](docs/engineering/android-device-bound-key-access.md), [iOS key-access findings](docs/engineering/ios-device-bound-key-access.md), and [snapshot interoperability findings](docs/engineering/cross-platform-encrypted-snapshot.md).

The agreed product direction is mobile first, native on iOS and Android, with a shared Rust domain core. The current spike exists to validate that platform boundary before account, cryptography, storage, and user experience decisions are implemented. See [architecture decisions](docs/decisions/0001-native-clients-and-shared-rust-core.md), the [Step 1 threat model and architecture gate](docs/engineering/step-1-threat-model-and-architecture-gate.md), the [native vault-key protection findings](docs/engineering/native-vault-key-protection.md), the [local vault key hierarchy decision](docs/decisions/0003-local-vault-key-hierarchy.md), and the [proposed portable recovery journey](docs/decisions/0004-recovery-factor-and-portable-vault-journey.md).

Reviewers of the portable encrypted vault export should start with
[ADR 0005](docs/decisions/0005-portable-encrypted-vault-export.md). That ADR
describes a candidate export format exercised with synthetic data in Rust tests.
Counter reservation is independent of completion order: if two snapshots reserve
counters 11 and 12, snapshot 11 can finish sealing later, and previewing it on a
device that has already recorded 12 still triggers the older-or-equal warning
([#26](https://github.com/getsotto/sotto-authenticator/pull/26)). SQLite
interruption coverage from
[#27](https://github.com/getsotto/sotto-authenticator/pull/27) lives with the
other portable-vault tests. From the repository root:

```sh
cargo test -p authenticator-bridge --locked portable_vault
```

Production use still needs ADR 0005’s
[review and interoperability gates](docs/decisions/0005-portable-encrypted-vault-export.md#decisions-requested).

## Local development

### Host Rust tests

From the repository root, run the shared-core suite with the pinned toolchain in
[`rust-toolchain.toml`](rust-toolchain.toml) (Rust 1.99.0). rustup installs that
toolchain automatically when you run Cargo here. The pin does not preinstall
iOS or Android targets; the native build scripts add those when you need them.

```sh
cargo test --locked -p authenticator-bridge
```

From the same repository root, reproduce CI's formatting and lint checks:

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
```

The first command reports formatting differences without changing files. The
second checks every workspace target and treats warnings as errors. The pinned
toolchain already includes `rustfmt` and `clippy`; these checks use the same
host prerequisites as the tests. See the [Verify workflow](.github/workflows/verify.yml).

Host prerequisites for these commands: rustup and a working C/C++ toolchain for
native crates (for example MSVC Build Tools on Windows, or a system linker on
Unix). Xcode, Android SDK/NDK, Java, Gradle, and the mobile build scripts are
not required for host tests.

For the portable vault counter tests and reviewer path, see issue
[#28](https://github.com/getsotto/sotto-authenticator/issues/28).

### Public Node.js vector checks

From the repository root, run the public vector checks with Node.js 24.
Node.js and the committed fixtures are the only requirements.

```sh
node --test "scripts/check-*.mjs"
```

The glob matches five scripts. Four are vector checks. The fifth,
`check-recovery-sender-signature-errors.mjs`, tests the sender signature check's
error messages. The test runner lists each script and exits with status 0 when
all of them pass. If a check fails, it reports the failing script and exits with
a nonzero status. CI runs the same scripts in the
[Verify workflow](.github/workflows/verify.yml).

While editing how the sender signature check reads its fixtures, run only the
error message test:

```sh
node --test scripts/check-recovery-sender-signature-errors.mjs
```

It copies the check and its two fixtures into a temporary directory. It breaks
each fixture in turn and expects the error to name the broken file and report
the parser's own message, then confirms that the copy still passes with intact
fixtures. That gives three quick results without running the other vector
checks, and it never changes the committed fixtures.

While changing the portable vault envelope format or its populated fixture, run
only the portable vault vector check:

```sh
node --test scripts/check-portable-vault-vector.mjs
```

Run `node scripts/check-portable-vault-vector.mjs` instead to see the four lines it
prints. It reads the synthetic populated vault in
[`populated-vault.json`](crates/authenticator-bridge/src/portable_vault/fixtures/populated-vault.json)
and uses only Node.js's built-in crypto, as a second implementation beside the Rust
code. It decrypts the fixture's envelope and compares the plaintext, then seals
the same plaintext from the fixture's fixed inputs and expects the same bytes. It
checks that a substituted wrapping record unwraps to the same data key but fails
payload authentication. Finally, it seals a plaintext of exactly the 1 MiB size
limit and compares the envelope's SHA-256 digest with the published one. It reads
the fixture without changing it. Run the full command above before sending a
change that touches other fixtures or checks. The
[format review](docs/engineering/portable-vault-format-review.md) explains the
vector.

While editing the source replacement fixture or how it is verified, run only that
check:

```sh
node --test scripts/check-recovery-source-replacement-authorisation.mjs
```

Run `node scripts/check-recovery-source-replacement-authorisation.mjs` instead to
see its one line of output. It reads
[`recovery-source-replacement-authorisation.json`](scripts/fixtures/recovery-source-replacement-authorisation.json),
a synthetic authorisation to replace a recovery source key. The fixture holds an
Ed25519 authority public key, a database identity, the previous generation, the
previous and replacement thumbprints and the signed message. The check verifies the
signature over those fields. It then expects verification to fail when the database
identity, the generation, the previous thumbprint or the replacement thumbprint is
changed. It reads the fixture without changing it. The
[Swift recovery fixture check](#swift-recovery-fixture-check) verifies the same
fixture. Run the full command above for changes that affect more than this fixture.

### Swift recovery fixture check

A Swift check reads the same committed public fixtures through CryptoKit, as a
second reader of the recovery formats. From the repository root on macOS 14 or
later with a Swift 6 toolchain, such as the one in Xcode 26.6 that CI uses, run:

```sh
swift -swift-version 6 scripts/check-recovery-recipient.swift
```

It uses only the public fixtures in `scripts/fixtures` and synthetic payloads
generated while it runs, so it needs no secrets and changes no files. It prints
one line for each result and exits with status 0 when all of them pass. If a
fixture cannot be read or decoded, it writes the fixture's filename and the
reason to standard error and exits with status 1.

Swift writes a module cache while it compiles the script. If your environment
does not let it write to the default location, add `-module-cache-path` with a
directory you can write to.

CI runs this check in the macOS job of the
[Verify workflow](.github/workflows/verify.yml), so it does not run on Linux.

### Native and mobile builds

The build scripts below require macOS with Xcode 26.6 command line tools, Rust
1.99.0, Android SDK platform 37, Android NDK 27.1, `cargo-ndk` 4.1.2, XcodeGen
2.46.0, JDK 25 (the version used by Android CI), and the Gradle wrapper
included here. The pinned Gradle 9.3.1 wrapper can run on Java 17 through 25;
see the [Gradle compatibility matrix](https://docs.gradle.org/9.3.1/userguide/compatibility.html#java).

If several JDKs are installed, run the wrapper from the repository root to
confirm its launcher and daemon JVMs:

```sh
./apps/android/gradlew --version
```

```sh
./scripts/generate-bindings.sh
./scripts/smoke-swift-bridge.sh
./scripts/build-rust-ios.sh
xcodegen generate --spec apps/ios/project.yml --project apps/ios
# Build-only for the arm64 simulator slice. Uses a generic destination so the
# step does not depend on a particular simulator device name or runtime.
xcodebuild -project apps/ios/AuthenticatorSpike.xcodeproj \
  -scheme AuthenticatorSpike \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 build
./scripts/build-rust-android.sh
./apps/android/gradlew -p apps/android assembleDebug
```

To check how `./scripts/build-rust-ios.sh` handles a failed packaging step, run
its regression check from the repository root. It needs Bash and Python 3, but no
Rust targets or Xcode:

```sh
./scripts/check-build-rust-ios-packaging.sh
```

The check runs a copy of the build script in a scratch directory, with stand-ins
for `rustup`, `cargo` and `xcodebuild`, so `build/ios` in your checkout is left
alone. It confirms that a failed packaging step exits with an error, that it keeps
a previous framework with its contents, and that on a fresh tree it leaves nothing
at the published path. It also confirms that a successful retry replaces the old
framework with one that has both the device and simulator slices. Because the
tools are stand-ins, it does not show that the real framework is valid. Run the
real `./scripts/build-rust-ios.sh` and the Xcode build above for that. The Verify
workflow runs this check and the real `./scripts/build-rust-ios.sh`, but does not
run the Xcode app build.

To check the order of the steps in `./scripts/build-rust-android.sh`, run its
regression check from the repository root. It needs only Bash, with no cargo-ndk,
Rust targets, Android SDK or NDK:

```sh
./scripts/check-build-rust-android-prereqs.sh
```

The check runs the build script with stand-ins for `cargo` and `rustup`. It
confirms that without cargo-ndk the script exits with an error and the install
command, and never calls `rustup`, so no Rust targets are downloaded for a build
that cannot run. With cargo-ndk it confirms that the script checks for it first,
then adds both Android Rust targets and builds the `arm64-v8a` and `x86_64`
libraries. Because the tools are stand-ins, it does not show that the libraries
compile. Run the real `./scripts/build-rust-android.sh`, with cargo-ndk and the
Android NDK installed, for that. The Verify workflow runs this check in its
Android job and the real script in its mobile job.

To run the iOS file-handling tests, first build the framework with
`./scripts/build-rust-ios.sh` as above. Then pick an available simulator and
copy its UDID from the parentheses after the device name:

```sh
xcrun simctl list devices available
```

From the repository root, run the focused test target with that UDID in place of
`SIMULATOR_UDID`:

```sh
xcodebuild test -project apps/ios/AuthenticatorSpike.xcodeproj \
  -scheme AuthenticatorSpike \
  -destination 'platform=iOS Simulator,id=SIMULATOR_UDID' \
  -only-testing:VerifiedDocumentTests
```

The `VerifiedDocumentTests` target holds both file-handling suites. In the output,
look for `Suite VerifiedDocumentTests passed` and
`Suite LocalVaultDirectoryTests passed`, followed by `** TEST SUCCEEDED **`.
The generic build above stays usable on its own, because it needs no simulator.

Before installing, check that the emulator or device can run the app. The app
needs Android 8.0 (API level 26) or later to run; that is `minSdk` in
[`apps/android/app/build.gradle.kts`](apps/android/app/build.gradle.kts), which
is separate from the SDK platform it is built against (`compileSdk`). It packages
native libraries for `arm64-v8a` and `x86_64` only. With one emulator or device
connected:

```sh
adb shell getprop ro.build.version.sdk
adb shell getprop ro.product.cpu.abilist
```

The first number must be 26 or higher, and the comma-separated list must include
`arm64-v8a` or `x86_64`. For example, an API 35 x86_64 emulator might print
(illustrative output):

```text
35
x86_64,x86
```

That emulator can run the app. An `x86`-only or `armeabi-v7a`-only image cannot,
whatever its API level.

From the repository root, with a connected emulator or device (`adb devices` shows it as
`device`), install and launch the debug APK that `assembleDebug` writes under
`apps/android/`:

```sh
adb install -r apps/android/app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n dev.getsotto.authenticator/.MainActivity
```

To launch the iOS app on a simulator, build it with a derived data path so the
app bundle is easy to find. This is the generic build above with one extra
option, and it needs the framework from `./scripts/build-rust-ios.sh`. The app
is built for `arm64` only, so this simulator launch requires an Apple silicon
Mac; Intel Macs need an x86_64 simulator framework and build path:

```sh
xcodebuild -project apps/ios/AuthenticatorSpike.xcodeproj \
  -scheme AuthenticatorSpike \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/ios-simulator \
  ARCHS=arm64 build
```

List the available simulators and copy the UDID of one from the parentheses after
its name. Choose an iPhone or iPad under an iOS 17.0 or later heading. The list
also shows watchOS, tvOS and visionOS simulators, which cannot run the app. Then,
from the repository root and with that UDID in place of `SIMULATOR_UDID`, boot it
if needed and wait until it has finished booting, install the app and launch it:

```sh
xcrun simctl list devices available
xcrun simctl bootstatus SIMULATOR_UDID -b
xcrun simctl install SIMULATOR_UDID \
  build/ios-simulator/Build/Products/Debug-iphonesimulator/SottoAuthenticatorSpike.app
xcrun simctl launch SIMULATOR_UDID dev.getsotto.authenticator.spike
```

`bootstatus -b` does nothing when the simulator is already booted. The commands run
without a window, so open the Simulator app to see the screen. The generic build
above stays usable on its own, because it needs no derived data path.

To try document saving on Android or iOS, tap **Save synthetic test document**
and choose a destination in the system picker. The app exports a synthetic test
document and reopens the saved document. It reports success once the length and SHA-256
digest match. This checks the bytes available from the provider at that moment.
Cloud upload and recovery on another device require separate verification.

On iOS, choose the sample before you tap the button. The segmented control above
it offers **Short (43 bytes)**, which is selected by default and saves as
`sotto-test-document.bin`, and **Large (16,385 bytes)**, which saves as
`sotto-test-document-large.bin`. The large sample cycles through byte values 0 to
255. It is more than 8,192 bytes, so verifying the saved file takes several reads,
which is useful when trying a Files provider that returns data in smaller pieces.
The control is disabled while the picker is open or the check is running, and each
save is verified against the sample that was chosen for it.

Android has no sample control. It shows one button for each sample: **Save synthetic
test document** saves the 43-byte test string as `sotto-test-document.bin`, and
**Save 16,385-byte test document** saves the large sample as
`sotto-test-document-16385.bin`. Each button opens the picker with its own file name.

Open **Preview recovery phrase protection** on either platform to reveal and
hide sample words. Android blocks capture of the preview and hides the words
when the window loses focus. iOS hides the words when the scene becomes inactive
or reports active capture, and warns after a screenshot. Both previews let
you practise entering the sample words using buttons. Android clears a partial
entry when the window loses focus. iOS clears it when the scene becomes
inactive, capture starts or iOS reports a screenshot.

The Android app opts out of system backup. On Android 12 and later it also
excludes its app storage from cloud backup and Android-to-Android transfer.
A device-bound Keystore key stays on the original device. Documents saved
through the system picker are managed by the chosen provider.

On iOS, tap **Check private vault backup setting** to create or reopen
`Library/Application Support/LocalVault`. The app sets the directory’s backup
exclusion and reads it back before reporting success. The setting advises iOS
which data it can omit. A physical backup and restore still needs verification.
[Apple’s backup guidance](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup)

Run `./scripts/check-bindings-custom-target.sh` to smoke-test the Swift bridge
with a fresh Cargo target directory outside the checkout.

To check only how that script reports a missing smoke binary, run its test from
the repository root. It runs on any machine with Bash and Git, with no Xcode or
Rust build:

```sh
./scripts/test-check-bindings-custom-target.sh
```

The test replaces the smoke helper with a stub and covers three cases for the
`swift-bridge-smoke` binary in the temporary target directory. It expects a
failure that names the expected path when the binary is missing, the same
failure when the file exists without execute permission, and success when it is
executable. It never compiles or runs Swift, so it does not replace the full
check above. Run the full check after changing the smoke helper, binding
generation, the Swift smoke source or how the Cargo target directory is chosen.
The Verify workflow runs both.

To check how `./scripts/smoke-swift-bridge.sh` finds its Cargo target directory,
run its test from the repository root. It needs Bash and Python 3, but no Xcode,
Rust build or Swift compiler:

```sh
./scripts/test-smoke-swift-bridge-metadata.sh
```

The test copies the script into a scratch tree and replaces `cargo`, the binding
generator and `swiftc` with stand-ins. It covers two cases. A failing
`cargo metadata` must stop the script with Cargo's diagnostic and exit status,
without a Python traceback or a binding generation run. A target directory
whose path contains a space must still build and run the smoke binary. It never
compiles or runs real Swift, so it does not replace the full smoke check. Run the
full check after changing the smoke helper, binding generation or the Swift smoke
source. The Verify workflow runs this test too.

Generated bindings are committed for review and reproducible native builds. Regenerate them only through the script. Native libraries and build outputs are generated locally and are not committed.

To see what the generator does before running it, ask for its help:

```sh
./scripts/generate-bindings.sh --help
```

The help text says that the script builds the bridge library with Cargo and then
regenerates both sets of committed bindings from it, overwriting them. It lists the
two output locations, `apps/ios/Authenticator/Generated/` for Swift and
`apps/android/app/src/main/java/dev/getsotto/authenticator/` for Kotlin. The help
command exits with status 0 before Cargo starts, so it builds nothing and
overwrites nothing. The script accepts no other option, and any other argument
prints the usage to standard error and exits with status 2.

The Verify workflow runs the Rust suite, formatting and lint checks, and the
public Node.js vectors on pull requests and pushes to `main`. Its macOS job
runs the Swift bridge smoke test from a temporary Cargo target directory with
spaces and checks that regenerating bindings leaves tracked files unchanged.
It also builds both iOS slices and both Android ABIs with the committed Cargo
lockfile, inspects them for fixture code and unexpected bridge symbols, and
checks that all tracked files, including `Cargo.lock`, remain unchanged.

To reproduce the public vector checks locally, use Node.js 24 to match CI.
Include the Node.js and OpenSSL versions when reporting a failure, since
OpenSSL versions can report the same rejected payload differently.

```sh
node -p '"Node.js " + process.version + " / OpenSSL " + process.versions.openssl'
node --test "scripts/check-*.mjs"
```

The Android JVM job logs the active Java runtime before running Gradle checks.
When reporting a difference between local and CI results, include the output
of `java -version` from your local shell and `./apps/android/gradlew --version`
for the JVM used by the Gradle wrapper.

The Android job also runs `./scripts/check-android-maven-mirror.sh`, which reads
the resolved repository URLs and fails if an empty or blank
`SOTTO_MAVEN_CENTRAL_MIRROR` does not fall back to Maven Central.

To check that script's argument handling without Gradle, run its test from the
repository root:

```sh
./scripts/test-check-android-maven-mirror.sh
```

The test copies the script next to a stub Gradle wrapper, so it needs no JDK or
Android SDK. It confirms that `--help` and `-h` print usage and that an unknown
argument fails, both before Gradle starts, and that running without arguments
still makes the four Gradle calls. It cannot show that Gradle resolves the right
repositories. For that, run the real
[mirror check](scripts/check-android-maven-mirror.sh) after changing
`apps/android/settings.gradle.kts` or the mirror setting. The Verify workflow runs
both.

The Rust dependency audit checks `Cargo.lock` against RustSec on pull requests,
pushes to `main` and once a week. Known vulnerabilities fail the check.
Maintenance warnings appear in the job log. To repeat the scan locally, run
`cargo audit --file Cargo.lock` with cargo-audit 0.23.0.

After regenerating bindings and running both Rust mobile build scripts, run
`./scripts/check-portable-vault-release.sh` to check that the provisional
portable vault stays in Rust test builds. See the
[release boundary findings](docs/engineering/portable-vault-release-boundary.md).

## License

Licensed under Apache License 2.0. See [LICENSE](LICENSE).
