<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MPS matrix host tests

Run the test from the darling-metal checkout with host builds of mslc and Indium.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json bash test/mps-matrix/run.sh \
    /path/to/output /path/to/mslc-build/mslc /path/to/indium-build
```

The test compiles the shaders shared with the framework, validates the individual entry points and combined modules with `spirv-val`, and loads each entry point and its reflection through Indium. The references cover products, softmax and top-k, factor reconstruction and solve residuals, activation and normalization gradients, and weighted combination and copy. Buffer fixtures use separate skipped and active batches, padded rows and batch strides, and nonzero binding offsets.

The random tests include the zero-counter, zero-key Philox4x32-10 known answer from [Random123](https://github.com/DEShawResearch/random123/blob/main/tests/kat_vectors), a split MTGP32 stream, and distribution statistics for both generators. The generator definitions come from [Salmon et al.](https://doi.org/10.1145/2063384.2063405) and the [MTGP description and parameters](https://www.math.sci.hiroshima-u.ac.jp/m-mat/MT/MTGP/index.html).

The guest test `mps_matrix_kernels.m` checks the same families at the public Objective-C entry points. It also checks each class, superclass and selector.

To check the corrected formulas and edge cases against previously compiled fixtures, run the current host executable with the fixture directory and `--corrections`.

```sh
/path/to/output/mps-matrix /path/to/fixtures --corrections
```

Pass `--benchmark` to time the scalar and register-blocked Float32 products, 512-by-512 factorizations and solves, and million-element top-k and random fills on the selected Vulkan device.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json /path/to/output/mps-matrix /path/to/output --benchmark
```
