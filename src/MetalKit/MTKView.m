// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalKit/MTKView.h>
#import <Metal/stubs.h>
#import <Foundation/NSObjectInternal.h>

@implementation MTKView

#if DARLING_METAL_ENABLED

{
	id<MTKViewDelegate> _delegate;
	NSInteger _preferredFramesPerSecond;
	BOOL _paused;
	BOOL _enableSetNeedsDisplay;
	id<CAMetalDrawable> _currentDrawable;
	NSTimer* _frameTimer;
	id<MTLTexture> _depthStencilTexture;
	// the last drawable size the delegate was told about
	CGSize _reportedDrawableSize;
	id<MTLTexture> _multisampleColorTexture;
	id<MTLResidencySet> _residencySet;
}

//
// properties
//

@synthesize autoResizeDrawable = _autoResizeDrawable;
@synthesize clearColor = _clearColor;
@synthesize depthStencilPixelFormat = _depthStencilPixelFormat;
@synthesize depthStencilAttachmentTextureUsage = _depthStencilAttachmentTextureUsage;
@synthesize depthStencilStorageMode = _depthStencilStorageMode;
@synthesize clearDepth = _clearDepth;
@synthesize clearStencil = _clearStencil;
@synthesize sampleCount = _sampleCount;
@synthesize multisampleColorAttachmentTextureUsage = _multisampleColorAttachmentTextureUsage;
@synthesize preferredFramesPerSecond = _preferredFramesPerSecond;
@synthesize paused = _paused;
@synthesize enableSetNeedsDisplay = _enableSetNeedsDisplay;

- (id<MTKViewDelegate>)delegate
{
	return objc_loadWeak(&_delegate);
}

- (void)setDelegate: (id<MTKViewDelegate>)delegate
{
	objc_storeWeak(&_delegate, delegate);
}

// The layer that holds the view's state. A view decoded from a nib has none until something asks for it, and the
// properties that live in the layer (pixel format, device, drawable size) have to keep what they are given before that.
- (CAMetalLayer*)_metalLayer
{
#if !DARLING_IOSSUPPORT
	if (self.layer == nil) {
		// a nib's archive of the view says it has no layer, whatever the initializers asked for
		self.wantsLayer = NO;
		self.wantsLayer = YES;
	}
#endif
	return (CAMetalLayer*)self.layer;
}

- (id<MTLDevice>)device
{
	return [self _metalLayer].device;
}

- (void)setDevice: (id<MTLDevice>)device
{
	[_residencySet release];
	_residencySet = nil;

	[self _metalLayer].device = device;
}

- (id<MTLDevice>)preferredDevice
{
	return [self _metalLayer].preferredDevice;
}

- (MTLPixelFormat)colorPixelFormat
{
	return [self _metalLayer].pixelFormat;
}

- (void)setColorPixelFormat: (MTLPixelFormat)colorPixelFormat
{
	[self _metalLayer].pixelFormat = colorPixelFormat;
}

- (CGColorSpaceRef)colorspace
{
	return [self _metalLayer].colorspace;
}

- (void)setColorspace: (CGColorSpaceRef)colorspace
{
	[self _metalLayer].colorspace = colorspace;
}

- (BOOL)framebufferOnly
{
	return [self _metalLayer].framebufferOnly;
}

- (void)setFramebufferOnly: (BOOL)framebufferOnly
{
	[self _metalLayer].framebufferOnly = framebufferOnly;
}

- (CGSize)drawableSize
{
	return [self _metalLayer].drawableSize;
}

- (void)setDrawableSize: (CGSize)drawableSize
{
	_reportedDrawableSize = drawableSize;
	[self _metalLayer].drawableSize = drawableSize;
	[_delegate mtkView: self drawableSizeWillChange: drawableSize];
}

