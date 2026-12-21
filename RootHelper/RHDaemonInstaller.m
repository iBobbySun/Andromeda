#import "RHDaemonInstaller.h"
#import "RHFileCommands.h"
#import "RHSystem.h"
#import <dlfcn.h>
#import <errno.h>
#import <spawn.h>
#import <stdlib.h>
#import <string.h>
#import <sys/wait.h>
#import <unistd.h>

static NSString *const kAndromedaAppBundleID = @"com.son3ra1n.andromeda";

/// Rootful, rootless (/var/jb) and RootHide (.jbroot-*) locations where a
/// previous install may have written the daemon plist and helper copy.
static NSArray<NSString*>* SCHCleanupPrefixes(void)
{
	NSMutableArray<NSString*>* prefixes = [NSMutableArray arrayWithObjects:@"", @"/var/jb", nil];
	NSString* prefix = SCHJailbreakPrefix();
	if (prefix.length > 0 && ![prefixes containsObject:prefix]) {
		[prefixes addObject:prefix];
	}
	return prefixes;
}

static NSArray<NSString*>* SCHLaunchctlCandidates(void)
{
	NSMutableArray<NSString*>* candidates = [NSMutableArray array];
	NSString* prefix = SCHJailbreakPrefix();
	if (prefix.length > 0) {
		// The jailbreak's own launchctl is the one that understands the
		// rootless / RootHide layout; prefer it over the system binary.
		[candidates addObject:[prefix stringByAppendingString:@"/bin/launchctl"]];
		[candidates addObject:[prefix stringByAppendingString:@"/usr/bin/launchctl"]];
	}
	[candidates addObject:@"/bin/launchctl"];
	[candidates addObject:@"/usr/bin/launchctl"];
	return candidates;
}

// Direct posix_spawn with a stdout/stderr pipe. RootHide's app namespace
// does not expose /bin/sh, so launchctl must not be wrapped in a shell.
static int SCHRunCommandCaptured(NSString* executable, NSArray<NSString*>* arguments, NSString** output)
{
	NSArray<NSString*>* argvArray = [@[executable] arrayByAddingObjectsFromArray:arguments];
	NSUInteger count = argvArray.count;
	char** argv = (char**)malloc((count + 1) * sizeof(char*));
	for (NSUInteger i = 0; i < count; i++) {
		argv[i] = strdup(argvArray[i].UTF8String);
	}
	argv[count] = NULL;

	int pipeFDs[2];
	if (pipe(pipeFDs) != 0) {
		for (NSUInteger i = 0; i < count; i++) free(argv[i]);
		free(argv);
		return -3;
	}

	posix_spawn_file_actions_t actions;
	posix_spawn_file_actions_init(&actions);
	posix_spawn_file_actions_adddup2(&actions, pipeFDs[1], STDOUT_FILENO);
	posix_spawn_file_actions_adddup2(&actions, pipeFDs[1], STDERR_FILENO);
	posix_spawn_file_actions_addclose(&actions, pipeFDs[0]);
	posix_spawn_file_actions_addclose(&actions, pipeFDs[1]);

	pid_t pid = 0;
	int spawnError = posix_spawn(&pid, executable.UTF8String, &actions, NULL, argv, NULL);
	for (NSUInteger i = 0; i < count; i++) free(argv[i]);
	free(argv);
	posix_spawn_file_actions_destroy(&actions);
	close(pipeFDs[1]);

	if (spawnError != 0) {
		close(pipeFDs[0]);
		if (output) *output = [NSString stringWithFormat:@"spawn error %d", spawnError];
		return spawnError;
	}

	NSMutableData* captured = [NSMutableData data];
	char buffer[4096];
	ssize_t bytesRead = 0;
	while ((bytesRead = read(pipeFDs[0], buffer, sizeof(buffer))) > 0) {
		[captured appendBytes:buffer length:(NSUInteger)bytesRead];
	}
	close(pipeFDs[0]);

	int status = 0;
	while (waitpid(pid, &status, 0) == -1 && errno == EINTR) {}
	if (output) {
		NSString* text = [[NSString alloc] initWithData:captured encoding:NSUTF8StringEncoding];
		*output = text ?: @"";
	}
	if (WIFEXITED(status)) return WEXITSTATUS(status);
	return -1;
}

