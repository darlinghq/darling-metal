// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNGraphPlan_h
#define MPSNNGraphPlan_h

#include <stddef.h>

typedef struct {
    const size_t *inputs;
    size_t inputCount;
    size_t reads;
} MPSNNPlanNode;

typedef struct {
    size_t node;
    size_t nextInput;
} MPSNNPlanFrame;

// The caller supplies nodeCount elements for each scratch and output array.
__attribute__((visibility("hidden")))
int MPSNNBuildPlan(const MPSNNPlanNode *nodes, size_t nodeCount, const size_t *roots,
    size_t rootCount, size_t *order, size_t *orderCount, size_t *reads,
    unsigned char *marks, MPSNNPlanFrame *stack);

// Nodes are in forward topological order. Stopped edges are absent from inputs.
__attribute__((visibility("hidden")))
int MPSNNBuildGradientPlan(const MPSNNPlanNode *nodes, size_t count, size_t root,
    size_t *order, size_t *orderCount, size_t *contributions);

#endif
