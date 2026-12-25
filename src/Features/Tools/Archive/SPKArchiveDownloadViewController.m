#import "SPKArchiveDownloadViewController.h"
#import <UIKit/UIKit.h>
#import "SPKArchiveMedia.h"
#import "SPKStrings.h"
#import "../../../Networking/SPKInstagramAPI.h"
#import "../../../Shared/Account/SPKAccountManager.h"
#import "../../../Shared/Downloads/SPKDownloadService.h"
#import "../../../Shared/Downloads/SPKDownloadRequest.h"
#import "../../../Shared/Downloads/SPKDownloadDuplicatePolicy.h"
#import "../../../Shared/Gallery/SPKGallerySaveMetadata.h"
#import "../../../Shared/Gallery/SPKGalleryFile.h"
#import <Photos/Photos.h>

static NSDictionary *SPKArchiveDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString *SPKArchivePath(NSString *path, NSArray<NSURLQueryItem *> *query) {
    NSURLComponents *components = [NSURLComponents new];
    components.path = path;
    components.queryItems = query;
    // NSURLComponents permits a literal '+' in query values, but form decoders
    // interpret it as a space. Cursors must round-trip unchanged.
    return [components.string stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
}

@interface SPKArchiveDownloadViewController ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *accountLabel;
@property (nonatomic, strong) UIButton *storiesButton;
@property (nonatomic, strong) UIButton *postsButton;
@property (nonatomic, strong) UIButton *stopButton;
@property (nonatomic, copy) NSString *owner;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, assign) BOOL stories;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, assign) NSUInteger queued;
@property (nonatomic, assign) NSUInteger skipped;
@property (nonatomic, assign) NSUInteger unavailable;
@property (nonatomic, strong) NSMutableSet<NSString *> *cursors;
@property (nonatomic, strong) NSMutableSet<NSString *> *seenMedia;
@property (nonatomic, strong) NSMutableSet<NSString *> *seenDays;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *diagnosticEvents;
@property (nonatomic, copy) NSString *lastFailure;
@property (nonatomic, copy) NSString *activeCursor;
@property (nonatomic, assign) BOOL startedOnce;
@property (nonatomic, assign) BOOL recordedShellShape;
@property (nonatomic, assign) BOOL scanCompleted;
@property (nonatomic, strong) NSMutableArray<SPKDownloadItemRequest *> *pendingDownloads;
@property (nonatomic, strong) NSMutableSet<NSString *> *queuedKeys;
@property (nonatomic, assign) BOOL waitingForQueue;
- (void)flushPendingDownloads:(NSUInteger)generation;
- (void)continueWhenQueueHasRoom:(NSUInteger)generation block:(void (^)(void))block;
- (BOOL)valid:(NSUInteger)generation;
- (void)handleDayBatch:(NSArray<NSString *> *)batch reels:(NSDictionary *)byID
                  days:(NSArray<NSString *> *)days index:(NSUInteger)index next:(NSString *)next
            generation:(NSUInteger)generation;
- (void)recordDiagnostic:(NSDictionary *)event;
- (void)fetchDays:(NSArray<NSString *> *)days index:(NSUInteger)index next:(NSString *)next generation:(NSUInteger)generation;
- (void)loadStoryBatch:(NSArray<NSString *> *)batch days:(NSArray<NSString *> *)days index:(NSUInteger)index
                  next:(NSString *)next generation:(NSUInteger)generation attempt:(NSUInteger)attempt;

@end

@implementation SPKArchiveDownloadViewController

