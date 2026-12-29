// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _MPS_MPS_H_
#define _MPS_MPS_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <CoreGraphics/CoreGraphics.h>
#import <MetalPerformanceShaders/MPSCoreTypes.h>
#import <MetalPerformanceShaders/MPSImage.h>
#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSState.h>
#import <MetalPerformanceShaders/MPSKeyedUnarchiver.h>
#import <MetalPerformanceShaders/MPSCommandBuffer.h>
#import <MetalPerformanceShaders/MPSKernel.h>
#import <MetalPerformanceShaders/MPSKernelTypes.h>
#import <MetalPerformanceShaders/MPSImageKernel.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>
#import <MetalPerformanceShaders/MPSNeuralNetworkTypes.h>
#import <MetalPerformanceShaders/MPSMatrixMultiplication.h>
#import <MetalPerformanceShaders/MPSMatrixSoftMax.h>
#import <MetalPerformanceShaders/MPSMatrixFindTopK.h>
#import <MetalPerformanceShaders/MPSMatrixNeuron.h>
#import <MetalPerformanceShaders/MPSMatrixFullyConnected.h>
#import <MetalPerformanceShaders/MPSMatrixBatchNormalization.h>
#import <MetalPerformanceShaders/MPSMatrixDecomposition.h>
#import <MetalPerformanceShaders/MPSMatrixSolve.h>
#import <MetalPerformanceShaders/MPSMatrixCombination.h>
#import <MetalPerformanceShaders/MPSMatrixSum.h>
#import <MetalPerformanceShaders/MPSMatrixRandom.h>
#import <MetalPerformanceShaders/MPSNNGradientState.h>
#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNTypes.h>
#import <MetalPerformanceShaders/MPSCNNLoss.h>
#import <MetalPerformanceShaders/MPSNNGraph.h>
#import <MetalPerformanceShaders/MPSNNOptimizers.h>
#import <MetalPerformanceShaders/MPSCNNNeuronType.h>
#import <MetalPerformanceShaders/MPSCNNNeuron.h>
#import <MetalPerformanceShaders/MPSCNNPooling.h>
#import <MetalPerformanceShaders/MPSCNNUpsampling.h>
#import <MetalPerformanceShaders/MPSCNNBatchNormalization.h>
#import <MetalPerformanceShaders/MPSCNNDropout.h>
#import <MetalPerformanceShaders/MPSCNNGroupNormalization.h>
#import <MetalPerformanceShaders/MPSCNNInstanceNormalization.h>
#import <MetalPerformanceShaders/MPSCNNMath.h>
#import <MetalPerformanceShaders/MPSCNNNormalization.h>
#import <MetalPerformanceShaders/MPSCNNNormalizationWeights.h>
#import <MetalPerformanceShaders/MPSCNNSoftMax.h>
#import <MetalPerformanceShaders/MPSNNGridSample.h>
#import <MetalPerformanceShaders/MPSNNReduce.h>
#import <MetalPerformanceShaders/MPSNNReshape.h>
#import <MetalPerformanceShaders/MPSNNResize.h>
#import <MetalPerformanceShaders/MPSNNSlice.h>
#import <MetalPerformanceShaders/MPSCNNConvolution.h>
#import <MetalPerformanceShaders/MPSNDArray.h>
#import <MetalPerformanceShaders/MPSNDArrayTypes.h>
#import <MetalPerformanceShaders/MPSNDArrayKernel.h>
#import <MetalPerformanceShaders/MPSNDArrayGradientState.h>
#import <MetalPerformanceShaders/MPSNDArrayGather.h>
#import <MetalPerformanceShaders/MPSNDArrayIdentity.h>
#import <MetalPerformanceShaders/MPSNDArrayStridedSlice.h>
#import <MetalPerformanceShaders/MPSNDArrayMatrixMultiplication.h>
#import <MetalPerformanceShaders/MPSNDArrayQuantization.h>
#import <MetalPerformanceShaders/MPSNDArrayQuantizedMatrixMultiplication.h>
#import <MetalPerformanceShaders/MPSAccelerationStructureGroup.h>
#import <MetalPerformanceShaders/MPSAccelerationStructure.h>
#import <MetalPerformanceShaders/MPSInstanceAccelerationStructure.h>
#import <MetalPerformanceShaders/MPSPolygonAccelerationStructure.h>
#import <MetalPerformanceShaders/MPSPolygonBuffer.h>
#import <MetalPerformanceShaders/MPSQuadrilateralAccelerationStructure.h>
#import <MetalPerformanceShaders/MPSRayIntersector.h>
#import <MetalPerformanceShaders/MPSRayIntersectorTypes.h>
#import <MetalPerformanceShaders/MPSSVGF.h>
#import <MetalPerformanceShaders/MPSTemporalAA.h>
#import <MetalPerformanceShaders/MPSTriangleAccelerationStructure.h>
#import <MetalPerformanceShaders/MPSRNNLayer.h>

#if __has_include(<CoreGraphics/CGColorConversionInfo.h>)
#import <CoreGraphics/CGColorConversionInfo.h>
#else
typedef const struct CF_BRIDGED_TYPE(id) CGColorConversionInfo *CGColorConversionInfoRef;
#endif

typedef NS_ENUM(NSUInteger, MPSAlphaType) {
    MPSAlphaTypeNonPremultiplied NS_SWIFT_NAME(nonPremultiplied) = 0,
    MPSAlphaTypeAlphaIsOne NS_SWIFT_NAME(alphaIsOne) = 1,
    MPSAlphaTypePremultiplied NS_SWIFT_NAME(premultiplied) = 2,
};

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageArithmetic : MPSBinaryImageKernel

