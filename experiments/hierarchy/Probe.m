// Manual developer check only. No store creation, reads or saves.
// Never use this output as capability admission or a compatibility fingerprint.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

int main(void) {
    @autoreleasepool {
        if (!dlopen("/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit",
                    RTLD_LAZY | RTLD_LOCAL)) return 2;
        // Encoding strings are observations from one build, not a portable ABI.
        const char *checks[][3] = {
            {"REMStore", "fetchReminderWithObjectID:error:", "@32@0:8@16^@24"},
            {"REMStore", "fetchListWithObjectID:error:", "@32@0:8@16^@24"},
            {"REMStore", "fetchAccountWithObjectID:error:", "@32@0:8@16^@24"},
            {"REMReminderStorage", "parentReminderID", "@16@0:8"},
            {"REMListStorage", "parentListID", "@16@0:8"},
            {"REMListStorage", "isGroup", "B16@0:8"},
            {"REMReminderSubtaskContext", "fetchRemindersWithError:", "@24@0:8^@16"},
            {"REMAccountGroupContext", "fetchGroupsWithError:", "@24@0:8^@16"},
            {"REMListSublistContext", "fetchListsWithError:", "@24@0:8^@16"},
            {"REMReminderSubtaskContextChangeItem", "addReminderChangeItem:", "v24@0:8@16"},
            {"REMReminderChangeItem", "removeFromParentReminder", "v16@0:8"},
            {"REMListSublistContextChangeItem", "addListChangeItem:", "v24@0:8@16"},
            {"REMListChangeItem", "removeFromParent", "v16@0:8"},
            {"REMSaveRequest", "addReminderWithTitle:toReminderSubtaskContextChangeItem:", "@32@0:8@16@24"},
            {"REMSaveRequest", "addGroupWithName:toAccountGroupContextChangeItem:", "@32@0:8@16@24"},
            {"REMSaveRequest", "setSyncToCloudKit:", "v20@0:8B16"},
            {"REMSaveRequest", "saveSynchronouslyWithError:", "B24@0:8^@16"},
        };
        size_t count = sizeof(checks) / sizeof(checks[0]);
        int status = 0;
        for (size_t i = 0; i < count; ++i) {
            Class cls = objc_getClass(checks[i][0]);
            Method method = class_getInstanceMethod(cls, sel_registerName(checks[i][1]));
            if (!method || strcmp(method_getTypeEncoding(method), checks[i][2])) {
                fprintf(stderr, "Mismatch: %s %s\n", checks[i][0], checks[i][1]);
                status = 1;
            }
        }
        if (!status) printf("%zu selector encodings matched (metadata only)\n", count);
        return status;
    }
}
