fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios register

```sh
[bundle exec] fastlane ios register
```

Đăng ký bundle ID và kiểm tra app đã có trên App Store Connect chưa

### ios beta

```sh
[bundle exec] fastlane ios beta
```

Build bản phát hành và tải lên TestFlight (số build tự tăng theo TestFlight)

### ios internal

```sh
[bundle exec] fastlane ios internal
```



### ios add_tester

```sh
[bundle exec] fastlane ios add_tester
```



----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