static int SCHRunLaunchctlWithPath(NSString* executable, NSArray<NSString*>* arguments)
{
	NSString* output = nil;
	int result = SCHRunCommandCaptured(executable, arguments, &output);
	SCHLog([NSString stringWithFormat:@"launchctl(%@) %@ -> %d :: %@",
		executable,
		[arguments componentsJoinedByString:@" "],
		result,
		[output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
	]);
	return result;
}

static int SCHRunLaunchctl(NSArray<NSString*>* arguments)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	int lastResult = -2;
	for (NSString* candidate in SCHLaunchctlCandidates()) {
		if (![manager isExecutableFileAtPath:candidate]) continue;
		lastResult = SCHRunLaunchctlWithPath(candidate, arguments);
		if (lastResult == 0) return 0;
	}
	if (lastResult == -2) {
		SCHLog(@"launchctl binary not found in any candidate path");
	}
	return lastResult;
}

static BOOL SCHBootoutPlist(NSString* plistPath, NSString* label)
{
	if (SCHRunLaunchctl(@[@"bootout", @"system", plistPath]) == 0) return YES;
	if (SCHRunLaunchctl(@[@"bootout", @"system", [NSString stringWithFormat:@"system/%@", label]]) == 0) return YES;
	// Legacy fallback for iOS versions / launchctl shims without bootstrap.
	return SCHRunLaunchctl(@[@"unload", plistPath]) == 0;
}

static BOOL SCHBootstrapPlist(NSString* plistPath, NSString* label)
{
	if (SCHRunLaunchctl(@[@"bootstrap", @"system", plistPath]) == 0) return YES;
	if (SCHRunLaunchctl(@[@"load", @"-w", plistPath]) == 0) return YES;
	// A re-install can hit "service already loaded" if bootout did not
	// unload the previous definition; if the job is registered, treat the
	// install as successful instead of failing the whole sync.
	if (SCHRunLaunchctl(@[@"print", [NSString stringWithFormat:@"system/%@", label]]) == 0) {
		SCHLog(@"installdaemon: job already registered, treating bootstrap as success");
		return YES;
	}
	return NO;
}

static BOOL SCHAppStillInstalled(void)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	BOOL enumerationOK = NO;
	for (NSString* root in @[@"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application"]) {
		NSArray<NSString*>* containers = [manager contentsOfDirectoryAtPath:root error:nil];
		if (!containers) continue;
		enumerationOK = YES;
		for (NSString* container in containers) {
			NSString* containerPath = [root stringByAppendingPathComponent:container];
			NSArray<NSString*>* entries = [manager contentsOfDirectoryAtPath:containerPath error:nil];
			for (NSString* entry in entries) {
				if (![entry.pathExtension isEqualToString:@"app"]) continue;
				NSString* infoPath = [[containerPath stringByAppendingPathComponent:entry] stringByAppendingPathComponent:@"Info.plist"];
				NSDictionary* info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
				if ([info[@"CFBundleIdentifier"] isEqualToString:kAndromedaAppBundleID]) return YES;
			}
		}
	}
	// Only claim "gone" when enumeration actually worked; on any doubt, keep
	// the daemon installed rather than deleting it on a transient failure.
	return !enumerationOK;
}

static NSString* SCHOwnExecutablePath(void)
{
	Dl_info info;
	if (dladdr((void*)SCHOwnExecutablePath, &info) && info.dli_fname) {
		return [NSString stringWithUTF8String:info.dli_fname];
	}
	return SCHHelperDestPath();
}

BOOL SCHSelfCleanupIfAppGone(NSString* label)
{
	if (SCHAppStillInstalled()) return NO;
	SCHLog(@"main app not found, scheduling daemon self-cleanup");
	for (NSString* prefix in SCHCleanupPrefixes()) {
		NSString* plistPath = [NSString stringWithFormat:@"%@/Library/LaunchDaemons/%@.plist", prefix, label];
		[[NSFileManager defaultManager] removeItemAtPath:plistPath error:nil];
		NSString* helperPath = [NSString stringWithFormat:@"%@/Library/Andromeda/GeraniumRootHelper", prefix];
		[[NSFileManager defaultManager] removeItemAtPath:helperPath error:nil];
	}
	[[NSFileManager defaultManager] removeItemAtPath:SCHOwnExecutablePath() error:nil];
	// Boot the (now removed) job out last: this can terminate the current
	// process, so all filesystem cleanup must already be done.
	SCHRunLaunchctl(@[@"bootout", @"system", [NSString stringWithFormat:@"system/%@", label]]);
	return YES;
}