- (CGSize)preferredDrawableSize
{
#if DARLING_IOSSUPPORT
	CGFloat scale = self.contentScaleFactor;
#else
	CGFloat scale = self.window ? self.window.backingScaleFactor : [NSScreen mainScreen].backingScaleFactor;
#endif
	if (scale <= 0) {
		scale = 1;
	}
	return CGSizeMake(self.bounds.size.width * scale, self.bounds.size.height * scale);
}

// there is no Metal 4 queue to render such a pass with
- (MTL4RenderPassDescriptor*)currentMTL4RenderPassDescriptor
{
	return nil;
}

// The drawables need no residency calls here, so the set has nothing in it; an application adds it to
// its queue as it would the real one.
- (id<MTLResidencySet>)residencySet
{
	if (_residencySet == nil && self.device != nil) {
		MTLResidencySetDescriptor* descriptor = [[MTLResidencySetDescriptor new] autorelease];
		_residencySet = [self.device newResidencySetWithDescriptor: descriptor error: NULL];
	}
	return _residencySet;
}

- (MTLRenderPassDescriptor*)currentRenderPassDescriptor
{
	id<MTLDevice> device = self.device;

	if (!device) {
		return nil;
	}

	id<CAMetalDrawable> drawable = self.currentDrawable;

	if (!drawable) {
		return nil;
	}

	[self _updateAttachmentsForDrawable: drawable];

	MTLRenderPassDescriptor* desc = [MTLRenderPassDescriptor renderPassDescriptor];

	if (_multisampleColorTexture != nil) {
		// the scene is drawn into the multisample texture and resolved into the drawable
		desc.colorAttachments[0].texture = _multisampleColorTexture;
		desc.colorAttachments[0].resolveTexture = drawable.texture;
		desc.colorAttachments[0].storeAction = MTLStoreActionMultisampleResolve;
	} else {
		desc.colorAttachments[0].texture = drawable.texture;
		desc.colorAttachments[0].storeAction = MTLStoreActionStore;
	}
	desc.colorAttachments[0].clearColor = _clearColor;
	desc.colorAttachments[0].loadAction = MTLLoadActionClear;

	if (_depthStencilTexture != nil) {
		const MTLPixelFormat format = _depthStencilPixelFormat;
		if (format != MTLPixelFormatStencil8) {
			desc.depthAttachment.texture = _depthStencilTexture;
			desc.depthAttachment.clearDepth = _clearDepth;
			desc.depthAttachment.loadAction = MTLLoadActionClear;
			desc.depthAttachment.storeAction = MTLStoreActionDontCare;
		}
		if (format == MTLPixelFormatStencil8 || format == MTLPixelFormatDepth32Float_Stencil8 || format == MTLPixelFormatDepth24Unorm_Stencil8 ||
		    format == MTLPixelFormatX32_Stencil8 || format == MTLPixelFormatX24_Stencil8) {
			desc.stencilAttachment.texture = _depthStencilTexture;
			desc.stencilAttachment.clearStencil = _clearStencil;
			desc.stencilAttachment.loadAction = MTLLoadActionClear;
			desc.stencilAttachment.storeAction = MTLStoreActionDontCare;
		}
	}

	return desc;
}

// The depth and stencil texture, and the multisample color texture, follow the drawable: they are made when the view
// asks for them and made again when the size, a pixel format, the sample count or the usage and storage options change.
- (id<MTLTexture>)_attachmentTextureWithFormat: (MTLPixelFormat)format
                                         width: (NSUInteger)width
                                        height: (NSUInteger)height
                                         usage: (MTLTextureUsage)usage
                                   storageMode: (MTLStorageMode)storageMode
                                      previous: (id<MTLTexture>)previous
{
	if (previous != nil && previous.pixelFormat == format && previous.width == width && previous.height == height &&
	    previous.usage == usage && previous.storageMode == storageMode && previous.sampleCount == _sampleCount) {
		return previous;
	}
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: format width: width height: height mipmapped: NO];
	descriptor.usage = usage;
	descriptor.storageMode = storageMode;
	if (_sampleCount > 1) {
		descriptor.textureType = MTLTextureType2DMultisample;
		descriptor.sampleCount = _sampleCount;
	}
	return [self.device newTextureWithDescriptor: descriptor];
}