- (UIButton *)button:(NSString *)title selector:(SEL)selector {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration tintedButtonConfiguration];
    config.title = title;
    config.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    config.contentInsets = NSDirectionalEdgeInsetsMake(14, 12, 14, 12);
    button.configuration = config;
    [button addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SPKL(@"ARCHIVE_DOWNLOAD_TITLE");
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
    ]];
    self.accountLabel = [UILabel new];
    self.accountLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    self.accountLabel.numberOfLines = 0;
    [stack addArrangedSubview:self.accountLabel];
    UILabel *help = [UILabel new];
    help.numberOfLines = 0;
    help.textColor = UIColor.secondaryLabelColor;
    help.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    help.text = SPKL(@"ARCHIVE_DOWNLOAD_HELP");
    [stack addArrangedSubview:help];
    self.storiesButton = [self button:SPKL(@"ARCHIVE_DOWNLOAD_STORIES") selector:@selector(startStories)];
    self.postsButton = [self button:SPKL(@"ARCHIVE_DOWNLOAD_POSTS") selector:@selector(startPosts)];
    self.stopButton = [self button:SPKL(@"ARCHIVE_DOWNLOAD_STOP") selector:@selector(stopScan)];
    [stack addArrangedSubview:self.storiesButton];
    [stack addArrangedSubview:self.postsButton];
    [stack addArrangedSubview:self.stopButton];
    [stack addArrangedSubview:[self button:SPKL(@"ARCHIVE_DOWNLOAD_RETRY") selector:@selector(retryFailed)]];
    [stack addArrangedSubview:[self button:SPKL(@"ARCHIVE_DOWNLOAD_DIAGNOSTICS") selector:@selector(copyDiagnostics)]];
    [stack addArrangedSubview:[self button:SPKL(@"ARCHIVE_DOWNLOAD_HISTORY") selector:@selector(openDownloads)]];
    self.statusLabel = [UILabel new];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    [stack addArrangedSubview:self.statusLabel];
    self.stopButton.enabled = NO;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(accountChanged:) name:SPKAccountDidChangeNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[SPKAccountManager shared] refreshCurrentAccount];
    [self updateAccountLabel];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        if (self.running) [self stopScan];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)updateAccountLabel {
    NSString *name = SPKAccountManager.currentAccountUsername ?: SPKAccountManager.currentAccountPK;
    self.accountLabel.text = name.length ? [NSString stringWithFormat:@"@%@", name] : SPKL(@"ARCHIVE_DOWNLOAD_NO_ACCOUNT");
}

- (void)accountChanged:(NSNotification *)note {
    (void)note;
    if (self.running) [self finish:SPKL(@"ARCHIVE_DOWNLOAD_ACCOUNT_CHANGED")];
    [self updateAccountLabel];
}

- (void)startStories { [self start:YES]; }
- (void)startPosts { [self start:NO]; }
- (void)startStoriesDownload { [self startStories]; }
- (void)startPostsDownload { [self startPosts]; }
- (void)openDownloads { [SPKDownloadService presentDownloadsHistorySheet]; }
- (void)stopScan {
    if (!self.running) return;
    [self finish:SPKL(@"ARCHIVE_DOWNLOAD_STOPPED")];
}
- (void)retryFailed {
    if (self.running) return;
    [self start:self.startedOnce ? self.stories : YES];
}

- (void)recordDiagnostic:(NSDictionary *)event {
    if (!self.diagnosticEvents) self.diagnosticEvents = [NSMutableArray array];
    NSMutableDictionary *entry = [event mutableCopy] ?: [NSMutableDictionary dictionary];
    entry[@"queued"] = @(self.queued);
    entry[@"skipped"] = @(self.skipped);
    entry[@"unavailable"] = @(self.unavailable);
    [self.diagnosticEvents addObject:entry];
    if (self.diagnosticEvents.count > 80) [self.diagnosticEvents removeObjectAtIndex:0];
}

