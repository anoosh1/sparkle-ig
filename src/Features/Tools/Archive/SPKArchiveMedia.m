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

NSArray<NSDictionary *> *SPKArchiveDayShells(NSDictionary *response) {
    if (![response isKindOfClass:NSDictionary.class]) return @[];
    for (NSString *key in @[@"items", @"days", @"archive_days", @"reel_shells", @"media_shells"]) {
        NSArray *items = SPKArchiveArray(response[key]);
        if (items.count) {
            NSMutableArray *days = [NSMutableArray array];
            for (id raw in items) {
                NSDictionary *day = SPKArchiveDict(raw);
                if (day) [days addObject:day];
            }
            if (days.count) return days;
        }
    }
    return @[];
}

NSString *SPKArchiveDayIdentifier(NSDictionary *day) {
    if (![day isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *key in @[@"id", @"reel_id", @"reel_pk", @"pk", @"strong_id__"]) {
        NSString *value = SPKArchiveString(day[key]);
        if (value.length) return value;
    }
    NSDictionary *reel = SPKArchiveDict(day[@"reel"]) ?: SPKArchiveDict(day[@"media"]);
    return reel ? SPKArchiveDayIdentifier(reel) : nil;
}

static void SPKArchiveCollectJSON(id parsed, NSMutableArray<NSDictionary *> *objects) {
    if ([parsed isKindOfClass:NSDictionary.class]) {
        [objects addObject:parsed];
        return;
    }
    if ([parsed isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)parsed) SPKArchiveCollectJSON(item, objects);
    }
}

NSArray<NSDictionary *> *SPKArchiveJSONObjects(NSData *data) {
    if (!data.length) return @[];
    NSMutableArray<NSDictionary *> *objects = [NSMutableArray array];
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (parsed) {
        SPKArchiveCollectJSON(parsed, objects);
        return objects;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text.length) return @[];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!trimmed.length) continue;
        NSData *lineData = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
        id lineParsed = lineData ? [NSJSONSerialization JSONObjectWithData:lineData options:0 error:nil] : nil;
        if (lineParsed) SPKArchiveCollectJSON(lineParsed, objects);
    }
    return objects;
}

NSDictionary *SPKArchiveReelsByID(NSArray<NSDictionary *> *objects) {
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    for (NSDictionary *response in objects) {
        if (![response isKindOfClass:NSDictionary.class]) continue;
        for (NSString *field in @[@"reels", @"reels_media"]) {
            id reels = response[field];
            if ([reels isKindOfClass:NSDictionary.class]) [byID addEntriesFromDictionary:reels];
            if ([reels isKindOfClass:NSArray.class]) {
                for (id raw in reels) {
                    NSDictionary *reel = SPKArchiveDict(raw);
                    NSString *key = SPKArchiveDayIdentifier(reel);
                    if (key.length) byID[key] = reel;
                }
            }
        }
        NSString *ownID = SPKArchiveDayIdentifier(response);
        if (ownID.length && SPKArchiveArray(response[@"items"])) byID[ownID] = response;
        for (NSString *key in response) {
            NSDictionary *reel = SPKArchiveDict(response[key]);
            if (reel && (SPKArchiveArray(reel[@"items"]) || [key containsString:@":"] || [key hasPrefix:@"archive"]))
                byID[key] = reel;
        }
    }
    return byID;
}

BOOL SPKArchiveResponseLooksSuccessful(NSDictionary *response, NSInteger statusCode, NSError *error) {
    if (error) return NO;
    if (statusCode > 0 && (statusCode < 200 || statusCode >= 300)) return NO;
    if (![response isKindOfClass:NSDictionary.class]) return NO;
    NSString *status = SPKArchiveString(response[@"status"]);
    if (status.length && ![status isEqualToString:@"ok"]) return NO;
    return YES;
}

static BOOL SPKArchiveDiagnosticKeyIsSensitive(NSString *key) {
    NSString *lower = key.lowercaseString;
    for (NSString *token in @[@"cookie", @"token", @"auth", @"session", @"password", @"csrf", @"url", @"uri"]) {
        if ([lower containsString:token]) return YES;
    }
    return NO;
}

static id SPKArchiveSanitizeValue(id value);

static NSDictionary *SPKArchiveSanitizeDictionary(NSDictionary *dict) {
    NSMutableDictionary *clean = [NSMutableDictionary dictionary];
    for (id key in dict) {
        if (![key isKindOfClass:NSString.class] || SPKArchiveDiagnosticKeyIsSensitive(key)) continue;
        id sanitized = SPKArchiveSanitizeValue(dict[key]);
        if (sanitized) clean[key] = sanitized;
    }
    return clean;
}

static id SPKArchiveSanitizeValue(id value) {
    if ([value isKindOfClass:NSDictionary.class]) return SPKArchiveSanitizeDictionary(value);
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *items = [NSMutableArray array];
        for (id item in (NSArray *)value) {
            id sanitized = SPKArchiveSanitizeValue(item);
            if (sanitized) [items addObject:sanitized];
            if (items.count >= 12) break;
        }
        return items;
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *string = value;
        if ([string.lowercaseString hasPrefix:@"http"] || [string containsString:@"cdninstagram"] || [string containsString:@"fbcdn"])
            return @"<redacted>";
        return string.length > 180 ? [[string substringToIndex:180] stringByAppendingString:@"…"] : string;
    }
    if ([value isKindOfClass:NSNumber.class] || value == NSNull.null) return value;
    return nil;
}

NSString *SPKArchiveSanitizedDiagnostics(NSDictionary *fields) {
    NSDictionary *clean = SPKArchiveSanitizeDictionary(fields ?: @{});
    NSData *data = [NSJSONSerialization dataWithJSONObject:clean options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"{}";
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