- (void)_updateAttachmentsForDrawable: (id<CAMetalDrawable>)drawable
{
	const NSUInteger width = drawable.texture.width;
	const NSUInteger height = drawable.texture.height;

	if (_depthStencilPixelFormat != MTLPixelFormatInvalid) {
		id<MTLTexture> texture = [self _attachmentTextureWithFormat: _depthStencilPixelFormat width: width height: height
		                                                      usage: _depthStencilAttachmentTextureUsage
		                                                storageMode: _depthStencilStorageMode previous: _depthStencilTexture];
		if (texture != _depthStencilTexture) {
			[_depthStencilTexture release];
			_depthStencilTexture = texture;
		}
	} else {
		[_depthStencilTexture release];
		_depthStencilTexture = nil;
	}

	if (_sampleCount > 1) {
		id<MTLTexture> texture = [self _attachmentTextureWithFormat: drawable.texture.pixelFormat width: width height: height
		                                                      usage: _multisampleColorAttachmentTextureUsage
		                                                storageMode: MTLStorageModePrivate previous: _multisampleColorTexture];
		if (texture != _multisampleColorTexture) {
			[_multisampleColorTexture release];
			_multisampleColorTexture = texture;
		}
	} else {
		[_multisampleColorTexture release];
		_multisampleColorTexture = nil;
	}
}

- (id<CAMetalDrawable>)currentDrawable
{
	if (!_currentDrawable) {
		_currentDrawable = [[[self _metalLayer] nextDrawable] retain];
	}
	return _currentDrawable;
}

- (id<MTLTexture>)depthStencilTexture
{
	if (self.device != nil && self.currentDrawable != nil) {
		[self _updateAttachmentsForDrawable: self.currentDrawable];
	}
	return _depthStencilTexture;
}

- (id<MTLTexture>)multisampleColorTexture
{
	if (self.device != nil && self.currentDrawable != nil) {
		[self _updateAttachmentsForDrawable: self.currentDrawable];
	}
	return _multisampleColorTexture;
}

// use the synthesized `preferredFramesPerSecond` getter

- (void)setPreferredFramesPerSecond: (NSInteger)preferredFramesPerSecond
{
	if (preferredFramesPerSecond > 60) {
		preferredFramesPerSecond = 60;
	}

	if (preferredFramesPerSecond < 1) {
		preferredFramesPerSecond = 1;
	}

	if (preferredFramesPerSecond == _preferredFramesPerSecond) {
		return;
	}

	_preferredFramesPerSecond = preferredFramesPerSecond;

	[self _resetTimer];
}

// use the synthesized `paused` getter

- (void)setPaused: (BOOL)paused
{
	if (paused == _paused) {
		return;
	}

	_paused = paused;

	[self _resetTimer];
}

// use the synthesized `enableSetNeedsDisplay` getter

- (void)setEnableSetNeedsDisplay: (BOOL)enableSetNeedsDisplay
{
	if (enableSetNeedsDisplay == _enableSetNeedsDisplay) {
		return;
	}

	_enableSetNeedsDisplay = enableSetNeedsDisplay;

	[self _resetTimer];
}

- (BOOL)presentsWithTransaction
{
	return [self _metalLayer].presentsWithTransaction;
}

- (void)setPresentsWithTransaction: (BOOL)presentsWithTransaction
{
	[self _metalLayer].presentsWithTransaction = presentsWithTransaction;
}

//
// methods
//