- (void)copyDiagnostics {
    NSDictionary *report = @{
        @"sparkle": @"1.7.3",
        @"instagram": [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"",
        @"mode": self.stories ? @"stories" : @"posts",
        @"running": @(self.running),
        @"queued": @(self.queued),
        @"skipped": @(self.skipped),
        @"unavailable": @(self.unavailable),
        @"last_failure": self.lastFailure ?: @"",
        @"events": self.diagnosticEvents ?: @[],
    };
    UIPasteboard.generalPasteboard.string = SPKArchiveSanitizedDiagnostics(report);
    self.statusLabel.text = SPKL(@"ARCHIVE_DOWNLOAD_DIAGNOSTICS_COPIED");
}

- (void)start:(BOOL)stories {
    if (self.running) return;
    [[SPKAccountManager shared] refreshCurrentAccount];
    NSString *owner = SPKAccountManager.currentAccountPK;
    if (!owner.length) {
        self.statusLabel.text = SPKL(@"ARCHIVE_DOWNLOAD_NO_ACCOUNT");
        return;
    }
    self.owner = owner;
    self.username = SPKAccountManager.currentAccountUsername;
    self.stories = stories;
    self.startedOnce = YES;
    self.queued = self.skipped = self.unavailable = 0;
    self.lastFailure = nil;
    self.diagnosticEvents = [NSMutableArray array];
    self.cursors = [NSMutableSet set];
    self.seenMedia = [NSMutableSet set];
    self.seenDays = [NSMutableSet set];
    self.pendingDownloads = [NSMutableArray array];
    self.queuedKeys = [NSMutableSet set];
    self.activeCursor = nil;
    self.recordedShellShape = NO;
    self.scanCompleted = NO;
    self.waitingForQueue = NO;
    // A new start always rescans from the beginning. Saved Photos items and
    // downloads already in the queue are skipped, so a stop, crash, or retry
    // can pick up anything that did not finish saving.
    [self recordDiagnostic:@{@"event": @"scan_started", @"mode": stories ? @"stories" : @"posts", @"resumed": @NO}];
    self.running = YES;
    NSUInteger generation = ++self.generation;
    self.storiesButton.enabled = self.postsButton.enabled = NO;
    self.stopButton.enabled = YES;
    self.statusLabel.text = SPKL(@"ARCHIVE_DOWNLOAD_SCANNING");
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self valid:generation]) return;
            if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
                [self finish:SPKL(@"ARCHIVE_DOWNLOAD_PERMISSION")];
                return;
            }
            [self fetchPage:nil generation:generation];
        });
    }];
}

- (BOOL)valid:(NSUInteger)generation {
    if (!self.running || self.generation != generation) return NO;
    [[SPKAccountManager shared] refreshCurrentAccount];
    if (!self.running || ![self.owner isEqualToString:SPKAccountManager.currentAccountPK]) {
        if (self.running) [self finish:SPKL(@"ARCHIVE_DOWNLOAD_ACCOUNT_CHANGED")];
        return NO;
    }
    return YES;
}

- (NSString *)counts {
    return [NSString stringWithFormat:SPKL(@"ARCHIVE_DOWNLOAD_COUNTS"), (unsigned long)self.queued,
            (unsigned long)self.skipped, (unsigned long)self.unavailable];
}

- (void)updateProgress {
    self.statusLabel.text = [NSString stringWithFormat:@"%@\n%@", SPKL(@"ARCHIVE_DOWNLOAD_SCANNING"), [self counts]];
}

- (void)finish:(NSString *)reason {
    if (!self.running) return;
    self.running = NO;
    self.waitingForQueue = NO;
    self.generation++;
    [self.pendingDownloads removeAllObjects];
    self.stopButton.enabled = NO;
    self.storiesButton.enabled = self.postsButton.enabled = YES;
    if (reason.length) self.lastFailure = reason;
    [self recordDiagnostic:@{@"event": @"scan_finished", @"reason": reason ?: @""}];
    self.statusLabel.text = [NSString stringWithFormat:@"%@\n%@", reason, [self counts]];
}

- (NSDictionary *)responseFromObjects:(NSArray<NSDictionary *> *)objects {
    for (NSDictionary *object in objects) {
        if (SPKArchiveDayShells(object).count || object[@"items"] || object[@"more_available"] || object[@"status"])
            return object;
    }
    return objects.firstObject;
}

