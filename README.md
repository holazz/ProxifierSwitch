# Proxifier Switch

Proxifier Switch is a macOS menu bar app. With automation enabled and a target Wi-Fi configured, it opens Proxifier on the target network and closes it on other networks or when Wi-Fi disconnects. If the network name is unavailable and a disconnect cannot be confirmed, it leaves Proxifier as it is.

Requires macOS 14 or later. Open **设置… → 定位权限 → 请求授权** to let macOS share Wi-Fi names with the app. If access was denied, use **打开系统设置** in the same row to enable Location Services for Proxifier Switch. The app checks the network again when authorization changes.

## Optional extension cleanup

Choose **安装…** on first launch, or **设置… → 退出清理 → 安装辅助程序…** later. macOS asks for administrator approval. If you skip installation, Wi-Fi switching still works.

With automation enabled, a manual or automatic Proxifier quit starts a one-second delay. Pausing automation or reopening Proxifier cancels pending cleanup. If Proxifier is still closed, the helper checks the path and vendor signature of its remaining system extension and forcibly stops that instance once. This can interrupt active connections. macOS may relaunch the extension. There is no periodic restart.

The on-demand helper and its launchd job are installed at `/Library/PrivilegedHelperTools/com.local.ProxifierSwitch.Helper` and `/Library/LaunchDaemons/com.local.ProxifierSwitch.Helper.plist`. The helper accepts requests from the authorizing account and signed build. After replacing the app, use **更新授权…** if prompted. Cleanup results appear in **退出清理** and in diagnostics when logging is enabled.

To remove the helper, use **设置… → 退出清理 → 卸载辅助程序…** before deleting the app. For a local installation made by `scripts/install.sh`, `scripts/uninstall.sh` removes both the helper and the copy in `~/Applications`. Proxifier and its extension remain installed.

## Defaults

- App name: `Proxifier Switch`
- Bundle ID: `com.local.ProxifierSwitch`
- Target Wi-Fi: none by default; configure it in the app settings
- Proxifier path: `/Applications/Proxifier.app`

## Build

```bash
scripts/build.sh
```

For local Debug builds without installing XcodeGen:

```bash
xcodebuild \
  -project ProxifierSwitch.xcodeproj \
  -scheme ProxifierSwitch \
  -configuration Debug \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath .build \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="-" \
  build
```

`project.yml` is kept as the project source definition. If a compatible XcodeGen binary is available at `$HOME/.local/bin/xcodegen` or `XCODEGEN=/path/to/xcodegen`, the scripts regenerate `ProxifierSwitch.xcodeproj`; otherwise they use the checked-in/generated project directly.

## Install Locally

```bash
scripts/install.sh
```

The install script builds a Release app with ad-hoc signing by default, which does not require a paid Apple Developer account and is closer to the GitHub Release artifact.

## Release

Create a version commit, tag it, and push the tag:

```bash
scripts/release.sh 1.0.0
```

Pushing a `v*` tag triggers the GitHub Actions release workflow, which builds an ad-hoc signed, non-notarized DMG and uploads it to the GitHub Release.
