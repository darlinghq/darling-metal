// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLCaptureManager.h>
#import <Foundation/NSMethodSignature.h>
#import <Foundation/NSInvocation.h>
#import <Metal/MTLCommandQueue.h>
#import <Metal/stubs.h>

MTL_EXTERN NSErrorDomain const MTLCaptureErrorDomain = @"MTLCaptureErrorDomain";

@implementation MTLCaptureDescriptor

@synthesize captureObject = _captureObject;
@synthesize destination = _destination;
@synthesize outputURL = _outputURL;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_destination = MTLCaptureDestinationDeveloperTools;
	}
	return self;
}

- (void)dealloc
{
	[_captureObject release];
	[_outputURL release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLCaptureDescriptor* copy = [[MTLCaptureDescriptor allocWithZone: zone] init];

	copy.captureObject = _captureObject;
	copy.destination = _destination;
	copy.outputURL = _outputURL;

	return copy;
}

@end

// A scope only marks where a capture would begin and end; with no capture engine it records nothing.
@interface MTLCaptureScopeInternal : NSObject <MTLCaptureScope> {
	NSString* _label;
	id<MTLDevice> _device;
	id<MTLCommandQueue> _commandQueue;
}
- (instancetype)initWithDevice: (id<MTLDevice>)device commandQueue: (id<MTLCommandQueue>)commandQueue;
@end

#if __LP64__
@implementation MTLCaptureScopeInternal

@synthesize label = _label;
@synthesize device = _device;
@synthesize commandQueue = _commandQueue;

- (instancetype)initWithDevice: (id<MTLDevice>)device commandQueue: (id<MTLCommandQueue>)commandQueue
{
	self = [super init];
	if (self != nil) {
		_device = [device retain];
		_commandQueue = [commandQueue retain];
	}
	return self;
}

- (void)dealloc
{
	[_label release];
	[_device release];
	[_commandQueue release];
	[super dealloc];
}

- (id<MTL4CommandQueue>)mtl4CommandQueue
{
	return nil;
}

- (void)beginScope
{
}

- (void)endScope
{
}

@end
#endif

@implementation MTLCaptureManager

@synthesize defaultCaptureScope = _defaultCaptureScope;

- (void)dealloc
{
	[_defaultCaptureScope release];
	[super dealloc];
}

- (id<MTLCaptureScope>)newCaptureScopeWithDevice: (id<MTLDevice>)device
{
#if __LP64__
	return [[MTLCaptureScopeInternal alloc] initWithDevice: device commandQueue: nil];
#else
	return nil;
#endif
}

- (id<MTLCaptureScope>)newCaptureScopeWithCommandQueue: (id<MTLCommandQueue>)commandQueue
{
#if __LP64__
	return [[MTLCaptureScopeInternal alloc] initWithDevice: commandQueue.device commandQueue: commandQueue];
#else
	return nil;
#endif
}

// there is no Metal 4 queue to make a scope for
- (id<MTLCaptureScope>)newCaptureScopeWithMTL4CommandQueue: (id<MTL4CommandQueue>)commandQueue
{
	return nil;
}

- (BOOL)supportsDestination: (MTLCaptureDestination)destination
{
	return NO;
}

// these three have no way to report failure; isCapturing stays NO
- (void)startCaptureWithDevice: (id<MTLDevice>)device
{
	NSLog(@"MTLCaptureManager: capture is not implemented");
}

- (void)startCaptureWithCommandQueue: (id<MTLCommandQueue>)commandQueue
{
	NSLog(@"MTLCaptureManager: capture is not implemented");
}

- (void)startCaptureWithScope: (id<MTLCaptureScope>)captureScope
{
	NSLog(@"MTLCaptureManager: capture is not implemented");
}

@synthesize isCapturing = _isCapturing;

+ (MTLCaptureManager*)sharedCaptureManager
{
	static MTLCaptureManager* shared = nil;
	static dispatch_once_t once;

	dispatch_once(&once, ^{
		shared = [[MTLCaptureManager alloc] init];
	});

	return shared;
}

- (BOOL)startCaptureWithDescriptor: (MTLCaptureDescriptor*)descriptor error: (NSError**)error
{
	// Capturing is refused rather than accepted and ignored. This method
	// previously had no signature at all and went through a void-signature
	// forwardInvocation, so the BOOL a caller read was whatever happened to be
	// in the return register: a caller that checked it could act on "capture
	// started" for a capture that never began. A descriptor that reports its
	// own values honestly is not much use if the thing that consumes it
	// answers arbitrarily, so the refusal is explicit.
	if (error) {
		*error = [NSError errorWithDomain: MTLCaptureErrorDomain
		                             code: MTLCaptureErrorNotSupported
		                         userInfo: [NSDictionary dictionaryWithObject:
			@"Metal capture is not implemented: there is no capture engine and no "
			@"trace format writer, so no capture can produce output."
		                             forKey: NSLocalizedDescriptionKey]];
	}

	return NO;
}

- (void)stopCapture
{
	// Nothing is ever capturing, so there is nothing to stop. Reporting that
	// would be an invention.
	NSLog(@"MTLCaptureManager: -stopCapture called, but no capture is running "
		@"because -startCaptureWithDescriptor:error: always refuses.");
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return MTLStubSignature(aSelector);
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
