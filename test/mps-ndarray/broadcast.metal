// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

kernel void mps_ndarray_broadcast_add(device const uchar* a [[buffer(0)]], device const uchar* b [[buffer(1)]],
    device uchar* dst [[buffer(8)]], constant NDPass& p [[buffer(9)]], device const uint* predicate [[buffer(10)]],
    uint3 gid [[thread_position_in_grid]]) {
    uint i = dispatchIndex(gid, p, predicate);
    uint columns = p.layout[8].lengths[0];
#if NDARRAY_BENCHMARK_ROWS
    if (i >= p.workCount) return;
    uint row = i / p.rowBlocks;
    uint column = (i - row * p.rowBlocks) * 4u;
    ulong aBit = rowOffset(p.layout[0], row) + ulong(column) * p.layout[0].strides[0];
    ulong dstBit = rowOffset(p.layout[8], row) + ulong(column) * p.layout[8].strides[0];
    float scalar = readNumber(b, p, 1u, rowOffset(p.layout[1], row));
    uint end = min(columns, column + 4u);
    for (; column < end; ++column) {
        writeNumber(dst, p, dstBit, readNumber(a, p, 0u, aBit) + scalar);
        aBit += p.layout[0].strides[0];
        dstBit += p.layout[8].strides[0];
    }
#else
    if (i >= p.count) return;
    uint coord[16];
    coordinates(p.layout[8], i, coord);
    ulong aBit = coordinateOffset(p.layout[0], coord);
    ulong dstBit = coordinateOffset(p.layout[8], coord);
    coord[0] = 0u;
    ulong bBit = coordinateOffset(p.layout[1], coord);
    writeNumber(dst, p, dstBit, readNumber(a, p, 0u, aBit) + readNumber(b, p, 1u, bBit));
#endif
}
