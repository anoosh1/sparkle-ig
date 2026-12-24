#import "SPKArchiveMedia.h"

NSString *SPKArchiveString(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return nil;
}

static NSDictionary *SPKArchiveDict(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSArray *SPKArchiveArray(id value) {
    return [value isKindOfClass:NSArray.class] ? value : nil;
}

static NSString *SPKArchiveOwner(NSDictionary *media) {
    NSDictionary *user = SPKArchiveDict(media[@"user"]);
    return SPKArchiveString(user[@"pk"]) ?: SPKArchiveString(user[@"id"]);
}

static NSDictionary *SPKArchiveBestCandidate(NSArray *candidates) {
    NSDictionary *best = nil;
    double bestArea = -1;
    for (id raw in candidates) {
        NSDictionary *candidate = SPKArchiveDict(raw);
        NSString *string = SPKArchiveString(candidate[@"url"]);
        NSURLComponents *parts = string.length ? [NSURLComponents componentsWithString:string] : nil;
        NSString *host = parts.host.lowercaseString;
        BOOL trusted = [host isEqualToString:@"cdninstagram.com"] || [host hasSuffix:@".cdninstagram.com"] ||
                       [host isEqualToString:@"fbcdn.net"] || [host hasSuffix:@".fbcdn.net"];
        if (!trusted || ![parts.scheme.lowercaseString isEqualToString:@"https"] || parts.user || parts.password ||
            (parts.port && parts.port.integerValue != 443) || !parts.URL) continue;
        double area = MAX(0, SPKArchiveString(candidate[@"width"]).doubleValue) *
                      MAX(0, SPKArchiveString(candidate[@"height"]).doubleValue);
        if (!best || area > bestArea) {
            best = candidate;
            bestArea = area;
        }
    }
    return best;
}

static void SPKArchiveAppend(NSDictionary *media, NSString *owner, NSDictionary *parent, NSUInteger index,
                             NSMutableArray *entries, NSUInteger *skipped) {
    NSString *mediaOwner = SPKArchiveOwner(media);
    // Require ownership on the parent/top-level item. A slide can omit its user
    // field; if it supplies one it must agree with the parent and active account.
    if (!media || (!parent && ![mediaOwner isEqualToString:owner]) ||
        (mediaOwner.length && ![mediaOwner isEqualToString:owner])) {
        (*skipped)++;
        return;
    }
    NSInteger type = SPKArchiveString(media[@"media_type"]).integerValue;
    if (type == 8 && !parent) {
        NSArray *slides = SPKArchiveArray(media[@"carousel_media"]);
        if (!slides.count) (*skipped)++;
        for (NSUInteger i = 0; i < slides.count; i++) SPKArchiveAppend(SPKArchiveDict(slides[i]), owner, media, i + 1, entries, skipped);
        return;
    }
    NSDictionary *identity = parent ?: media;
    NSString *pk = SPKArchiveString(identity[@"pk"]) ?: SPKArchiveString(identity[@"id"]);
    pk = [[pk componentsSeparatedByString:@"_"] firstObject];
    if (!pk.length || (type != 1 && type != 2)) {
        (*skipped)++;
        return;
    }
    NSArray *candidates = type == 2 ? SPKArchiveArray(media[@"video_versions"]) :
        SPKArchiveArray(SPKArchiveDict(media[@"image_versions2"])[@"candidates"]);
    NSDictionary *best = SPKArchiveBestCandidate(candidates);
    if (!best) {
        (*skipped)++;
        return;
    }
    NSString *code = SPKArchiveString(identity[@"code"]) ?: @"";
    NSTimeInterval taken = SPKArchiveString(media[@"taken_at"]).doubleValue;
    if (taken <= 0) taken = SPKArchiveString(identity[@"taken_at"]).doubleValue;
    [entries addObject:@{@"pk":pk, @"code":code, @"index":@(index), @"type":@(type), @"url":best[@"url"],
                         @"taken_at":@(taken), @"width":@(SPKArchiveString(best[@"width"]).intValue),
                         @"height":@(SPKArchiveString(best[@"height"]).intValue)}];
}

NSArray<NSDictionary *> *SPKArchiveMediaEntries(NSArray *items, NSString *owner, NSUInteger *skipped) {
    NSMutableArray *entries = [NSMutableArray array];
    NSUInteger rejected = 0;
    for (id raw in items) {
        NSDictionary *media = SPKArchiveDict(raw);
        NSDictionary *wrapped = SPKArchiveDict(media[@"media"]);
        SPKArchiveAppend(wrapped ?: media, owner, nil, 0, entries, &rejected);
    }
    if (skipped) *skipped = rejected;
    return entries;
}

NSString *SPKArchiveNextCursor(NSDictionary *response, NSMutableSet<NSString *> *seen, BOOL *invalid) {
    if (invalid) *invalid = NO;
    NSString *cursor = SPKArchiveString(response[@"next_max_id"]);
    if (!cursor.length) cursor = SPKArchiveString(response[@"max_id"]);
    id more = response[@"more_available"];
    BOOL hasMore = [more respondsToSelector:@selector(boolValue)] && [more boolValue];
    if ([more respondsToSelector:@selector(boolValue)] && !hasMore) return nil;
    if (!cursor.length) {
        if (invalid) *invalid = hasMore;
        return nil;
    }
    if ([seen containsObject:cursor]) {
        if (invalid) *invalid = YES;
        return nil;
    }
    [seen addObject:cursor];
    return cursor;
}
