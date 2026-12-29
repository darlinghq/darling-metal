// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalKit/MTKTextureLoader.h>
#include <stdlib.h>
#include <string.h>
#import <ModelIO/MDLTexture.h>
#include <simd/simd.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

const MTKTextureLoaderError MTKTextureLoaderErrorDomain = @"MTKTextureLoaderErrorDomain";
const MTKTextureLoaderError MTKTextureLoaderErrorKey = @"MTKTextureLoaderErrorKey";

const MTKTextureLoaderOption MTKTextureLoaderOptionAllocateMipmaps = @"MTKTextureLoaderOptionAllocateMipmaps";
const MTKTextureLoaderOption MTKTextureLoaderOptionGenerateMipmaps = @"MTKTextureLoaderOptionGenerateMipmaps";
const MTKTextureLoaderOption MTKTextureLoaderOptionSRGB = @"MTKTextureLoaderOptionSRGB";
const MTKTextureLoaderOption MTKTextureLoaderOptionTextureUsage = @"MTKTextureLoaderOptionTextureUsage";
const MTKTextureLoaderOption MTKTextureLoaderOptionTextureCPUCacheMode = @"MTKTextureLoaderOptionTextureCPUCacheMode";
const MTKTextureLoaderOption MTKTextureLoaderOptionTextureStorageMode = @"MTKTextureLoaderOptionTextureStorageMode";
const MTKTextureLoaderOption MTKTextureLoaderOptionCubeLayout = @"MTKTextureLoaderOptionCubeLayout";
const MTKTextureLoaderOption MTKTextureLoaderOptionLoadAsArray = @"MTKTextureLoaderOptionLoadAsArray";
const MTKTextureLoaderCubeLayout MTKTextureLoaderCubeLayoutVertical = @"MTKTextureLoaderCubeLayoutVertical";
const MTKTextureLoaderOption MTKTextureLoaderOptionOrigin = @"MTKTextureLoaderOptionOrigin";

const MTKTextureLoaderOrigin MTKTextureLoaderOriginTopLeft = @"MTKTextureLoaderOriginTopLeft";
const MTKTextureLoaderOrigin MTKTextureLoaderOriginBottomLeft = @"MTKTextureLoaderOriginBottomLeft";
const MTKTextureLoaderOrigin MTKTextureLoaderOriginFlippedVertically = @"MTKTextureLoaderOriginFlippedVertically";

static NSString* const kImageResourceExtensions[] = {
	@"png", @"jpg", @"jpeg", @"tiff", @"tif", @"bmp", @"gif",
};

static id MTKTextureLoaderFail(NSError** error, NSString* format, ...) {
	va_list args;
	va_start(args, format);
	NSString* description = [[[NSString alloc] initWithFormat: format arguments: args] autorelease];
	va_end(args);

	if (error) {
		*error = [NSError errorWithDomain: MTKTextureLoaderErrorDomain
		                             code: 0
		                         userInfo: @{
			NSLocalizedDescriptionKey: description,
			MTKTextureLoaderErrorKey: description,
		}];
	}
	return nil;
}

// The documentation says only that these loaders work asynchronously. GUESS: the work runs on the
// global default-priority queue, and so does the handler.
static dispatch_queue_t MTKTextureLoaderQueue(void) {
	return dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
}

// Runs a loader off the calling thread and then reports its outcome. The loaders return a
// texture the caller owns, so it is released once the handler has seen it.
static void MTKTextureLoaderLoadAsync(id<MTLTexture> (^load)(NSError** error), MTKTextureLoaderCallback completionHandler) {
	if (!completionHandler) {
		return;
	}
	dispatch_async(MTKTextureLoaderQueue(), ^{
		@autoreleasepool {
			NSError* error = nil;
			id<MTLTexture> texture = load(&error);
			completionHandler(texture, texture ? nil : error);
			[texture release];
		}
	});
}