- (void)request:(NSString *)path generation:(NSUInteger)generation completion:(void (^)(NSDictionary *))completion {
    if (![self valid:generation]) return;
    // Sequential requests, spaced apart; do not attempt to bypass rate limits,
    // challenges, login errors or retired API endpoints.
    [SPKInstagramAPI sendRawRequestWithMethod:@"GET" path:path body:nil completion:^(NSDictionary *response, NSData *data, NSInteger statusCode, NSError *error) {
        if (![self valid:generation]) return;
        NSArray *objects = response ? @[response] : SPKArchiveJSONObjects(data);
        NSDictionary *parsed = response ?: [self responseFromObjects:objects];
        NSMutableDictionary *event = [@{
            @"event": @"http",
            @"method": @"GET",
            @"path": [path componentsSeparatedByString:@"?"].firstObject ?: @"",
            @"status": @(statusCode),
            @"parsed": @(parsed != nil),
            @"keys": parsed.allKeys ?: @[],
            @"error_code": @(error.code),
        } mutableCopy];
        if (error || statusCode >= 400 || !SPKArchiveResponseLooksSuccessful(parsed, statusCode, error))
            [event addEntriesFromDictionary:SPKArchiveSanitizedErrorFields(parsed, statusCode, error)];
        [self recordDiagnostic:event];
        if (SPKArchiveResponseMustStop(parsed, statusCode) || !SPKArchiveResponseLooksSuccessful(parsed, statusCode, error)) {
            [self finish:SPKL(@"ARCHIVE_DOWNLOAD_REQUEST_FAILED")];
            return;
        }
        completion(parsed);
    }];
}

- (void)fetchPage:(NSString *)cursor generation:(NSUInteger)generation {
    if (self.stories) self.activeCursor = cursor;
    NSMutableArray *queries = [NSMutableArray array];
    if (self.stories) {
        // Instagram 460's IGMediaShellGalleryController loads this same endpoint
        // with include_memories and include_cover.
        [queries addObject:[NSURLQueryItem queryItemWithName:@"timezone_offset" value:@(NSTimeZone.localTimeZone.secondsFromGMT).stringValue]];
        [queries addObject:[NSURLQueryItem queryItemWithName:@"include_memories" value:@"0"]];
        [queries addObject:[NSURLQueryItem queryItemWithName:@"include_cover" value:@"1"]];
    }
    if (cursor.length) {
        [queries addObject:[NSURLQueryItem queryItemWithName:@"max_id" value:cursor]];
        if (self.stories) [queries addObject:[NSURLQueryItem queryItemWithName:@"cursor" value:cursor]];
    }
    NSString *path = SPKArchivePath(self.stories ? @"archive/reel/day_shells_paginated/" : @"feed/only_me_feed/", queries);
    [self request:path generation:generation completion:^(NSDictionary *response) {
        NSArray *items = self.stories ? SPKArchiveDayShells(response) : response[@"items"];
        BOOL invalid = NO;
        NSString *next = SPKArchiveNextCursor(response, self.cursors, &invalid);
        if (!next.length) {
            NSString *oldest = SPKArchiveString(response[@"oldest_media_ts"]);
            id more = response[@"more_available"];
            BOOL hasMore = [more respondsToSelector:@selector(boolValue)] && [more boolValue];
            if (self.stories && hasMore && oldest.length && ![self.cursors containsObject:oldest]) {
                [self.cursors addObject:oldest];
                next = oldest;
                invalid = NO;
            }
        }
        NSMutableDictionary *pageEvent = [@{
            @"event": @"page",
            @"item_count": @([items isKindOfClass:NSArray.class] ? items.count : 0),
            @"has_cursor": @(next.length > 0),
            @"more_available": response[@"more_available"] ?: NSNull.null,
            @"total_num_archive_media": response[@"total_num_archive_media"] ?: NSNull.null,
        } mutableCopy];
        if (self.stories && !self.recordedShellShape) {
            NSDictionary *first = SPKArchiveDictionary(items.firstObject);
            if (first) {
                self.recordedShellShape = YES;
                pageEvent[@"item_keys"] = first.allKeys ?: @[];
                pageEvent[@"item_types"] = SPKArchivePayloadFieldTypes(first);
                pageEvent[@"id_key"] = SPKArchiveDayIdentifierKey(first) ?: @"";
                pageEvent[@"id_shape"] = SPKArchiveIdentifierShape(SPKArchiveDayIdentifier(first));
            }
        }
        [self recordDiagnostic:pageEvent];
        if (![items isKindOfClass:NSArray.class] || invalid) {
            [self finish:SPKL(@"ARCHIVE_DOWNLOAD_INCOMPLETE")];
            return;
        }
        if (!self.stories) {
            [self enqueue:items generation:generation];
            [self continueWhenQueueHasRoom:generation block:^{
                [self continueWithCursor:next generation:generation];
            }];
            return;
        }
        NSMutableArray *days = [NSMutableArray array];
        for (id raw in items) {
            NSDictionary *day = SPKArchiveDictionary(raw);
            NSString *dayID = SPKArchiveDayIdentifier(day);
            if (!dayID.length) {
                self.unavailable++;
                continue;
            }
            if ([self.seenDays containsObject:dayID]) continue;
            [days addObject:dayID];
            NSArray *embedded = day[@"items"];
            if ([embedded isKindOfClass:NSArray.class] && embedded.count)
                [self enqueue:embedded generation:generation];
        }
        [self continueWhenQueueHasRoom:generation block:^{
            [self fetchDays:days index:0 next:next generation:generation];
        }];
    }];
}