- (void)_initCommon
{
	_autoResizeDrawable = YES;
	_clearColor = MTLClearColorMake(0, 0, 0, 1);
	_depthStencilPixelFormat = MTLPixelFormatInvalid;
	_depthStencilAttachmentTextureUsage = MTLTextureUsageRenderTarget;
	// Apple's default is Private for sample counts 1 and 4 (black-box probe P7, macOS 26.1)
	_depthStencilStorageMode = MTLStorageModePrivate;
	_clearDepth = 1;
	_clearStencil = 0;
	_sampleCount = 1;
	_multisampleColorAttachmentTextureUsage = MTLTextureUsageRenderTarget;
	_preferredFramesPerSecond = 60;
	_paused = NO;
	_enableSetNeedsDisplay = NO;

	[self _followSize];
	[self _resetTimer];
}

- (instancetype)initWithCoder: (NSCoder*)decoder
{
	// TODO: check if MTKView has any coding stuff of its own
	self = [super initWithCoder: decoder];
	if (self != nil) {
#if !DARLING_IOSSUPPORT
		// after the superclass, which restores the layer state the archive has (none, for a view of a nib)
		self.wantsLayer = YES;
#endif
		[self _initCommon];
	}
	return self;
}

- (instancetype)initWithFrame: (CGRect)frame
{
	self = [super initWithFrame: frame];
	if (self != nil) {
#if !DARLING_IOSSUPPORT
		// not before: until then the view has no frame and no alpha value to give the layer
		self.wantsLayer = YES;
#endif
		[self _initCommon];
	}
	return self;
}

- (instancetype)initWithFrame: (CGRect)frame
                       device: (id<MTLDevice>)device
{
	self = [super initWithFrame: frame];
	if (self != nil) {
#if !DARLING_IOSSUPPORT
		// not before: until then the view has no frame and no alpha value to give the layer
		self.wantsLayer = YES;
#endif
		self.device = device;
		[self _initCommon];
	}
	return self;
}

- (void)dealloc
{
	objc_storeWeak(&_delegate, nil);
	[_currentDrawable release];
	[_depthStencilTexture release];
	[_multisampleColorTexture release];
	[_residencySet release];
	[_frameTimer invalidate];
	[_frameTimer release];
	[super dealloc];
}

#if DARLING_IOSSUPPORT
+ (Class)layerClass
{
	return [CAMetalLayer class];
}
#else
- (CALayer*)makeBackingLayer
{
	return [CAMetalLayer layer];
}
#endif

- (void)draw
{
	[_currentDrawable release];
	_currentDrawable = [[[self _metalLayer] nextDrawable] retain];

	if ([self methodForSelector: @selector(drawRect:)] != [MTKView instanceMethodForSelector: @selector(drawRect:)]) {
		// a subclass has overridden this method; invoke it.
		[self drawRect: self.bounds];
	} else {
		// `drawRect:` has not been overridden; invoke the delegate's method.
		[_delegate drawInMTKView: self];
	}

	[_currentDrawable release];
	_currentDrawable = nil;
}

- (void)releaseDrawables
{
	[_depthStencilTexture release];
	_depthStencilTexture = nil;
	[_multisampleColorTexture release];
	_multisampleColorTexture = nil;
}

- (void)_resetTimer
{
	[_frameTimer invalidate];
	[_frameTimer release];
	_frameTimer = nil;

	if (_paused) {
		return;
	}

	_NSWeakRef* weakSelf = [[[_NSWeakRef alloc] initWithObject: self] autorelease];

	_frameTimer = [[NSTimer scheduledTimerWithTimeInterval: 1.0 / _preferredFramesPerSecond
	                                               repeats: YES
	                                                 block: ^(NSTimer* timer) {
		MTKView* me = weakSelf.object;
		[me draw];
	}] retain];
}