// Loads every item in order. A failed item leaves an NSNull in its place. The callback pages say
// error is the first problem that occurred and nil when everything loaded; the synchronous page
// says only that which item the error belongs to is undefined, so reporting the first failed item
// is a choice made here (GUESS). The items are loaded one after the other (GUESS: the
// documentation does not say whether they may overlap).
static NSArray<id<MTLTexture>>* MTKTextureLoaderLoadAll(NSUInteger count, NSError** error, id<MTLTexture> (^load)(NSUInteger index, NSError** itemError)) {
	NSMutableArray* textures = [[NSMutableArray alloc] initWithCapacity: count];
	NSError* firstError = nil;

	for (NSUInteger i = 0; i < count; ++i) {
		@autoreleasepool {
			NSError* itemError = nil;
			id<MTLTexture> texture = load(i, &itemError);
			if (texture) {
				[textures addObject: texture];
				[texture release];
			} else {
				[textures addObject: [NSNull null]];
				if (!firstError) {
					// the error is autoreleased into this pass's pool, so keep it past the pool
					firstError = [itemError retain];
				}
			}
		}
	}

	if (error) {
		*error = [firstError autorelease];
	} else {
		[firstError release];
	}
	return textures;
}

static void MTKTextureLoaderLoadAllAsync(NSUInteger count, id<MTLTexture> (^load)(NSUInteger index, NSError** itemError), MTKTextureLoaderArrayCallback completionHandler) {
	if (!completionHandler) {
		return;
	}
	dispatch_async(MTKTextureLoaderQueue(), ^{
		@autoreleasepool {
			NSError* error = nil;
			NSArray<id<MTLTexture>>* textures = MTKTextureLoaderLoadAll(count, &error, load);
			completionHandler(textures, error);
			[textures release];
		}
	});
}


