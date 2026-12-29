#import <Foundation/Foundation.h>

// Source-only adapter. The caller owns admission and exact object resolution.
// No store initialization, runtime loading, or user-facing entry point here.
typedef NS_ENUM(NSUInteger, RHOperation) {
    RHAttach, RHDetach, RHCreateChild, RHCreateGroup, RHGroupList, RHUngroupList
};

@interface RHHierarchy : NSObject
// Every returned relationship uses native identifiers, never titles or row numbers.
// nil means unknown, not an empty family.
+ (NSDictionary *)reminder:(id)item;
+ (NSDictionary *)list:(id)item;
+ (NSArray *)groups:(id)account;

// Stage exactly one edit on a fresh, unsaved request. On failure discard it.
// Attach/detach use (child,parent), group/ungroup use (list,group).
// Creation uses (parent,nil) or (account,nil) and a supplied name.
+ (BOOL)stage:(RHOperation)op request:(id)request item:(id)item
       parent:(id)parent name:(NSString *)name createdID:(NSString **)created;

// Compare full relationship snapshots, including the inverse relationship.
// Input maps are keyed by native UUID string. Include every affected endpoint.
+ (BOOL)verify:(RHOperation)op child:(NSString *)child parent:(NSString *)parent
        before:(NSDictionary *)before after:(NSDictionary *)after;
@end

// An admitted host must resolve a fresh set of objects for each read. A frame
// binds a complete relationship map to independently obtained field guards.
// Keep host handles local. Do not serialize objects into an MCP request.
@protocol RHHost <NSObject>
- (BOOL)admittedFor:(RHOperation)operation;
- (NSDictionary *)freshFrame;
- (id)modelForID:(NSString *)key;
- (id)newSaveRequest;
- (BOOL)createdFieldsMatch:(NSString *)identifier name:(NSString *)name;
@end

@interface RHTransaction : NSObject
+ (NSString *)run:(RHOperation)operation host:(id<RHHost>)host
            child:(NSString *)child parent:(NSString *)parent
             name:(NSString *)name expected:(NSDictionary *)frame;
@end

// Resolve only a caller-admitted native ID, never a title or EventKit external ID.
typedef NS_ENUM(NSUInteger, RHKind) { RHReminder, RHList, RHAccount };
@interface RHLookup : NSObject
+ (id)fetch:(RHKind)kind uuid:(NSUUID *)uuid inStore:(id)store
    modelClass:(Class)modelClass;
@end
