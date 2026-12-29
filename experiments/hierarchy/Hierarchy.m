#import "Hierarchy.h"

// Only the selectors needed for the isolated adapter. No private headers.
@protocol RHModel <NSObject>
- (id)objectID;
- (NSUUID *)uuid;
- (id)storage;
- (id)accountID;
- (id)listID;
- (id)parentReminderID;
- (id)parentListID;
- (id)list;
- (id)subtaskContext;
- (id)sublistContext;
- (id)groupContext;
- (NSArray *)fetchRemindersWithError:(NSError **)error;
- (NSArray *)fetchListsWithError:(NSError **)error;
- (NSArray *)fetchGroupsWithError:(NSError **)error;
- (BOOL)isGroup;
- (BOOL)isShared;
- (BOOL)isUnsupported;
- (BOOL)isPlaceholder;
- (BOOL)daIsReadOnly;
- (BOOL)isCompleted;
- (BOOL)isRecurrent;
- (BOOL)canBeIncludedInGroup;
- (NSString *)name;
@end

@protocol RHRequest <NSObject>
- (id)updateReminder:(id)item;
- (id)updateAccount:(id)item;
- (id)updateList:(id)item;
- (id)addReminderWithTitle:(NSString *)title toReminderSubtaskContextChangeItem:(id)context;
- (id)addGroupWithName:(NSString *)name toAccountGroupContextChangeItem:(id)context;
- (void)addReminderChangeItem:(id)change;
- (void)addListChangeItem:(id)change;
- (void)removeFromParentReminder;
- (void)removeFromParent;
@end

static NSString *identifier(id<RHModel> key) {
    NSUUID *value = [key uuid];
    return [value isKindOfClass:NSUUID.class] ? value.UUIDString : nil;
}

static NSString *identity(id<RHModel> model) {
    return identifier([model objectID]);
}

static BOOL equal(id a, id b) {
    return a != nil && [a isEqual:b];
}

static BOOL writable(id<RHModel> list) {
    id<RHModel> storage = [list storage];
    return storage && ![list isShared] && ![storage daIsReadOnly] &&
           ![storage isPlaceholder] && ![storage isUnsupported];
}

static BOOL eligible(id<RHModel> reminder) {
    id<RHModel> storage = [reminder storage];
    id<RHModel> list = [reminder list];
    return storage && ![storage isUnsupported] && ![storage isCompleted] &&
           ![storage isRecurrent] && writable(list) &&
           equal(identity(list), identifier([storage listID])) &&
           equal(identifier([[list storage] accountID]), identifier([storage accountID]));
}

static NSDictionary *snapshot(id<RHModel> model, BOOL isList) {
    id<RHModel> storage = [model storage];
    NSString *key = identity(model), *account = identifier([storage accountID]);
    if (!key || !account || !equal(key, identity(storage))) return nil;
    BOOL group = isList && [storage isGroup];
    id rawParent = isList ? [storage parentListID] : [storage parentReminderID];
    NSString *parent = identifier(rawParent);
    if ((rawParent && !parent) || equal(key, parent) || (group && parent)) return nil;
    NSString *scope = isList ? account : identifier([storage listID]);
    if (!scope) return nil;
    NSError *error = nil;
    NSArray *members = @[];
    if (group) members = [[model sublistContext] fetchListsWithError:&error];
    else if (!isList) members = [[model subtaskContext] fetchRemindersWithError:&error];
    if (error || ![members isKindOfClass:NSArray.class] || members.count > 100 ||
        (parent && members.count)) return nil;
    NSMutableOrderedSet *children = [NSMutableOrderedSet orderedSet];
    for (id<RHModel> member in members) {
        id<RHModel> s = [member storage];
        NSString *cid = identity(member);
        if (!cid || !equal(cid, identity(s)) || equal(cid, key) ||
            [children containsObject:cid] || !equal(identifier([s accountID]), account)) return nil;
        if (group) {
            if ([s isGroup] || !equal(identifier([s parentListID]), key)) return nil;
        } else if (!equal(identifier([s listID]), scope) ||
                   !equal(identifier([s parentReminderID]), key)) return nil;
        [children addObject:cid];
    }
    return @{@"id":key, @"account":account, @"scope":scope,
             @"kind":isList ? (group ? @"group" : @"list") : @"reminder",
             @"parent":parent ?: NSNull.null, @"children":children.array};
}

