<!-- SPDX-FileCopyrightText: 2026 Darling Developers -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# darling-metal

[Darling](https://github.com/darlinghq/darling)'s implementation of Metal and the frameworks around it. It's ABI-compatible with Apple's, so that unmodified macOS applications can use it, and it runs on top of Vulkan.

| Framework | Sources |
|---|---|
| `Metal.framework` | `src/Metal`, `include/Metal` |
| `MetalKit.framework` | `src/MetalKit`, `include/MetalKit` |
| `MetalPerformanceShaders.framework` | `src/MPS*.m`, `include/MetalPerformanceShaders` |
| `MTLSimImplementation.framework` (private), the host side of the iOS Simulator's Metal driver | `src/MTLSimImplementation` |

## How it fits together

`Metal.framework` has the Objective-C classes and protocols that applications see. The work is done by two libraries that are submodules here:

- [Indium](https://github.com/darlinghq/indium) (`deps/indium`) implements a Metal-like C++ API on Vulkan. Its Iridium library translates precompiled Metal libraries (AIR) to SPIR-V.
- [mslc](https://github.com/darlinghq/mslc) (`deps/mslc`) compiles Metal source to SPIR-V, for `newLibraryWithSource:`. `Metal.framework` loads it the first time an application compiles source. It's 64-bit only.

The public frameworks also have a 32-bit slice, because 32-bit applications can link to Metal. As on macOS, where the GPU drivers are 64-bit only, a 32-bit process has no Metal device.

## Building

This repository is built as part of Darling, where it's the `src/external/metal` submodule. See the [build instructions](https://docs.darlinghq.org/build-instructions.html).

Darling's `ENABLE_METAL` CMake option decides whether it's built with Indium and mslc. The default, `AUTO`, turns Metal support on when CMake finds `llvm-config` and Vulkan, and otherwise builds the frameworks without it, so look for `building with Metal support` in the CMake output. With `ENABLE_METAL=ON`, Metal support is always built, and configuring fails if Vulkan or LLVM is missing.

## Testing

There's no test target. `test/guest` has programs that run inside Darling, and `test/guest/build.sh <metal checkout> <output directory>` cross-compiles most of them. It needs a Darling that you've built and installed, and it expects the [darling-skills](https://github.com/darlinghq/darling-skills) repository in `~/darling-skills`, for its `guest-cc.sh`. Run the programs with `darling shell`. The other directories under `test` have checks that are built by hand, and some of them have a `README.md` that says how.

`examples/triangle` is a small MetalKit application. Its `build.sh` runs within Darling or on macOS, and needs `xcrun metal`.

To debug a rendering problem, set `METAL_INDIUM_VALIDATION=1` in the application's environment. Indium then enables the Vulkan validation layer.

## Contributing

New files need an SPDX copyright and license header, because CI runs a [REUSE](https://reuse.software/) check. Pull requests are also built and tested as part of Darling. See [Contributing](https://docs.darlinghq.org/contributing/index.html) for how to submit one.

## License

Most of the code is under the [MPL-2.0](LICENSES/MPL-2.0.txt). Each file's SPDX header names its license.
