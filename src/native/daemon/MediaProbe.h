// Opt-in, separate process. Never start the HTTP host or open a database.
#import <objc/runtime.h>
static NSArray *ProbeMethods(void) {
    NSMutableArray *rows = [NSMutableArray array];
    unsigned count = 0;
    Class *classes = objc_copyClassList(&count);
    for (unsigned i=0; i<count; ++i) {
        Class cls = classes[i];
        const char *image = class_getImageName(cls);
        NSString *name = NSStringFromClass(cls);
        if (!(image && strstr(image,"/MediaLibrary.framework/")) &&
            ![name hasPrefix:@"ML3"] && ![name hasPrefix:@"MPMediaLibrary"] &&
            ![name hasPrefix:@"ATDeviceSync"] && ![name hasPrefix:@"SSDownload"]) continue;
        for (int meta=0; meta<2; ++meta) {
            unsigned n=0;
            Method *methods = class_copyMethodList(meta ? object_getClass(cls) : cls,&n);
            for (unsigned j=0; j<n; ++j) {
                const char *types = method_getTypeEncoding(methods[j]);
                [rows addObject:@{@"class":name, @"scope":meta ? @"+" : @"-",
                    @"selector":NSStringFromSelector(method_getName(methods[j])),
                    @"encoding":types ? @(types) : @""}];
            }
            free(methods);
        }
    }
    free(classes);
    return rows;
}

static NSString *ProbeDigest(NSString *path, long long size) {
    int fd = open(path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW);
    if (fd < 0) return nil;
    struct stat st;
    if (fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_size != size) { close(fd); return nil; }
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    unsigned char block[32768], digest[CC_SHA256_DIGEST_LENGTH];
    ssize_t n;
    long long total=0;
    while ((n=read(fd,block,sizeof block))>0) {
        CC_SHA256_Update(&ctx,block,(CC_LONG)n);
        total+=n;
    }
    close(fd);
    if (n<0 || total!=size) return nil;
    CC_SHA256_Final(digest,&ctx);
    NSMutableString *hex=[NSMutableString string];
    for (unsigned i=0;i<sizeof digest;i++) [hex appendFormat:@"%02x",digest[i]];
    return hex;
}

static int ProbeMedia(long long size) {
    if (size<=0) return 2;
    void *ml = dlopen("/System/Library/PrivateFrameworks/MediaLibrary.framework/MediaLibrary",RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/StoreServices.framework/StoreServices",RTLD_LAZY);
    NSArray *items = MovieItems();
    NSMutableArray *movies=[NSMutableArray array], *files=[NSMutableArray array], *errors=[NSMutableArray array];
    for (MPMediaItem *item in items) {
        NSNumber *pid=[item valueForProperty:MPMediaItemPropertyPersistentID];
        NSURL *url=[item valueForProperty:MPMediaItemPropertyAssetURL];
        double seconds=[[item valueForProperty:MPMediaItemPropertyPlaybackDuration] doubleValue];
        [movies addObject:@{@"pid":pid.stringValue ?: @"", @"title":[item valueForProperty:MPMediaItemPropertyTitle] ?: @"",
            @"duration":@(isfinite(seconds) ? seconds : 0), @"asset":url.absoluteString ?: @"",
            @"genre":[item valueForProperty:MPMediaItemPropertyGenre] ?: @"",
            @"type":[item valueForProperty:MPMediaItemPropertyMediaType] ?: @0,
            @"cloud":[item valueForProperty:MPMediaItemPropertyIsCloudItem] ?: [NSNull null]}];
    }
    for (NSString *root in @[@"/var/mobile/Media/Purchases",@"/var/mobile/Media/iTunes_Control/Music"]) {
        NSURL *dir=[NSURL fileURLWithPath:root isDirectory:YES];
        NSDirectoryEnumerator *walk=[[NSFileManager defaultManager] enumeratorAtURL:dir includingPropertiesForKeys:nil
            options:0 errorHandler:^BOOL(NSURL *url,NSError *error) {
                [errors addObject:error.localizedDescription ?: root]; return YES;
            }];
        if (!walk) [errors addObject:root];
        for (NSURL *url in walk) {
            @autoreleasepool {
                struct stat st;
                if (lstat(url.path.fileSystemRepresentation,&st)) { [errors addObject:url.path]; continue; }
                if (!S_ISREG(st.st_mode) || st.st_size!=size) continue;
                NSString *hash=ProbeDigest(url.path,size);
                if (hash) [files addObject:@{@"path":url.path, @"sha256":hash}];
                else [errors addObject:url.path];
            }
        }
    }
    NSDictionary *result=@{@"schema":@1,@"libraryLoaded":@(ml!=NULL),@"queryAvailable":@(items!=nil),
        @"methods":ProbeMethods(),@"movies":movies,@"files":files,@"errors":errors,
        @"receipts":[NSArray arrayWithContentsOfFile:ReceiptPath()] ?: @[]};
    NSData *json=[NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
    if (!json.length) return 3;
    return fwrite(json.bytes,1,json.length,stdout)==json.length ? 0 : 4;
}