static BOOL validName(NSString *name) {
    return [name isKindOfClass:NSString.class] && name.length <= 256 &&
           [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length;
}

@implementation RHHierarchy
+ (NSDictionary *)reminder:(id)item {
    @try { return snapshot(item, NO); } @catch (NSException *exception) { return nil; }
}

+ (NSDictionary *)list:(id)item {
    @try { return snapshot(item, YES); } @catch (NSException *exception) { return nil; }
}

+ (NSArray *)groups:(id<RHModel>)account {
    @try {
        NSString *aid = identity(account);
        NSError *error = nil;
        NSArray *groups = [[account groupContext] fetchGroupsWithError:&error];
        if (!aid || error || ![groups isKindOfClass:NSArray.class] || groups.count > 100) return nil;
        NSMutableArray *result = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        for (id group in groups) {
            NSDictionary *row = snapshot(group, YES);
            if (!equal(row[@"kind"], @"group") || !equal(row[@"account"], aid) ||
                [seen containsObject:row[@"id"]]) return nil;
            [seen addObject:row[@"id"]];
            [result addObject:row];
        }
        return result.copy;
    } @catch (NSException *exception) { return nil; }
}

+ (BOOL)stage:(RHOperation)op request:(id<RHRequest>)request item:(id<RHModel>)item
       parent:(id<RHModel>)parent name:(NSString *)name createdID:(NSString **)created {
    @try {
        if (!request || !item || op > RHUngroupList) return NO;
        if (op == RHCreateGroup || op == RHCreateChild) {
            if (!created || parent || !validName(name)) return NO;
            if (op == RHCreateGroup) {
                NSError *error = nil;
                NSArray *groups = [[item groupContext] fetchGroupsWithError:&error];
                if ([item isUnsupported] || !identity(item) || error || ![groups isKindOfClass:NSArray.class] ||
                    groups.count >= 100) return NO;
                for (id<RHModel> group in groups) {
                    NSString *existing = [[group storage] name];
                    if (![[group storage] isGroup] || !validName(existing) || [existing caseInsensitiveCompare:name] == NSOrderedSame ||
                        !equal(identifier([[group storage] accountID]), identity(item))) return NO;
                }
                id context = [[request updateAccount:item] groupContext];
                if (!context) return NO;
                *created = identity([request addGroupWithName:name toAccountGroupContextChangeItem:context]);
                return *created != nil;
            }
            NSDictionary *row = snapshot(item, NO);
            if (!eligible(item) || row[@"parent"] != NSNull.null ||
                [row[@"children"] count] >= 100) return NO;
            id context = [[request updateReminder:item] subtaskContext];
            if (!context) return NO;
            *created = identity([request addReminderWithTitle:name toReminderSubtaskContextChangeItem:context]);
            return *created != nil;
        }
        if (!parent || name) return NO;
        BOOL lists = op == RHGroupList || op == RHUngroupList;
        BOOL remove = op == RHDetach || op == RHUngroupList;
        NSDictionary *child = snapshot(item, lists), *root = snapshot(parent, lists);
        if (!child || !root || !equal(child[@"account"], root[@"account"]) ||
            !equal(child[@"scope"], root[@"scope"]) || equal(child[@"id"], root[@"id"]) ||
            root[@"parent"] != NSNull.null || [child[@"children"] count] ||
            !equal(child[@"kind"], lists ? @"list" : @"reminder") ||
            !equal(root[@"kind"], lists ? @"group" : @"reminder")) return NO;
        if (remove) {
            if (!equal(child[@"parent"], root[@"id"]) ||
                ![root[@"children"] containsObject:child[@"id"]]) return NO;
        } else if (child[@"parent"] != NSNull.null || [root[@"children"] count] >= 100 ||
                   [root[@"children"] containsObject:child[@"id"]]) return NO;
        if (lists) {
            if (!writable(item) || !writable(parent) || (!remove && ![item canBeIncludedInGroup])) return NO;
            id<RHRequest> change = [request updateList:item];
            if (!change) return NO;
            if (remove) [change removeFromParent];
            else {
                id<RHRequest> context = [[request updateList:parent] sublistContext];
                if (!context) return NO;
                [context addListChangeItem:change];
            }
        } else {
            if (!eligible(item) || !eligible(parent)) return NO;
            id<RHRequest> change = [request updateReminder:item];
            if (!change) return NO;
            if (remove) [change removeFromParentReminder];
            else {
                id<RHRequest> context = [[request updateReminder:parent] subtaskContext];
                if (!context) return NO;
                [context addReminderChangeItem:change];
            }
        }
        return YES;
    } @catch (NSException *exception) { return NO; }
}

+ (BOOL)verify:(RHOperation)op child:(NSString *)child parent:(NSString *)parent
        before:(NSDictionary *)before after:(NSDictionary *)after {
    @try {
        if (op > RHUngroupList || equal(child, parent) ||
            ![[NSUUID alloc] initWithUUIDString:child] ||
            ![[NSUUID alloc] initWithUUIDString:parent]) return NO;
        BOOL create = op == RHCreateChild || op == RHCreateGroup;
        BOOL remove = op == RHDetach || op == RHUngroupList;
        BOOL lists = op == RHGroupList || op == RHUngroupList;
        NSDictionary *old = before[child], *current = after[child], *root = before[parent];
        if (!equal(current[@"id"], child) || !equal(root[@"id"], parent) ||
            root[@"parent"] != NSNull.null || !equal(root[@"account"], current[@"account"]) ||
            !equal(root[@"scope"], current[@"scope"]) ||
            !equal(root[@"kind"], lists ? @"group" : op == RHCreateGroup ? @"account" : @"reminder") ||
            !equal(current[@"kind"], lists ? @"list" : op == RHCreateGroup ? @"group" : @"reminder") ||
            !equal(current[@"children"], @[]) || ![root[@"children"] isKindOfClass:NSArray.class] ||
            (create ? old != nil : !equal(old[@"id"], child))) return NO;
        if (op == RHCreateGroup && !equal(current[@"account"], parent)) return NO;
        if (!create && !equal(old[@"parent"], remove ? parent : NSNull.null)) return NO;
        NSMutableDictionary *expected = [before mutableCopy];
        NSMutableDictionary *newRoot = [root mutableCopy];
        NSMutableArray *members = [root[@"children"] mutableCopy];
        if ([members containsObject:child] != remove ||
            [NSSet setWithArray:members].count != members.count) return NO;
        if (remove) [members removeObject:child];
        else [members addObject:child];
        newRoot[@"children"] = members;
        expected[parent] = newRoot;
        NSMutableDictionary *leaf = [(create ? current : old) mutableCopy];
        leaf[@"parent"] = (remove || op == RHCreateGroup) ? NSNull.null : parent;
        expected[child] = leaf;
        return [expected isEqualToDictionary:after];
    } @catch (NSException *exception) { return NO; }
}
@end

@protocol RHSave <NSObject>
- (void)setSyncToCloudKit:(BOOL)sync;
- (BOOL)saveSynchronouslyWithError:(NSError **)error;
@end

// Frame guards include all stable user-authored fields except the requested
// edge. A revision guard additionally covers changes before the commit.
static BOOL validFrame(NSDictionary *frame) {
    if (![frame isKindOfClass:NSDictionary.class] || ![frame[@"revision"] isKindOfClass:NSString.class] ||
        ![frame[@"revision"] length]) return NO;
    NSDictionary *rows = frame[@"rows"], *fields = frame[@"fields"];
    if (![rows isKindOfClass:NSDictionary.class] || ![fields isKindOfClass:NSDictionary.class] ||
        !rows.count || rows.count > 102 || fields.count != rows.count) return NO;
    for (NSString *key in rows) {
        if (!equal(rows[key][@"id"], key) || ![fields[key] isKindOfClass:NSString.class] ||
            ![fields[key] length]) return NO;
    }
    return YES;
}

@implementation RHTransaction
+ (NSString *)run:(RHOperation)op host:(id<RHHost>)host
            child:(NSString *)child parent:(NSString *)parent
             name:(NSString *)name expected:(NSDictionary *)frame {
    BOOL attempted = NO;
    @try {
        if (op > RHUngroupList || ![host admittedFor:op]) return @"unavailable";
        BOOL create = op == RHCreateChild || op == RHCreateGroup;
        if (!validFrame(frame) || !frame[@"rows"][parent] ||
            (create ? child != nil : !frame[@"rows"][child])) return @"invalid_input";
        if (!equal(frame, [host freshFrame])) return @"stale";
        BOOL lists = op == RHGroupList || op == RHUngroupList;
        id root = [host modelForID:parent], leaf = create ? nil : [host modelForID:child];
        if (!equal(identity(root), parent) || (!create && !equal(identity(leaf), child))) return @"identity_mismatch";
        // Reject stale handles even if the host provided a current frame.
        if (op == RHCreateGroup) {
            NSArray *groups = [RHHierarchy groups:root];
            if (!groups || !equal([groups valueForKey:@"id"], frame[@"rows"][parent][@"children"]) ||
                !equal(frame[@"rows"][parent][@"kind"], @"account")) return @"stale";
        } else if (!equal(snapshot(root, lists), frame[@"rows"][parent]) ||
                   (!create && !equal(snapshot(leaf, lists), frame[@"rows"][child]))) {
            return @"stale";
        }
        id<RHSave> request = [host newSaveRequest];
        if (!request || ![request respondsToSelector:@selector(saveSynchronouslyWithError:)] ||
            ![request respondsToSelector:@selector(setSyncToCloudKit:)]) return @"unavailable";
        [request setSyncToCloudKit:YES];
        NSString *created = nil;
        if (![RHHierarchy stage:op request:request item:create ? root : leaf
                        parent:create ? nil : root name:name createdID:&created]) return @"rejected";
        if (create) {
            child = created;
            if (![[NSUUID alloc] initWithUUIDString:child] || frame[@"rows"][child]) return @"identity_mismatch";
        }
        if (![host admittedFor:op] || !equal(frame, [host freshFrame])) return @"stale";
        NSError *error = nil;
        attempted = YES;
        BOOL saved = [request saveSynchronouslyWithError:&error];
        NSDictionary *after = [host freshFrame];
        if (!saved || error || !validFrame(after)) return @"verification_pending";
        if (![RHHierarchy verify:op child:child parent:parent before:frame[@"rows"] after:after[@"rows"]])
            return @"verification_pending";
        for (NSString *key in frame[@"fields"])
            if (!equal(frame[@"fields"][key], after[@"fields"][key])) return @"verification_pending";
        if (create && ![host createdFieldsMatch:child name:name]) return @"verification_pending";
        return @"verified_local";
    } @catch (NSException *exception) {
        return attempted ? @"verification_pending" : @"rejected";
    }
}
@end

@protocol RHStore <NSObject>
- (id)fetchReminderWithObjectID:(id)key error:(NSError **)error;
- (id)fetchListWithObjectID:(id)key error:(NSError **)error;
- (id)fetchAccountWithObjectID:(id)key error:(NSError **)error;
@end
@protocol RHFactory <NSObject>
+ (id)objectIDWithUUID:(NSUUID *)uuid;
@end

@implementation RHLookup
+ (id)fetch:(RHKind)kind uuid:(NSUUID *)uuid inStore:(id<RHStore>)store
    modelClass:(Class<RHFactory>)modelClass {
    @try {
        if (![uuid isKindOfClass:NSUUID.class] || !store || !modelClass) return nil;
        id key = [modelClass objectIDWithUUID:uuid];
        if (!equal(identifier(key), uuid.UUIDString)) return nil;
        NSError *error = nil;
        id value = nil;
        switch (kind) {
            case RHReminder: value = [store fetchReminderWithObjectID:key error:&error]; break;
            case RHList: value = [store fetchListWithObjectID:key error:&error]; break;
            case RHAccount: value = [store fetchAccountWithObjectID:key error:&error]; break;
            default: return nil;
        }
        if (error || ![value isKindOfClass:modelClass] || !equal(identity(value), uuid.UUIDString))
            return nil;
        return value;
    } @catch (NSException *exception) { return nil; }
}
@end
