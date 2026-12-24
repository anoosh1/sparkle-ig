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
/// Day shells from Instagram 460's archive pagination response. The payload may
/// use `items` or another array of day objects; IDs are not required to use a
/// historical `archiveDay:` prefix.
NSArray<NSDictionary *> *SPKArchiveDayShells(NSDictionary *_Nullable response);
NSString *_Nullable SPKArchiveDayIdentifier(NSDictionary *_Nullable day);
/// Parse a dictionary, JSON array, or streamed sequence of JSON objects.
NSArray<NSDictionary *> *SPKArchiveJSONObjects(NSData *_Nullable data);
NSDictionary *SPKArchiveReelsByID(NSArray<NSDictionary *> *objects);
/// HTTP 2xx with a usable archive payload is success even when `status` is absent.
BOOL SPKArchiveResponseLooksSuccessful(NSDictionary *_Nullable response, NSInteger statusCode, NSError *_Nullable error);
NSString *SPKArchiveSanitizedDiagnostics(NSDictionary *fields);
NS_ASSUME_NONNULL_END
