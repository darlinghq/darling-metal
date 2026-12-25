// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalFX/MetalFX.h>

#if __LP64__

@implementation MTLFXFrameInterpolatorDescriptor

@synthesize colorTextureFormat = _colorTextureFormat;
@synthesize depthTextureFormat = _depthTextureFormat;
@synthesize inputHeight = _inputHeight;
@synthesize inputWidth = _inputWidth;
@synthesize motionTextureFormat = _motionTextureFormat;
@synthesize outputHeight = _outputHeight;
@synthesize outputTextureFormat = _outputTextureFormat;
@synthesize outputWidth = _outputWidth;
@synthesize scaler = _scaler;
@synthesize uiTextureFormat = _uiTextureFormat;

- (void)dealloc
{
	[_scaler release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLFXFrameInterpolatorDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.colorTextureFormat = _colorTextureFormat;
	copy.depthTextureFormat = _depthTextureFormat;
	copy.inputHeight = _inputHeight;
	copy.inputWidth = _inputWidth;
	copy.motionTextureFormat = _motionTextureFormat;
	copy.outputHeight = _outputHeight;
	copy.outputTextureFormat = _outputTextureFormat;
	copy.outputWidth = _outputWidth;
	copy.scaler = _scaler;
	[copy setUITextureFormat: _uiTextureFormat];
	return copy;
}

+ (BOOL)supportsDevice: (id<MTLDevice>)device
{
	return NO;
}

+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device
{
	return NO;
}

- (id<MTLFXFrameInterpolator>)newFrameInterpolatorWithDevice: (id<MTLDevice>)device
{
	return nil;
}

- (id<MTL4FXFrameInterpolator>)newFrameInterpolatorWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler
{
	return nil;
}

@end

@implementation MTLFXSpatialScalerDescriptor

@synthesize colorProcessingMode = _colorProcessingMode;
@synthesize colorTextureFormat = _colorTextureFormat;
@synthesize inputHeight = _inputHeight;
@synthesize inputWidth = _inputWidth;
@synthesize outputHeight = _outputHeight;
@synthesize outputTextureFormat = _outputTextureFormat;
@synthesize outputWidth = _outputWidth;

- (id)copyWithZone: (NSZone*)zone
{
	MTLFXSpatialScalerDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.colorProcessingMode = _colorProcessingMode;
	copy.colorTextureFormat = _colorTextureFormat;
	copy.inputHeight = _inputHeight;
	copy.inputWidth = _inputWidth;
	copy.outputHeight = _outputHeight;
	copy.outputTextureFormat = _outputTextureFormat;
	copy.outputWidth = _outputWidth;
	return copy;
}

+ (BOOL)supportsDevice: (id<MTLDevice>)device
{
	return NO;
}

+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device
{
	return NO;
}

- (id<MTLFXSpatialScaler>)newSpatialScalerWithDevice: (id<MTLDevice>)device
{
	return nil;
}

- (id<MTL4FXSpatialScaler>)newSpatialScalerWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler
{
	return nil;
}

@end

@implementation MTLFXTemporalDenoisedScalerDescriptor

@synthesize autoExposureEnabled = _autoExposureEnabled;
@synthesize colorTextureFormat = _colorTextureFormat;
@synthesize denoiseStrengthMaskTextureEnabled = _denoiseStrengthMaskTextureEnabled;
@synthesize denoiseStrengthMaskTextureFormat = _denoiseStrengthMaskTextureFormat;
@synthesize depthTextureFormat = _depthTextureFormat;
@synthesize diffuseAlbedoTextureFormat = _diffuseAlbedoTextureFormat;
@synthesize inputHeight = _inputHeight;
@synthesize inputWidth = _inputWidth;
@synthesize motionTextureFormat = _motionTextureFormat;
@synthesize normalTextureFormat = _normalTextureFormat;
@synthesize outputHeight = _outputHeight;
@synthesize outputTextureFormat = _outputTextureFormat;
@synthesize outputWidth = _outputWidth;
@synthesize reactiveMaskTextureEnabled = _reactiveMaskTextureEnabled;
@synthesize reactiveMaskTextureFormat = _reactiveMaskTextureFormat;
@synthesize requiresSynchronousInitialization = _requiresSynchronousInitialization;
@synthesize roughnessTextureFormat = _roughnessTextureFormat;
@synthesize specularAlbedoTextureFormat = _specularAlbedoTextureFormat;
@synthesize specularHitDistanceTextureEnabled = _specularHitDistanceTextureEnabled;
@synthesize specularHitDistanceTextureFormat = _specularHitDistanceTextureFormat;
@synthesize transparencyOverlayTextureEnabled = _transparencyOverlayTextureEnabled;
@synthesize transparencyOverlayTextureFormat = _transparencyOverlayTextureFormat;

- (id)copyWithZone: (NSZone*)zone
{
	MTLFXTemporalDenoisedScalerDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.autoExposureEnabled = _autoExposureEnabled;
	copy.colorTextureFormat = _colorTextureFormat;
	copy.denoiseStrengthMaskTextureEnabled = _denoiseStrengthMaskTextureEnabled;
	copy.denoiseStrengthMaskTextureFormat = _denoiseStrengthMaskTextureFormat;
	copy.depthTextureFormat = _depthTextureFormat;
	copy.diffuseAlbedoTextureFormat = _diffuseAlbedoTextureFormat;
	copy.inputHeight = _inputHeight;
	copy.inputWidth = _inputWidth;
	copy.motionTextureFormat = _motionTextureFormat;
	copy.normalTextureFormat = _normalTextureFormat;
	copy.outputHeight = _outputHeight;
	copy.outputTextureFormat = _outputTextureFormat;
	copy.outputWidth = _outputWidth;
	copy.reactiveMaskTextureEnabled = _reactiveMaskTextureEnabled;
	copy.reactiveMaskTextureFormat = _reactiveMaskTextureFormat;
	copy.requiresSynchronousInitialization = _requiresSynchronousInitialization;
	copy.roughnessTextureFormat = _roughnessTextureFormat;
	copy.specularAlbedoTextureFormat = _specularAlbedoTextureFormat;
	copy.specularHitDistanceTextureEnabled = _specularHitDistanceTextureEnabled;
	copy.specularHitDistanceTextureFormat = _specularHitDistanceTextureFormat;
	copy.transparencyOverlayTextureEnabled = _transparencyOverlayTextureEnabled;
	copy.transparencyOverlayTextureFormat = _transparencyOverlayTextureFormat;
	return copy;
}

+ (BOOL)supportsDevice: (id<MTLDevice>)device
{
	return NO;
}

+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device
{
	return NO;
}

+ (float)supportedInputContentMinScaleForDevice: (id<MTLDevice>)device
{
	return 1.0f;
}

+ (float)supportedInputContentMaxScaleForDevice: (id<MTLDevice>)device
{
	return 1.0f;
}

- (id<MTLFXTemporalDenoisedScaler>)newTemporalDenoisedScalerWithDevice: (id<MTLDevice>)device
{
	return nil;
}

- (id<MTL4FXTemporalDenoisedScaler>)newTemporalDenoisedScalerWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler
{
	return nil;
}

@end

@implementation MTLFXTemporalScalerDescriptor

@synthesize autoExposureEnabled = _autoExposureEnabled;
@synthesize colorTextureFormat = _colorTextureFormat;
@synthesize depthTextureFormat = _depthTextureFormat;
@synthesize inputContentMaxScale = _inputContentMaxScale;
@synthesize inputContentMinScale = _inputContentMinScale;
@synthesize inputContentPropertiesEnabled = _inputContentPropertiesEnabled;
@synthesize inputHeight = _inputHeight;
@synthesize inputWidth = _inputWidth;
@synthesize motionTextureFormat = _motionTextureFormat;
@synthesize outputHeight = _outputHeight;
@synthesize outputTextureFormat = _outputTextureFormat;
@synthesize outputWidth = _outputWidth;
@synthesize reactiveMaskTextureEnabled = _reactiveMaskTextureEnabled;
@synthesize reactiveMaskTextureFormat = _reactiveMaskTextureFormat;
@synthesize requiresSynchronousInitialization = _requiresSynchronousInitialization;

- (id)copyWithZone: (NSZone*)zone
{
	MTLFXTemporalScalerDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.autoExposureEnabled = _autoExposureEnabled;
	copy.colorTextureFormat = _colorTextureFormat;
	copy.depthTextureFormat = _depthTextureFormat;
	copy.inputContentMaxScale = _inputContentMaxScale;
	copy.inputContentMinScale = _inputContentMinScale;
	copy.inputContentPropertiesEnabled = _inputContentPropertiesEnabled;
	copy.inputHeight = _inputHeight;
	copy.inputWidth = _inputWidth;
	copy.motionTextureFormat = _motionTextureFormat;
	copy.outputHeight = _outputHeight;
	copy.outputTextureFormat = _outputTextureFormat;
	copy.outputWidth = _outputWidth;
	copy.reactiveMaskTextureEnabled = _reactiveMaskTextureEnabled;
	copy.reactiveMaskTextureFormat = _reactiveMaskTextureFormat;
	copy.requiresSynchronousInitialization = _requiresSynchronousInitialization;
	return copy;
}

+ (BOOL)supportsDevice: (id<MTLDevice>)device
{
	return NO;
}

+ (BOOL)supportsMetal4FX: (id<MTLDevice>)device
{
	return NO;
}

+ (float)supportedInputContentMinScaleForDevice: (id<MTLDevice>)device
{
	return 1.0f;
}

+ (float)supportedInputContentMaxScaleForDevice: (id<MTLDevice>)device
{
	return 1.0f;
}

- (id<MTLFXTemporalScaler>)newTemporalScalerWithDevice: (id<MTLDevice>)device
{
	return nil;
}

- (id<MTL4FXTemporalScaler>)newTemporalScalerWithDevice: (id<MTLDevice>)device compiler: (id<MTL4Compiler>)compiler
{
	return nil;
}

@end

#endif // __LP64__
