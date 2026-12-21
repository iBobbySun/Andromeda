#import <Foundation/Foundation.h>
#import "RHCommand.h"

/// Shared file helpers.
BOOL SCHCopyOverwrite(NSString* source, NSString* destination);
void SCHSetPermissions(NSString* path, NSUInteger permissions);
BOOL SCHEnsureDirectory(NSString* path);
id SCHReadJSONArrayAtPath(NSString* path);

/// CLI command handlers (argv[1] dispatch).
int RHCommandWriteData(int argc, char* argv[]);
int RHCommandFileMove(int argc, char* argv[]);
int RHCommandFileCopy(int argc, char* argv[]);
int RHCommandMakeDirectory(int argc, char* argv[]);
int RHCommandRemoveItem(int argc, char* argv[]);
int RHCommandPermissionSet(int argc, char* argv[]);
int RHCommandDaemonPerm(int argc, char* argv[]);
int RHCommandRebuildIconCache(int argc, char* argv[]);
int RHCommandInstallSchedules(int argc, char* argv[]);
