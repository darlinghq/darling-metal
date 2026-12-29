// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#import <Metal/MTLStageInputOutputDescriptor.h>

#if DARLING_METAL_ENABLED
#include <indium/compute-pipeline.hpp>

@interface MTLStageInputOutputDescriptor (Internal)
- (std::optional<Indium::StageInputOutputDescriptor>)asIndiumDescriptor;
@end
#endif
