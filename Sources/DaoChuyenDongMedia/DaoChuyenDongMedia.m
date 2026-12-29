// Trợ giúp "Đang phát": chạy BÊN TRONG /usr/bin/perl (xem include/DaoChuyenDongMedia.h).
// MediaRemote là framework riêng của Apple nên mọi hàm đều nạp bằng dlsym lúc chạy;
// thiếu hàm nào thì báo lỗi ra stderr rồi thoát, Đảo Chuyển Động chỉ tắt phần Nhạc.

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "DaoChuyenDongMedia.h"

#if !__has_feature(objc_arc)
#error "DaoChuyenDongMedia cần ARC (-fobjc-arc)"
#endif

typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*MRClientStringFn)(id);
typedef Boolean (*MRSendCommandFn)(int, CFDictionaryRef);
typedef void (*MRSetElapsedFn)(double);

static MRRegisterFn mrRegister;
static MRGetInfoFn mrGetInfo;
static MRGetIsPlayingFn mrGetIsPlaying;
static MRGetClientFn mrGetClient;
static MRClientStringFn mrClientBundle;
static MRClientStringFn mrClientParentBundle;
static MRSendCommandFn mrSendCommand;
static MRSetElapsedFn mrSetElapsed;

// Khoá trong từ điển "Đang phát" (đọc từ framework, không có thì dùng tên hằng).
static NSString *keyTitle, *keyArtist, *keyAlbum, *keyDuration, *keyElapsed,
                *keyTimestamp, *keyRate, *keyArtwork;

static dispatch_queue_t workQueue;
static dispatch_source_t stdinSource;
static NSMutableData *stdinBuffer;
static uint64_t generation;
static NSData *lastArtwork;
static NSString *lastTitle;
static NSString *lastArtist;
static NSString *lastAlbum;
/// Bài liền trước và bìa của nó, để nhận ra bìa cũ mà trình duyệt còn gửi kèm bài mới.
static NSData *previousArtwork;
static NSString *previousTitle;
static NSString *previousArtist;
static NSString *previousAlbum;

static NSString *mrString(void *handle, const char *symbol) {
    CFStringRef *pointer = (CFStringRef *)dlsym(handle, symbol);
    if (pointer != NULL && *pointer != NULL) {
        return (__bridge NSString *)*pointer;
    }
    return [NSString stringWithUTF8String:symbol];
}

static void emit(NSDictionary *object) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (json == nil) {
        return;
    }
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static NSNumber *numberValue(NSDictionary *info, NSString *key) {
    id value = info[key];
    return [value isKindOfClass:[NSNumber class]] ? value : nil;
}

