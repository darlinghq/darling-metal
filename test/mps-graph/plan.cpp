// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

extern "C" {
#include "MPSNNGraphPlan.h"
}

#include <array>
#include <cassert>
#include <iostream>

int main() {
    // The left and right branches share an input, and their join also reads it.
    // The left branch is a second result. The final branch must stay unused.
    const size_t left[] = {0, 1};
    const size_t right[] = {0, 1};
    const size_t join[] = {2, 3, 0};
    const size_t unused[] = {0, 1};
    const MPSNNPlanNode nodes[] = {
        {nullptr, 0, 0}, {nullptr, 0, 0}, {left, 2, 1}, {right, 2, 0}, {join, 3, 2}, {unused, 2, 0},
    };
    const size_t results[] = {4, 2, 4};
    size_t count = 0;
    std::array<size_t, 6> order{}, reads{};
    unsigned char marks[6];
    MPSNNPlanFrame stack[6];
    assert(MPSNNBuildPlan(nodes, 6, results, 3, order.data(), &count, reads.data(), marks, stack));
    assert(count == 5);
    assert((order == std::array<size_t, 6>{0, 1, 2, 3, 4, 0}));
    assert((reads == std::array<size_t, 6>{3, 2, 2, 1, 2, 0}));
    assert(marks[5] == 0);

    std::array<size_t, 6> contributions{};
    assert(MPSNNBuildGradientPlan(nodes, 6, 4, order.data(), &count, contributions.data()));
    assert(count == 5);
    assert((order == std::array<size_t, 6>{4, 3, 2, 1, 0, 0}));
    assert((contributions == std::array<size_t, 6>{3, 2, 1, 1, 1, 0}));

    const size_t branch[] = {2, 3};
    const MPSNNPlanNode stopped[] = {
        {nullptr, 0, 0}, {nullptr, 0, 0}, {left, 2, 0}, {nullptr, 0, 0}, {branch, 2, 0},
    };
    assert(MPSNNBuildGradientPlan(stopped, 5, 4, order.data(), &count, contributions.data()));
    assert((contributions == std::array<size_t, 6>{1, 1, 1, 1, 1, 0}));

    const size_t parent[] = {1}, child[] = {0};
    const MPSNNPlanNode cycle[] = {{parent, 1, 0}, {child, 1, 0}};
    const size_t first[] = {0}, outOfBounds[] = {2};
    assert(!MPSNNBuildPlan(cycle, 2, first, 1, order.data(), &count, reads.data(), marks, stack));
    assert(!MPSNNBuildPlan(cycle, 2, outOfBounds, 1, order.data(), &count, reads.data(), marks, stack));

    std::cout << "Graph plan ordering, pruning and retained reads passed\n";
}
