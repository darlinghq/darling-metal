<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# CNN kernel tests

Run the shader checks with Clang, a host Indium build, mslc, and
`spirv-val`.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  bash test/mps-cnn1/run.sh <output-directory> <mslc-executable> <indium-build>
```

The runner compiles the same Metal source as the framework, prepares Indium
reflection, and checks GPU results against C++ formulas. The test uses array
textures and 2D array views of 2D textures. It checks feature channels, clipped
output and untouched channels, odd image sizes, multiple images, and half
storage. The convolution weight and bias gradients are checked both on first
write and when accumulated.

The public API numerical tests and runtime lookups are registered in
`test/guest/build.sh`.