// Creates the texture of a descriptor and fills it, with upload called once for each slice of the texture (6 for a cube)
// to write the pixels of level 0 into the texture it is given. The CPU cannot write into private storage, so the
// pixels then go into a texture of shared storage, which a blit copies into the private one; the call waits for
// the blit. The levels are generated from level 0 when asked. Returns an owned texture, or nil and the error.
static id<MTLTexture> MTKTextureLoaderBuild(id<MTLDevice> device, MTLTextureDescriptor* descriptor, NSNumber* storageMode, BOOL generateMipmaps,
                                            NSError** error, void (^upload)(id<MTLTexture> target, NSUInteger slice)) {
	const BOOL privateStorage = storageMode != nil && storageMode.unsignedIntegerValue == MTLStorageModePrivate;
	if (storageMode != nil) {
		descriptor.storageMode = storageMode.unsignedIntegerValue;
	}
	const NSUInteger slices = descriptor.textureType == MTLTextureTypeCube ? 6 : 1;

	id<MTLTexture> texture = [device newTextureWithDescriptor: descriptor];
	if (!texture) {
		return MTKTextureLoaderFail(error, @"the device could not allocate a %lux%lu texture", (unsigned long)descriptor.width, (unsigned long)descriptor.height);
	}

	id<MTLTexture> staging = nil;
	if (privateStorage) {
		MTLTextureDescriptor* stagingDescriptor = [[descriptor copy] autorelease];
		stagingDescriptor.storageMode = MTLStorageModeShared;
		stagingDescriptor.mipmapLevelCount = 1;
		stagingDescriptor.usage = MTLTextureUsageShaderRead;
		staging = [device newTextureWithDescriptor: stagingDescriptor];
		if (!staging) {
			[texture release];
			return MTKTextureLoaderFail(error, @"the device could not allocate a staging texture of %lux%lu", (unsigned long)descriptor.width, (unsigned long)descriptor.height);
		}
	}

	id<MTLTexture> target = staging ?: texture;
	for (NSUInteger slice = 0; slice < slices; slice++) {
		upload(target, slice);
	}

	if (staging || generateMipmaps) {
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		if (staging) {
			for (NSUInteger slice = 0; slice < slices; slice++) {
				[blit copyFromTexture: staging
				          sourceSlice: slice
				          sourceLevel: 0
				         sourceOrigin: MTLOriginMake(0, 0, 0)
				           sourceSize: MTLSizeMake(descriptor.width, descriptor.height, 1)
				            toTexture: texture
				     destinationSlice: slice
				     destinationLevel: 0
				    destinationOrigin: MTLOriginMake(0, 0, 0)];
			}
		}
		if (generateMipmaps) {
			[blit generateMipmapsForTexture: texture];
		}
		[blit endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		const BOOL done = commands.status == MTLCommandBufferStatusCompleted;
		NSError* failure = commands.error;
		[queue release];
		[staging release];
		if (!done) {
			[texture release];
			return MTKTextureLoaderFail(error, @"the texture could not be filled or its mipmaps generated: %@", failure);
		}
	}
	return texture;
}

@implementation MTKTextureLoader

static char MTKTextureLoaderDeviceKey;

- (id<MTLDevice>)device
{
	return objc_getAssociatedObject(self, &MTKTextureLoaderDeviceKey);
}

- (instancetype)initWithDevice: (id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		// The loader's public ivar layout is also used by the fragile runtime.
		objc_setAssociatedObject(self, &MTKTextureLoaderDeviceKey, device, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	}
	return self;
}

- (id<MTLTexture>)newTextureWithCGImage: (CGImageRef)cgImage
                                options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                                  error: (NSError**)error
{
	if (!cgImage) {
		return MTKTextureLoaderFail(error, @"no image was given");
	}
	if (!self.device) {
		return MTKTextureLoaderFail(error, @"no Metal device is available to load the image");
	}

	for (MTKTextureLoaderOption key in @[
		MTKTextureLoaderOptionAllocateMipmaps,
		MTKTextureLoaderOptionGenerateMipmaps,
		MTKTextureLoaderOptionSRGB,
		MTKTextureLoaderOptionTextureUsage,
		MTKTextureLoaderOptionTextureCPUCacheMode,
		MTKTextureLoaderOptionTextureStorageMode,
		MTKTextureLoaderOptionLoadAsArray,
	]) {
		id value = options[key];
		if (value != nil && ![value isKindOfClass: [NSNumber class]]) {
			return MTKTextureLoaderFail(error, @"%@ must be an NSNumber, not a %@", key, [value class]);
		}
	}

	MTKTextureLoaderCubeLayout cubeLayout = options[MTKTextureLoaderOptionCubeLayout];
	if (cubeLayout != nil && ![cubeLayout isKindOfClass: [NSString class]]) {
		return MTKTextureLoaderFail(error, @"%@ must be an NSString, not a %@", MTKTextureLoaderOptionCubeLayout, [cubeLayout class]);
	}
	const BOOL cube = cubeLayout != nil;
	if (cube && ![cubeLayout isEqualToString: MTKTextureLoaderCubeLayoutVertical]) {
		return MTKTextureLoaderFail(error, @"unknown cube layout \"%@\"", cubeLayout);
	}
	if (cube && [options[MTKTextureLoaderOptionLoadAsArray] boolValue]) {
		return MTKTextureLoaderFail(error, @"%@ and %@ cannot be used together", MTKTextureLoaderOptionCubeLayout, MTKTextureLoaderOptionLoadAsArray);
	}

	BOOL flipVertically = NO;
	MTKTextureLoaderOrigin origin = options[MTKTextureLoaderOptionOrigin];
	if (origin != nil) {
		if (![origin isKindOfClass: [NSString class]]) {
			return MTKTextureLoaderFail(error, @"%@ must be an NSString, not a %@", MTKTextureLoaderOptionOrigin, [origin class]);
		}
		if ([origin isEqualToString: MTKTextureLoaderOriginBottomLeft] || [origin isEqualToString: MTKTextureLoaderOriginFlippedVertically]) {
			flipVertically = YES;
		} else if (![origin isEqualToString: MTKTextureLoaderOriginTopLeft]) {
			return MTKTextureLoaderFail(error, @"unknown texture origin \"%@\"", origin);
		}
	}

	size_t width = CGImageGetWidth(cgImage);
	size_t height = CGImageGetHeight(cgImage);

	if (width == 0 || height == 0) {
		return MTKTextureLoaderFail(error, @"the image is empty (%zux%zu)", width, height);
	}
	if (width > SIZE_MAX / 4 || height > SIZE_MAX / (4 * width)) {
		return MTKTextureLoaderFail(error, @"the image is too large to decode into a BGRA bitmap");
	}
	if (cube && (width > SIZE_MAX / 6 || height != width * 6)) {
		return MTKTextureLoaderFail(error, @"a vertical cube image must be six times as high as it is wide, not %zux%zu", width, height);
	}
	const size_t textureHeight = cube ? width : height;

	// BGRA premultiplied is the only 32-bit layout Onyx2D renders into natively, so ask for exactly
	// that and hand the bytes to Metal as BGRA8Unorm. note that this means every texture loaded
	// here has premultiplied alpha, whatever the source file used.
	//
	// Onyx2D does no color management either: the bytes it writes are the decoder's own samples,
	// and those are gamma encoded for the formats anyone loads textures from. so default to an
	// sRGB pixel format and let MTKTextureLoaderOptionSRGB opt out.
	BOOL srgb = YES;
	NSNumber* srgbOption = options[MTKTextureLoaderOptionSRGB];
	if (srgbOption != nil) {
		srgb = srgbOption.boolValue;
	}

	CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, colorSpace, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(colorSpace);

	if (!context) {
		return MTKTextureLoaderFail(error, @"could not create a %zux%zu BGRA bitmap for the image", width, height);
	}

	if (flipVertically && !cube) {
		CGContextTranslateCTM(context, 0, height);
		CGContextScaleCTM(context, 1, -1);
	}
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImage);

	void* pixels = CGBitmapContextGetData(context);
	size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context);

	if (!pixels) {
		CGContextRelease(context);
		return MTKTextureLoaderFail(error, @"the bitmap for the image has no backing store");
	}

	// An origin change flips each cube face, not the six-face strip. This keeps the face order fixed.
	if (flipVertically && cube) {
		void* temporaryRow = malloc(bytesPerRow);
		if (!temporaryRow) {
			CGContextRelease(context);
			return MTKTextureLoaderFail(error, @"could not allocate a row while flipping the cube image");
		}
		uint8_t* bytes = pixels;
		for (NSUInteger slice = 0; slice < 6; slice++) {
			uint8_t* face = bytes + slice * textureHeight * bytesPerRow;
			for (size_t y = 0; y < textureHeight / 2; y++) {
				uint8_t* top = face + y * bytesPerRow;
				uint8_t* bottom = face + (textureHeight - y - 1) * bytesPerRow;
				memcpy(temporaryRow, top, bytesPerRow);
				memcpy(top, bottom, bytesPerRow);
				memcpy(bottom, temporaryRow, bytesPerRow);
			}
		}
		free(temporaryRow);
	}

	// A full chain of levels is allocated when the caller asks for the levels or for them to be generated
	const BOOL generateMipmaps = [options[MTKTextureLoaderOptionGenerateMipmaps] boolValue];
	const BOOL allocateMipmaps = generateMipmaps || [options[MTKTextureLoaderOptionAllocateMipmaps] boolValue];
	const MTLPixelFormat pixelFormat = srgb ? MTLPixelFormatBGRA8Unorm_sRGB : MTLPixelFormatBGRA8Unorm;
	MTLTextureDescriptor* descriptor = cube
		? [MTLTextureDescriptor textureCubeDescriptorWithPixelFormat: pixelFormat size: width mipmapped: allocateMipmaps]
		: [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: pixelFormat width: width height: textureHeight mipmapped: allocateMipmaps];

	// Indium enables every usage flag on the images it creates and ignores the descriptor's usage,
	// so this only records what the caller asked for; it neither grants nor withholds anything
	// an image loaded "as an array" is a texture array of that one image
	if (descriptor.textureType == MTLTextureType2D && [options[MTKTextureLoaderOptionLoadAsArray] boolValue]) {
		descriptor.textureType = MTLTextureType2DArray;
	}

	NSNumber* usage = options[MTKTextureLoaderOptionTextureUsage];
	if (usage != nil) {
		descriptor.usage = usage.unsignedIntegerValue;
	}

	NSNumber* cpuCacheMode = options[MTKTextureLoaderOptionTextureCPUCacheMode];
	if (cpuCacheMode != nil) {
		descriptor.cpuCacheMode = cpuCacheMode.unsignedIntegerValue;
	}

	CGContextRef pixelContext = context;
	id<MTLTexture> texture = MTKTextureLoaderBuild(self.device, descriptor, options[MTKTextureLoaderOptionTextureStorageMode], generateMipmaps, error,
		^(id<MTLTexture> target, NSUInteger slice) {
			const uint8_t* face = (const uint8_t*)pixels + slice * textureHeight * bytesPerRow;
			[target replaceRegion: MTLRegionMake2D(0, 0, width, textureHeight)
			          mipmapLevel: 0
			                slice: slice
			            withBytes: face
			          bytesPerRow: bytesPerRow
			        bytesPerImage: 0];
		});
	CGContextRelease(pixelContext);
	return texture;
}

