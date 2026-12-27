// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Each thread writes its grid position into threadgroup memory and reads back what the thread mirrored in its
// group of four wrote, so the output shows that the memory is there and shared by the group.
#include <metal_stdlib>
using namespace metal;

kernel void threadgroup_main(device uint* out [[buffer(0)]], threadgroup uint* scratch [[threadgroup(2)]],
	uint tid [[thread_position_in_threadgroup]], uint gid [[thread_position_in_grid]]) {
	scratch[tid] = gid + 100;
	threadgroup_barrier(mem_flags::mem_threadgroup);
	out[gid] = scratch[3 - tid];
}
