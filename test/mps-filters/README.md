<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MPS image filter host tests

Run with a host mslc build, a host Indium build and a writable output directory.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json bash test/mps-filters/run.sh \
    /path/to/output /path/to/mslc-build/mslc /path/to/indium-build
```

The test compiles the Metal strings used by the framework, validates each SPIR-V module, binds its resources through Indium and checks the GPU results against C++ references. The inputs cover odd sizes, edge modes, clipped writes and source offsets, Float16 and Float32 textures, and multiple 2D views of array textures. The executable checks that it dispatched every compiled entry point.

Use the same compiled modules to time the 2048×2048 paths. The executable reports command submission through completion, excluding resource preparation and input upload.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json /path/to/output/mps-filters /path/to/output --benchmark
```

The two guest tests build through `test/guest/build.sh`.
