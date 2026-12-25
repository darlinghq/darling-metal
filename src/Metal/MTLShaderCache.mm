// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLShaderCache.h>
#include <limits.h>
#include <unistd.h>

// QUIRK: MTLGetShaderCachePath() is exported by Metal but not declared in any public header. The signature and
// results come from black-box observation of macOS 15.8.4 (24H322) on an Apple M1, natively (arm64) and
// under Rosetta (x86_64), with identical results. Evidence tier 2 (reproducible observation).
// Test: test/guest/shader_cache_path.m.
//
// MTLGetShaderCachePath() was observed to return the per-user cache directory
// (confstr(_CS_DARWIN_USER_CACHE_DIR), which ends in a slash) with "/com.apple.metal" appended, as is,
// so the result contains "//". The same string object is returned on every call.
NSString* MTLGetShaderCachePath(void)
{
	static NSString* path;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		char directory[PATH_MAX];
		size_t length = confstr(_CS_DARWIN_USER_CACHE_DIR, directory, sizeof(directory));
		if (length > 0 && length <= sizeof(directory)) {
			path = [[NSString alloc] initWithFormat: @"%s/com.apple.metal", directory];
		}
	});
	return path;
}
