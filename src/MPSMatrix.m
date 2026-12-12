// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

// The matrix half of MetalPerformanceShaders. Darling runs no MPS kernel, so nothing here computes:
// the descriptors and matrices hold the shape and buffer they were given, so that a caller can read
// them back, and the multiply refuses to encode. A caller that checks MPSSupportsMTLDevice() first,
// as it is documented to, takes its own path and never reaches the refusal.

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

// There is no MPS-capable device on this system.
BOOL MPSSupportsMTLDevice(id<MTLDevice> device) {
    (void) device;
    return NO;
}

@implementation MPSMatrixDescriptor

@synthesize rows = _rows;
@synthesize columns = _columns;
@synthesize rowBytes = _rowBytes;
@synthesize dataType = _dataType;

+ (instancetype)matrixDescriptorWithRows: (NSUInteger)rows
                                 columns: (NSUInteger)columns
                                rowBytes: (NSUInteger)rowBytes
                                dataType: (MPSDataType)dataType
{
    MPSMatrixDescriptor *descriptor = [[[self alloc] init] autorelease];
    if (descriptor == nil)
        return nil;

    descriptor->_rows = rows;
    descriptor->_columns = columns;
    descriptor->_rowBytes = rowBytes;
    descriptor->_dataType = dataType;
    return descriptor;
}

@end

@implementation MPSMatrix

@synthesize data = _data;
@synthesize matrixDescriptor = _matrixDescriptor;
@synthesize rows = _rows;
@synthesize columns = _columns;
@synthesize dataType = _dataType;

- (instancetype)initWithBuffer: (id<MTLBuffer>)buffer descriptor: (MPSMatrixDescriptor *)descriptor
{
    self = [super init];
    if (self == nil)
        return nil;

    _data = [buffer retain];
    _matrixDescriptor = [descriptor retain];
    _rows = descriptor.rows;
    _columns = descriptor.columns;
    _dataType = descriptor.dataType;
    return self;
}

- (void)dealloc
{
    [_data release];
    [_matrixDescriptor release];
    [super dealloc];
}

- (NSUInteger)rowBytes
{
    return _matrixDescriptor.rowBytes;
}

@end

@implementation MPSMatrixMultiplication

@synthesize transposeLeft = _transposeLeft;
@synthesize transposeRight = _transposeRight;
@synthesize resultRows = _resultRows;
@synthesize resultColumns = _resultColumns;
@synthesize interiorColumns = _interiorColumns;
@synthesize alpha = _alpha;
@synthesize beta = _beta;

- (instancetype)initWithDevice: (id<MTLDevice>)device
                 transposeLeft: (BOOL)transposeLeft
                transposeRight: (BOOL)transposeRight
                    resultRows: (NSUInteger)resultRows
                 resultColumns: (NSUInteger)resultColumns
               interiorColumns: (NSUInteger)interiorColumns
                         alpha: (double)alpha
                          beta: (double)beta
{
    self = [super init];
    if (self == nil)
        return nil;

    _transposeLeft = transposeLeft;
    _transposeRight = transposeRight;
    _resultRows = resultRows;
    _resultColumns = resultColumns;
    _interiorColumns = interiorColumns;
    _alpha = alpha;
    _beta = beta;
    return self;
}

// A multiply that quietly leaves its destination untouched would be indistinguishable from one that
// ran, so the encode is refused rather than skipped.
- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                  leftMatrix: (MPSMatrix *)leftMatrix
                 rightMatrix: (MPSMatrix *)rightMatrix
                resultMatrix: (MPSMatrix *)resultMatrix
{
    (void) commandBuffer;
    (void) leftMatrix;
    (void) rightMatrix;
    (void) resultMatrix;
    [NSException raise: NSGenericException
                format: @"MPSMatrixMultiplication -encodeToCommandBuffer:leftMatrix:rightMatrix:resultMatrix: "
                         "is not implemented in Darling (no MPS kernel); refusing to leave the result untouched"];
}

@end