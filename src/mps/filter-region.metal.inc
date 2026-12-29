// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct FilterRegion {\n"
"    uint width, height, originX, originY;\n"
"    int offsetX, offsetY;\n"
"    uint edgeMode, kind;\n"
"};\n"
// QUIRK: image filters treat the constant edge mode like clamping (seen with a box filter
// and a convolution). Evidence: black box on macOS 27.3, arm64 (tier 2).
// Test: mps-filters "constant edge".
"static int filterEdge(int p, int size, uint mode) {\n"
"    if (p >= 0 && p < size) return p;\n"
"    if (mode == 1u || mode == 4u) return clamp(p, 0, size - 1);\n"
"    if (mode != 2u && mode != 3u) return -1;\n"
"    if (size == 1) return 0;\n"
"    int repeated = mode == 3u ? 1 : 0;\n"
"    int period = 2 * (size - 1 + repeated);\n"
"    int folded = p % period;\n"
"    if (folded < 0) folded += period;\n"
"    return folded < size ? folded : period - folded - repeated;\n"
"}\n"
"static float4 filterFetch(texture2d<float, access::read> src, int x, int y, uint mode) {\n"
"    x = filterEdge(x, int(src.get_width()), mode);\n"
"    y = filterEdge(y, int(src.get_height()), mode);\n"
"    if (x < 0 || y < 0) return float4(0.0f);\n"
"    return src.read(uint2(uint(x), uint(y)));\n"
"}\n"
