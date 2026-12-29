// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include "MPSNNGraphPlan.h"

int MPSNNBuildPlan(const MPSNNPlanNode *nodes, size_t nodeCount, const size_t *roots,
    size_t rootCount, size_t *order, size_t *orderCount, size_t *reads,
    unsigned char *marks, MPSNNPlanFrame *stack)
{
    *orderCount = 0;
    for (size_t i = 0; i < nodeCount; ++i) {
        reads[i] = 0;
        marks[i] = 0;
    }
    for (size_t i = 0; i < rootCount; ++i) {
        size_t root = roots[i];
        if (root >= nodeCount)
            return 0;
        if (marks[root] == 2)
            continue;
        size_t depth = 1;
        marks[root] = 1;
        stack[0] = (MPSNNPlanFrame){root, 0};
        while (depth) {
            MPSNNPlanFrame *frame = &stack[depth - 1];
            const MPSNNPlanNode *node = &nodes[frame->node];
            if (frame->nextInput == node->inputCount) {
                size_t index = frame->node;
                if (reads[index] > (size_t)-1 - node->reads)
                    return 0;
                reads[index] += node->reads;
                marks[index] = 2;
                order[(*orderCount)++] = index;
                --depth;
                continue;
            }

            size_t input = node->inputs[frame->nextInput++];
            if (input >= nodeCount || marks[input] == 1 || reads[input] == (size_t)-1)
                return 0;
            ++reads[input];
            if (!marks[input]) {
                marks[input] = 1;
                stack[depth++] = (MPSNNPlanFrame){input, 0};
            }
        }
    }
    return 1;
}

int MPSNNBuildGradientPlan(const MPSNNPlanNode *nodes, size_t count, size_t root,
    size_t *order, size_t *orderCount, size_t *contributions)
{
    *orderCount = 0;
    for (size_t i = 0; i < count; ++i)
        contributions[i] = 0;
    if (root >= count)
        return 0;
    contributions[root] = 1;
    for (size_t i = root + 1; i > 0; --i) {
        size_t node = i - 1;
        if (!contributions[node])
            continue;
        order[(*orderCount)++] = node;
        for (size_t j = 0; j < nodes[node].inputCount; ++j) {
            size_t input = nodes[node].inputs[j];
            if (input >= node || contributions[input] == (size_t)-1)
                return 0;
            ++contributions[input];
        }
    }
    return 1;
}
