// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSCNNLoss.h>

#if __OBJC2__
#import "MPSCNNLossInternal.h"

// A graph archives the descriptor of its loss node.
@interface MPSCNNYOLOLossDescriptor () <NSSecureCoding>
- (instancetype)mpsInitWithXY:(MPSCNNLossType)xy wh:(MPSCNNLossType)wh confidence:(MPSCNNLossType)confidence
    classes:(MPSCNNLossType)classes reduction:(MPSCNNReductionType)reduction anchorBoxes:(NSData *)anchorBoxes count:(NSUInteger)count;
@end

static NSString *const yoloParameters[] = {
    @"scaleXY", @"scaleWH", @"scaleNoObject", @"scaleObject", @"scaleClass",
    @"minIOUForObjectPresence", @"maxIOUForObjectAbsence", @"reductionType", @"reduceAcrossBatch",
    @"numberOfAnchorBoxes", @"rescore"
};

@implementation MPSCNNYOLOLossDescriptor

+ (instancetype)cnnLossDescriptorWithXYLossType:(MPSCNNLossType)xy WHLossType:(MPSCNNLossType)wh
    confidenceLossType:(MPSCNNLossType)confidence classesLossType:(MPSCNNLossType)classes
    reductionType:(MPSCNNReductionType)reduction anchorBoxes:(NSData *)anchorBoxes numberOfAnchorBoxes:(NSUInteger)count {
    return [[[self alloc] mpsInitWithXY:xy wh:wh confidence:confidence classes:classes
        reduction:reduction anchorBoxes:anchorBoxes count:count] autorelease];
}

- (instancetype)mpsInitWithXY:(MPSCNNLossType)xy wh:(MPSCNNLossType)wh confidence:(MPSCNNLossType)confidence
    classes:(MPSCNNLossType)classes reduction:(MPSCNNReductionType)reduction anchorBoxes:(NSData *)anchorBoxes count:(NSUInteger)count {
    if ((self = [super init])) {
        _XYLossDescriptor = [[MPSCNNLossDescriptor cnnLossDescriptorWithType:xy reductionType:reduction] retain];
        _WHLossDescriptor = [[MPSCNNLossDescriptor cnnLossDescriptorWithType:wh reductionType:reduction] retain];
        _confidenceLossDescriptor = [[MPSCNNLossDescriptor cnnLossDescriptorWithType:confidence reductionType:reduction] retain];
        _classesLossDescriptor = [[MPSCNNLossDescriptor cnnLossDescriptorWithType:classes reductionType:reduction] retain];
        _anchorBoxes = [anchorBoxes copy];
        _numberOfAnchorBoxes = count;
        _reductionType = reduction;
        _rescore = YES;
        _scaleXY = 10;
        _scaleWH = 10;
        _scaleNoObject = 5;
        _scaleObject = 100;
        _scaleClass = 2;
        _minIOUForObjectPresence = 0.7f;
        _maxIOUForObjectAbsence = 0.3f;
    }
    return self;
}

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)initWithCoder:(NSCoder *)coder {
    NSData *anchors = [coder decodeObjectOfClass:[NSData class] forKey:@"anchors"];
    NSDictionary *params = [coder decodeObjectOfClasses:[NSSet setWithArray:@[[NSDictionary class], [NSString class], [NSNumber class]]]
        forKey:@"parameters"];
    NSArray *descriptors = [coder decodeObjectOfClasses:[NSSet setWithArray:@[[NSArray class], [MPSCNNLossDescriptor class]]]
        forKey:@"losses"];
    if (descriptors.count != 4 || !anchors) {
        [self release];
        return nil;
    }
    if (!(self = [self mpsInitWithXY:0 wh:0 confidence:0 classes:0 reduction:0 anchorBoxes:anchors
            count:[params[@"numberOfAnchorBoxes"] unsignedIntegerValue]])) {
        return nil;
    }
    self.XYLossDescriptor = descriptors[0];
    self.WHLossDescriptor = descriptors[1];
    self.confidenceLossDescriptor = descriptors[2];
    self.classesLossDescriptor = descriptors[3];
    for (NSUInteger i = 0; i < sizeof(yoloParameters) / sizeof(*yoloParameters); ++i) {
        NSString *key = yoloParameters[i];
        if (params[key])
            [self setValue:params[key] forKey:key];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < sizeof(yoloParameters) / sizeof(*yoloParameters); ++i)
        params[yoloParameters[i]] = [self valueForKey:yoloParameters[i]];
    [coder encodeObject:params forKey:@"parameters"];
    [coder encodeObject:_anchorBoxes forKey:@"anchors"];
    [coder encodeObject:@[_XYLossDescriptor, _WHLossDescriptor, _confidenceLossDescriptor, _classesLossDescriptor]
        forKey:@"losses"];
}

- (void)dealloc {
    [_XYLossDescriptor release];
    [_WHLossDescriptor release];
    [_confidenceLossDescriptor release];
    [_classesLossDescriptor release];
    [_anchorBoxes release];
    [super dealloc];
}
@end