- (void)continueWithCursor:(NSString *)cursor generation:(NSUInteger)generation {
    if (![self valid:generation]) return;
    if (!cursor.length) {
        self.scanCompleted = YES;
        [self finish:self.unavailable ? SPKL(@"ARCHIVE_DOWNLOAD_PARTIAL") : SPKL(@"ARCHIVE_DOWNLOAD_DONE")];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([self valid:generation]) [self fetchPage:cursor generation:generation];
    });
}

- (void)fetchDays:(NSArray<NSString *> *)days index:(NSUInteger)index next:(NSString *)next generation:(NSUInteger)generation {
    if (![self valid:generation]) return;
    if (index >= days.count) {
        [self continueWithCursor:next generation:generation];
        return;
    }
    NSUInteger count = MIN((NSUInteger)10, days.count - index);
    NSArray *batch = [days subarrayWithRange:NSMakeRange(index, count)];
    [self loadStoryBatch:batch days:days index:index next:next generation:generation attempt:0];
}

- (NSDictionary *)storiesPayloadForBatch:(NSArray<NSString *> *)batch {
    NSMutableDictionary *payload = [@{
        @"reel_ids": batch ?: @[],
        @"reason": @"on_tap",
        @"source": @"archive",
        @"batch_size": @(batch.count),
    } mutableCopy];
    NSString *uuid = UIDevice.currentDevice.identifierForVendor.UUIDString;
    if (uuid.length) payload[@"_uuid"] = uuid;
    if (self.owner.length) payload[@"_uid"] = self.owner;
    return payload;
}