static NSString *stringValue(NSDictionary *info, NSString *key) {
    id value = info[key];
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

/// Ghép một dòng JSON từ thông tin "Đang phát" (chạy trên workQueue).
static void publish(NSDictionary *info, BOOL playing, NSString *bundle) {
    NSString *title = stringValue(info, keyTitle);
    if (info.count == 0 || title.length == 0) {
        lastArtwork = nil;
        lastTitle = nil;
        lastArtist = nil;
        lastAlbum = nil;
        previousArtwork = nil;
        previousTitle = nil;
        previousArtist = nil;
        previousAlbum = nil;
        emit(@{ @"none": @YES });
        return;
    }

    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"playing"] = playing ? @YES : @NO;
    out[@"title"] = title;
    NSString *artist = stringValue(info, keyArtist) ?: @"";
    NSString *album = stringValue(info, keyAlbum) ?: @"";
    out[@"artist"] = artist;
    out[@"album"] = album;
    NSNumber *duration = numberValue(info, keyDuration);
    if (duration != nil) out[@"duration"] = duration;
    NSNumber *elapsed = numberValue(info, keyElapsed);
    if (elapsed != nil) out[@"elapsed"] = elapsed;
    NSNumber *rate = numberValue(info, keyRate);
    if (rate != nil) out[@"rate"] = rate;
    id timestamp = info[keyTimestamp];
    if ([timestamp isKindOfClass:[NSDate class]]) {
        out[@"timestamp"] = @([(NSDate *)timestamp timeIntervalSince1970]);
    }
    if (bundle.length > 0) out[@"bundle"] = bundle;

    // Bìa đĩa chỉ gửi khi đổi. Bìa hay đến trễ hoặc biến mất chốc lát giữa chừng:
    // cùng bài mà tạm không có bìa thì giữ bìa cũ, sang bài khác mới xoá.
    id artValue = info[keyArtwork];
    NSData *artwork = ([artValue isKindOfClass:[NSData class]] && [(NSData *)artValue length] > 0) ? artValue : nil;
    BOOL sameTitle = lastTitle != nil && [title isEqualToString:lastTitle];
    if (!sameTitle && lastTitle != nil) {
        previousArtwork = lastArtwork;
        previousTitle = lastTitle;
        previousArtist = lastArtist;
        previousAlbum = lastAlbum;
    }
    // Brave/Chrome đổi sang tab khác (tắt tiếng tab này, bật tiếng tab kia): tên và kênh đổi ngay nhưng ảnh gửi kèm
    // vẫn là ảnh của tab cũ. Bài khác, người khác, album khác mà bìa giống hệt bài trước thì coi là ảnh cũ, đợi ảnh
    // thật. Nhạc cùng ca sĩ hoặc cùng album (dùng chung bìa) không bị ảnh hưởng.
    if (artwork != nil && previousArtwork != nil && [artwork isEqualToData:previousArtwork]
        && ![title isEqualToString:previousTitle] && ![artist isEqualToString:previousArtist]
        && (album.length == 0 || ![album isEqualToString:previousAlbum])) {
        artwork = nil;
    }
    if (artwork == nil) {
        if (lastArtwork != nil && !sameTitle) {
            out[@"art"] = [NSNull null];
            lastArtwork = nil;
        }
    } else if (lastArtwork == nil || ![artwork isEqualToData:lastArtwork]) {
        out[@"art"] = [artwork base64EncodedStringWithOptions:0];
        lastArtwork = artwork;
    }
    lastTitle = title;
    lastArtist = artist;
    lastAlbum = album;
    emit(out);
}

static void fetchNow(void) {
    mrGetInfo(workQueue, ^(CFDictionaryRef infoRef) {
        NSDictionary *info = infoRef != NULL ? (__bridge NSDictionary *)infoRef : @{};
        mrGetIsPlaying(workQueue, ^(Boolean isPlaying) {
            BOOL playing = isPlaying ? YES : NO;
            if (mrGetClient == NULL || mrClientBundle == NULL) {
                publish(info, playing, nil);
                return;
            }
            mrGetClient(workQueue, ^(id client) {
                NSString *bundle = nil;
                if (client != nil) {
                    // Nhạc trong trình duyệt: lấy app cha (Brave, Chrome…) thay vì tiến trình con.
                    CFStringRef parent = mrClientParentBundle != NULL ? mrClientParentBundle(client) : NULL;
                    CFStringRef own = mrClientBundle(client);
                    CFStringRef chosen = parent != NULL ? parent : own;
                    if (chosen != NULL) bundle = [(__bridge NSString *)chosen copy];
                }
                publish(info, playing, bundle);
            });
        });
    });
}

/// MediaRemote hay bắn nhiều thông báo liền nhau: gom lại, đọc một lần sau 60 ms.
static void scheduleFetch(void) {
    uint64_t mine = ++generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), workQueue, ^{
        if (mine == generation) {
            fetchNow();
        }
    });
}

static void handleLine(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    if (parts.count == 2 && [parts[0] isEqualToString:@"cmd"]) {
        // Chỉ nhận đúng các lệnh Đảo Chuyển Động dùng: phát, dừng, phát/dừng, bài sau, bài trước.
        int command = [parts[1] intValue];
        BOOL allowed = command == 0 || command == 1 || command == 2 || command == 4 || command == 5;
        if (allowed && mrSendCommand != NULL) {
            mrSendCommand(command, NULL);
        }
    } else if (parts.count == 2 && [parts[0] isEqualToString:@"seek"]) {
        double seconds = [parts[1] doubleValue];
        // Vị trí tua hợp lệ: từ 0 tới 24 giờ.
        if (mrSetElapsed != NULL && isfinite(seconds) && seconds >= 0 && seconds <= 86400) {
            mrSetElapsed(seconds);
        }
        scheduleFetch();
    } else if ([line isEqualToString:@"refresh"]) {
        scheduleFetch();
    }
}

