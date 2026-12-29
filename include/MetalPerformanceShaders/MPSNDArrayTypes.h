// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayTypes_h
#define MPSNDArrayTypes_h

#import <Foundation/Foundation.h>

typedef struct {
    NSInteger dimensions[16];
} MPSNDArrayOffsets;

typedef struct {
    NSUInteger dimensions[16];
} MPSNDArraySizes;

#endif