- (void)loadStoryBatch:(NSArray<NSString *> *)batch days:(NSArray<NSString *> *)days index:(NSUInteger)index
                  next:(NSString *)next generation:(NSUInteger)generation attempt:(NSUInteger)attempt {
    if (![self valid:generation]) return;
    NSDictionary *payload = [self storiesPayloadForBatch:batch];
    NSString *signedBody = SPKArchiveSignedBody(payload);
    if (!signedBody.length) {
        [self finish:SPKL(@"ARCHIVE_DOWNLOAD_INCOMPLETE")];
        return;
    }
    // Instagram 460's IGScopedNetworker sends private POSTs as signed_body.
    // The archive read does not archive, unarchive, mark viewed, or edit anything.
    [self recordDiagnostic:@{
        @"event": @"reels_request",
        @"method": @"POST",
        @"path": @"feed/reels_media_stream/",
        @"signed": @YES,
        @"attempt": @(attempt),
        @"fields": SPKArchivePayloadFieldTypes(@{@"signed_body": signedBody}),
        @"payload_fields": SPKArchivePayloadFieldTypes(payload),
        @"reel_count": @(batch.count),
        @"id_shape": SPKArchiveIdentifierShape(batch.firstObject),
    }];
    [SPKInstagramAPI sendRawRequestWithMethod:@"POST" path:@"feed/reels_media_stream/"
        body:@{@"signed_body": signedBody}
        completion:^(NSDictionary *response, NSData *data, NSInteger statusCode, NSError *error) {
        if (![self valid:generation]) return;
        NSArray *objects = SPKArchiveJSONObjects(data);
        if (response) objects = [@[response] arrayByAddingObjectsFromArray:objects];
        NSDictionary *byID = SPKArchiveReelsByID(objects);
        NSMutableDictionary *event = [@{
            @"event": @"reels",
            @"method": @"POST",
            @"path": @"feed/reels_media_stream/",
            @"status": @(statusCode),
            @"object_count": @(objects.count),
            @"reel_count": @(byID.count),
            @"error_code": @(error.code),
            @"attempt": @(attempt),
        } mutableCopy];
        if (error || statusCode >= 400) [event addEntriesFromDictionary:SPKArchiveSanitizedErrorFields(response, statusCode, error)];
        [self recordDiagnostic:event];
        if (SPKArchiveResponseMustStop(response, statusCode)) {
            [self finish:SPKL(@"ARCHIVE_DOWNLOAD_REQUEST_FAILED")];
            return;
        }
        BOOL transient = error && statusCode == 0;
        BOOL serverError = statusCode >= 500;
        if ((transient || serverError) && attempt < 2) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self loadStoryBatch:batch days:days index:index next:next generation:generation attempt:attempt + 1];
            });
            return;
        }
        BOOL httpOK = !error && statusCode > 0 && statusCode < 400;
        if (httpOK && byID.count) {
            [self handleDayBatch:batch reels:byID days:days index:index next:next generation:generation];
            return;
        }
        // Fall back to the dictionary reel endpoint with the same archive reel ids.
        // Do this for an empty stream and for a rejected unsigned-style body, but
        // never for login, challenge or rate-limit responses.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (![self valid:generation]) return;
            NSString *ids = SPKArchiveReelIDsJSON(batch);
            if (!ids.length) {
                [self finish:SPKL(@"ARCHIVE_DOWNLOAD_INCOMPLETE")];
                return;
            }
            NSString *path = SPKArchivePath(@"feed/reels_media/", @[[NSURLQueryItem queryItemWithName:@"reel_ids" value:ids]]);
            [self request:path generation:generation completion:^(NSDictionary *legacy) {
                NSDictionary *legacyReels = SPKArchiveReelsByID(legacy ? @[legacy] : @[]);
                [self handleDayBatch:batch reels:legacyReels days:days index:index next:next generation:generation];
            }];
        });
    }];
}

- (void)handleDayBatch:(NSArray<NSString *> *)batch reels:(NSDictionary *)byID
                  days:(NSArray<NSString *> *)days index:(NSUInteger)index next:(NSString *)next
            generation:(NSUInteger)generation {
    if (![self valid:generation]) return;
    NSMutableArray *media = [NSMutableArray array];
    for (NSString *dayID in batch) {
        [self.seenDays addObject:dayID];
        NSDictionary *reel = SPKArchiveReelForIdentifier(byID, dayID);
        NSArray *items = reel[@"items"];
        if (![items isKindOfClass:NSArray.class] || !items.count) {
            self.unavailable++;
            continue;
        }
        [media addObjectsFromArray:items];
    }
    [self enqueue:media generation:generation];
    [self continueWhenQueueHasRoom:generation block:^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [self fetchDays:days index:index + batch.count next:next generation:generation];
        });
    }];
}