- (id<MTLTexture>)newTextureWithImageSource: (CGImageSourceRef)source
                                    options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                                      error: (NSError**)error
{
	if (!source) {
		return MTKTextureLoaderFail(error, @"the image data could not be read");
	}

	if (CGImageSourceGetCount(source) == 0) {
		return MTKTextureLoaderFail(error, @"the image data contains no images");
	}

	CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);

	if (!image) {
		return MTKTextureLoaderFail(error, @"the image could not be decoded");
	}

	id<MTLTexture> texture = [self newTextureWithCGImage: image options: options error: error];
	CGImageRelease(image);
	return texture;
}

- (id<MTLTexture>)newTextureWithContentsOfURL: (NSURL*)URL
                                      options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                                        error: (NSError**)error
{
	if (!URL) {
		return MTKTextureLoaderFail(error, @"no URL was given");
	}

	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)URL, NULL);
	id<MTLTexture> texture = [self newTextureWithImageSource: source options: options error: error];
	if (source) {
		CFRelease(source);
	}
	return texture;
}

- (id<MTLTexture>)newTextureWithData: (NSData*)data
                             options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                               error: (NSError**)error
{
	if (!data) {
		return MTKTextureLoaderFail(error, @"no data was given");
	}

	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)data, NULL);
	id<MTLTexture> texture = [self newTextureWithImageSource: source options: options error: error];
	if (source) {
		CFRelease(source);
	}
	return texture;
}

