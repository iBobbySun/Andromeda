#import <stdio.h>
#import <string.h>
@import Foundation;

#import "RHCommand.h"
#import "RHDaemonInstaller.h"
#import "RHFileCommands.h"
#import "RHScheduler.h"
#import "RHSystem.h"
#import "TSUtil.h"

// ---------------------------------------------------------------------------
// Andromeda GeraniumRootHelper CLI.
//
// Actions (argv[1]):
//   schedulefire [label]
//   schedulerloop [label]
//   installdaemon <appBundleHelperPath> <plistTemplatePath> <label>
//   uninstalldaemon [label]
//   setlocation <latitude> <longitude> <altitude>
//   seedtask <taskID> <iso8601Timestamp>
//   installschedules <sourceJSONPath> <destJSONPath>
//   writedata <string> <path>
//   filemove <from> <to>
//   filecopy <from> <to>
//   makedirectory <path>
//   removeitem <path>
//   permissionset <path>
//   daemonperm <path>
//   rebuildiconcache
// ---------------------------------------------------------------------------

typedef int (*RHCommandHandler)(int argc, char *argv[]);

typedef struct {
	const char *name;
	int minimumArgc;
	BOOL requiresLegacyEnvironment;
	RHCommandHandler handler;
} RHCommandEntry;

static const RHCommandEntry kRHCommands[] = {
	{ "schedulefire", 2, NO, RHCommandScheduleFire },
	{ "schedulerloop", 2, NO, RHCommandSchedulerLoop },
	{ "installdaemon", 5, NO, RHCommandInstallDaemon },
	{ "uninstalldaemon", 2, NO, RHCommandUninstallDaemon },
	{ "setlocation", 5, NO, RHCommandSetLocation },
	{ "seedtask", 4, NO, RHCommandSeedTask },
	{ "installschedules", 4, NO, RHCommandInstallSchedules },
	{ "writedata", 2, YES, RHCommandWriteData },
	{ "filemove", 2, YES, RHCommandFileMove },
	{ "filecopy", 2, YES, RHCommandFileCopy },
	{ "makedirectory", 2, YES, RHCommandMakeDirectory },
	{ "removeitem", 2, YES, RHCommandRemoveItem },
	{ "permissionset", 2, YES, RHCommandPermissionSet },
	{ "daemonperm", 2, YES, RHCommandDaemonPerm },
	{ "rebuildiconcache", 2, YES, RHCommandRebuildIconCache },
};

static const RHCommandEntry *RHFindCommand(const char *name)
{
	size_t count = sizeof(kRHCommands) / sizeof(kRHCommands[0]);
	for (size_t index = 0; index < count; index++) {
		if (strcmp(kRHCommands[index].name, name) == 0) {
			return &kRHCommands[index];
		}
	}
	return NULL;
}

// Legacy actions and the app's `loadMCM` call (which passes an empty action
// name) run after MobileContainerManager is loaded into this process.
static void RHPrepareLegacyEnvironment(void)
{
	[[NSFileManager defaultManager] createDirectoryAtPath:@"/var/mobile/testrebuild" withIntermediateDirectories:true attributes:nil error:nil];
	loadMCMFramework();
}

int main(int argc, char *argv[], char *envp[])
{
	@autoreleasepool {
		if (argc < 2 || !argv[1]) return RHExitCodeUsage;
		NSString* action = [NSString stringWithUTF8String:argv[1]];
		SCHPreparePaths();

		const RHCommandEntry *command = RHFindCommand(action.UTF8String);
		if (!command) {
			// `loadMCM` and unknown actions keep the legacy fallback: load MCM
			// in-process and exit successfully.
			RHPrepareLegacyEnvironment();
			return RHExitCodeSuccess;
		}
		if (argc < command->minimumArgc) return RHExitCodeUsage;
		if (command->requiresLegacyEnvironment) {
			RHPrepareLegacyEnvironment();
		}
		int result = command->handler(argc, argv);
		fflush(stderr);
		return result;
	}
}
