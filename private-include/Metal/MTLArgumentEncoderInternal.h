// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLARGUMENTENCODERINTERNAL_H_
#define _METAL_MTLARGUMENTENCODERINTERNAL_H_

#import <Metal/MTLArgumentEncoder.h>
#import <Metal/MTLDevice.h>

#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>
#include <indium/argument-encoder.hpp>

@interface MTLArgumentEncoderInternal : NSObject <MTLArgumentEncoder>

- (instancetype)initWithEncoder: (std::shared_ptr<Indium::ArgumentEncoder>)encoder device: (id<MTLDevice>)device;

@end
#endif

#endif // _METAL_MTLARGUMENTENCODERINTERNAL_H_
