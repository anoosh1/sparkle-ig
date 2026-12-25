#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#import "../src/Features/Tools/Archive/SPKArchiveMedia.h"

static void check(BOOL result, NSString *message) {
    if (!result) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

int main(void) {
    @autoreleasepool {
        NSDictionary *owner = @{@"pk":@"42"};
        NSDictionary *small = @{@"url":@"https://s.cdninstagram.com/small.jpg", @"width":@100, @"height":@100};
        NSDictionary *big = @{@"url":@"https://s.cdninstagram.com/big.jpg", @"width":@1000, @"height":@1000};
        NSDictionary *bad = @{@"url":@"https://cdninstagram.com.attacker.example/image.jpg", @"width":@10000, @"height":@10000};
        NSDictionary *image = @{@"pk":@"100", @"user":owner, @"media_type":@1, @"taken_at":@1700000000,
                                 @"image_versions2":@{@"candidates":@[small, bad, big]}};
        NSDictionary *video = @{@"pk":@"101", @"media_type":@2, @"video_versions":@[
            @{@"url":@"https://v.fbcdn.net/clip.mp4", @"width":@720, @"height":@1280}]};
        NSDictionary *carousel = @{@"pk":@"200", @"user":owner, @"media_type":@8, @"taken_at":@1700000001,
                                    @"carousel_media":@[image, video]};
        NSDictionary *foreign = @{@"pk":@"300", @"user":@{@"pk":@"99"}, @"media_type":@1,
                                   @"image_versions2":@{@"candidates":@[small]}};
        NSDictionary *unknown = @{@"pk":@"400", @"media_type":@1, @"image_versions2":@{@"candidates":@[small]}};
        NSUInteger rejected = 0;
        NSArray *entries = SPKArchiveMediaEntries(@[image, @{@"media":carousel}, foreign, unknown, NSNull.null], @"42", &rejected);
        check(entries.count == 3 && rejected == 3, @"ownership, wrapping and carousel parsing");
        check([entries[0][@"url"] isEqual:big[@"url"]], @"choose largest trusted candidate");
        check([entries[1][@"pk"] isEqual:@"200"] && [entries[1][@"index"] isEqual:@1], @"carousel parent identity");
        check([entries[2][@"type"] isEqual:@2] && [entries[2][@"taken_at"] isEqual:@1700000001], @"video and inherited date");
        NSDictionary *invalidVideo = @{@"pk":@"500", @"user":owner, @"media_type":@2,
                                       @"image_versions2":@{@"candidates":@[small]}};
        check(SPKArchiveMediaEntries(@[invalidVideo], @"42", &rejected).count == 0 && rejected == 1, @"never substitute a video thumbnail");
        NSMutableSet *cursors = [NSMutableSet set];
        BOOL invalid = YES;
        check([SPKArchiveNextCursor(@{@"max_id":@"abc", @"more_available":@YES}, cursors, &invalid) isEqual:@"abc"] && !invalid, @"first cursor");
        check(!SPKArchiveNextCursor(@{@"max_id":@"abc"}, cursors, &invalid) && invalid, @"repeated cursor");
        check(!SPKArchiveNextCursor(@{@"more_available":@YES}, cursors, &invalid) && invalid, @"missing cursor on nonterminal page");
        check(!SPKArchiveNextCursor(@{@"more_available":@NO, @"max_id":@"abc"}, cursors, &invalid) && !invalid, @"explicit terminal page");
        check([SPKArchiveNextCursor(@{@"next_max_id":@"xyz"}, cursors, &invalid) isEqual:@"xyz"] && !invalid, @"next_max_id");
        NSDictionary *shellPage = @{@"items":@[@{@"id":@"day-1", @"media_count":@2}], @"oldest_media_ts":@"99", @"more_available":@YES};
        NSArray *shells = SPKArchiveDayShells(shellPage);
        check(shells.count == 1 && [SPKArchiveDayIdentifier(shells[0]) isEqual:@"day-1"], @"Instagram 460 day shells without archiveDay prefix");
        NSDictionary *covered = @{@"id":@"archiveDay:9", @"cover_media":@{@"id":@"media-1"}, @"reel_id":@"other"};
        check([SPKArchiveDayIdentifier(covered) isEqual:@"archiveDay:9"] && [SPKArchiveDayIdentifierKey(covered) isEqual:@"id"], @"day reel id wins over cover media id");
        check([SPKArchiveIdentifierShape(@"archiveDay:9") isEqual:@"prefixed"] && [SPKArchiveIdentifierShape(@"42") isEqual:@"numeric"], @"identifier shape omits the id");
        NSDictionary *payload = @{@"reel_ids":@[@"archiveDay:9"], @"reason":@"on_tap", @"source":@"archive", @"batch_size":@1};
        NSDictionary *types = SPKArchivePayloadFieldTypes(payload);
        check([types[@"reel_ids"] isEqual:@"array"] && [types[@"batch_size"] isEqual:@"number"] && types[@"signed_body"] == nil, @"payload diagnostics record types only");
        NSString *signedBody = SPKArchiveSignedBody(payload);
        check([signedBody hasPrefix:@"SIGNATURE."] && [signedBody containsString:@"reel_ids"] && [SPKArchiveReelIDsJSON(@[@"archiveDay:9"]) containsString:@"archiveDay:9"], @"Instagram 460 signed archive body");
        NSDictionary *challenge = SPKArchiveSanitizedErrorFields(@{@"message":@"challenge_required", @"status":@"fail", @"checkpoint_url":@"https://i.instagram.com/challenge/"}, 400, nil);
        check([challenge[@"message"] isEqual:@"challenge_required"] && challenge[@"checkpoint_url"] == nil && SPKArchiveResponseMustStop(@{@"message":@"challenge_required"}, 400), @"challenge responses stop and drop checkpoint URLs");
        check(!SPKArchiveResponseMustStop(@{@"message":@"Invalid request"}, 400), @"plain rejected media request can fall back");
        NSDictionary *mapped = SPKArchiveReelForIdentifier(@{@"other":@{@"id":@"archiveDay:9", @"items":@[]}}, @"archiveDay:9");
        check([mapped[@"id"] isEqual:@"archiveDay:9"], @"reel lookup matches the day id inside the reel");
        check(SPKArchiveResponseLooksSuccessful(@{@"items":@[]}, 200, nil), @"missing status is accepted on HTTP success");
        check(!SPKArchiveResponseLooksSuccessful(@{@"status":@"fail"}, 200, nil), @"explicit failure status");
        NSData *stream = [@"{\"id\":\"day-1\",\"items\":[{\"pk\":\"9\"}]}\n{\"id\":\"day-2\",\"items\":[]}\n" dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *reels = SPKArchiveReelsByID(SPKArchiveJSONObjects(stream));
        check(reels[@"day-1"] && reels[@"day-2"], @"streamed reels_media_stream objects");
        NSString *diagnostics = SPKArchiveSanitizedDiagnostics(@{
            @"status":@403, @"url":@"https://scontent.cdninstagram.com/private.jpg", @"cookie":@"secret", @"signed_body":@"SIGNATURE.secret", @"path":@"archive/reel/day_shells_paginated/"
        });
        check([diagnostics containsString:@"403"] && ![diagnostics containsString:@"cdninstagram"] && ![diagnostics containsString:@"secret"] && ![diagnostics containsString:@"SIGNATURE"], @"diagnostics redact media URLs, cookies and signed bodies");
        puts("Archive parser tests passed");
    }
    return 0;
}
