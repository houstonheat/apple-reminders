#import "Hierarchy.h"
#include <assert.h>

@interface Node : NSObject
@property NSUUID *uuid;
@property Node *accountID, *listID, *parentReminderID, *parentListID;
@property NSArray *members;
@property NSString *name;
@property BOOL isGroup, isShared, isUnsupported, isPlaceholder, daIsReadOnly;
@property BOOL isCompleted, isRecurrent, canBeIncludedInGroup;
@end

@implementation Node
+ (id)objectIDWithUUID:(NSUUID *)uuid {
    Node *key = [Node new];
    key.uuid = uuid;
    return key;
}
- (id)fetchReminderWithObjectID:(id)key error:(NSError **)error { return self; }
- (id)fetchListWithObjectID:(id)key error:(NSError **)error { return self; }
- (id)fetchAccountWithObjectID:(id)key error:(NSError **)error { return self; }
- (instancetype)init {
    if ((self = [super init])) {
        _uuid = NSUUID.UUID;
        _members = @[];
        _canBeIncludedInGroup = YES;
    }
    return self;
}
- (id)objectID { return self; }
- (id)storage { return self; }
- (id)list { return self.listID; }
- (id)subtaskContext { return self; }
- (id)sublistContext { return self; }
- (id)groupContext { return self; }
- (NSArray *)fetchRemindersWithError:(NSError **)error { return self.members; }
- (NSArray *)fetchListsWithError:(NSError **)error { return self.members; }
- (NSArray *)fetchGroupsWithError:(NSError **)error { return self.members; }
@end

@interface Fake : NSObject <RHHost>
@property Node *p, *c, *account, *list;
@property BOOL admitted, sync, failSave, loseField, missingRead, stale, ignoreSave, wrongTitle;
@property NSUInteger reads, writes;
@property RHOperation op;
@property NSString *title;
@property (copy) void (^pending)(void);
@end

@implementation Fake
- (instancetype)init {
    if ((self = [super init])) {
        _p = [Node new]; _c = [Node new]; _account = [Node new]; _list = [Node new];
        _p.listID = _c.listID = _list;
        _p.accountID = _c.accountID = _list.accountID = _account;
        _admitted = YES;
    }
    return self;
}
- (id)newSaveRequest { return self; }
- (void)setSyncToCloudKit:(BOOL)sync { self.sync = sync; }
- (BOOL)admittedFor:(RHOperation)op { return self.admitted && self.op == op; }
- (id)modelForID:(NSString *)key {
    for (Node *n in @[self.p, self.c, self.account])
        if ([n.uuid.UUIDString isEqual:key]) return n;
    return nil;
}
- (id)updateReminder:(id)item { return self; }
- (id)updateAccount:(id)item { return self; }
- (id)updateList:(id)item { return self; }
- (id)groupContext { return self; }
- (id)subtaskContext { return self; }
- (id)sublistContext { return self; }
- (void)addReminderChangeItem:(id)item {
    Node *c = self.c, *p = self.p;
    self.pending = ^{ c.parentReminderID = p; p.members = @[c]; };
}
- (void)removeFromParentReminder {
    Node *c = self.c, *p = self.p;
    self.pending = ^{ c.parentReminderID = nil; p.members = @[]; };
}
- (void)addListChangeItem:(id)item {
    Node *c = self.c, *p = self.p;
    self.pending = ^{ c.parentListID = p; p.members = @[c]; };
}
- (void)removeFromParent {
    Node *c = self.c, *p = self.p;
    self.pending = ^{ c.parentListID = nil; p.members = @[]; };
}
- (id)addReminderWithTitle:(NSString *)name toReminderSubtaskContextChangeItem:(id)ctx {
    self.title = name;
    [self addReminderChangeItem:self];
    return self.c;
}
- (id)addGroupWithName:(NSString *)name toAccountGroupContextChangeItem:(id)ctx {
    Node *account = self.account, *c = self.c;
    self.title = name;
    self.pending = ^{ c.isGroup = YES; c.name = name; account.members = @[c]; };
    return c;
}
- (BOOL)saveSynchronouslyWithError:(NSError **)error {
    self.writes++;
    assert(self.sync && self.pending && self.writes == 1);
    if (!self.ignoreSave) self.pending();
    return !self.failSave;
}
- (BOOL)createdFieldsMatch:(NSString *)identifier name:(NSString *)name {
    return !self.wrongTitle && [self.c.uuid.UUIDString isEqual:identifier] && [self.title isEqual:name];
}
- (NSDictionary *)freshFrame {
    self.reads++;
    if (self.writes && self.missingRead) return nil;
    NSMutableDictionary *rows = [NSMutableDictionary dictionary];
    if (self.op == RHCreateGroup) {
        NSString *key = self.account.uuid.UUIDString;
        NSArray *groups = [RHHierarchy groups:self.account];
        assert(groups);
        rows[key] = @{@"id":key, @"account":key, @"scope":key, @"kind":@"account",
                      @"children":[groups valueForKey:@"id"], @"parent":NSNull.null};
        for (NSDictionary *group in groups) rows[group[@"id"]] = group;
    } else {
        BOOL lists = self.op == RHGroupList || self.op == RHUngroupList;
        rows[self.p.uuid.UUIDString] = lists ? [RHHierarchy list:self.p] : [RHHierarchy reminder:self.p];
        if (self.op != RHCreateChild || self.c.parentReminderID)
            rows[self.c.uuid.UUIDString] = lists ? [RHHierarchy list:self.c] : [RHHierarchy reminder:self.c];
    }
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSString *key in rows) fields[key] = self.writes && self.loseField ? @"changed" : @"stable";
    return @{@"revision":self.stale && self.reads >= 3 ? @"later" : @"initial",
             @"rows":rows, @"fields":fields};
}
@end

