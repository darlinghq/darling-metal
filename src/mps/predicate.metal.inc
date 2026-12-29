// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

"#include <metal_stdlib>\n"
"using namespace metal;\n"
"kernel void mps_predicate_dispatch(device const uint* predicate [[buffer(0)]],\n"
"    device uint* indirect [[buffer(1)]], constant uint* groups [[buffer(2)]], uint3 gid [[thread_position_in_grid]]) {\n"
"    if (gid.x || gid.y || gid.z) return;\n"
"    indirect[0] = predicate[0] != 0u ? groups[0] : 0u;\n"
"    indirect[1] = groups[1];\n"
"    indirect[2] = groups[2];\n"
"}\n"
