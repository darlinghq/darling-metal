// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// -[MTLDevice newTextureWithDescriptor:] returns nil for a texture the device cannot make (the contract of the
// method) and Darling's Metal logs each distinct refusal once: the descriptor's shape without its dimensions
// and the reason, so a refused format does not look like a missing texture. A texture that works logs nothing;
// the same refusal at other sizes, and again, logs no further line; another shape or format is another line.
// Darling only (macOS logs nothing here). Exits 77 when there is no Metal device or when the device can make an
// ASTC texture.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The size of the log in the file standard error was redirected to
static NSString *g_logPath;
static NSString *logText(void) {
	fflush(stderr);
	return [NSString stringWithContentsOfFile: g_logPath encoding: NSUTF8StringEncoding error: NULL] ?: @"";
}
static NSUInteger countOf(NSString *haystack, NSString *needle) {
	NSUInteger n = 0, pos = 0;
	for (;;) {
		NSRange r = [haystack rangeOfString: needle options: 0 range: NSMakeRange(pos, [haystack length] - pos)];
		if (r.location == NSNotFound) return n;
		n++; pos = NSMaxRange(r);
	}
}

static MTLTextureDescriptor *descriptor(MTLPixelFormat format, NSUInteger w, NSUInteger h, MTLTextureUsage usage) {
	MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: format width: w height: h mipmapped: NO];
	d.usage = usage;
	return d;
}

int main(void) {
	@autoreleasepool {
		g_logPath = [NSString stringWithFormat: @"%@/texfail-%d.log", NSTemporaryDirectory(), getpid()];
		int fd = open([g_logPath fileSystemRepresentation], O_CREAT | O_TRUNC | O_WRONLY, 0600);
		dup2(fd, 2);
		close(fd);

		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) return 77;

		// A texture that works makes no log line
		id<MTLTexture> ok = [device newTextureWithDescriptor: descriptor(MTLPixelFormatRGBA8Unorm, 16, 16, MTLTextureUsageShaderRead)];
		CHECK(ok != nil);
		CHECK(countOf(logText(), @"newTextureWithDescriptor failed") == 0);

		// A format the device cannot make (ASTC is not offered by desktop GPUs through Vulkan here)
		id<MTLTexture> astc = [device newTextureWithDescriptor: descriptor(MTLPixelFormatASTC_4x4_LDR, 64, 64, MTLTextureUsageShaderRead)];
		NSString *log = logText();
		printf("ASTC texture: %s\nlog after the first failure:\n%s", astc ? "created" : "nil", [log UTF8String]);
		if (astc != nil) {
			printf("SKIP: the device created an ASTC texture\n");
			return 77;
		} else {
			// One line, naming the shape and not the dimensions
			CHECK(countOf(log, @"newTextureWithDescriptor failed") == 1);
			CHECK(countOf(log, @"size=64x64x1") == 1);
			// The same failure at other sizes, and again: still nil, no further line
			for (int i = 0; i < 3; i++) {
				id<MTLTexture> again = [device newTextureWithDescriptor: descriptor(MTLPixelFormatASTC_4x4_LDR, 128 + i, 32, MTLTextureUsageShaderRead)];
				CHECK(again == nil);
			}
			CHECK(countOf(logText(), @"newTextureWithDescriptor failed") == 1);
			// Another shape (usage) and another format are other lines
			id<MTLTexture> other = [device newTextureWithDescriptor: descriptor(MTLPixelFormatASTC_4x4_LDR, 64, 64, MTLTextureUsageShaderRead | MTLTextureUsagePixelFormatView)];
			CHECK(other == nil);
			CHECK(countOf(logText(), @"newTextureWithDescriptor failed") == 2);
			id<MTLTexture> pvrtc = [device newTextureWithDescriptor: descriptor(MTLPixelFormatPVRTC_RGBA_2BPP, 64, 64, MTLTextureUsageShaderRead)];
			CHECK(pvrtc == nil);
			CHECK(countOf(logText(), @"newTextureWithDescriptor failed") == 3);
		}
	}
	printf(failures ? "FAILED\n" : "PASS texture_failure_log\n");
	return failures != 0;
}