static MPSCNNYOLOLossDescriptor *snapshotYOLO(MPSCNNYOLOLossDescriptor *source) {
    CNNRequire(source && source.XYLossDescriptor && source.WHLossDescriptor && source.confidenceLossDescriptor &&
        source.classesLossDescriptor && source.numberOfAnchorBoxes &&
        source.anchorBoxes.length == MPSCheckedMultiply(source.numberOfAnchorBoxes, 2 * sizeof(float)),
        @"Invalid YOLO anchor boxes or loss descriptors");
    MPSCNNYOLOLossDescriptor *copy = [MPSCNNYOLOLossDescriptor cnnLossDescriptorWithXYLossType:source.XYLossDescriptor.lossType
        WHLossType:source.WHLossDescriptor.lossType confidenceLossType:source.confidenceLossDescriptor.lossType
        classesLossType:source.classesLossDescriptor.lossType reductionType:source.reductionType
        anchorBoxes:source.anchorBoxes numberOfAnchorBoxes:source.numberOfAnchorBoxes];
    for (NSUInteger i = 0; i < sizeof(yoloParameters) / sizeof(*yoloParameters); ++i) {
        NSString *key = yoloParameters[i];
        [copy setValue:[source valueForKey:key] forKey:key];
    }
    copy.XYLossDescriptor = CNNLossSnapshot(source.XYLossDescriptor);
    copy.WHLossDescriptor = CNNLossSnapshot(source.WHLossDescriptor);
    copy.confidenceLossDescriptor = CNNLossSnapshot(source.confidenceLossDescriptor);
    copy.classesLossDescriptor = CNNLossSnapshot(source.classesLossDescriptor);
    return copy;
}

static MPSCNNLoss *component(id<MTLDevice> device, MPSCNNLossDescriptor *descriptor, MPSCNNYOLOLossDescriptor *parent) {
    descriptor.reductionType = parent.reductionType;
    descriptor.reduceAcrossBatch = parent.reduceAcrossBatch;
    return [[MPSCNNLoss alloc] initWithDevice:device lossDescriptor:descriptor];
}

@implementation MPSCNNYOLOLoss {
    MPSCNNYOLOLossDescriptor *_descriptor;
}

- (BOOL)mpsConfigureYOLO:(MPSCNNYOLOLossDescriptor *)descriptor {
    _descriptor = [snapshotYOLO(descriptor) retain];
    _lossXY = component(self.device, _descriptor.XYLossDescriptor, _descriptor);
    _lossWH = component(self.device, _descriptor.WHLossDescriptor, _descriptor);
    _lossConfidence = component(self.device, _descriptor.confidenceLossDescriptor, _descriptor);
    _lossClasses = component(self.device, _descriptor.classesLossDescriptor, _descriptor);
    return _lossXY && _lossWH && _lossConfidence && _lossClasses;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device lossDescriptor:(MPSCNNYOLOLossDescriptor *)descriptor {
    if ((self = [super initWithDevice:device]) && ![self mpsConfigureYOLO:descriptor]) {
        [self release];
        return nil;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if (!(self = [super initWithCoder:coder device:device]))
        return nil;
    MPSCNNYOLOLossDescriptor *descriptor = [[[MPSCNNYOLOLossDescriptor alloc] initWithCoder:coder] autorelease];
    if (!descriptor) {
        [self release];
        return nil;
    }
    if (![self mpsConfigureYOLO:descriptor]) {
        [self release];
        return nil;
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [_descriptor encodeWithCoder:coder];
}

- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device lossDescriptor:_descriptor];
}

- (float)scaleXY { return _descriptor.scaleXY; }
- (float)scaleWH { return _descriptor.scaleWH; }
- (float)scaleNoObject { return _descriptor.scaleNoObject; }
- (float)scaleObject { return _descriptor.scaleObject; }
- (float)scaleClass { return _descriptor.scaleClass; }
- (float)minIOUForObjectPresence { return _descriptor.minIOUForObjectPresence; }
- (float)maxIOUForObjectAbsence { return _descriptor.maxIOUForObjectAbsence; }
- (MPSCNNReductionType)reductionType { return _descriptor.reductionType; }
- (NSUInteger)numberOfAnchorBoxes { return _descriptor.numberOfAnchorBoxes; }
- (NSData *)anchorBoxes { return _descriptor.anchorBoxes; }
- (BOOL)reduceAcrossBatch { return _descriptor.reduceAcrossBatch; }

static void requireYOLOTargetEncoding(void) {
    [NSException raise:NSGenericException format:@"MPSCNNYOLOLoss requires the target encoding and anchor matching contract"];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src
    labels:(MPSCNNLossLabels *)labels destinationImage:(MPSImage *)dst {
    requireYOLOTargetEncoding();
}

- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src labels:(MPSCNNLossLabels *)labels {
    requireYOLOTargetEncoding();
    return nil;
}

- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)src
    labels:(MPSCNNLossLabelsBatch *)labels destinationImages:(MPSImageBatch *)dst {
    requireYOLOTargetEncoding();
}

- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)src
    labels:(MPSCNNLossLabelsBatch *)labels {
    requireYOLOTargetEncoding();
    return nil;
}

- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state
    destination:(MPSImage *)dst {
    requireYOLOTargetEncoding();
}

- (void)dealloc {
    [_descriptor release];
    [_lossXY release];
    [_lossWH release];
    [_lossConfidence release];
    [_lossClasses release];
    [super dealloc];
}
@end

#else
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation MPSCNNYOLOLossDescriptor
@end
@implementation MPSCNNYOLOLoss
@end
#endif