// FIXME: this is a lazy (and probably half-assed) implementation.
//        currently, subclassing an MTKView and implementing `drawRect:`
//        will result in the method always being invoked after `setNeedsDisplay:`,
//        regardless of whether or not `enableSetNeedsDisplay` is set.
//
//        we need to check what the official behavior regarding this method
//        is with subclasses: we need to check whether `drawRect:` is always
//        invoked from `setNeedsDisplay:` or if setting `enableSetNeedsDisplay`
//        to NO will prevent the subclass' `drawRect:` from being invoked due
//        to `setNeedsDisplay`.
//
//        the reason i didn't go ahead and do what sounds like the right behavior
//        right now is because that would requiring overridding various display-related
//        methods, not just `setNeedsDisplay`.
#if DARLING_IOSSUPPORT
// A UIView draws when its layer is displayed. -drawRect: stays UIView's, so that -draw can tell whether a subclass
// overrides it.
- (void)displayLayer: (CALayer*)layer
{
	if (!_paused || !_enableSetNeedsDisplay) {
		return;
	}
	[self draw];
}
#else
- (void)drawRect: (NSRect)rect
{
	// if we're not paused, we only redraw when the timer fires.
	// if we're not supposed to respond to setNeedsDisplay, we only redraw via manual calls of `draw`.
	if (!_paused || !_enableSetNeedsDisplay) {
		return;
	}
	[self draw];
}
#endif

// The drawable follows the size of the view whichever way the size changes: -setFrame: (which sends -setFrameSize:),
// -setFrameSize: itself, which is what a superview's autoresizing and a window's resize call, and the bounds. The delegate
// hears about a size that is new only.
- (void)_followSize
{
	CGSize size = self.preferredDrawableSize;
	if (_autoResizeDrawable && !CGSizeEqualToSize(size, _reportedDrawableSize)) {
		self.drawableSize = size;
	}
}

#if DARLING_IOSSUPPORT
- (void)setFrame: (CGRect)frame
{
	[super setFrame: frame];
	[self _followSize];
}

- (void)setBounds: (CGRect)bounds
{
	[super setBounds: bounds];
	[self _followSize];
}

// a superview's autoresizing and Auto Layout change the size without a setter
- (void)layoutSubviews
{
	[super layoutSubviews];
	[self _followSize];
}

- (void)setContentScaleFactor: (CGFloat)scale
{
	[super setContentScaleFactor: scale];
	[self _followSize];
}

- (void)didMoveToWindow
{
	[super didMoveToWindow];
	[self _followSize];
}
#else
- (void)setFrame: (CGRect)frame
{
	[super setFrame: frame];
	[self _followSize];
}

- (void)setFrameSize: (NSSize)size
{
	[super setFrameSize: size];
	[self _followSize];
}

- (void)setBounds: (NSRect)bounds
{
	[super setBounds: bounds];
	[self _followSize];
}

- (void)setBoundsSize: (NSSize)size
{
	[super setBoundsSize: size];
	[self _followSize];
}
#endif

- (void)setAutoResizeDrawable: (BOOL)autoResizeDrawable
{
	_autoResizeDrawable = autoResizeDrawable;
	[self _followSize];
}

#if !DARLING_IOSSUPPORT
- (void)viewDidMoveToWindow
{
	[super viewDidMoveToWindow];
	[self _followSize];
}

- (void)viewDidChangeBackingProperties
{
	[super viewDidChangeBackingProperties];
	[self _followSize];
}
#endif

#else

@dynamic delegate;
@dynamic device;
@dynamic preferredDevice;
@dynamic colorPixelFormat;
@dynamic colorspace;
@dynamic framebufferOnly;
@dynamic drawableSize;
@dynamic preferredDrawableSize;
@dynamic autoResizeDrawable;
@dynamic clearColor;
@dynamic depthStencilPixelFormat;
@dynamic depthStencilAttachmentTextureUsage;
@dynamic clearDepth;
@dynamic clearStencil;
@dynamic sampleCount;
@dynamic multisampleColorAttachmentTextureUsage;
@dynamic currentRenderPassDescriptor;
@dynamic currentDrawable;
@dynamic depthStencilTexture;
@dynamic multisampleColorTexture;
@dynamic preferredFramesPerSecond;
@dynamic paused;
@dynamic enableSetNeedsDisplay;
@dynamic presentsWithTransaction;
@dynamic depthStencilStorageMode;

MTL_UNSUPPORTED_CLASS

#endif

@end
