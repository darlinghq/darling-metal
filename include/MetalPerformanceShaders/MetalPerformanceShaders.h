// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _MPS_MPS_H_
#define _MPS_MPS_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <CoreGraphics/CoreGraphics.h>
#import <MetalPerformanceShaders/MPSCoreTypes.h>
#import <MetalPerformanceShaders/MPSCommandBuffer.h>
#import <MetalPerformanceShaders/MPSNDArray.h>

#if __has_include(<CoreGraphics/CGColorConversionInfo.h>)
#import <CoreGraphics/CGColorConversionInfo.h>
#else
typedef const struct CF_BRIDGED_TYPE(id) CGColorConversionInfo *CGColorConversionInfoRef;
#endif

typedef struct MPSOffset {
    NSInteger x;
    NSInteger y;
    NSInteger z;
} MPSOffset;

typedef struct MPSOrigin {
    double x;
    double y;
    double z;
} MPSOrigin;

typedef struct MPSSize {
    double width;
    double height;
    double depth;
} MPSSize;

typedef struct MPSRegion {
    MPSOrigin origin;
    MPSSize size;
} MPSRegion;

typedef NS_ENUM(NSUInteger, MPSImageEdgeMode) {
    MPSImageEdgeModeZero = 0,
    MPSImageEdgeModeClamp = 1,
};

typedef NS_ENUM(NSUInteger, MPSAlphaType) {
    MPSAlphaTypeNonPremultiplied = 0,
    MPSAlphaTypeAlphaIsOne = 1,
    MPSAlphaTypePremultiplied = 2,
};

typedef struct MPSScaleTransform {
    double scaleX;
    double scaleY;
    double translateX;
    double translateY;
} MPSScaleTransform;

FOUNDATION_EXPORT const MTLRegion MPSRectNoClip;
FOUNDATION_EXPORT BOOL MPSSupportsMTLDevice(id<MTLDevice> device);

@interface MPSKernel : NSObject <NSCopying>

@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (atomic, copy) NSString *label;

- (instancetype)initWithDevice: (id<MTLDevice>)device;
- (nonnull instancetype)copyWithZone:(nullable NSZone *)zone
                              device:(nullable id<MTLDevice>)device;

@end

// Hands a kernel that cannot work in place a new, retained texture to write instead.
// The attribute is part of the public type: an ARC caller's block has to hand over a reference too.
typedef id<MTLTexture> (^MPSCopyAllocator)(MPSKernel *filter, id<MTLCommandBuffer> commandBuffer,
                                           id<MTLTexture> sourceTexture) NS_RETURNS_RETAINED;

@interface MPSUnaryImageKernel : MPSKernel

@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) MPSOffset offset;
@property (nonatomic) MPSImageEdgeMode edgeMode;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                sourceTexture: (id<MTLTexture>)sourceTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

- (BOOL)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
               inPlaceTexture: (id<MTLTexture> *)texture
        fallbackCopyAllocator: (MPSCopyAllocator)copyAllocator;

@end

@interface MPSBinaryImageKernel : MPSKernel

@property (nonatomic) MPSOffset primaryOffset;
@property (nonatomic) MPSOffset secondaryOffset;
@property (nonatomic) MPSImageEdgeMode primaryEdgeMode;
@property (nonatomic) MPSImageEdgeMode secondaryEdgeMode;
@property (nonatomic) MTLRegion clipRect;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
               primaryTexture: (id<MTLTexture>)primaryTexture
             secondaryTexture: (id<MTLTexture>)secondaryTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

- (BOOL)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
        inPlacePrimaryTexture: (id<MTLTexture> *)inPlacePrimaryTexture
             secondaryTexture: (id<MTLTexture>)secondaryTexture
        fallbackCopyAllocator: (MPSCopyAllocator)copyAllocator;

- (BOOL)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
               primaryTexture: (id<MTLTexture>)primaryTexture
      inPlaceSecondaryTexture: (id<MTLTexture> *)inPlaceSecondaryTexture
        fallbackCopyAllocator: (MPSCopyAllocator)copyAllocator;

