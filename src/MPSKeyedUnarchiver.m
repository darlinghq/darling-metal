// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSKeyedUnarchiver.h>

@implementation MPSKeyedUnarchiver

static NSError *archiveError(NSString *reason) {
    return [NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
                           userInfo:@{NSLocalizedDescriptionKey:reason}];
}

- (instancetype)initForReadingFromData:(NSData *)data device:(id<MTLDevice>)device error:(NSError **)error {
    if (!device) {
        if (error) {
            *error = archiveError(@"MPS decoding requires a Metal device");
        }
        [self release];
        return nil;
    }
    if ((self = [super initForReadingFromData:data error:error])) {
        _mpsDevice = [(id)device retain];
    }
    return self;
}

- (instancetype)initForReadingWithData:(NSData *)data device:(id<MTLDevice>)device {
    if (!device) {
        [self release];
        return nil;
    }
    if ((self = [super initForReadingWithData:data])) {
        _mpsDevice = [(id)device retain];
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if (!device) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _mpsDevice = [(id)device retain];
    }
    return self;
}

- (id<MTLDevice>)mpsMTLDevice {
    return _mpsDevice;
}

+ (id)unarchivedObjectOfClasses:(NSSet<Class> *)classes fromData:(NSData *)data
                         device:(id<MTLDevice>)device error:(NSError **)error {
    MPSKeyedUnarchiver *reader = [[[self alloc] initForReadingFromData:data device:device error:error] autorelease];
    if (!reader) {
        return nil;
    }
    reader.requiresSecureCoding = YES;
    reader.decodingFailurePolicy = NSDecodingFailurePolicySetErrorAndReturn;
    @try {
        id decoded = [reader decodeObjectOfClasses:classes forKey:NSKeyedArchiveRootObjectKey];
        [reader finishDecoding];
        if (reader.error) {
            if (error) {
                *error = reader.error;
            }
            return nil;
        }
        return decoded;
    } @catch (NSException *exception) {
        if (error) {
            *error = archiveError(exception.reason);
        }
        return nil;
    }
}

+ (id)unarchivedObjectOfClass:(Class)cls fromData:(NSData *)data device:(id<MTLDevice>)device error:(NSError **)error {
    return [self unarchivedObjectOfClasses:[NSSet setWithObject:cls] fromData:data device:device error:error];
}

+ (id)unarchiveTopLevelObjectWithData:(NSData *)data device:(id<MTLDevice>)device error:(NSError **)error {
    MPSKeyedUnarchiver *reader = [[[self alloc] initForReadingFromData:data device:device error:error] autorelease];
    if (!reader) {
        return nil;
    }
    @try {
        id decoded = [reader decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [reader finishDecoding];
        return decoded;
    } @catch (NSException *exception) {
        if (error) {
            *error = archiveError(exception.reason);
        }
        return nil;
    }
}

+ (id)unarchiveObjectWithData:(NSData *)data device:(id<MTLDevice>)device {
    return [self unarchiveTopLevelObjectWithData:data device:device error:NULL];
}

+ (id)unarchiveObjectWithFile:(NSString *)path device:(id<MTLDevice>)device {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [self unarchiveObjectWithData:data device:device] : nil;
}

- (void)dealloc {
    [(id)_mpsDevice release];
    [super dealloc];
}
@end
