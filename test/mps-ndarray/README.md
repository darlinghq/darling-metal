<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# NDArray kernel tests

Run from the Metal checkout with the host builds of mslc and Indium.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json bash test/mps-ndarray/run.sh \
    /path/to/output /path/to/mslc-build/mslc /path/to/indium-build
```

The host test compiles the shared indexed, bucket, arithmetic and product entry points, validates them for Vulkan 1.3, and exercises them through Indium. The C++ expectations cover logical reshape order, padding and offsets, gathers with repeated indices, rank-16 slices, broadcasting and transposed matrix layouts, and grouped affine and lookup-table dequantization. The quantized product tests compute the dot product directly from the original values and the quantization parameters.

The guest tests exercise the public encoders, allocation, archiving, and temporary lifetimes. They also check the classes, their direct superclasses, and their available selectors.

To run one workload three times after building, pass its name to the host executable.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json /path/to/output/mps-ndarray /path/to/output f32
```

The other workloads are `f16`, `quantized`, `gather`, `gradient`, `slice` and `addition`. An untimed dispatch warms the pipeline at the measured threadgroup size. The timer then runs from command submission through completion. The addition workload uses a host fixture that broadcasts a scalar per row through the shared buffer reader.