- (NSString *)mediaKeyForMetadata:(SPKGallerySaveMetadata *)metadata fallback:(NSString *)fallback {
    if (metadata.sourceMediaPK.length)
        return [NSString stringWithFormat:@"%@:%@", metadata.sourceMediaPK, metadata.sourceMediaURLString ?: @""];
    return fallback ?: @"";
}

- (void)rememberQueuedDownloads {
    NSArray *jobs = [[[SPKDownloadService shared] jobsMatchingFilter:SPKDownloadHistoryFilterActive]
        arrayByAddingObjectsFromArray:[[SPKDownloadService shared] jobsMatchingFilter:SPKDownloadHistoryFilterQueued]];
    for (SPKDownloadJob *job in jobs) {
        if (job.request.destination != SPKDownloadDestinationPhotos || ![job.ownerAccountPK isEqualToString:self.owner]) continue;
        for (SPKDownloadItem *item in job.items) {
            if (SPKDownloadStateIsTerminal(item.state)) continue;
            NSString *key = [self mediaKeyForMetadata:item.metadata fallback:item.itemID];
            if (key.length) [self.queuedKeys addObject:key];
        }
    }
}

- (NSUInteger)outstandingDownloadCount {
    NSUInteger count = 0;
    NSArray *jobs = [[[SPKDownloadService shared] jobsMatchingFilter:SPKDownloadHistoryFilterActive]
        arrayByAddingObjectsFromArray:[[SPKDownloadService shared] jobsMatchingFilter:SPKDownloadHistoryFilterQueued]];
    for (SPKDownloadJob *job in jobs) {
        if (job.request.destination != SPKDownloadDestinationPhotos || ![job.ownerAccountPK isEqualToString:self.owner]) continue;
        for (SPKDownloadItem *item in job.items) {
            if (!SPKDownloadStateIsTerminal(item.state)) count++;
        }
    }
    return count;
}

- (void)flushPendingDownloads:(NSUInteger)generation {
    if (![self valid:generation]) return;
    static NSUInteger const kSPKArchiveSubmitChunk = 12;
    static NSUInteger const kSPKArchiveMaxOutstanding = 24;
    while (self.pendingDownloads.count && [self outstandingDownloadCount] < kSPKArchiveMaxOutstanding) {
        NSUInteger count = MIN(kSPKArchiveSubmitChunk, self.pendingDownloads.count);
        NSArray *chunk = [self.pendingDownloads subarrayWithRange:NSMakeRange(0, count)];
        [self.pendingDownloads removeObjectsInRange:NSMakeRange(0, count)];
        for (SPKDownloadItemRequest *item in chunk) item.index = 0;
        for (NSUInteger i = 0; i < chunk.count; i++) ((SPKDownloadItemRequest *)chunk[i]).index = i;
        SPKDownloadRequest *request = [SPKDownloadRequest requestWithItems:chunk destination:SPKDownloadDestinationPhotos];
        request.sourceSurface = self.stories ? SPKDownloadSourceSurfaceStories : SPKDownloadSourceSurfaceFeed;
        request.duplicatePolicy = SPKDownloadDuplicatePolicySkipExisting;
        request.presentationMode = SPKDownloadPresentationModeQuiet;
        request.titleOverride = self.stories ? SPKL(@"ARCHIVE_DOWNLOAD_STORIES") : SPKL(@"ARCHIVE_DOWNLOAD_POSTS");
        self.queued += count;
        [[SPKDownloadService shared] submitRequest:request completion:^(NSString *jobID, NSError *error) {
            if (![self valid:generation]) return;
            if (!jobID.length || error) {
                self.queued = self.queued > count ? self.queued - count : 0;
                self.unavailable += count;
                [self finish:SPKL(@"ARCHIVE_DOWNLOAD_INCOMPLETE")];
            }
        }];
    }
    if ([self valid:generation]) [self updateProgress];
}

