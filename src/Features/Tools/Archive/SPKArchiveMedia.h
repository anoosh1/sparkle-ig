#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// Parse only media belonging to the active account. Each output is one photo/video,
/// including individual carousel slides. Invalid, unsupported or non-owned media
/// increments skipped rather than being silently treated as downloaded.
NSArray<NSDictionary *> *SPKArchiveMediaEntries(NSArray *items, NSString *owner, NSUInteger *skipped);
/// The archive APIs use either max_id or next_max_id. A true more_available flag
/// without a usable cursor (or a repeated cursor) signals an incomplete scan.
NSString *_Nullable SPKArchiveNextCursor(NSDictionary *response, NSMutableSet<NSString *> *seen, BOOL *invalid);
NSString *_Nullable SPKArchiveString(id _Nullable value);
NS_ASSUME_NONNULL_END