static void startReadingStdin(void) {
    stdinBuffer = [NSMutableData data];
    stdinSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, workQueue);
    dispatch_source_set_event_handler(stdinSource, ^{
        char chunk[512];
        ssize_t count = read(STDIN_FILENO, chunk, sizeof chunk);
        if (count <= 0) {
            // Đảo Chuyển Động đã thoát (stdin đóng): thoát theo.
            exit(0);
        }
        [stdinBuffer appendBytes:chunk length:(NSUInteger)count];
        while (YES) {
            const char *bytes = stdinBuffer.bytes;
            const char *newline = memchr(bytes, '\n', stdinBuffer.length);
            if (newline == NULL) break;
            NSUInteger length = (NSUInteger)(newline - bytes);
            NSString *line = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
            [stdinBuffer replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
            if (line.length > 0) {
                handleLine([line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
            }
        }
    });
    dispatch_resume(stdinSource);
}

void daochuyendong_media_run(void) {
    @autoreleasepool {
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle == NULL) {
            fprintf(stderr, "không mở được MediaRemote: %s\n", dlerror());
            exit(2);
        }
        mrRegister = (MRRegisterFn)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
        mrGetInfo = (MRGetInfoFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
        mrGetIsPlaying = (MRGetIsPlayingFn)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        mrGetClient = (MRGetClientFn)dlsym(handle, "MRMediaRemoteGetNowPlayingClient");
        mrClientBundle = (MRClientStringFn)dlsym(handle, "MRNowPlayingClientGetBundleIdentifier");
        mrClientParentBundle = (MRClientStringFn)dlsym(handle, "MRNowPlayingClientGetParentAppBundleIdentifier");
        mrSendCommand = (MRSendCommandFn)dlsym(handle, "MRMediaRemoteSendCommand");
        mrSetElapsed = (MRSetElapsedFn)dlsym(handle, "MRMediaRemoteSetElapsedTime");
        if (mrRegister == NULL || mrGetInfo == NULL || mrGetIsPlaying == NULL) {
            fprintf(stderr, "MediaRemote thiếu hàm cần dùng\n");
            exit(3);
        }

        keyTitle = mrString(handle, "kMRMediaRemoteNowPlayingInfoTitle");
        keyArtist = mrString(handle, "kMRMediaRemoteNowPlayingInfoArtist");
        keyAlbum = mrString(handle, "kMRMediaRemoteNowPlayingInfoAlbum");
        keyDuration = mrString(handle, "kMRMediaRemoteNowPlayingInfoDuration");
        keyElapsed = mrString(handle, "kMRMediaRemoteNowPlayingInfoElapsedTime");
        keyTimestamp = mrString(handle, "kMRMediaRemoteNowPlayingInfoTimestamp");
        keyRate = mrString(handle, "kMRMediaRemoteNowPlayingInfoPlaybackRate");
        keyArtwork = mrString(handle, "kMRMediaRemoteNowPlayingInfoArtworkData");

        workQueue = dispatch_queue_create("local.daochuyendong.media", DISPATCH_QUEUE_SERIAL);

        const char *notifications[] = {
            "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
        };
        for (size_t index = 0; index < sizeof notifications / sizeof notifications[0]; index++) {
            NSString *name = mrString(handle, notifications[index]);
            [[NSNotificationCenter defaultCenter] addObserverForName:name
                                                              object:nil
                                                               queue:nil
                                                          usingBlock:^(NSNotification *note) {
                (void)note;
                dispatch_async(workQueue, ^{
                    scheduleFetch();
                });
            }];
        }
        mrRegister(dispatch_get_main_queue());

        startReadingStdin();
        dispatch_async(workQueue, ^{
            fetchNow();
        });
    }
    CFRunLoopRun();
    exit(0);
}
