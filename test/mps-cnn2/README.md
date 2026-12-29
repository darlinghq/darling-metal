<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# CNN image operation tests

Run the host tests with an existing build of mslc and Indium. The runner compiles
the shader fragments used by the framework, validates each SPIR-V entry point,
and compares Indium's results with C++ references. The small cases cover odd
dimensions, clipped writes and channel offsets, image arrays, and Float16 and
Float32 textures.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json bash test/mps-cnn2/run.sh \
    /path/to/output /path/to/mslc-build/mslc /path/to/indium-build --benchmark
```

Omit `--benchmark` to skip timings. The optional measurements use 512 × 512
Float32 input images with 32 feature channels. Normalization measurements
include statistics, the forward pass, and the gradient passes. Dispatch times
include command encoding and completion waits, with upload, download, and
pipeline construction outside the measurement.

The guest tests are `mps_cnn2` and `mps_cnn2_api`; the latter checks the classes, protocols and selectors.
