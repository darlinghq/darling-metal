<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MPS ray and temporal filters

Run the host fixtures with a built mslc CLI and an Indium host library.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  bash test/mps-ray/run.sh <output-directory> <mslc-executable> <indium-build>
```

The test compiles the framework shader strings, validates their SPIR-V, and
loads them through Indium. The ray test compares nearest and any-hit results
with a brute-force plane and area test. The image test calculates the temporal
and spatial filters independently on the host.

The guest fixture
in `test/guest/mps_ray.m` checks the exported runtime classes, selectors,
ray data layout, and GPU results through the public API.
