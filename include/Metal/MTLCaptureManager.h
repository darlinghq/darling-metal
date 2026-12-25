// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLCAPTUREMANAGER_H_
#define _METAL_MTLCAPTUREMANAGER_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>

METAL_DECLARATIONS_BEGIN

typedef NS_ENUM(NSInteger, MTLCaptureDestination) {
	MTLCaptureDestinationDeveloperTools = 1,
	MTLCaptureDestinationGPUTraceDocument = 2,
};

typedef NS_ENUM(NSInteger, MTLCaptureError) {
	MTLCaptureErrorNotSupported = 1,
	MTLCaptureErrorAlreadyCapturing = 2,
	MTLCaptureErrorInvalidDescriptor = 3,
};

MTL_EXTERN NSErrorDomain const MTLCaptureErrorDomain;

/**
 * Says what to capture and where to put it.
 *
 * A stored value is returned unchanged, so the descriptor itself is honest.
 * What consumes it is not: there is no capture engine, no trace format writer
 * and nowhere to deliver a GPU trace document, so
 * -[MTLCaptureManager startCaptureWithDescriptor:error:] answers NO with a
 * specific error rather than reporting a capture that never began.
 */
@protocol MTLDevice;
@protocol MTLCommandQueue;
@protocol MTL4CommandQueue;

/** A named stretch of work that a capture tool could be asked to record. */
@protocol MTLCaptureScope <NSObject>

- (void)beginScope;
- (void)endScope;

@property(nullable, copy, atomic) NSString* label;
@property(nonnull, readonly, nonatomic) id<MTLDevice> device;
@property(nullable, readonly, nonatomic) id<MTLCommandQueue> commandQueue;
@property(nullable, readonly, nonatomic) id<MTL4CommandQueue> mtl4CommandQueue;

@end

MTL_EXPORT
@interface MTLCaptureDescriptor : NSObject <NSCopying>
{
	// declared here because the 32-bit runtime cannot add instance variables in the implementation
@private
	id _captureObject;
	MTLCaptureDestination _destination;
	NSURL* _outputURL;
}

@property(nullable, nonatomic, retain) id captureObject;
@property(nonatomic) MTLCaptureDestination destination;
@property(nullable, nonatomic, copy) NSURL* outputURL;

@end

MTL_EXPORT
@interface MTLCaptureManager : NSObject
{
	// declared here because the 32-bit runtime cannot add instance variables in the implementation
@private
	BOOL _isCapturing;
	id _defaultCaptureScope;
}

+ (MTLCaptureManager*)sharedCaptureManager;

@property(readonly) BOOL isCapturing;
@property(nullable, readwrite, retain) id<MTLCaptureScope> defaultCaptureScope;

- (id<MTLCaptureScope>)newCaptureScopeWithDevice: (id<MTLDevice>)device;
- (id<MTLCaptureScope>)newCaptureScopeWithCommandQueue: (id<MTLCommandQueue>)commandQueue;
- (id<MTLCaptureScope>)newCaptureScopeWithMTL4CommandQueue: (id<MTL4CommandQueue>)commandQueue;
- (BOOL)supportsDestination: (MTLCaptureDestination)destination;
- (void)startCaptureWithDevice: (id<MTLDevice>)device;
- (void)startCaptureWithCommandQueue: (id<MTLCommandQueue>)commandQueue;
- (void)startCaptureWithScope: (id<MTLCaptureScope>)captureScope;

- (BOOL)startCaptureWithDescriptor: (MTLCaptureDescriptor*)descriptor error: (NSError**)error;
- (void)stopCapture;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLCAPTUREMANAGER_H_