static NSString *run(Fake *f, RHOperation op) {
    f.op = op;
    if (op == RHGroupList || op == RHUngroupList) f.p.isGroup = YES;
    if (op == RHDetach) { f.c.parentReminderID = f.p; f.p.members = @[f.c]; }
    if (op == RHUngroupList) { f.c.parentListID = f.p; f.p.members = @[f.c]; }
    BOOL create = op == RHCreateGroup || op == RHCreateChild;
    NSString *root = (op == RHCreateGroup ? f.account : f.p).uuid.UUIDString;
    return [RHTransaction run:op host:f child:create ? nil : f.c.uuid.UUIDString
                       parent:root name:create ? @"Example" : nil expected:[f freshFrame]];
}

int main(void) {
    @autoreleasepool {
        Node *model = [Node new];
        for (RHKind kind = RHReminder; kind <= RHAccount; kind++) {
            assert([RHLookup fetch:kind uuid:model.uuid inStore:model modelClass:Node.class] == model);
            assert(![RHLookup fetch:kind uuid:NSUUID.UUID inStore:model modelClass:Node.class]);
            assert(![RHLookup fetch:kind uuid:model.uuid inStore:[NSObject new] modelClass:Node.class]);
        }
        for (RHOperation op = RHAttach; op <= RHUngroupList; op++) {
            Fake *f = [Fake new];
            assert([run(f, op) isEqual:@"verified_local"] && f.writes == 1);
            f = [Fake new]; f.admitted = NO;
            assert([run(f, op) isEqual:@"unavailable"] && !f.writes);
            f = [Fake new]; f.stale = YES;
            assert([run(f, op) isEqual:@"stale"] && !f.writes);
            for (NSString *flag in @[@"failSave", @"missingRead", @"ignoreSave", @"loseField"]) {
                f = [Fake new]; [f setValue:@YES forKey:flag];
                assert([run(f, op) isEqual:@"verification_pending"] && f.writes == 1);
            }
        }
        Fake *f = [Fake new]; f.c.listID = [Node new];
        assert([run(f, RHAttach) isEqual:@"rejected"] && !f.writes);
        f = [Fake new]; f.c.accountID = [Node new];
        assert([run(f, RHGroupList) isEqual:@"rejected"] && !f.writes);
        f = [Fake new]; f.c.isRecurrent = YES;
        assert([run(f, RHAttach) isEqual:@"rejected"] && !f.writes);
        f = [Fake new]; f.list.isShared = YES;
        assert([run(f, RHCreateChild) isEqual:@"rejected"] && !f.writes);
        f = [Fake new]; f.c.daIsReadOnly = YES;
        assert([run(f, RHGroupList) isEqual:@"rejected"] && !f.writes);
        f = [Fake new]; f.wrongTitle = YES;
        assert([run(f, RHCreateGroup) isEqual:@"verification_pending"] && f.writes == 1);
        f = [Fake new]; f.p.members = @[f.c];
        assert(![RHHierarchy reminder:f.p]);
        f.c.parentReminderID = f.p; f.p.members = @[f.c, f.c];
        assert(![RHHierarchy reminder:f.p]);
        f = [Fake new]; f.p.name = @"EXAMPLE"; f.p.isGroup = YES; f.account.members = @[f.p];
        assert([run(f, RHCreateGroup) isEqual:@"rejected"] && !f.writes);
        puts("Synthetic hierarchy checks passed");
    }
}
