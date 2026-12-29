// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSMatrixTypes.h>
#import "MPSMatrixInternal.h"

// Matrix origins use x for the row and y for the column.
static void encodeOrigin(NSCoder *coder, MTLOrigin origin, NSString *key) {
    [coder encodeInt64:(int64_t)origin.x forKey:[key stringByAppendingString:@".x"]];
    [coder encodeInt64:(int64_t)origin.y forKey:[key stringByAppendingString:@".y"]];
    [coder encodeInt64:(int64_t)origin.z forKey:[key stringByAppendingString:@".z"]];
}

static MTLOrigin decodeOrigin(NSCoder *coder, NSString *key) {
    return MTLOriginMake((NSUInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".x"]],
                         (NSUInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".y"]],
                         (NSUInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".z"]]);
}

void MPSMatrixEncodeOrigin(NSCoder *coder, MTLOrigin origin, NSString *key) {
    encodeOrigin(coder, origin, key);
}

MTLOrigin MPSMatrixDecodeOrigin(NSCoder *coder, NSString *key) {
    return decodeOrigin(coder, key);
}

@implementation MPSMatrixUnaryKernel

@synthesize sourceMatrixOrigin = _sourceMatrixOrigin;
@synthesize resultMatrixOrigin = _resultMatrixOrigin;
@synthesize batchStart = _batchStart;
@synthesize batchSize = _batchSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _batchSize = NSUIntegerMax;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _sourceMatrixOrigin = decodeOrigin(coder, @"sourceMatrixOrigin");
        _resultMatrixOrigin = decodeOrigin(coder, @"resultMatrixOrigin");
        _batchStart = (NSUInteger)[coder decodeInt64ForKey:@"batchStart"];
        _batchSize = (NSUInteger)[coder decodeInt64ForKey:@"batchSize"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    encodeOrigin(coder, _sourceMatrixOrigin, @"sourceMatrixOrigin");
    encodeOrigin(coder, _resultMatrixOrigin, @"resultMatrixOrigin");
    [coder encodeInt64:(int64_t)_batchStart forKey:@"batchStart"];
    [coder encodeInt64:(int64_t)_batchSize forKey:@"batchSize"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSMatrixUnaryKernel *copy = [super copyWithZone:zone device:device];
    copy.sourceMatrixOrigin = _sourceMatrixOrigin;
    copy.resultMatrixOrigin = _resultMatrixOrigin;
    copy.batchStart = _batchStart;
    copy.batchSize = _batchSize;
    return copy;
}
@end

@implementation MPSMatrixBinaryKernel

@synthesize primarySourceMatrixOrigin = _primarySourceMatrixOrigin;
@synthesize secondarySourceMatrixOrigin = _secondarySourceMatrixOrigin;
@synthesize resultMatrixOrigin = _resultMatrixOrigin;
@synthesize batchStart = _batchStart;
@synthesize batchSize = _batchSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _batchSize = NSUIntegerMax;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _primarySourceMatrixOrigin = decodeOrigin(coder, @"primarySourceMatrixOrigin");
        _secondarySourceMatrixOrigin = decodeOrigin(coder, @"secondarySourceMatrixOrigin");
        _resultMatrixOrigin = decodeOrigin(coder, @"resultMatrixOrigin");
        _batchStart = (NSUInteger)[coder decodeInt64ForKey:@"batchStart"];
        _batchSize = (NSUInteger)[coder decodeInt64ForKey:@"batchSize"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    encodeOrigin(coder, _primarySourceMatrixOrigin, @"primarySourceMatrixOrigin");
    encodeOrigin(coder, _secondarySourceMatrixOrigin, @"secondarySourceMatrixOrigin");
    encodeOrigin(coder, _resultMatrixOrigin, @"resultMatrixOrigin");
    [coder encodeInt64:(int64_t)_batchStart forKey:@"batchStart"];
    [coder encodeInt64:(int64_t)_batchSize forKey:@"batchSize"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSMatrixBinaryKernel *copy = [super copyWithZone:zone device:device];
    copy.primarySourceMatrixOrigin = _primarySourceMatrixOrigin;
    copy.secondarySourceMatrixOrigin = _secondarySourceMatrixOrigin;
    copy.resultMatrixOrigin = _resultMatrixOrigin;
    copy.batchStart = _batchStart;
    copy.batchSize = _batchSize;
    return copy;
}
@end
