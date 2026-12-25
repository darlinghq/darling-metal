// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// MetalFX. No device here supports it: +supportsDevice: says so and no scaler is ever made.

#ifndef _METAL_METALFX_H_
#define _METAL_METALFX_H_

#import <Foundation/Foundation.h>

#import <Metal/Metal.h>

METAL_DECLARATIONS_BEGIN

typedef NS_ENUM(NSInteger, MTLFXSpatialScalerColorProcessingMode) {
	MTLFXSpatialScalerColorProcessingModePerceptual = 0,
	MTLFXSpatialScalerColorProcessingModeLinear = 1,
	MTLFXSpatialScalerColorProcessingModeHDR = 2,
};

@protocol MTL4Compiler;
@protocol MTL4FXFrameInterpolator;
@protocol MTL4FXSpatialScaler;
@protocol MTL4FXTemporalDenoisedScaler;
@protocol MTL4FXTemporalScaler;
@protocol MTLDevice;
@protocol MTLFXFrameInterpolatableScaler;
@protocol MTLFXFrameInterpolator;
@protocol MTLFXSpatialScaler;
@protocol MTLFXTemporalDenoisedScaler;
@protocol MTLFXTemporalScaler;
@class MTLFXFrameInterpolatorDescriptor;
@class MTLFXSpatialScalerDescriptor;
@class MTLFXTemporalDenoisedScalerDescriptor;
@class MTLFXTemporalScalerDescriptor;

MTL_EXPORT
@interface MTLFXFrameInterpolatorDescriptor : NSObject <NSCopying>

@property(nonatomic) MTLPixelFormat colorTextureFormat;
@property(nonatomic) MTLPixelFormat depthTextureFormat;
@property(nonatomic) NSUInteger inputHeight;
@property(nonatomic) NSUInteger inputWidth;
@property(nonatomic) MTLPixelFormat motionTextureFormat;
@property(nonatomic) NSUInteger outputHeight;
@property(nonatomic) MTLPixelFormat outputTextureFormat;
@property(nonatomic) NSUInteger outputWidth;
@property(nonatomic, retain) id<MTLFXFrameInterpolatableScaler> _Nullable scaler;
@property(nonatomic, setter=setUITextureFormat:) MTLPixelFormat uiTextureFormat;
+ (BOOL)supportsDevice: (id<MTLDevice>)device;
+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device;
- (nullable id<MTLFXFrameInterpolator>)newFrameInterpolatorWithDevice: (id<MTLDevice>)device;
- (nullable id<MTL4FXFrameInterpolator>)newFrameInterpolatorWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler;

@end

MTL_EXPORT
@interface MTLFXSpatialScalerDescriptor : NSObject <NSCopying>

@property(nonatomic) MTLFXSpatialScalerColorProcessingMode colorProcessingMode;
@property(nonatomic) MTLPixelFormat colorTextureFormat;
@property(nonatomic) NSUInteger inputHeight;
@property(nonatomic) NSUInteger inputWidth;
@property(nonatomic) NSUInteger outputHeight;
@property(nonatomic) MTLPixelFormat outputTextureFormat;
@property(nonatomic) NSUInteger outputWidth;
+ (BOOL)supportsDevice: (id<MTLDevice>)device;
+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device;
- (nullable id<MTLFXSpatialScaler>)newSpatialScalerWithDevice: (id<MTLDevice>)device;
- (nullable id<MTL4FXSpatialScaler>)newSpatialScalerWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler;

@end

MTL_EXPORT
@interface MTLFXTemporalDenoisedScalerDescriptor : NSObject <NSCopying>