- (void)continueWhenQueueHasRoom:(NSUInteger)generation block:(void (^)(void))block {
    if (![self valid:generation] || !block) return;
    [self flushPendingDownloads:generation];
    if (![self valid:generation]) return;
    static NSUInteger const kSPKArchiveMaxOutstanding = 24;
    if (self.pendingDownloads.count == 0 && [self outstandingDownloadCount] <= kSPKArchiveMaxOutstanding) {
        self.waitingForQueue = NO;
        block();
        return;
    }
    self.waitingForQueue = YES;
    [self updateProgress];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self continueWhenQueueHasRoom:generation block:block];
    });
}

- (void)enqueue:(NSArray *)raw generation:(NSUInteger)generation {
    if (![self valid:generation]) return;
    if (!self.queuedKeys.count) [self rememberQueuedDownloads];
    NSUInteger unavailable = 0;
    NSArray *entries = SPKArchiveMediaEntries(raw, self.owner, &unavailable);
    self.unavailable += unavailable;
    if (!self.pendingDownloads) self.pendingDownloads = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
        NSString *key = [NSString stringWithFormat:@"%@:%@", entry[@"pk"], entry[@"index"]];
        if ([self.seenMedia containsObject:key]) {
            self.skipped++;
            continue;
        }
        [self.seenMedia addObject:key];
        BOOL video = [entry[@"type"] integerValue] == 2;
        SPKGallerySaveMetadata *meta = [SPKGallerySaveMetadata new];
        meta.source = self.stories ? SPKGallerySourceStories : SPKGallerySourceFeed;
        meta.sourceUserPK = self.owner;
        meta.sourceUsername = self.username;
        meta.sourceMediaPK = entry[@"pk"];
        meta.sourceMediaCode = entry[@"code"];
        NSUInteger slide = [entry[@"index"] unsignedIntegerValue];
        if (slide) {
            meta.sourceMediaURLString = [NSString stringWithFormat:@"https://www.instagram.com/p/%@/?img_index=%lu",
                                         meta.sourceMediaCode ?: @"", (unsigned long)slide];
        }
        NSTimeInterval date = [entry[@"taken_at"] doubleValue];
        if (date > 0 && date <= NSDate.date.timeIntervalSince1970) {
            meta.importPostedDate = [NSDate dateWithTimeIntervalSince1970:date];
            meta.preservePhotosCreationDate = YES;
        }
        meta.pixelWidth = [entry[@"width"] intValue];
        meta.pixelHeight = [entry[@"height"] intValue];
        NSString *queuedKey = [self mediaKeyForMetadata:meta fallback:key];
        if ([self.queuedKeys containsObject:queuedKey]) {
            self.skipped++;
            continue;
        }
        if ([SPKDownloadDuplicatePolicy destinationContainsMediaForMetadata:meta
                mediaType:video ? SPKGalleryMediaTypeVideo : SPKGalleryMediaTypeImage destination:SPKDownloadDestinationPhotos]) {
            self.skipped++;
            continue;
        }
        SPKDownloadItemRequest *item = [SPKDownloadItemRequest itemWithRemoteURL:[NSURL URLWithString:entry[@"url"]]
                           mediaKind:video ? SPKDownloadMediaKindVideo : SPKDownloadMediaKindImage];
        item.metadata = meta;
        item.preferredFileExtension = video ? @"mp4" : @"jpg";
        [self.pendingDownloads addObject:item];
        [self.queuedKeys addObject:queuedKey];
    }
    [self flushPendingDownloads:generation];
}

@end