- (id<MTLTexture>)newTextureWithName: (NSString*)name
                         scaleFactor: (CGFloat)scaleFactor
                              bundle: (NSBundle*)bundle
                             options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                               error: (NSError**)error
{
	if (!name) {
		return MTKTextureLoaderFail(error, @"no texture name was given");
	}

	NSBundle* searchBundle = bundle ?: [NSBundle mainBundle];

	// the documentation says this loader ignores the generateMipmaps, SRGB, cubeLayout and origin options
	NSMutableDictionary<MTKTextureLoaderOption, id>* nameOptions = [[options mutableCopy] autorelease];
	[nameOptions removeObjectsForKeys: @[
		MTKTextureLoaderOptionGenerateMipmaps,
		MTKTextureLoaderOptionSRGB,
		MTKTextureLoaderOptionCubeLayout,
		MTKTextureLoaderOptionOrigin,
	]];

	NSMutableArray<NSString*>* candidates = [NSMutableArray array];
	if (scaleFactor > 1.0) {
		[candidates addObject: [NSString stringWithFormat: @"%@@%lux", name, (unsigned long)lround(scaleFactor)]];
	}
	[candidates addObject: name];

	for (NSString* candidate in candidates) {
		for (size_t i = 0; i < sizeof(kImageResourceExtensions) / sizeof(*kImageResourceExtensions); ++i) {
			NSURL* url = [searchBundle URLForResource: candidate withExtension: kImageResourceExtensions[i]];
			if (url != nil) {
				return [self newTextureWithContentsOfURL: url options: nameOptions error: error];
			}
		}
	}

	// the official framework reads these out of a compiled asset catalog, which Darling has no
	// reader for; a caller that ships loose image files still works via the search above
	return MTKTextureLoaderFail(error, @"no image resource named \"%@\" in %@ (asset catalogs are not supported)", name, searchBundle.bundlePath);
}

- (id<MTLTexture>)newTextureWithName: (NSString*)name
                         scaleFactor: (CGFloat)scaleFactor
                        displayGamut: (NSDisplayGamut)displayGamut
                              bundle: (NSBundle*)bundle
                             options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                               error: (NSError**)error
{
	// the gamut selects between variants of an asset in a catalog; the loose files searched here
	// have none, so every gamut gets the same file
	return [self newTextureWithName: name scaleFactor: scaleFactor bundle: bundle options: options error: error];
}

