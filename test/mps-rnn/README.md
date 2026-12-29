<!-- Copyright (C) 2026 Lubos Dolezel -->
<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MPS recurrent network host checks

From the repository root, pass an output directory, the mslc CLI and an Indium
host build containing `libindium`.

```sh
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  bash test/mps-rnn/run.sh /path/to/output /path/to/mslc /path/to/indium-build
```

The test validates every recurrent shader entry point, then runs the same
shaders through Indium. The double-precision reference computes recurrent
outputs from the gate equations. Central differences of that reference check
the GPU weight, source and initial-state gradients. The fixtures include
shrinking batches, both matrix precisions, both recurrence directions,
peepholes, a minimal GRU, stacked passes, and clipped image array output.
Matrix byte offsets and row padding have guard values.

Add `--timing` to time one inference and one forward-plus-backward training
sequence using 64 steps, 32 rows, and 256 input and output features. The time
includes encoding, submission and completion. Dispatch totals include the
activation transfers and exclude one-time weight and pipeline setup.

The guest tests `mps_rnn` and `mps_rnn_api` use the public Metal and MPS entry
points and are built by `test/guest/build.sh`.
