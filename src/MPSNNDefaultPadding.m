// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSNeuralNetworkTypes.h>
#import <MetalPerformanceShaders/MPSImageKernel.h>

__attribute__((used))
static Protocol *mpsImageSizeEncodingProtocol(void) {
    return @protocol(MPSImageSizeEncodingState);
}

@protocol MPSPoolingEdgeMode
- (void)setEdgeMode:(MPSImageEdgeMode)mode;
@end

@implementation MPSNNDefaultPadding
+ (instancetype)paddingWithMethod:(MPSNNPaddingMethod)method {
    // QUIRK: the reserved alignment gives no object. Undocumented; observed on macOS 27.3, arm64 (tier 2).
    // Test: mps_cnn1.
    if ((method & MPSNNPaddingMethodAlignMask) == MPSNNPaddingMethodAlignMask) {
        return nil;
    }
    MPSNNDefaultPadding *padding = [[[self alloc] init] autorelease];
    padding->_paddingMethod = method;
    return padding;
}

+ (instancetype)paddingForTensorflowAveragePooling {
    MPSNNDefaultPadding *padding = [self paddingWithMethod:MPSNNPaddingMethodCustom | MPSNNPaddingMethodSizeSame |
        MPSNNPaddingMethodAlignCentered | MPSNNPaddingMethodAddRemainderToBottomRight];
    padding->_clampAveragePooling = YES;
    return padding;
}

+ (instancetype)paddingForTensorflowAveragePoolingValidOnly {
    // QUIRK: these flags. Evidence: black box on macOS 27.3, arm64 (tier 2).
    // Test: guest/mps_core.m.
    return [self paddingWithMethod:MPSNNPaddingMethodCustom | MPSNNPaddingMethodSizeValidOnly |
        MPSNNPaddingMethodAlignTopLeft | MPSNNPaddingMethodAddRemainderToBottomRight];
}

- (MPSNNPaddingMethod)paddingMethod {
    return _paddingMethod;
}

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(NSArray<MPSState *> *)sourceStates forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    if (_clampAveragePooling && [kernel respondsToSelector:@selector(setEdgeMode:)]) {
        [(id<MPSPoolingEdgeMode>)kernel setEdgeMode:MPSImageEdgeModeClamp];
    }
    return descriptor;
}

- (NSString *)label {
    // QUIRK: the label lists the names of the flags, each followed by a comma: alignment, remainder, size; the
    // ExcludeEdges flag is described by the text below. Undocumented; observed on macOS 27.3, arm64 (tier 2).
    // Test: mps_cnn1.
    // GUESS: the label of the Custom flag, for which macOS creates no default padding.
    static NSString *const alignments[] = {@"AlignCentered", @"AlignTopLeft", @"AlignBottomRight", @"AlignReserved"};
    static NSString *const remainders[] = {@"AddRemainderToTopLeft", @"AddRemainderToTopRight",
        @"AddRemainderToBottomLeft", @"AddRemainderToBottomRight"};
    static NSString *const sizes[] = {@"SizeValidOnly", @"SizeSame", @"SizeFull", @"SizeReserved"};
    NSMutableString *label = [NSMutableString stringWithFormat:@"%@, %@, %@, ",
        alignments[_paddingMethod & MPSNNPaddingMethodAlignMask],
        remainders[(_paddingMethod & MPSNNPaddingMethodAddRemainderToMask) >> 2],
        sizes[(_paddingMethod & MPSNNPaddingMethodSizeMask) >> 4]];
    if (_paddingMethod & MPSNNPaddingMethodExcludeEdges) {
        [label appendString:@"MPSNNPaddingMethod.Custom (inhibits node fusion)"];
    }
    if (_paddingMethod & MPSNNPaddingMethodCustom) {
        [label appendString:@"Custom, "];
    }
    return label;
}

+ (BOOL)supportsSecureCoding {
    return YES;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        // Property names are the keys of Darling archives.
        _paddingMethod = (MPSNNPaddingMethod)[coder decodeInt64ForKey:@"paddingMethod"];
        _clampAveragePooling = [coder decodeBoolForKey:@"clampAveragePooling"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInt64:(int64_t)_paddingMethod forKey:@"paddingMethod"];
    [coder encodeBool:_clampAveragePooling forKey:@"clampAveragePooling"];
}
@end