- (id<MTLTexture>)newTextureWithMDLTexture: (MDLTexture*)texture
                                   options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                                     error: (NSError**)error
{
	if (!self.device) {
		return MTKTextureLoaderFail(error, @"no Metal device is available to load the image");
	}
	if (!texture) {
		return MTKTextureLoaderFail(error, @"no texture was given");
	}
	for (MTKTextureLoaderOption key in @[
		MTKTextureLoaderOptionAllocateMipmaps,
		MTKTextureLoaderOptionGenerateMipmaps,
		MTKTextureLoaderOptionSRGB,
		MTKTextureLoaderOptionTextureUsage,
		MTKTextureLoaderOptionTextureCPUCacheMode,
		MTKTextureLoaderOptionTextureStorageMode,
	]) {
		id value = options[key];
		if (value != nil && ![value isKindOfClass: [NSNumber class]]) {
			return MTKTextureLoaderFail(error, @"%@ must be an NSNumber, not a %@", key, [value class]);
		}
	}

	// the texels are read with the origin the caller names, the top left one by default
	BOOL bottomLeft = NO;
	MTKTextureLoaderOrigin origin = options[MTKTextureLoaderOptionOrigin];
	if (origin != nil) {
		if (![origin isKindOfClass: [NSString class]]) {
			return MTKTextureLoaderFail(error, @"%@ must be an NSString, not a %@", MTKTextureLoaderOptionOrigin, [origin class]);
		}
		if ([origin isEqualToString: MTKTextureLoaderOriginBottomLeft] || [origin isEqualToString: MTKTextureLoaderOriginFlippedVertically]) {
			bottomLeft = YES;
		} else if (![origin isEqualToString: MTKTextureLoaderOriginTopLeft]) {
			return MTKTextureLoaderFail(error, @"unknown texture origin \"%@\"", origin);
		}
	}

	const vector_int2 dimensions = texture.dimensions;
	const BOOL cube = texture.isCube;
	if (dimensions.x <= 0 || dimensions.y <= 0 || (cube && dimensions.y != dimensions.x * 6)) {
		return MTKTextureLoaderFail(error, @"the texture has dimensions %dx%d, which are not those of %@", dimensions.x, dimensions.y, cube ? @"a cube" : @"an image");
	}
	const NSUInteger width = (NSUInteger) dimensions.x;
	const NSUInteger height = cube ? width : (NSUInteger) dimensions.y;
	const NSUInteger channels = texture.channelCount;
	const BOOL srgb = options[MTKTextureLoaderOptionSRGB] != nil ? [options[MTKTextureLoaderOptionSRGB] boolValue] : YES;

	// the Metal format of the channels; three channels become four, with an opaque alpha, as Metal has no 3-channel format
	MTLPixelFormat format = MTLPixelFormatInvalid;
	NSUInteger channelBytes = 0;
	switch (texture.channelEncoding) {
		case MDLTextureChannelEncodingUInt8:
			channelBytes = 1;
			switch (channels) {
				case 1: format = srgb ? MTLPixelFormatR8Unorm_sRGB : MTLPixelFormatR8Unorm; break;
				case 2: format = srgb ? MTLPixelFormatRG8Unorm_sRGB : MTLPixelFormatRG8Unorm; break;
				case 3: case 4: format = srgb ? MTLPixelFormatRGBA8Unorm_sRGB : MTLPixelFormatRGBA8Unorm; break;
			}
			break;
		case MDLTextureChannelEncodingFloat16:
			channelBytes = 2;
			format = channels == 1 ? MTLPixelFormatR16Float : channels == 2 ? MTLPixelFormatRG16Float : channels == 4 ? MTLPixelFormatRGBA16Float : MTLPixelFormatInvalid;
			break;
		case MDLTextureChannelEncodingFloat32:
			channelBytes = 4;
			format = channels == 1 ? MTLPixelFormatR32Float : channels == 2 ? MTLPixelFormatRG32Float : channels == 4 ? MTLPixelFormatRGBA32Float : MTLPixelFormatInvalid;
			break;
		default:
			break;
	}
	if (format == MTLPixelFormatInvalid) {
		return MTKTextureLoaderFail(error, @"a texture of %lu channels with channel encoding %ld cannot be loaded", (unsigned long) channels, (long) texture.channelEncoding);
	}

	NSData* texels = bottomLeft ? [texture texelDataWithBottomLeftOrigin] : [texture texelDataWithTopLeftOrigin];
	const NSUInteger sourceStride = (NSUInteger) texture.rowStride;
	const NSUInteger pixelBytes = (channels == 3 ? 4 : channels) * channelBytes;
	if (texels == nil || sourceStride < width * channels * channelBytes || texels.length < sourceStride * (NSUInteger) dimensions.y) {
		return MTKTextureLoaderFail(error, @"the texture has no texels of its size");
	}

	const BOOL generateMipmaps = [options[MTKTextureLoaderOptionGenerateMipmaps] boolValue];
	const BOOL allocateMipmaps = generateMipmaps || [options[MTKTextureLoaderOptionAllocateMipmaps] boolValue];
	MTLTextureDescriptor* descriptor = cube
		? [MTLTextureDescriptor textureCubeDescriptorWithPixelFormat: format size: width mipmapped: allocateMipmaps]
		: [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: format width: width height: height mipmapped: allocateMipmaps];
	// an image loaded "as an array" is a texture array of that one image
	if (descriptor.textureType == MTLTextureType2D && [options[MTKTextureLoaderOptionLoadAsArray] boolValue]) {
		descriptor.textureType = MTLTextureType2DArray;
	}

	NSNumber* usage = options[MTKTextureLoaderOptionTextureUsage];
	if (usage != nil) {
		descriptor.usage = usage.unsignedIntegerValue;
	}
	NSNumber* cpuCacheMode = options[MTKTextureLoaderOptionTextureCPUCacheMode];
	if (cpuCacheMode != nil) {
		descriptor.cpuCacheMode = cpuCacheMode.unsignedIntegerValue;
	}

	return MTKTextureLoaderBuild(self.device, descriptor, options[MTKTextureLoaderOptionTextureStorageMode], generateMipmaps, error,
		^(id<MTLTexture> target, NSUInteger slice) {
			// the rows of one face, packed; three channels get an opaque alpha of the channel's maximum
			NSMutableData* rows = [NSMutableData dataWithLength: pixelBytes * width * height];
			uint8_t* out = rows.mutableBytes;
			for (NSUInteger y = 0; y < height; y++) {
				const uint8_t* in = (const uint8_t*) texels.bytes + (slice * height + y) * sourceStride;
				if (channels == 3) {
					for (NSUInteger x = 0; x < width; x++) {
						memcpy(out + (y * width + x) * pixelBytes, in + x * 3 * channelBytes, 3 * channelBytes);
						uint8_t* alpha = out + (y * width + x) * pixelBytes + 3 * channelBytes;
						for (NSUInteger b = 0; b < channelBytes; b++) {
							alpha[b] = 0xFF;
						}
					}
				} else {
					memcpy(out + y * width * pixelBytes, in, width * pixelBytes);
				}
			}
			[target replaceRegion: MTLRegionMake2D(0, 0, width, height)
			          mipmapLevel: 0
			                slice: slice
			            withBytes: rows.bytes
			          bytesPerRow: width * pixelBytes
			        bytesPerImage: 0];
		});
}

