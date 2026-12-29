// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>

#if __OBJC2__
@interface MPSImageArithmetic (MPSImageMathInitialization)
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device __attribute__((objc_method_family(init)));
@end
#endif

@implementation MPSImageSubtract
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super mpsInitWithDevice:device];
}
#else
MTL_UNSUPPORTED_CLASS
#endif
@end

@implementation MPSImageMultiply
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super mpsInitWithDevice:device];
}
#else
MTL_UNSUPPORTED_CLASS
#endif
@end

@implementation MPSImageDivide
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super mpsInitWithDevice:device];
}
#else
MTL_UNSUPPORTED_CLASS
#endif
@end
