// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
@implementation MPSImageLaplacianPyramid

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)width kernelHeight:(NSUInteger)height
                       weights:(const float *)weights {
    if ((self = [super initWithDevice:device kernelWidth:width kernelHeight:height weights:weights])) {
        _laplacianScale = 1.0f;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _laplacianScale = [coder decodeFloatForKey:@"laplacianScale"];
        _laplacianBias = [coder decodeFloatForKey:@"laplacianBias"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeFloat:_laplacianScale forKey:@"laplacianScale"];
    [coder encodeFloat:_laplacianBias forKey:@"laplacianBias"];
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageLaplacianPyramid *copy = [super newKernelWithZone:zone device:device];
    copy.laplacianScale = _laplacianScale;
    copy.laplacianBias = _laplacianBias;
    return copy;
}

@end
#else
@implementation MPSImageLaplacianPyramid
@dynamic laplacianScale, laplacianBias;
@end
#endif

@implementation MPSImageLaplacianPyramidAdd
@end

@implementation MPSImageLaplacianPyramidSubtract
@end