- (MPSRegion)primarySourceRegionForDestinationSize: (MTLSize)destinationSize;
- (MPSRegion)secondarySourceRegionForDestinationSize: (MTLSize)destinationSize;

@end

@interface MPSImageArithmetic : MPSBinaryImageKernel

@property (nonatomic) float primaryScale;
@property (nonatomic) float secondaryScale;
@property (nonatomic) float bias;
@property (nonatomic) float minimumValue;
@property (nonatomic) float maximumValue;
@property (nonatomic) MTLSize primaryStrideInPixels;
@property (nonatomic) MTLSize secondaryStrideInPixels;

@end

@interface MPSImageAdd : MPSImageArithmetic
@end

@interface MPSImageScale : MPSUnaryImageKernel

@property (nonatomic, assign) const MPSScaleTransform *scaleTransform;

@end

@interface MPSImageBilinearScale : MPSImageScale
@end

@interface MPSImageLanczosScale : MPSImageScale
@end

@interface MPSImageBox : MPSUnaryImageKernel

@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

- (instancetype)initWithDevice: (id<MTLDevice>)device
                   kernelWidth: (NSUInteger)kernelWidth
                  kernelHeight: (NSUInteger)kernelHeight;

@end

@interface MPSImageTent : MPSImageBox
@end

@interface MPSImageAreaMax : MPSUnaryImageKernel

@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

- (instancetype)initWithDevice: (id<MTLDevice>)device
                   kernelWidth: (NSUInteger)kernelWidth
                  kernelHeight: (NSUInteger)kernelHeight;

@end

@interface MPSImagePyramid : MPSUnaryImageKernel

@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

- (instancetype)initWithDevice: (id<MTLDevice>)device centerWeight: (float)centerWeight;
- (instancetype)initWithDevice: (id<MTLDevice>)device
                   kernelWidth: (NSUInteger)kernelWidth
                  kernelHeight: (NSUInteger)kernelHeight
                       weights: (const float *)kernelWeights;

@end

@interface MPSImageGaussianPyramid : MPSImagePyramid
@end

@interface MPSImageConversion : MPSUnaryImageKernel {
    MPSAlphaType _sourceAlpha;
    MPSAlphaType _destinationAlpha;
}

@property (readonly, nonatomic) MPSAlphaType sourceAlpha;
@property (readonly, nonatomic) MPSAlphaType destinationAlpha;

- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device
                              srcAlpha:(MPSAlphaType)srcAlpha
                             destAlpha:(MPSAlphaType)destAlpha
                       backgroundColor:(nullable CGFloat *)backgroundColor
                        conversionInfo:(nullable CGColorConversionInfoRef)conversionInfo;

@end

@interface MPSImageGaussianBlur : MPSUnaryImageKernel

@property (nonatomic, readonly) float sigma;

- (instancetype)initWithDevice: (id<MTLDevice>)device sigma: (float)sigma;

@end

@interface MPSImageGuidedFilter : MPSKernel

@property (nonatomic, readonly) NSUInteger kernelDiameter;
@property (nonatomic) float epsilon;
@property (nonatomic) float reconstructScale;
@property (nonatomic) float reconstructOffset;

- (instancetype)initWithDevice: (id<MTLDevice>)device kernelDiameter: (NSUInteger)kernelDiameter;

- (void)encodeRegressionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                          sourceTexture: (id<MTLTexture>)sourceTexture
                        guidanceTexture: (id<MTLTexture>)guidanceTexture
                         weightsTexture: (id<MTLTexture>)weightsTexture
         destinationCoefficientsTexture: (id<MTLTexture>)destinationCoefficientsTexture;

- (void)encodeRegressionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                          sourceTexture: (id<MTLTexture>)sourceTexture
                        guidanceTexture: (id<MTLTexture>)guidanceTexture
                         weightsTexture: (id<MTLTexture>)weightsTexture
        destinationCoefficientsTextureA: (id<MTLTexture>)destinationCoefficientsTextureA
        destinationCoefficientsTextureB: (id<MTLTexture>)destinationCoefficientsTextureB;