- (void)newTextureWithContentsOfURL: (NSURL*)URL
                           options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                 completionHandler: (MTKTextureLoaderCallback)completionHandler
{
	MTKTextureLoaderLoadAsync(^id<MTLTexture>(NSError** error) {
		return [self newTextureWithContentsOfURL: URL options: options error: error];
	}, completionHandler);
}

- (void)newTextureWithData: (NSData*)data
                   options: (NSDictionary<MTKTextureLoaderOption, id>*)options
         completionHandler: (MTKTextureLoaderCallback)completionHandler
{
	MTKTextureLoaderLoadAsync(^id<MTLTexture>(NSError** error) {
		return [self newTextureWithData: data options: options error: error];
	}, completionHandler);
}

- (void)newTextureWithCGImage: (CGImageRef)cgImage
                      options: (NSDictionary<MTKTextureLoaderOption, id>*)options
            completionHandler: (MTKTextureLoaderCallback)completionHandler
{
	if (!completionHandler) {
		return;
	}

	// the image is read on another thread, so hold it until the load is done
	if (cgImage) {
		CGImageRetain(cgImage);
	}
	MTKTextureLoaderLoadAsync(^id<MTLTexture>(NSError** error) {
		id<MTLTexture> texture = [self newTextureWithCGImage: cgImage options: options error: error];
		if (cgImage) {
			CGImageRelease(cgImage);
		}
		return texture;
	}, completionHandler);
}

