// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-softmax.metal.inc"
;

static void encode(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb, NSArray<MPSImage *> *images,
                   MPSImage *destination, BOOL logarithmic, BOOL gradient) {
    CNNSoftMaxPass p = {0};
    p.dst = CNNOutput(kernel, destination, [kernel mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[kernel mpsSourceAtIndex:0], p.dst.count);
    if (gradient) {
        p.other = CNNImage(images[1], *[kernel mpsSourceAtIndex:1], p.dst.count);
        CNNRequire(p.src.channels >= p.dst.channels, @"Softmax gradient needs all forward channels");
    }
    p.logarithmic = logarithmic;
    CNNDispatch(kernel, cb, shader, gradient ? @"cnnSoftMaxGradient" : @"cnnSoftMax",
        images, destination, &p, sizeof(p), nil, NULL, MTLSizeMake(p.dst.width, p.dst.height, p.dst.count));
}

#define SOFTMAX(logarithmic, gradient) \
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst { \
    encode((id)self, cb, images, dst, logarithmic, gradient); \
}
#else
#define SOFTMAX(logarithmic, gradient)
#endif

@implementation MPSCNNSoftMax
SOFTMAX(NO, NO)
@end
@implementation MPSCNNLogSoftMax
SOFTMAX(YES, NO)
@end
@implementation MPSCNNSoftMaxGradient
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
#endif
SOFTMAX(NO, YES)
@end
@implementation MPSCNNLogSoftMaxGradient
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
#endif
SOFTMAX(YES, YES)
@end
