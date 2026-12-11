// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// The persistent translation cache: translating a library writes a record under the per-user cache directory
// (confstr(_CS_DARWIN_USER_CACHE_DIR), inside the prefix) and the same library translated by a second process is read
// from there. usage: translation_cache [hit]. Run it twice, the second time with "hit": a second process finds the record the first one wrote.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <dirent.h>
#include <unistd.h>
#include <string.h>
#include <sys/stat.h>

#include "air_coverage_metallib.h"

static int countRecords(const char* root) {
	int count = 0;
	DIR* top = opendir(root);
	if (!top) return 0;
	struct dirent* v;
	while ((v = readdir(top)) != NULL) {
		if (v->d_name[0] == 46) continue;
		char path[1024];
		snprintf(path, sizeof(path), "%s/%s", root, v->d_name);
		DIR* inner = opendir(path);
		if (!inner) continue;
		struct dirent* e;
		while ((e = readdir(inner)) != NULL) {
			size_t n = strlen(e->d_name);
			if (n > 6 && strcmp(e->d_name + n - 6, ".indtr") == 0) count++;
		}
		closedir(inner);
	}
	closedir(top);
	return count;
}

int main(int argc, char** argv) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) { printf("no device\n"); return 77; }
		char buffer[1024];
		size_t length = confstr(_CS_DARWIN_USER_CACHE_DIR, buffer, sizeof(buffer));
		printf("user cache dir: %s\n", length ? buffer : "(none)");
		NSString* root = [NSString stringWithFormat: @"%s/org.darlinghq.indium/translations", buffer];
		int before = countRecords(root.UTF8String);
		dispatch_data_t data = dispatch_data_create(air_coverage_metallib, sizeof(air_coverage_metallib), NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithData: data error: &error];
		if (!library) { printf("FAIL newLibrary: %s\n", error.description.UTF8String); return 1; }
		int after = countRecords(root.UTF8String);
		printf("records before %d after %d\n", before, after);
		int fails = 0;
		if (after < 1) { printf("FAIL no record under %s\n", root.UTF8String); fails++; }
		if (argc > 1 && strcmp(argv[1], "hit") == 0 && after != before) { printf("FAIL a hit wrote a record\n"); fails++; }
		if (argc > 1 && strcmp(argv[1], "miss") == 0 && after != before + 1) { printf("FAIL a miss did not write one record\n"); fails++; }
		printf(fails ? "FAILED\n" : "PASS\n");
		return fails ? 1 : 0;
	}
}
