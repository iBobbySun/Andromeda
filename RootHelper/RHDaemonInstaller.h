#import <Foundation/Foundation.h>
#import "RHCommand.h"

/// Removes the installed plist/helper when the main app is no longer present.
BOOL SCHSelfCleanupIfAppGone(NSString* label);

/// Installs / uninstalls the launchd daemon plist and copied helper binary.
int SCHDoInstallDaemon(NSString* sourceHelperPath, NSString* plistTemplatePath, NSString* label);
int SCHDoUninstallDaemon(NSString* label);

/// CLI command handlers (argv[1] dispatch).
int RHCommandInstallDaemon(int argc, char* argv[]);
int RHCommandUninstallDaemon(int argc, char* argv[]);