- (void)newTextureWithMDLTexture: (MDLTexture*)texture
                         options: (NSDictionary<MTKTextureLoaderOption, id>*)options
               completionHandler: (MTKTextureLoaderCallback)completionHandler
{
	MTKTextureLoaderLoadAsync(^id<MTLTexture>(NSError** error) {
		return [self newTextureWithMDLTexture: texture options: options error: error];
	}, completionHandler);
}

- (void)newTextureWithName: (NSString*)name
               scaleFactor: (CGFloat)scaleFactor
                    bundle: (NSBundle*)bundle
                   options: (NSDictionary<MTKTextureLoaderOption, id>*)options
         completionHandler: (MTKTextureLoaderCallback)completionHandler
{
	MTKTextureLoaderLoadAsync(^id<MTLTexture>(NSError** error) {
		return [self newTextureWithName: name scaleFactor: scaleFactor bundle: bundle options: options error: error];
	}, completionHandler);
}

- (void)newTextureWithName: (NSString*)name
               scaleFactor: (CGFloat)scaleFactor
              displayGamut: (NSDisplayGamut)displayGamut
                    bundle: (NSBundle*)bundle
                   options: (NSDictionary<MTKTextureLoaderOption, id>*)options
         completionHandler: (MTKTextureLoaderCallback)completionHandler
{
	MTKTextureLoaderLoadAsync(^id<MTLTexture>(NSError** error) {
		return [self newTextureWithName: name scaleFactor: scaleFactor displayGamut: displayGamut bundle: bundle options: options error: error];
	}, completionHandler);
}

- (void)newTexturesWithNames: (NSArray<NSString*>*)names
                 scaleFactor: (CGFloat)scaleFactor
                displayGamut: (NSDisplayGamut)displayGamut
                      bundle: (NSBundle*)bundle
                     options: (NSDictionary<MTKTextureLoaderOption, id>*)options
           completionHandler: (MTKTextureLoaderArrayCallback)completionHandler
{
	MTKTextureLoaderLoadAllAsync(names.count, ^id<MTLTexture>(NSUInteger index, NSError** itemError) {
		return [self newTextureWithName: names[index] scaleFactor: scaleFactor displayGamut: displayGamut bundle: bundle options: options error: itemError];
	}, completionHandler);
}

- (NSArray<id<MTLTexture>>*)newTexturesWithContentsOfURLs: (NSArray<NSURL*>*)URLs
                                                  options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                                                    error: (NSError**)error
{
	return MTKTextureLoaderLoadAll(URLs.count, error, ^id<MTLTexture>(NSUInteger index, NSError** itemError) {
		return [self newTextureWithContentsOfURL: URLs[index] options: options error: itemError];
	});
}

- (void)newTexturesWithContentsOfURLs: (NSArray<NSURL*>*)URLs
                              options: (NSDictionary<MTKTextureLoaderOption, id>*)options
                    completionHandler: (MTKTextureLoaderArrayCallback)completionHandler
{
	MTKTextureLoaderLoadAllAsync(URLs.count, ^id<MTLTexture>(NSUInteger index, NSError** itemError) {
		return [self newTextureWithContentsOfURL: URLs[index] options: options error: itemError];
	}, completionHandler);
}

- (void)newTexturesWithNames: (NSArray<NSString*>*)names
                 scaleFactor: (CGFloat)scaleFactor
                      bundle: (NSBundle*)bundle
                     options: (NSDictionary<MTKTextureLoaderOption, id>*)options
           completionHandler: (MTKTextureLoaderArrayCallback)completionHandler
{
	MTKTextureLoaderLoadAllAsync(names.count, ^id<MTLTexture>(NSUInteger index, NSError** itemError) {
		return [self newTextureWithName: names[index] scaleFactor: scaleFactor bundle: bundle options: options error: itemError];
	}, completionHandler);
}

@end