int SCHDoInstallDaemon(NSString* sourceHelperPath, NSString* plistTemplatePath, NSString* label)
{
	SCHEnsureDirectory(SCHSchedulerDir());
	NSString* helperDest = SCHHelperDestPath();
	if (!SCHEnsureDirectory([helperDest stringByDeletingLastPathComponent])) {
		SCHLog([NSString stringWithFormat:@"installdaemon: cannot create helper directory %@", [helperDest stringByDeletingLastPathComponent]]);
		return 1;
	}
	SCHLog([NSString stringWithFormat:@"installdaemon: source=%@ dest=%@ plistTemplate=%@ jailbreakPrefix=%@",
		sourceHelperPath, helperDest, plistTemplatePath, SCHJailbreakPrefix()]);

	if (![sourceHelperPath isEqualToString:helperDest]) {
		if (!SCHCopyOverwrite(sourceHelperPath, helperDest)) {
			SCHLog(@"installdaemon: failed to copy helper binary");
			return 1;
		}
	}
	SCHSetPermissions(helperDest, 0755);

	NSString* template = [NSString stringWithContentsOfFile:plistTemplatePath encoding:NSUTF8StringEncoding error:nil];
	if (!template) {
		SCHLog([NSString stringWithFormat:@"installdaemon: cannot read plist template at %@", plistTemplatePath]);
		return 1;
	}
	NSString* plist = [template stringByReplacingOccurrencesOfString:@"__ANDROMEDA_HELPER_PATH__" withString:helperDest];

	NSString* plistDest = SCHPlistDestPath(label);
	if (!SCHEnsureDirectory([plistDest stringByDeletingLastPathComponent])) {
		SCHLog([NSString stringWithFormat:@"installdaemon: cannot create plist directory %@", [plistDest stringByDeletingLastPathComponent]]);
		return 1;
	}
	NSError* error = nil;
	if (![plist writeToFile:plistDest atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
		SCHLog([NSString stringWithFormat:@"installdaemon: cannot write plist: %@", error.localizedDescription]);
		return 1;
	}
	SCHSetPermissions(plistDest, 0644);
	SCHLog([NSString stringWithFormat:@"installdaemon: wrote plist %@", plistDest]);

	SCHBootoutPlist(plistDest, label);
	if (!SCHBootstrapPlist(plistDest, label)) {
		SCHLog(@"installdaemon: launchctl bootstrap/load/print failed");
		return 1;
	}
	SCHLog([NSString stringWithFormat:@"installdaemon: installed helper=%@ plist=%@", helperDest, plistDest]);
	return 0;
}

int SCHDoUninstallDaemon(NSString* label)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	BOOL allRemoved = YES;
	for (NSString* prefix in SCHCleanupPrefixes()) {
		NSString* plistPath = [NSString stringWithFormat:@"%@/Library/LaunchDaemons/%@.plist", prefix, label];
		if ([manager fileExistsAtPath:plistPath]) {
			SCHBootoutPlist(plistPath, label);
			if (![manager removeItemAtPath:plistPath error:nil]) {
				SCHLog([NSString stringWithFormat:@"uninstalldaemon: failed to remove plist %@", plistPath]);
				allRemoved = NO;
			}
		}
		NSString* helperPath = [NSString stringWithFormat:@"%@/Library/Andromeda/GeraniumRootHelper", prefix];
		if ([manager fileExistsAtPath:helperPath] &&
			![manager removeItemAtPath:helperPath error:nil]) {
			SCHLog([NSString stringWithFormat:@"uninstalldaemon: failed to remove helper %@", helperPath]);
			allRemoved = NO;
		}
	}
	SCHLog(allRemoved ? @"uninstalldaemon: done" : @"uninstalldaemon: incomplete");
	return allRemoved ? 0 : 1;
}

#pragma mark - CLI commands

int RHCommandInstallDaemon(int argc, char* argv[])
{
	int result = SCHDoInstallDaemon(
		[NSString stringWithUTF8String:argv[2]],
		[NSString stringWithUTF8String:argv[3]],
		[NSString stringWithUTF8String:argv[4]]
	);
	return result;
}

int RHCommandUninstallDaemon(int argc, char* argv[])
{
	NSString* label = (argc > 2 && argv[2]) ? [NSString stringWithUTF8String:argv[2]] : kAndromedaSchedulerLabel;
	int result = SCHDoUninstallDaemon(label);
	return result;
}
