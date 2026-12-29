<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MPS core host test

Build mslc and Indium for the Linux host. Run the test from the darling-metal checkout with paths to those builds and a writable output directory.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json bash test/mps-core/run.sh \
    /path/to/output /path/to/mslc-build/mslc /path/to/indium-build
```

The test compiles each shared shader entry point, validates SPIR-V, and loads the binary and reflection through Indium. It compares matrix multiplication and the GPU predicate against a dot product, checks a strided Float32-to-Float16 buffer transfer, and compares NDArray image exports and imports with scalar indexing. Image cases cover odd grids, offsets, untouched texels and lanes, one through four channels, wider feature slices, Float16, Float32, and array textures. The custom-kernel probe checks the public metadata layout, shader coordinates and BF16 round trips. The host test also checks each quotient interval for every nonzero 16-bit divisor.

The guest program in `test/guest/mps_core.m` checks classes, superclasses, protocols, selectors and representative API behavior. Build it with the neighboring guest tests against the updated frameworks.