@property (nonatomic) float primaryScale;
@property (nonatomic) float secondaryScale;
@property (nonatomic) float bias;
@property (nonatomic) float minimumValue API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) float maximumValue API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) MTLSize primaryStrideInPixels;
@property (nonatomic) MTLSize secondaryStrideInPixels;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageAdd : MPSImageArithmetic

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageScale : MPSUnaryImageKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@property (nonatomic, assign) const MPSScaleTransform * _Nullable scaleTransform;

- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageBilinearScale : MPSImageScale

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageLanczosScale : MPSImageScale

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageBox : MPSUnaryImageKernel

@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

- (instancetype)initWithDevice: (id<MTLDevice>)device
                   kernelWidth: (NSUInteger)kernelWidth
                  kernelHeight: (NSUInteger)kernelHeight NS_DESIGNATED_INITIALIZER;

- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageTent : MPSImageBox
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageAreaMax : MPSUnaryImageKernel

@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

- (instancetype)initWithDevice: (id<MTLDevice>)device
                   kernelWidth: (NSUInteger)kernelWidth
                  kernelHeight: (NSUInteger)kernelHeight NS_DESIGNATED_INITIALIZER;

- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImagePyramid : MPSUnaryImageKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

- (instancetype)initWithDevice: (id<MTLDevice>)device centerWeight: (float)centerWeight;
- (instancetype)initWithDevice: (id<MTLDevice>)device
                   kernelWidth: (NSUInteger)kernelWidth
                  kernelHeight: (NSUInteger)kernelHeight
                       weights: (const float *)kernelWeights NS_DESIGNATED_INITIALIZER;

- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageGaussianPyramid : MPSImagePyramid
@end

// Alpha conversion uses a three-component RGB background. Opaque CGColorConversionInfo transforms are unsupported.
API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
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

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageGaussianBlur : MPSUnaryImageKernel

@property (nonatomic, readonly) float sigma;

- (instancetype)initWithDevice: (id<MTLDevice>)device sigma: (float)sigma NS_DESIGNATED_INITIALIZER;

- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageGuidedFilter : MPSKernel

@property (nonatomic, readonly) NSUInteger kernelDiameter;
@property (nonatomic) float epsilon;
@property (nonatomic) float reconstructScale;
@property (nonatomic) float reconstructOffset;

- (instancetype)initWithDevice: (id<MTLDevice>)device kernelDiameter: (NSUInteger)kernelDiameter NS_DESIGNATED_INITIALIZER;

- (void)encodeRegressionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                          sourceTexture: (id<MTLTexture>)sourceTexture
                        guidanceTexture: (id<MTLTexture>)guidanceTexture
                         weightsTexture: (nullable id<MTLTexture>)weightsTexture
         destinationCoefficientsTexture: (id<MTLTexture>)destinationCoefficientsTexture;

- (void)encodeRegressionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                          sourceTexture: (id<MTLTexture>)sourceTexture
                        guidanceTexture: (id<MTLTexture>)guidanceTexture
                         weightsTexture: (nullable id<MTLTexture>)weightsTexture
        destinationCoefficientsTextureA: (id<MTLTexture>)destinationCoefficientsTextureA
        destinationCoefficientsTextureB: (id<MTLTexture>)destinationCoefficientsTextureB
    NS_SWIFT_NAME(encodeRegression(commandBuffer:source:guidance:weights:destinationCoefficientsA:destinationCoefficientsB:))
    API_AVAILABLE(macos(10.15.4), ios(13.2), tvos(13.2));

- (void)encodeReconstructionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture: (id<MTLTexture>)guidanceTexture
                        coefficientsTexture: (id<MTLTexture>)coefficientsTexture
                         destinationTexture: (id<MTLTexture>)destinationTexture;

- (void)encodeReconstructionToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture: (id<MTLTexture>)guidanceTexture
                       coefficientsTextureA: (id<MTLTexture>)coefficientsTextureA
                       coefficientsTextureB: (id<MTLTexture>)coefficientsTextureB
                         destinationTexture: (id<MTLTexture>)destinationTexture
    NS_SWIFT_NAME(encodeReconstruction(commandBuffer:guidance:coefficientsA:coefficientsB:destination:))
    API_AVAILABLE(macos(10.15.4), ios(13.2), tvos(13.2));

- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

#import <MetalPerformanceShaders/MPSImageConvolution.h>
#import <MetalPerformanceShaders/MPSImageCopy.h>
#import <MetalPerformanceShaders/MPSImageDistanceTransform.h>
#import <MetalPerformanceShaders/MPSImageEDLines.h>
#import <MetalPerformanceShaders/MPSImageHistogram.h>
#import <MetalPerformanceShaders/MPSImageIntegral.h>
#import <MetalPerformanceShaders/MPSImageKeypoint.h>
#import <MetalPerformanceShaders/MPSImageMath.h>
#import <MetalPerformanceShaders/MPSImageMedian.h>
#import <MetalPerformanceShaders/MPSImageMorphology.h>
#import <MetalPerformanceShaders/MPSImageReduce.h>
#import <MetalPerformanceShaders/MPSImageStatistics.h>
#import <MetalPerformanceShaders/MPSImageThreshold.h>
#import <MetalPerformanceShaders/MPSImageTranspose.h>

#import <MetalPerformanceShaders/MPSImageConversion.h>

#import <MetalPerformanceShaders/MPSImageGuidedFilter.h>

#import <MetalPerformanceShaders/MPSImageResampling.h>

#import <MetalPerformanceShaders/MPSImageTypes.h>

#endif // _MPS_MPS_H_