- (void)encodeReconstructionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture: (id<MTLTexture>)guidanceTexture
                        coefficientsTexture: (id<MTLTexture>)coefficientsTexture
                         destinationTexture: (id<MTLTexture>)destinationTexture;

- (void)encodeReconstructionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture: (id<MTLTexture>)guidanceTexture
                       coefficientsTextureA: (id<MTLTexture>)coefficientsTextureA
                       coefficientsTextureB: (id<MTLTexture>)coefficientsTextureB
                         destinationTexture: (id<MTLTexture>)destinationTexture;

@end

// Whether a Metal device can run MPS. The matrix kernels here are ordinary compute kernels, so any
// device (not nil) that hands out command buffers can run them.
BOOL MPSSupportsMTLDevice(id<MTLDevice> device);

// The shape and element type of a matrix: rows and columns, the distance in bytes from one row to
// the next, and the element type. This is a value object; it is only ever read back.
@interface MPSMatrixDescriptor : NSObject {
    NSUInteger _rows;
    NSUInteger _columns;
    NSUInteger _rowBytes;
    MPSDataType _dataType;
}

@property (nonatomic, readonly) NSUInteger rows;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, readonly) NSUInteger rowBytes;
@property (nonatomic, readonly) MPSDataType dataType;

+ (instancetype)matrixDescriptorWithRows: (NSUInteger)rows
                                 columns: (NSUInteger)columns
                                rowBytes: (NSUInteger)rowBytes
                                dataType: (MPSDataType)dataType;

@end

// A matrix over a Metal buffer: the buffer it reads from or writes to, and its descriptor.
@interface MPSMatrix : NSObject {
    id<MTLBuffer> _data;
    MPSMatrixDescriptor *_matrixDescriptor;
    NSUInteger _rows;
    NSUInteger _columns;
    MPSDataType _dataType;
}

@property (nonatomic, readonly) id<MTLBuffer> data;
@property (nonatomic, readonly) MPSMatrixDescriptor *matrixDescriptor;
@property (nonatomic, readonly) NSUInteger rows;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, readonly) MPSDataType dataType;

- (instancetype)initWithBuffer: (id<MTLBuffer>)buffer descriptor: (MPSMatrixDescriptor *)descriptor;

@end

// A matrix multiply, run as a Metal compute kernel: alpha * (left * right) + beta * result, with
// either source read transposed. The kernel is compiled by the device on the first encode and kept.
@interface MPSMatrixMultiplication : MPSKernel {
    BOOL _transposeLeft;
    BOOL _transposeRight;
    NSUInteger _resultRows;
    NSUInteger _resultColumns;
    NSUInteger _interiorColumns;
    double _alpha;
    double _beta;
    // the pipeline state of the kernel this object multiplies with, and the device it was built for;
    // both are made on the first encode and reused by every later one
    id<MTLComputePipelineState> _pipelineState;
    id<MTLDevice> _device;
    NSError* _pipelineError;
}

- (instancetype)initWithDevice: (id<MTLDevice>)device
                 transposeLeft: (BOOL)transposeLeft
                transposeRight: (BOOL)transposeRight
                    resultRows: (NSUInteger)resultRows
                 resultColumns: (NSUInteger)resultColumns
               interiorColumns: (NSUInteger)interiorColumns
                         alpha: (double)alpha
                          beta: (double)beta;

@property (nonatomic, readonly) BOOL transposeLeft;
@property (nonatomic, readonly) BOOL transposeRight;
@property (nonatomic, readonly) NSUInteger resultRows;
@property (nonatomic, readonly) NSUInteger resultColumns;
@property (nonatomic, readonly) NSUInteger interiorColumns;
@property (nonatomic, readonly) double alpha;
@property (nonatomic, readonly) double beta;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                  leftMatrix: (MPSMatrix *)leftMatrix
                 rightMatrix: (MPSMatrix *)rightMatrix
                resultMatrix: (MPSMatrix *)resultMatrix;

@end

#endif // _MPS_MPS_H_