@property(nonatomic, getter=isAutoExposureEnabled) BOOL autoExposureEnabled;
@property(nonatomic) MTLPixelFormat colorTextureFormat;
@property(nonatomic, getter=isDenoiseStrengthMaskTextureEnabled) BOOL denoiseStrengthMaskTextureEnabled;
@property(nonatomic) MTLPixelFormat denoiseStrengthMaskTextureFormat;
@property(nonatomic) MTLPixelFormat depthTextureFormat;
@property(nonatomic) MTLPixelFormat diffuseAlbedoTextureFormat;
@property(nonatomic) NSUInteger inputHeight;
@property(nonatomic) NSUInteger inputWidth;
@property(nonatomic) MTLPixelFormat motionTextureFormat;
@property(nonatomic) MTLPixelFormat normalTextureFormat;
@property(nonatomic) NSUInteger outputHeight;
@property(nonatomic) MTLPixelFormat outputTextureFormat;
@property(nonatomic) NSUInteger outputWidth;
@property(nonatomic, getter=isReactiveMaskTextureEnabled) BOOL reactiveMaskTextureEnabled;
@property(nonatomic) MTLPixelFormat reactiveMaskTextureFormat;
@property(nonatomic) BOOL requiresSynchronousInitialization;
@property(nonatomic) MTLPixelFormat roughnessTextureFormat;
@property(nonatomic) MTLPixelFormat specularAlbedoTextureFormat;
@property(nonatomic, getter=isSpecularHitDistanceTextureEnabled) BOOL specularHitDistanceTextureEnabled;
@property(nonatomic) MTLPixelFormat specularHitDistanceTextureFormat;
@property(nonatomic, getter=isTransparencyOverlayTextureEnabled) BOOL transparencyOverlayTextureEnabled;
@property(nonatomic) MTLPixelFormat transparencyOverlayTextureFormat;
+ (BOOL)supportsDevice: (id<MTLDevice>)device;
+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device;
+ (float)supportedInputContentMinScaleForDevice: (id<MTLDevice>)device;
+ (float)supportedInputContentMaxScaleForDevice: (id<MTLDevice>)device;
- (nullable id<MTLFXTemporalDenoisedScaler>)newTemporalDenoisedScalerWithDevice: (id<MTLDevice>)device;
- (nullable id<MTL4FXTemporalDenoisedScaler>)newTemporalDenoisedScalerWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler;

@end

MTL_EXPORT
@interface MTLFXTemporalScalerDescriptor : NSObject <NSCopying>

@property(nonatomic, getter=isAutoExposureEnabled) BOOL autoExposureEnabled;
@property(nonatomic) MTLPixelFormat colorTextureFormat;
@property(nonatomic) MTLPixelFormat depthTextureFormat;
@property(nonatomic) float inputContentMaxScale;
@property(nonatomic) float inputContentMinScale;
@property(nonatomic, getter=isInputContentPropertiesEnabled) BOOL inputContentPropertiesEnabled;
@property(nonatomic) NSUInteger inputHeight;
@property(nonatomic) NSUInteger inputWidth;
@property(nonatomic) MTLPixelFormat motionTextureFormat;
@property(nonatomic) NSUInteger outputHeight;
@property(nonatomic) MTLPixelFormat outputTextureFormat;
@property(nonatomic) NSUInteger outputWidth;
@property(nonatomic, getter=isReactiveMaskTextureEnabled) BOOL reactiveMaskTextureEnabled;
@property(nonatomic) MTLPixelFormat reactiveMaskTextureFormat;
@property(nonatomic) BOOL requiresSynchronousInitialization;
+ (BOOL)supportsDevice: (id<MTLDevice>)device;
+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device;
+ (float)supportedInputContentMinScaleForDevice: (id<MTLDevice>)device;
+ (float)supportedInputContentMaxScaleForDevice: (id<MTLDevice>)device;
- (nullable id<MTLFXTemporalScaler>)newTemporalScalerWithDevice: (id<MTLDevice>)device;
- (nullable id<MTL4FXTemporalScaler>)newTemporalScalerWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler;

@end

METAL_DECLARATIONS_END

#endif // _METAL_METALFX_H_
