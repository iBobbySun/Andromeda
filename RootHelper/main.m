#import <stdio.h>
@import Foundation;
#import "uicache.h"
#import <sys/stat.h>
#import <dlfcn.h>
#import <spawn.h>
#import <objc/runtime.h>
#import "TSUtil.h"
#import <sys/utsname.h>

#if __has_include(<SpringBoardServices/SpringBoardServices.h>)
#import <SpringBoardServices/SpringBoardServices.h>
#endif
#import <Security/Security.h>
#import <CoreLocation/CoreLocation.h>
#import <math.h>
#import <sys/wait.h>
#import <time.h>
#include <unistd.h>
@import Foundation;

#define kAndromedaSchedulerProtocolVersion 4

// ---------------------------------------------------------------------------
// Andromeda scheduled-location LaunchDaemon support.
//
// Actions (argv[1]):
//   installdaemon <appBundleHelperPath> <plistTemplatePath> <label>
//   uninstalldaemon <label>
//   schedulefire
//   setlocation <latitude> <longitude> <altitude>
//   seedtask <taskID> <iso8601Timestamp>
//   installschedules <sourceJSONPath> <destJSONPath>
// ---------------------------------------------------------------------------

static NSString *const kAndromedaLegacyDir = @"/var/mobile/Library/Andromeda";
static NSString *const kAndromedaGroupIdentifier = @"group.live.cclerc.geraniumBookmarks";

// Resolved at startup. On RootHide the app runs in a namespace where /var/jb
// is a masked, read-only symlink to /, while the real jailbreak root is
// reachable at /var/containers/Bundle/Application/.jbroot-<hash>. Both the
// app and its helper must write there, and the App Group container is the
// only filesystem location reliably shared with the launchd daemon.
static NSString* gJailbreakPrefix = nil;
static NSString* gSchedulerDir = nil;

static NSString* SCHSchedulerDir(void)
{
	return gSchedulerDir ?: kAndromedaLegacyDir;
}

static NSString* SCHSchedulerFile(NSString* name)
{
	return [SCHSchedulerDir() stringByAppendingPathComponent:name];
}

static NSString* SCHSchedulesPath(void) { return SCHSchedulerFile(@"schedules.json"); }
static NSString* SCHStatePath(void) { return SCHSchedulerFile(@"schedule-state.json"); }
static NSString* SCHHeartbeatPath(void) { return SCHSchedulerFile(@"app-heartbeat"); }
static NSString* SCHLogPath(void) { return SCHSchedulerFile(@"daemon.log"); }
static NSString* SCHStopRouteSignalPath(void) { return SCHSchedulerFile(@"stop-route-signal"); }
static NSString* SCHRouteControlPath(void) { return SCHSchedulerFile(@"route-control.json"); }

static BOOL SCHHasStopRouteSignal(void)
{
	return access(SCHStopRouteSignalPath().UTF8String, F_OK) == 0;
}

static NSString* SCHResolveGroupContainer(void)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	NSString* base = @"/var/mobile/Containers/Shared/AppGroup";
	for (NSString* entry in [manager contentsOfDirectoryAtPath:base error:nil]) {
		NSString* directory = [base stringByAppendingPathComponent:entry];
		NSString* metadataPath = [directory stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
		NSDictionary* metadata = [NSDictionary dictionaryWithContentsOfFile:metadataPath];
		if ([metadata[@"MCMMetadataIdentifier"] isEqualToString:kAndromedaGroupIdentifier]) {
			return directory;
		}
	}
	return nil;
}

static NSString* SCHResolveJailbreakPrefix(void)
{
	NSFileManager* manager = [NSFileManager defaultManager];

	// Normal rootless jailbreaks: /var/jb really is the writable prefix.
	if ([manager fileExistsAtPath:@"/var/jb"] &&
		access("/var/jb/Library/LaunchDaemons", W_OK) == 0) {
		return @"/var/jb";
	}

	// RootHide: find the real, hidden jailbreak root that the app namespace
	// can still reach through the .jbroot-* directory.
	for (NSString* root in @[@"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application"]) {
		for (NSString* entry in [manager contentsOfDirectoryAtPath:root error:nil]) {
			if (![entry hasPrefix:@".jbroot-"]) continue;
			NSString* candidate = [root stringByAppendingPathComponent:entry];
			BOOL hasDaemons = [manager fileExistsAtPath:[candidate stringByAppendingPathComponent:@"Library/LaunchDaemons"]];
			BOOL hasLaunchctl = [manager fileExistsAtPath:[candidate stringByAppendingPathComponent:@"bin/launchctl"]] ||
				[manager fileExistsAtPath:[candidate stringByAppendingPathComponent:@"usr/bin/launchctl"]];
			if (hasDaemons && hasLaunchctl) {
				return candidate;
			}
		}
	}

	return @"";
}

static void SCHPreparePaths(void)
{
	if (!gSchedulerDir) {
		gSchedulerDir = SCHResolveGroupContainer() ?: kAndromedaLegacyDir;
		[[NSFileManager defaultManager] createDirectoryAtPath:gSchedulerDir
								  withIntermediateDirectories:YES
												   attributes:nil
														error:nil];
	}
	if (!gJailbreakPrefix) {
		gJailbreakPrefix = SCHResolveJailbreakPrefix();
	}
	NSLog(@"[Andromeda] schedulerDir=%@ jailbreakPrefix=%@", gSchedulerDir, gJailbreakPrefix);
}
static NSString *const kAndromedaAppBundleID = @"com.son3ra1n.andromeda";

// Mirrors Geranium/LocSim/LocSimPrivateHeaders.h (runtime-resolved class, so
// no direct linking against the private class symbol is required).
@interface CLSimulationManager : NSObject
-(void)clearSimulatedLocations;
-(void)startLocationSimulation;
-(void)stopLocationSimulation;
-(void)appendSimulatedLocation:(id)arg1 ;
-(void)flush;
@end

static NSString* SCHISOString(NSDate* date)
{
	NSISO8601DateFormatter* formatter = [[NSISO8601DateFormatter alloc] init];
	formatter.formatOptions = NSISO8601DateFormatWithInternetDateTime;
	return [formatter stringFromDate:date];
}

static NSDate* SCHDateFromISO(NSString* string)
{
	if (![string isKindOfClass:[NSString class]] || string.length == 0) return nil;
	NSISO8601DateFormatter* formatter = [[NSISO8601DateFormatter alloc] init];
	formatter.formatOptions = NSISO8601DateFormatWithInternetDateTime;
	NSDate* date = [formatter dateFromString:string];
	if (date) return date;
	// Fallback for timestamps without fractional seconds / colon in tz.
	NSDateFormatter* fallback = [[NSDateFormatter alloc] init];
	fallback.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
	fallback.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssZ";
	return [fallback dateFromString:string];
}

static void SCHLog(NSString* message)
{
	@autoreleasepool {
		[[NSFileManager defaultManager] createDirectoryAtPath:SCHSchedulerDir() withIntermediateDirectories:YES attributes:nil error:nil];
		NSString* line = [NSString stringWithFormat:@"[%@] %@\n", SCHISOString([NSDate date]), message];
		FILE* file = fopen(SCHLogPath().UTF8String, "a");
		if (file) {
			fputs(line.UTF8String, file);
			fclose(file);
		}
		fprintf(stderr, "%s", line.UTF8String);
	}
}

static void SCHSetPermissions(NSString* path, NSUInteger permissions);

static BOOL SCHEnsureDirectory(NSString* path)
{
	if (path.length == 0) return NO;
	NSError* error = nil;
	BOOL ok = [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&error];
	if (!ok) SCHLog([NSString stringWithFormat:@"failed to create directory %@: %@", path, error.localizedDescription]);
	return ok;
}

// Fresh heartbeat => the app is actively replaying a route in the
// foreground and its 1 Hz route timer would immediately overwrite whatever
// we set here, so scheduled set-location actions yield to it.
static BOOL SCHAppRouteSimulationActive(void)
{
	struct stat st;
	if (stat(SCHHeartbeatPath().UTF8String, &st) != 0) return NO;
	time_t now = time(NULL);
	return (now - st.st_mtimespec.tv_sec) < 15;
}

static BOOL SCHCopyOverwrite(NSString* source, NSString* destination)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	if (source.length == 0 || destination.length == 0) return NO;
	if ([source isEqualToString:destination]) return [manager fileExistsAtPath:destination];
	// Read + write instead of NSFileManager copyItem: copying from a
	// TrollStore app bundle into the hidden RootHide jailbreak root trips
	// up copyfile(2), while plain reads and writes work in both namespaces.
	NSData* contents = [NSData dataWithContentsOfFile:source];
	if (!contents) {
		SCHLog([NSString stringWithFormat:@"copy failed: cannot read %@", source]);
		return NO;
	}
	[manager removeItemAtPath:destination error:nil];
	NSError* error = nil;
	BOOL ok = [contents writeToFile:destination options:NSDataWritingAtomic error:&error];
	if (!ok) {
		SCHLog([NSString stringWithFormat:@"copy failed %@ -> %@: %@", source, destination, error.localizedDescription]);
		return NO;
	}
	return YES;
}

static void SCHSetPermissions(NSString* path, NSUInteger permissions)
{
	[[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @(permissions)} ofItemAtPath:path error:nil];
}

// Dopamine rootless jailbreaks expose /var/jb; rootful installs use "".
static NSString* SCHJailbreakPrefix(void)
{
	if (!gJailbreakPrefix) {
		gJailbreakPrefix = SCHResolveJailbreakPrefix();
	}
	return gJailbreakPrefix ?: @"";
}

static NSString* SCHHelperDestPath(void)
{
	return [NSString stringWithFormat:@"%@/Library/Andromeda/GeraniumRootHelper", SCHJailbreakPrefix()];
}

static NSString* SCHPlistDestPath(NSString* label)
{
	return [NSString stringWithFormat:@"%@/Library/LaunchDaemons/%@.plist", SCHJailbreakPrefix(), label];
}

static int SCHRunCommand(NSString* executable, NSArray<NSString*>* arguments)
{
	NSArray<NSString*>* argvArray = [@[executable] arrayByAddingObjectsFromArray:arguments];
	NSUInteger count = argvArray.count;
	char** argv = (char**)malloc((count + 1) * sizeof(char*));
	for (NSUInteger i = 0; i < count; i++) {
		argv[i] = strdup(argvArray[i].UTF8String);
	}
	argv[count] = NULL;

	pid_t pid = 0;
	int spawnError = posix_spawn(&pid, executable.UTF8String, NULL, NULL, argv, NULL);
	for (NSUInteger i = 0; i < count; i++) free(argv[i]);
	free(argv);
	if (spawnError != 0) {
		SCHLog([NSString stringWithFormat:@"posix_spawn failed for %@: %d", executable, spawnError]);
		return spawnError;
	}

	int status = 0;
	while (waitpid(pid, &status, 0) == -1 && errno == EINTR) {}
	if (WIFEXITED(status)) return WEXITSTATUS(status);
	return -1;
}

static NSString* SCHShellQuote(NSString* string)
{
	return [NSString stringWithFormat:@"'%@'", [string stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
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

static void SCHPostTimezoneUpdate(void)
{
	CFNotificationCenterPostNotificationWithOptions(
		CFNotificationCenterGetDarwinNotifyCenter(),
		(__bridge CFStringRef)@"AutomaticTimeZoneUpdateNeeded",
		NULL, NULL, kCFNotificationDeliverImmediately);
}

static id SCHSimulationManager(void)
{
	static id gSimManager = nil;
	if (!gSimManager) {
		Class cls = NSClassFromString(@"CLSimulationManager");
		if (!cls) {
			SCHLog(@"CLSimulationManager class not available");
			return nil;
		}
		gSimManager = [[cls alloc] init];
	}
	return gSimManager;
}

static BOOL SCHExecuteSetLocationEx(double latitude, double longitude, double altitude, double horizontalAccuracy, BOOL postTimezone)
{
	id manager = SCHSimulationManager();
	if (!manager) return NO;
	CLLocation* location = [[CLLocation alloc] initWithCoordinate:CLLocationCoordinate2DMake(latitude, longitude)
		altitude:altitude horizontalAccuracy:horizontalAccuracy verticalAccuracy:5 timestamp:[NSDate date]];
	[(CLSimulationManager*)manager stopLocationSimulation];
	[(CLSimulationManager*)manager clearSimulatedLocations];
	[(CLSimulationManager*)manager appendSimulatedLocation:location];
	[(CLSimulationManager*)manager flush];
	[(CLSimulationManager*)manager startLocationSimulation];
	if (postTimezone) {
		SCHPostTimezoneUpdate();
	}
	return YES;
}

static BOOL SCHExecuteSetLocation(double latitude, double longitude, double altitude)
{
	return SCHExecuteSetLocationEx(latitude, longitude, altitude, 5.0, YES);
}

static BOOL SCHExecuteStop(void)
{
	id manager = SCHSimulationManager();
	if (!manager) return NO;
	[(CLSimulationManager*)manager stopLocationSimulation];
	[(CLSimulationManager*)manager clearSimulatedLocations];
	[(CLSimulationManager*)manager flush];
	SCHPostTimezoneUpdate();
	return YES;
}

static id SCHReadJSONArrayAtPath(NSString* path)
{
	NSData* data = [NSData dataWithContentsOfFile:path];
	if (!data) return nil;
	NSError* error = nil;
	id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
	if (error) SCHLog([NSString stringWithFormat:@"failed to parse %@: %@", path, error.localizedDescription]);
	return object;
}

static NSMutableDictionary* SCHReadState(void)
{
	id object = SCHReadJSONArrayAtPath(SCHStatePath());
	if ([object isKindOfClass:[NSDictionary class]]) {
		NSMutableDictionary* state = [object mutableCopy];
		id lastFired = state[@"lastFiredByID"];
		if ([lastFired isKindOfClass:[NSDictionary class]]) {
			state[@"lastFiredByID"] = [lastFired mutableCopy];
		} else {
			state[@"lastFiredByID"] = [NSMutableDictionary dictionary];
		}
		return state;
	}
	return [NSMutableDictionary dictionaryWithDictionary:@{@"lastFiredByID": [NSMutableDictionary dictionary]}];
}

static BOOL SCHWriteState(NSDictionary* state)
{
	SCHEnsureDirectory(SCHSchedulerDir());
	NSError* error = nil;
	NSData* data = [NSJSONSerialization dataWithJSONObject:state options:NSJSONWritingPrettyPrinted error:&error];
	if (!data) {
		SCHLog([NSString stringWithFormat:@"failed to encode state: %@", error.localizedDescription]);
		return NO;
	}
	BOOL ok = [data writeToFile:SCHStatePath() atomically:YES];
	if (ok) SCHSetPermissions(SCHStatePath(), 0644);
	return ok;
}

static NSInteger SCHIntValue(NSDictionary* task, NSString* key, NSInteger fallback)
{
	id value = task[key];
	if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
	return fallback;
}

static NSDate* SCHCandidateDate(NSDictionary* task, NSDate* now, NSCalendar* calendar)
{
	// The resident scheduler polls every few seconds, so occurrences must
	// not be treated as due before their actual time (the old launchd
	// StartCalendarInterval path needed a lead at the minute boundary).
	NSDate* effectiveNow = now;
	NSInteger hour = SCHIntValue(task, @"hour", 0);
	NSInteger minute = SCHIntValue(task, @"minute", 0);
	NSString* repeat = [task[@"repeat"] isKindOfClass:[NSString class]] ? task[@"repeat"] : @"daily";

	if ([repeat isEqualToString:@"once"]) {
		NSDateComponents* components = [[NSDateComponents alloc] init];
		components.year = SCHIntValue(task, @"year", 0);
		components.month = SCHIntValue(task, @"month", 0);
		components.day = SCHIntValue(task, @"day", 0);
		components.hour = hour;
		components.minute = minute;
		components.second = 0;
		NSDate* candidate = [calendar dateFromComponents:components];
		if (!candidate || [candidate compare:effectiveNow] == NSOrderedDescending) return nil;
		return candidate;
	}

	NSDateComponents* todayComponents = [calendar components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:now];
	NSInteger maxBack = [repeat isEqualToString:@"weekly"] ? 7 : 1;
	NSArray* weekdays = [task[@"weekdays"] isKindOfClass:[NSArray class]] ? task[@"weekdays"] : @[];

	for (NSInteger offset = 0; offset <= maxBack; offset++) {
		NSDate* day = (offset == 0) ? now : [calendar dateByAddingUnit:NSCalendarUnitDay value:-offset toDate:now options:0];
		if (!day) continue;
		NSDateComponents* components = [calendar components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitWeekday) fromDate:day];
		if ([repeat isEqualToString:@"weekly"]) {
			BOOL weekdayMatches = NO;
			for (id weekday in weekdays) {
				if ([weekday isKindOfClass:[NSNumber class]] && [weekday integerValue] == components.weekday) {
					weekdayMatches = YES;
					break;
				}
			}
			if (!weekdayMatches) continue;
		}
		components.hour = hour;
		components.minute = minute;
		components.second = 0;
		NSDate* candidate = [calendar dateFromComponents:components];
		if (candidate && [candidate compare:effectiveNow] != NSOrderedDescending) return candidate;
	}
	return nil;
}

static NSString* SCHTaskID(NSDictionary* task)
{
	return [task[@"id"] isKindOfClass:[NSString class]] ? task[@"id"] : @"";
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

static BOOL SCHSelfCleanupIfAppGone(NSString* label)
{
	if (SCHAppStillInstalled()) return NO;
	SCHLog(@"main app not found, scheduling daemon self-cleanup");
	for (NSString* prefix in @[@"", @"/var/jb"]) {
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

static int SCHConsumeStopRouteSignal(void)
{
	NSString* path = SCHStopRouteSignalPath();
	NSData* data = [NSData dataWithContentsOfFile:path];
	if (!data) return 0;
	[[NSFileManager defaultManager] removeItemAtPath:path error:nil];
	NSString* command = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	command = [command stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
	if ([command isEqualToString:@"stop"]) return 2;
	if ([command isEqualToString:@"yield"]) return 1;
	return 1;
}

static double SCHHaversineMeters(double lat1, double lon1, double lat2, double lon2)
{
	const double radius = 6371000.0;
	double dLat = (lat2 - lat1) * M_PI / 180.0;
	double dLon = (lon2 - lon1) * M_PI / 180.0;
	double rLat1 = lat1 * M_PI / 180.0;
	double rLat2 = lat2 * M_PI / 180.0;
	double a = sin(dLat / 2.0) * sin(dLat / 2.0) + cos(rLat1) * cos(rLat2) * sin(dLon / 2.0) * sin(dLon / 2.0);
	double c = 2.0 * atan2(sqrt(a), sqrt(MAX(0.0, 1.0 - a)));
	return radius * c;
}

@interface SCHActiveRoute : NSObject {
@public
	CLLocationCoordinate2D* _coords;
	double* _cumulativeDistances;
}
@property (nonatomic, copy) NSString* taskID;
@property (nonatomic, copy) NSString* taskName;
@property (nonatomic, copy) NSString* startName;
@property (nonatomic, copy) NSString* endName;
@property (nonatomic, copy) NSString* routeFile;
@property (nonatomic, copy) NSString* travelMode;
@property (nonatomic, strong) NSDate* startedAt;
@property (nonatomic, strong) NSDate* lastStepAt;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, assign) double speedMps;
@property (nonatomic, assign) double speedMultiplier;
@property (nonatomic, assign) double altitude;
@property (nonatomic, assign) BOOL stopOnArrival;
@property (nonatomic, assign) BOOL isPaused;
@property (nonatomic, assign) NSUInteger pointCount;
@property (nonatomic, assign) double totalDistance;
@property (nonatomic, assign) double traveledDistance;
@property (nonatomic, assign) double lastLatitude;
@property (nonatomic, assign) double lastLongitude;
- (BOOL)loadCoordinatesFromPath:(NSString*)path;
- (CLLocationCoordinate2D)coordinateAtDistance:(double)targetDist outProgress:(double*)outProgress outFinished:(BOOL*)outFinished;
- (CLLocationCoordinate2D)advanceToDate:(NSDate*)now outProgress:(double*)outProgress outFinished:(BOOL*)outFinished;
- (void)updateSpeedMps:(double)newSpeedMps multiplier:(double)newMultiplier atDate:(NSDate*)now;
- (void)setPaused:(BOOL)paused atDate:(NSDate*)now;
- (NSTimeInterval)remainingDuration;
@end

@implementation SCHActiveRoute

- (void)dealloc
{
	if (_coords) { free(_coords); _coords = NULL; }
	if (_cumulativeDistances) { free(_cumulativeDistances); _cumulativeDistances = NULL; }
}

- (BOOL)loadCoordinatesFromPath:(NSString*)path
{
	NSData* data = [NSData dataWithContentsOfFile:path];
	if (!data) {
		SCHLog([NSString stringWithFormat:@"route load failed: missing file %@", path]);
		return NO;
	}
	NSError* error = nil;
	id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
	if (error || ![object isKindOfClass:[NSArray class]]) {
		SCHLog([NSString stringWithFormat:@"route load failed: invalid json at %@ (%@)", path, error.localizedDescription]);
		return NO;
	}
	NSArray* raw = (NSArray*)object;
	if (raw.count < 2) {
		SCHLog([NSString stringWithFormat:@"route load failed: fewer than 2 points in %@", path]);
		return NO;
	}

	if (_coords) { free(_coords); _coords = NULL; }
	if (_cumulativeDistances) { free(_cumulativeDistances); _cumulativeDistances = NULL; }

	_coords = (CLLocationCoordinate2D*)calloc(raw.count, sizeof(CLLocationCoordinate2D));
	_cumulativeDistances = (double*)calloc(raw.count, sizeof(double));
	if (!_coords || !_cumulativeDistances) {
		if (_coords) { free(_coords); _coords = NULL; }
		if (_cumulativeDistances) { free(_cumulativeDistances); _cumulativeDistances = NULL; }
		return NO;
	}

	NSUInteger count = 0;
	for (id entry in raw) {
		double lat = 0, lon = 0;
		BOOL valid = NO;
		if ([entry isKindOfClass:[NSArray class]] && [(NSArray*)entry count] >= 2) {
			id la = entry[0];
			id lo = entry[1];
			if ([la isKindOfClass:[NSNumber class]] && [lo isKindOfClass:[NSNumber class]]) {
				lat = [la doubleValue];
				lon = [lo doubleValue];
				valid = YES;
			}
		} else if ([entry isKindOfClass:[NSDictionary class]]) {
			id la = entry[@"latitude"];
			id lo = entry[@"longitude"];
			if ([la isKindOfClass:[NSNumber class]] && [lo isKindOfClass:[NSNumber class]]) {
				lat = [la doubleValue];
				lon = [lo doubleValue];
				valid = YES;
			}
		}
		if (!valid) continue;
		_coords[count] = CLLocationCoordinate2DMake(lat, lon);
		if (count == 0) {
			_cumulativeDistances[0] = 0.0;
		} else {
			double seg = SCHHaversineMeters(
				_coords[count - 1].latitude, _coords[count - 1].longitude,
				_coords[count].latitude, _coords[count].longitude
			);
			_cumulativeDistances[count] = _cumulativeDistances[count - 1] + seg;
		}
		count++;
	}

	if (count < 2) {
		free(_coords); _coords = NULL;
		free(_cumulativeDistances); _cumulativeDistances = NULL;
		SCHLog([NSString stringWithFormat:@"route load failed: fewer than 2 valid points in %@", path]);
		return NO;
	}

	_pointCount = count;
	_totalDistance = _cumulativeDistances[count - 1];
	return YES;
}

- (CLLocationCoordinate2D)coordinateAtDistance:(double)targetDist outProgress:(double*)outProgress outFinished:(BOOL*)outFinished
{
	if (_pointCount < 2 || !_coords || !_cumulativeDistances) {
		if (outProgress) *outProgress = 1.0;
		if (outFinished) *outFinished = YES;
		return CLLocationCoordinate2DMake(0, 0);
	}

	if (_totalDistance <= 0.0 || targetDist >= _totalDistance) {
		if (outProgress) *outProgress = 1.0;
		if (outFinished) *outFinished = YES;
		return _coords[_pointCount - 1];
	}

	if (targetDist <= 0.0) {
		if (outProgress) *outProgress = 0.0;
		if (outFinished) *outFinished = NO;
		return _coords[0];
	}

	NSUInteger lo = 0;
	NSUInteger hi = _pointCount - 1;
	while (lo + 1 < hi) {
		NSUInteger mid = lo + (hi - lo) / 2;
		if (_cumulativeDistances[mid] <= targetDist) {
			lo = mid;
		} else {
			hi = mid;
		}
	}

	double d0 = _cumulativeDistances[lo];
	double d1 = _cumulativeDistances[hi];
	double seg = d1 - d0;
	double t = seg > 0.0 ? (targetDist - d0) / seg : 0.0;
	t = MIN(1.0, MAX(0.0, t));

	double lat = _coords[lo].latitude + (_coords[hi].latitude - _coords[lo].latitude) * t;
	double lon = _coords[lo].longitude + (_coords[hi].longitude - _coords[lo].longitude) * t;

	if (outProgress) *outProgress = MIN(1.0, MAX(0.0, targetDist / MAX(_totalDistance, 1.0)));
	if (outFinished) *outFinished = NO;
	return CLLocationCoordinate2DMake(lat, lon);
}

- (CLLocationCoordinate2D)advanceToDate:(NSDate*)now outProgress:(double*)outProgress outFinished:(BOOL*)outFinished
{
	if (!self.isPaused && self.lastStepAt != nil) {
		NSTimeInterval dt = [now timeIntervalSinceDate:self.lastStepAt];
		if (dt > 0.0) {
			self.traveledDistance += dt * MAX(self.speedMps, 0.1);
		}
	}
	self.lastStepAt = now;
	return [self coordinateAtDistance:self.traveledDistance outProgress:outProgress outFinished:outFinished];
}

- (void)updateSpeedMps:(double)newSpeedMps multiplier:(double)newMultiplier atDate:(NSDate*)now
{
	if (!self.isPaused && self.lastStepAt != nil) {
		NSTimeInterval dt = [now timeIntervalSinceDate:self.lastStepAt];
		if (dt > 0.0) {
			self.traveledDistance += dt * MAX(self.speedMps, 0.1);
		}
	}
	self.lastStepAt = now;
	self.speedMps = MAX(newSpeedMps, 0.1);
	if (newMultiplier > 0.0) {
		self.speedMultiplier = MIN(MAX(newMultiplier, 0.1), 10.0);
	}
}

- (void)setPaused:(BOOL)paused atDate:(NSDate*)now
{
	if (paused == self.isPaused) {
		self.lastStepAt = now;
		return;
	}
	if (paused) {
		if (self.lastStepAt != nil) {
			NSTimeInterval dt = [now timeIntervalSinceDate:self.lastStepAt];
			if (dt > 0.0) {
				self.traveledDistance += dt * MAX(self.speedMps, 0.1);
			}
		}
		self.isPaused = YES;
		self.lastStepAt = now;
	} else {
		self.isPaused = NO;
		self.lastStepAt = now;
	}
}

- (NSTimeInterval)remainingDuration
{
	double remainingDist = MAX(0.0, self.totalDistance - self.traveledDistance);
	return remainingDist / MAX(self.speedMps, 0.1);
}

@end

// Global single-slot active route guarantees at most one scheduled task executes at a time.
static SCHActiveRoute* gActiveRoute = nil;
static time_t gLastActiveRouteWrite = 0;

static double SCHBaseSpeedForTravelMode(NSString* travelMode)
{
	if ([travelMode isEqualToString:@"Walking"]) return 5.0 / 3.6;
	if ([travelMode isEqualToString:@"Cycling"]) return 20.0 / 3.6;
	return 50.0 / 3.6;
}

static NSDictionary* SCHActiveRouteDictionary(SCHActiveRoute* route, double progress, double lat, double lon)
{
	NSDate* now = [NSDate date];
	NSDate* estEnd = [now dateByAddingTimeInterval:[route remainingDuration]];
	double safeMultiplier = route.speedMultiplier > 0.0
		? route.speedMultiplier
		: MIN(MAX(route.speedMps / MAX(SCHBaseSpeedForTravelMode(route.travelMode), 0.1), 0.1), 10.0);
	return @{
		@"taskID": route.taskID ?: @"",
		@"taskName": route.taskName ?: @"",
		@"startName": route.startName ?: @"",
		@"endName": route.endName ?: @"",
		@"travelMode": route.travelMode ?: @"Driving",
		@"startedAt": SCHISOString(route.startedAt ?: now),
		@"updatedAt": SCHISOString(now),
		@"estimatedEndAt": SCHISOString(estEnd ?: now),
		@"progress": @(MIN(1.0, MAX(0.0, progress))),
		@"speedMultiplier": @(safeMultiplier),
		@"speedMps": @(MAX(route.speedMps, 0.1)),
		@"traveledDistance": @(MIN(route.totalDistance, MAX(0.0, route.traveledDistance))),
		@"totalDistance": @(MAX(route.totalDistance, 0.0)),
		@"stopOnArrival": @(route.stopOnArrival),
		@"isPaused": @(route.isPaused),
		@"latitude": @(lat),
		@"longitude": @(lon)
	};
}

static void SCHClearActiveRoute(NSMutableDictionary* state, BOOL stopSim, NSString* reason, BOOL persistState)
{
	gActiveRoute = nil;
	gLastActiveRouteWrite = 0;
	if (state) {
		[state removeObjectForKey:@"activeRoute"];
		if (reason.length > 0) {
			state[@"lastResult"] = reason;
			state[@"lastRunAt"] = SCHISOString([NSDate date]);
		}
	}
	if (stopSim) {
		SCHExecuteStop();
	}
	if (reason.length > 0) {
		SCHLog(reason);
	}
	if (persistState && state) {
		SCHWriteState(state);
	}
}

static void SCHPersistActiveRouteState(SCHActiveRoute* route, double progress, double lat, double lon, BOOL forceWrite)
{
	time_t nowSec = time(NULL);
	time_t minInterval = route.isPaused ? 3 : 1;
	if (!forceWrite && (nowSec - gLastActiveRouteWrite) < minInterval) {
		return;
	}
	NSMutableDictionary* state = SCHReadState();
	state[@"activeRoute"] = SCHActiveRouteDictionary(route, progress, lat, lon);
	if (SCHWriteState(state)) {
		gLastActiveRouteWrite = nowSec;
	}
}

static BOOL SCHStartRouteTaskWithOverrides(
	NSDictionary* task,
	NSDate* candidate,
	NSDate* now,
	NSMutableDictionary* state,
	double initialTraveledDistanceOverride,
	double speedMpsOverride,
	double speedMultiplierOverride,
	BOOL initialPaused,
	NSString** outSummary
)
{
	NSString* taskID = SCHTaskID(task);
	NSString* name = [task[@"name"] isKindOfClass:[NSString class]] ? task[@"name"] : @"(unnamed)";
	NSString* startName = [task[@"routeStartName"] isKindOfClass:[NSString class]] ? task[@"routeStartName"] : @"";
	NSString* endName = [task[@"routeEndName"] isKindOfClass:[NSString class]] ? task[@"routeEndName"] : @"";
	NSString* routeFile = [task[@"routeFile"] isKindOfClass:[NSString class]] ? task[@"routeFile"] : @"";
	NSString* travelMode = [task[@"routeTravelMode"] isKindOfClass:[NSString class]] ? task[@"routeTravelMode"] : @"Driving";
	double duration = [task[@"routeDuration"] doubleValue];
	double baseSpeedMps = MAX([task[@"routeSpeedMps"] doubleValue], 0.1);
	double speedMps = speedMpsOverride > 0.0 ? MAX(speedMpsOverride, 0.1) : baseSpeedMps;
	double speedMultiplier = speedMultiplierOverride > 0.0
		? MIN(MAX(speedMultiplierOverride, 0.1), 10.0)
		: ([task[@"routeSpeedMultiplier"] isKindOfClass:[NSNumber class]]
			? MIN(MAX([task[@"routeSpeedMultiplier"] doubleValue], 0.1), 10.0)
			: MIN(MAX(speedMps / MAX(SCHBaseSpeedForTravelMode(travelMode), 0.1), 0.1), 10.0));
	double altitude = [task[@"altitude"] doubleValue];
	BOOL stopOnArrival = [task[@"stopOnArrival"] isKindOfClass:[NSNumber class]] ? [task[@"stopOnArrival"] boolValue] : NO;

	if (duration <= 0.0) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"FAILED route (%@): invalid duration", name];
		return NO;
	}

	// Skip routes whose planned end time has already passed (avoid sudden teleport catch-up)
	// unless restoring an explicitly tracked active route with remaining distance.
	NSTimeInterval elapsedSinceStart = [now timeIntervalSinceDate:candidate];
	if (initialTraveledDistanceOverride < 0.0 && elapsedSinceStart >= duration) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"Skipped expired route (%@)", name];
		return YES;
	}

	if (SCHAppRouteSimulationActive()) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"Skipped route (%@): route replay is active in the app", name];
		return YES;
	}

	if (routeFile.length == 0) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"FAILED route (%@): missing routeFile", name];
		return NO;
	}

	NSString* fullPath = [routeFile hasPrefix:@"/"] ? routeFile : SCHSchedulerFile(routeFile);
	SCHActiveRoute* route = [[SCHActiveRoute alloc] init];
	if (![route loadCoordinatesFromPath:fullPath]) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"FAILED route (%@): could not load route coordinates", name];
		return NO;
	}

	route.taskID = taskID;
	route.taskName = name;
	route.startName = startName;
	route.endName = endName;
	route.routeFile = routeFile;
	route.travelMode = travelMode;
	route.startedAt = candidate;
	route.lastStepAt = now;
	route.duration = duration;
	route.speedMps = speedMps;
	route.speedMultiplier = speedMultiplier;
	route.altitude = altitude;
	route.stopOnArrival = stopOnArrival;
	route.isPaused = initialPaused;
	route.traveledDistance = initialTraveledDistanceOverride >= 0.0
		? initialTraveledDistanceOverride
		: MAX(0.0, elapsedSinceStart) * speedMps;

	if (gActiveRoute != nil) {
		SCHLog([NSString stringWithFormat:@"Preempted active route (%@) for new route (%@)", gActiveRoute.taskName ?: @"(unnamed)", name]);
	}

	double progress = 0.0;
	BOOL finished = NO;
	CLLocationCoordinate2D initial = [route coordinateAtDistance:route.traveledDistance outProgress:&progress outFinished:&finished];
	if (finished) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"Skipped expired route (%@)", name];
		return YES;
	}

	BOOL ok = SCHExecuteSetLocationEx(initial.latitude, initial.longitude, altitude, 5.0, YES);
	if (!ok) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"FAILED to start route (%@)", name];
		return NO;
	}

	route.lastLatitude = initial.latitude;
	route.lastLongitude = initial.longitude;
	gActiveRoute = route;
	gLastActiveRouteWrite = time(NULL);

	state[@"lastAction"] = @"simulateRoute";
	state[@"lastTaskName"] = name;
	state[@"lastLatitude"] = @(initial.latitude);
	state[@"lastLongitude"] = @(initial.longitude);
	state[@"activeRoute"] = SCHActiveRouteDictionary(route, progress, initial.latitude, initial.longitude);

	if (elapsedSinceStart > 10.0) {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"Resumed route (%@) at %d%%", name, (int)llround(progress * 100.0)];
	} else {
		if (outSummary) *outSummary = [NSString stringWithFormat:@"Started route (%@): %@ -> %@", name, startName, endName];
	}
	return YES;
}

static BOOL SCHStartRouteTask(NSDictionary* task, NSDate* candidate, NSDate* now, NSMutableDictionary* state, NSString** outSummary)
{
	return SCHStartRouteTaskWithOverrides(task, candidate, now, state, -1.0, 0.0, 0.0, NO, outSummary);
}

static void SCHConsumeRouteControl(void)
{
	NSString* path = SCHRouteControlPath();
	NSData* data = [NSData dataWithContentsOfFile:path];
	if (!data) return;
	[[NSFileManager defaultManager] removeItemAtPath:path error:nil];

	id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
	if (![parsed isKindOfClass:[NSDictionary class]]) return;
	NSDictionary* cmd = (NSDictionary*)parsed;

	SCHActiveRoute* route = gActiveRoute;
	if (!route) return;

	NSString* targetTaskID = [cmd[@"taskID"] isKindOfClass:[NSString class]] ? cmd[@"taskID"] : @"";
	if (targetTaskID.length > 0 && ![targetTaskID isEqualToString:route.taskID]) {
		return;
	}

	NSDate* now = [NSDate date];
	BOOL changed = NO;

	id speedMpsObj = cmd[@"speedMps"];
	id speedMultObj = cmd[@"speedMultiplier"];
	if ([speedMpsObj isKindOfClass:[NSNumber class]] || [speedMultObj isKindOfClass:[NSNumber class]]) {
		double newMult = [speedMultObj isKindOfClass:[NSNumber class]]
			? MIN(MAX([speedMultObj doubleValue], 0.1), 10.0)
			: route.speedMultiplier;
		double newMps = [speedMpsObj isKindOfClass:[NSNumber class]]
			? MAX([speedMpsObj doubleValue], 0.1)
			: MAX(SCHBaseSpeedForTravelMode(route.travelMode) * newMult, 0.1);
		[route updateSpeedMps:newMps multiplier:newMult atDate:now];
		changed = YES;
	}

	if ([cmd[@"stopOnArrival"] isKindOfClass:[NSNumber class]]) {
		route.stopOnArrival = [cmd[@"stopOnArrival"] boolValue];
		changed = YES;
	}

	if ([cmd[@"paused"] isKindOfClass:[NSNumber class]]) {
		BOOL newPaused = [cmd[@"paused"] boolValue];
		if (newPaused != route.isPaused) {
			[route setPaused:newPaused atDate:now];
			changed = YES;
		}
	}

	if ([cmd[@"taskName"] isKindOfClass:[NSString class]]) {
		NSString* newName = [cmd[@"taskName"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if (newName.length > 0) {
			route.taskName = newName;
			changed = YES;
		}
	}

	if (changed) {
		double progress = route.totalDistance > 0.0
			? MIN(1.0, MAX(0.0, route.traveledDistance / route.totalDistance))
			: 0.0;
		SCHPersistActiveRouteState(route, progress, route.lastLatitude, route.lastLongitude, YES);
		SCHLog([NSString stringWithFormat:@"Updated active route (%@): speed=%.1fx (%.2f m/s) paused=%@ stopOnArrival=%@",
			route.taskName ?: @"(unnamed)",
			route.speedMultiplier,
			route.speedMps,
			route.isPaused ? @"YES" : @"NO",
			route.stopOnArrival ? @"YES" : @"NO"]);
	}
}

static void SCHStepActiveRoute(void)
{
	SCHActiveRoute* route = gActiveRoute;
	if (!route) return;

	if (SCHHasStopRouteSignal()) {
		return;
	}

	if (SCHAppRouteSimulationActive()) {
		NSMutableDictionary* state = SCHReadState();
		SCHClearActiveRoute(state, NO, [NSString stringWithFormat:@"Yielded active route (%@): app foreground route replay active", route.taskName ?: @"(unnamed)"], YES);
		return;
	}

	if (route.isPaused) {
		route.lastStepAt = [NSDate date];
		double pausedProgress = route.totalDistance > 0.0
			? MIN(1.0, MAX(0.0, route.traveledDistance / route.totalDistance))
			: 0.0;
		SCHPersistActiveRouteState(route, pausedProgress, route.lastLatitude, route.lastLongitude, NO);
		return;
	}

	NSDate* now = [NSDate date];
	double progress = 0.0;
	BOOL finished = NO;
	CLLocationCoordinate2D coord = [route advanceToDate:now outProgress:&progress outFinished:&finished];

	if (finished) {
		BOOL stopOnArrival = route.stopOnArrival;
		NSString* name = route.taskName ?: @"(unnamed)";
		double alt = route.altitude;
		NSMutableDictionary* state = SCHReadState();
		NSString* summary = nil;
		if (stopOnArrival) {
			SCHExecuteStop();
			state[@"lastAction"] = @"stopSimulation";
			summary = [NSString stringWithFormat:@"Completed route (%@) and stopped simulation", name];
		} else {
			SCHExecuteSetLocationEx(coord.latitude, coord.longitude, alt, 5.0, YES);
			state[@"lastAction"] = @"simulateRoute";
			state[@"lastLatitude"] = @(coord.latitude);
			state[@"lastLongitude"] = @(coord.longitude);
			summary = [NSString stringWithFormat:@"Completed route (%@), holding at destination", name];
		}
		state[@"lastTaskName"] = name;
		SCHClearActiveRoute(state, NO, summary, YES);
		return;
	}

	if (SCHHasStopRouteSignal()) {
		return;
	}

	// Subtle natural jitter matches RouteSimulator.swift.
	double latJitter = (((double)arc4random() / (double)UINT32_MAX) * 2.0 - 1.0) * 0.00001;
	double lonJitter = (((double)arc4random() / (double)UINT32_MAX) * 2.0 - 1.0) * 0.00001;
	double altJitter = (((double)arc4random() / (double)UINT32_MAX) * 2.0 - 1.0) * 0.5;
	double hAcc = 3.0 + ((double)arc4random() / (double)UINT32_MAX) * 3.0;

	SCHExecuteSetLocationEx(coord.latitude + latJitter, coord.longitude + lonJitter, route.altitude + altJitter, hAcc, NO);
	route.lastLatitude = coord.latitude;
	route.lastLongitude = coord.longitude;
	SCHPersistActiveRouteState(route, progress, coord.latitude, coord.longitude, NO);
}

static void SCHRestoreActiveRouteIfNeeded(void)
{
	NSMutableDictionary* state = SCHReadState();
	NSDictionary* saved = [state[@"activeRoute"] isKindOfClass:[NSDictionary class]] ? state[@"activeRoute"] : nil;
	if (!saved) return;

	NSString* taskID = [saved[@"taskID"] isKindOfClass:[NSString class]] ? saved[@"taskID"] : @"";
	NSDate* startedAt = SCHDateFromISO(saved[@"startedAt"]);
	if (taskID.length == 0 || !startedAt) {
		SCHClearActiveRoute(state, NO, nil, YES);
		return;
	}

	id parsed = SCHReadJSONArrayAtPath(SCHSchedulesPath());
	NSDictionary* matchingTask = nil;
	if ([parsed isKindOfClass:[NSArray class]]) {
		for (id entry in (NSArray*)parsed) {
			if (![entry isKindOfClass:[NSDictionary class]]) continue;
			NSDictionary* task = entry;
			if (![SCHTaskID(task) isEqualToString:taskID]) continue;
			BOOL enabled = ![task[@"enabled"] isKindOfClass:[NSNumber class]] || [task[@"enabled"] boolValue];
			NSString* action = [task[@"action"] isKindOfClass:[NSString class]] ? task[@"action"] : @"";
			if (enabled && [action isEqualToString:@"simulateRoute"]) {
				matchingTask = task;
			}
			break;
		}
	}

	if (!matchingTask) {
		SCHClearActiveRoute(state, NO, @"Cleared stale active route: task disabled or removed", YES);
		return;
	}

	NSDate* now = [NSDate date];
	double savedSpeedMps = [saved[@"speedMps"] isKindOfClass:[NSNumber class]] ? [saved[@"speedMps"] doubleValue] : 0.0;
	double savedSpeedMult = [saved[@"speedMultiplier"] isKindOfClass:[NSNumber class]] ? [saved[@"speedMultiplier"] doubleValue] : 0.0;
	BOOL savedPaused = [saved[@"isPaused"] isKindOfClass:[NSNumber class]] ? [saved[@"isPaused"] boolValue] : NO;
	double initialTraveled = -1.0;

	if ([saved[@"traveledDistance"] isKindOfClass:[NSNumber class]]) {
		double savedTraveled = MAX(0.0, [saved[@"traveledDistance"] doubleValue]);
		if (savedPaused) {
			initialTraveled = savedTraveled;
		} else {
			NSDate* savedUpdatedAt = SCHDateFromISO(saved[@"updatedAt"]);
			double effectiveSpeed = savedSpeedMps > 0.0 ? savedSpeedMps : MAX([matchingTask[@"routeSpeedMps"] doubleValue], 0.1);
			NSTimeInterval extraElapsed = savedUpdatedAt ? MAX(0.0, [now timeIntervalSinceDate:savedUpdatedAt]) : 0.0;
			initialTraveled = savedTraveled + extraElapsed * effectiveSpeed;
		}
		double savedTotal = [saved[@"totalDistance"] isKindOfClass:[NSNumber class]] ? [saved[@"totalDistance"] doubleValue] : 0.0;
		if (savedTotal > 0.0 && initialTraveled >= savedTotal) {
			SCHClearActiveRoute(state, NO, @"Cleared expired active route on daemon startup", YES);
			return;
		}
	} else {
		double duration = [matchingTask[@"routeDuration"] doubleValue];
		if (duration <= 0.0 || [now timeIntervalSinceDate:startedAt] >= duration) {
			SCHClearActiveRoute(state, NO, @"Cleared expired active route on daemon startup", YES);
			return;
		}
	}

	NSString* summary = nil;
	if (SCHStartRouteTaskWithOverrides(matchingTask, startedAt, now, state, initialTraveled, savedSpeedMps, savedSpeedMult, savedPaused, &summary)) {
		if (summary) SCHLog(summary);
		SCHWriteState(state);
	} else {
		SCHClearActiveRoute(state, NO, summary ?: @"Failed to restore active route", YES);
	}
}

static int SCHDoScheduleFire(NSString* label)
{
	if (SCHSelfCleanupIfAppGone(label)) return 0;

	id parsed = SCHReadJSONArrayAtPath(SCHSchedulesPath());
	if (![parsed isKindOfClass:[NSArray class]]) {
		SCHLog([NSString stringWithFormat:@"schedulefire: no schedules at %@", SCHSchedulesPath()]);
		return 1;
	}

	NSDate* now = [NSDate date];
	NSCalendar* calendar = [NSCalendar currentCalendar];
	NSMutableDictionary* state = SCHReadState();
	NSDictionary* lastFiredByID = state[@"lastFiredByID"];

	// If the currently running route task was disabled or removed, stop simulation cleanly.
	// If it is still enabled, sync live editable settings (speed, stopOnArrival, name).
	BOOL activeRouteStateChanged = NO;
	if (gActiveRoute != nil) {
		BOOL stillEnabled = NO;
		NSDictionary* matchingActiveTask = nil;
		for (id entry in (NSArray*)parsed) {
			if (![entry isKindOfClass:[NSDictionary class]]) continue;
			NSDictionary* task = entry;
			if (![SCHTaskID(task) isEqualToString:gActiveRoute.taskID]) continue;
			BOOL enabled = ![task[@"enabled"] isKindOfClass:[NSNumber class]] || [task[@"enabled"] boolValue];
			NSString* action = [task[@"action"] isKindOfClass:[NSString class]] ? task[@"action"] : @"";
			if (enabled && [action isEqualToString:@"simulateRoute"]) {
				stillEnabled = YES;
				matchingActiveTask = task;
			}
			break;
		}
		if (!stillEnabled) {
			NSString* stoppedName = gActiveRoute.taskName ?: @"(unnamed)";
			SCHClearActiveRoute(state, YES, [NSString stringWithFormat:@"Stopped active route (%@): task disabled or removed", stoppedName], NO);
			state[@"lastAction"] = @"stopSimulation";
			state[@"lastTaskName"] = stoppedName;
			activeRouteStateChanged = YES;
		} else if (matchingActiveTask != nil) {
			BOOL liveUpdated = NO;
			double taskSpeedMps = MAX([matchingActiveTask[@"routeSpeedMps"] doubleValue], 0.1);
			double taskSpeedMult = [matchingActiveTask[@"routeSpeedMultiplier"] isKindOfClass:[NSNumber class]]
				? MIN(MAX([matchingActiveTask[@"routeSpeedMultiplier"] doubleValue], 0.1), 10.0)
				: MIN(MAX(taskSpeedMps / MAX(SCHBaseSpeedForTravelMode(gActiveRoute.travelMode), 0.1), 0.1), 10.0);
			if (fabs(taskSpeedMps - gActiveRoute.speedMps) > 0.01) {
				[gActiveRoute updateSpeedMps:taskSpeedMps multiplier:taskSpeedMult atDate:now];
				liveUpdated = YES;
			}
			if ([matchingActiveTask[@"stopOnArrival"] isKindOfClass:[NSNumber class]]) {
				BOOL newStop = [matchingActiveTask[@"stopOnArrival"] boolValue];
				if (newStop != gActiveRoute.stopOnArrival) {
					gActiveRoute.stopOnArrival = newStop;
					liveUpdated = YES;
				}
			}
			if ([matchingActiveTask[@"name"] isKindOfClass:[NSString class]]) {
				NSString* newName = matchingActiveTask[@"name"];
				if (newName.length > 0 && ![newName isEqualToString:gActiveRoute.taskName]) {
					gActiveRoute.taskName = newName;
					liveUpdated = YES;
				}
			}
			if (liveUpdated) {
				double progress = gActiveRoute.totalDistance > 0.0
					? MIN(1.0, MAX(0.0, gActiveRoute.traveledDistance / gActiveRoute.totalDistance))
					: 0.0;
				state[@"activeRoute"] = SCHActiveRouteDictionary(gActiveRoute, progress, gActiveRoute.lastLatitude, gActiveRoute.lastLongitude);
				activeRouteStateChanged = YES;
			}
		}
	}

	NSMutableArray<NSDictionary*>* due = [NSMutableArray array];
	for (id entry in (NSArray*)parsed) {
		if (![entry isKindOfClass:[NSDictionary class]]) continue;
		NSDictionary* task = entry;
		if ([task[@"enabled"] isKindOfClass:[NSNumber class]] && ![task[@"enabled"] boolValue]) continue;
		NSDate* candidate = SCHCandidateDate(task, now, calendar);
		if (!candidate) continue;
		// Ignore stale occurrences (e.g. task created earlier today, or a
		// one-off from long ago) beyond a 12h catch-up window.
		if ([now timeIntervalSinceDate:candidate] > 12 * 60 * 60) continue;
		NSDate* lastFired = SCHDateFromISO(lastFiredByID[SCHTaskID(task)]);
		if (lastFired && [lastFired compare:candidate] != NSOrderedAscending) continue;
		[due addObject:@{@"task": task, @"candidate": candidate}];
	}

	[due sortUsingComparator:^NSComparisonResult(NSDictionary* lhs, NSDictionary* rhs) {
		return [lhs[@"candidate"] compare:rhs[@"candidate"]];
	}];

	if (due.count == 0) {
		if (activeRouteStateChanged) {
			SCHWriteState(state);
		}
		return 0;
	}

	NSMutableArray<NSString*>* summaries = [NSMutableArray array];
	NSMutableDictionary* firedStamps = [NSMutableDictionary dictionary];
	for (NSDictionary* item in due) {
		NSDictionary* task = item[@"task"];
		NSDate* candidate = item[@"candidate"];
		NSString* name = [task[@"name"] isKindOfClass:[NSString class]] ? task[@"name"] : @"(unnamed)";
		NSString* action = [task[@"action"] isKindOfClass:[NSString class]] ? task[@"action"] : @"setLocation";
		BOOL ok = NO;
		NSString* summary = nil;
		if ([action isEqualToString:@"simulateRoute"]) {
			ok = SCHStartRouteTask(task, candidate, now, state, &summary);
		} else if ([action isEqualToString:@"stopSimulation"]) {
			if (gActiveRoute != nil) {
				SCHClearActiveRoute(state, NO, [NSString stringWithFormat:@"Preempted active route (%@) for stop task (%@)", gActiveRoute.taskName ?: @"(unnamed)", name], NO);
			}
			ok = SCHExecuteStop();
			summary = ok ? [NSString stringWithFormat:@"Stopped simulation (%@)", name]
			             : [NSString stringWithFormat:@"FAILED to stop simulation (%@)", name];
		} else {
			double latitude = [task[@"latitude"] doubleValue];
			double longitude = [task[@"longitude"] doubleValue];
			double altitude = [task[@"altitude"] doubleValue];
			BOOL routeActive = SCHAppRouteSimulationActive();
			if (routeActive) {
				// Treated as handled to avoid a catch-up loop; the app owns
				// the reported position while its route replay is running.
				ok = YES;
				summary = [NSString stringWithFormat:@"Skipped (%@): route replay is active in the app", name];
			} else {
				if (gActiveRoute != nil) {
					SCHClearActiveRoute(state, NO, [NSString stringWithFormat:@"Preempted active route (%@) for location task (%@)", gActiveRoute.taskName ?: @"(unnamed)", name], NO);
				}
				ok = SCHExecuteSetLocation(latitude, longitude, altitude);
				summary = ok ? [NSString stringWithFormat:@"Set location (%@) to %.6f,%.6f", name, latitude, longitude]
				             : [NSString stringWithFormat:@"FAILED to set location (%@)", name];
			}
			if (ok && !routeActive) {
				state[@"lastLatitude"] = @(latitude);
				state[@"lastLongitude"] = @(longitude);
				state[@"lastAction"] = @"setLocation";
				state[@"lastTaskName"] = name;
			}
		}
		if (summary) {
			[summaries addObject:summary];
			SCHLog(summary);
		}
		if (ok) {
			firedStamps[SCHTaskID(task)] = SCHISOString(candidate);
			if ([action isEqualToString:@"stopSimulation"]) {
				state[@"lastAction"] = @"stopSimulation";
				state[@"lastTaskName"] = name;
			}
		}
	}

	if (firedStamps.count > 0) {
		NSMutableDictionary* updated = [state[@"lastFiredByID"] mutableCopy];
		[updated addEntriesFromDictionary:firedStamps];
		state[@"lastFiredByID"] = updated;
		state[@"lastRunAt"] = SCHISOString(now);
	}
	state[@"lastResult"] = [summaries componentsJoinedByString:@"; "];
	SCHWriteState(state);
	return firedStamps.count > 0 ? 0 : 1;
}

static void SCHWriteDaemonHeartbeat(void)
{
	NSDictionary* heartbeat = @{
		@"pid": @(getpid()),
		@"protocolVersion": @(kAndromedaSchedulerProtocolVersion),
		@"time": SCHISOString([NSDate date])
	};
	NSData* data = [NSJSONSerialization dataWithJSONObject:heartbeat options:0 error:nil];
	if (data) {
		[data writeToFile:SCHSchedulerFile(@"daemon-heartbeat.json") atomically:YES];
	}
}

static time_t SCHFileMtime(NSString* path)
{
	struct stat st;
	if (stat(path.UTF8String, &st) != 0) return 0;
	return st.st_mtimespec.tv_sec;
}

// Resident polling daemon: schedules can change at any time (the app only
// rewrites schedules.json in the shared App Group container), so the plist
// never needs to be regenerated. Sleeps 1s while replaying a route and 5s when idle.
static int SCHDoSchedulerLoop(NSString* label)
{
	SCHLog(@"schedulerloop: started (protocol v4)");
	SCHRestoreActiveRouteIfNeeded();

	int tick = 0;
	time_t lastSchedulesMtime = 0;
	while (1) {
		@autoreleasepool {
			int signal = SCHConsumeStopRouteSignal();
			if (signal > 0) {
				BOOL stopSim = (signal == 2);
				NSMutableDictionary* state = SCHReadState();
				if (gActiveRoute != nil) {
					NSString* routeName = gActiveRoute.taskName ?: @"(unnamed)";
					NSString* reason = stopSim
						? [NSString stringWithFormat:@"Stopped active route (%@) by user request", routeName]
						: [NSString stringWithFormat:@"Yielded active route (%@) to app action", routeName];
					SCHClearActiveRoute(state, stopSim, reason, NO);
					if (stopSim) {
						state[@"lastAction"] = @"stopSimulation";
						state[@"lastTaskName"] = routeName;
					}
					SCHWriteState(state);
				} else if (stopSim) {
					SCHClearActiveRoute(state, YES, @"Stopped simulation by user request", NO);
					state[@"lastAction"] = @"stopSimulation";
					SCHWriteState(state);
				} else if (state[@"activeRoute"] != nil) {
					SCHClearActiveRoute(state, NO, nil, YES);
				}
			}

			SCHConsumeRouteControl();

			time_t mtime = SCHFileMtime(SCHSchedulesPath());
			if (gActiveRoute != nil) {
				if ((tick % 5 == 0) || (mtime != lastSchedulesMtime)) {
					lastSchedulesMtime = mtime;
					SCHDoScheduleFire(label);
				}
				if (gActiveRoute != nil) {
					SCHStepActiveRoute();
				}
				if (tick % 5 == 0) {
					SCHWriteDaemonHeartbeat();
				}
				tick++;
			} else {
				lastSchedulesMtime = mtime;
				SCHDoScheduleFire(label);
				SCHWriteDaemonHeartbeat();
				tick = 1;
			}
		}
		if (gActiveRoute != nil) {
			sleep(1);
		} else {
			for (int i = 0; i < 5; i++) {
				if (SCHHasStopRouteSignal()) {
					break;
				}
				sleep(1);
			}
		}
	}
	return 0;
}

static int SCHDoSetLocation(double latitude, double longitude, double altitude)
{
	BOOL ok = SCHExecuteSetLocation(latitude, longitude, altitude);
	SCHLog(ok ? [NSString stringWithFormat:@"setlocation: %.6f,%.6f alt %.1f", latitude, longitude, altitude]
	          : @"setlocation: FAILED (CLSimulationManager unavailable or locationd rejected the request)");
	NSMutableDictionary* state = SCHReadState();
	state[@"lastRunAt"] = SCHISOString([NSDate date]);
	state[@"lastAction"] = @"setLocation";
	state[@"lastTaskName"] = @"Manual daemon test";
	state[@"lastLatitude"] = @(latitude);
	state[@"lastLongitude"] = @(longitude);
	state[@"lastResult"] = ok ? @"Manual daemon test succeeded" : @"Manual daemon test FAILED";
	SCHWriteState(state);
	return ok ? 0 : 1;
}

static int SCHDoInstallDaemon(NSString* sourceHelperPath, NSString* plistTemplatePath, NSString* label)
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

static int SCHDoUninstallDaemon(NSString* label)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	for (NSString* prefix in @[@"", @"/var/jb"]) {
		NSString* plistPath = [NSString stringWithFormat:@"%@/Library/LaunchDaemons/%@.plist", prefix, label];
		if ([manager fileExistsAtPath:plistPath]) {
			SCHBootoutPlist(plistPath, label);
			[manager removeItemAtPath:plistPath error:nil];
		}
		NSString* helperPath = [NSString stringWithFormat:@"%@/Library/Andromeda/GeraniumRootHelper", prefix];
		[manager removeItemAtPath:helperPath error:nil];
	}
	SCHLog(@"uninstalldaemon: done");
	return 0;
}

static int SCHDoSeedTask(NSString* taskID, NSString* isoTimestamp)
{
	NSMutableDictionary* state = SCHReadState();
	NSMutableDictionary* lastFired = [state[@"lastFiredByID"] mutableCopy];
	lastFired[taskID] = isoTimestamp.length > 0 ? isoTimestamp : SCHISOString([NSDate date]);
	state[@"lastFiredByID"] = lastFired;
	return SCHWriteState(state) ? 0 : 1;
}

NSSet<NSString*>* immutableAppBundleIdentifiers(void)
{
	NSMutableSet* systemAppIdentifiers = [NSMutableSet new];

	LSEnumerator* enumerator = [LSEnumerator enumeratorForApplicationProxiesWithOptions:0];
	LSApplicationProxy* appProxy;
	while(appProxy = [enumerator nextObject])
	{
		if(appProxy.installed)
		{
			if(![appProxy.bundleURL.path hasPrefix:@"/private/var/containers"])
			{
				[systemAppIdentifiers addObject:appProxy.bundleIdentifier.lowercaseString];
			}
		}
	}

	return systemAppIdentifiers.copy;
}

void refreshAppRegistrations()
{
	registerPath((char*)trollStoreAppPath().UTF8String, 0, YES);

	for(NSString* appPath in trollStoreInstalledAppBundlePaths())
	{
		registerPath((char*)appPath.UTF8String, 0, YES);
	}
}

// Apparently there is some odd behaviour where TrollStore installed apps sometimes get restricted
// This works around that issue at least and is triggered when rebuilding icon cache
void cleanRestrictions(void)
{
	NSString* clientTruthPath = @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles/ClientTruth.plist";
	NSURL* clientTruthURL = [NSURL fileURLWithPath:clientTruthPath];
	NSDictionary* clientTruthDictionary = [NSDictionary dictionaryWithContentsOfURL:clientTruthURL];

	if(!clientTruthDictionary) return;

	NSArray* valuesArr;

	NSDictionary* lsdAppRemoval = clientTruthDictionary[@"com.apple.lsd.appremoval"];
	if(lsdAppRemoval && [lsdAppRemoval isKindOfClass:NSDictionary.class])
	{
		NSDictionary* clientRestrictions = lsdAppRemoval[@"clientRestrictions"];
		if(clientRestrictions && [clientRestrictions isKindOfClass:NSDictionary.class])
		{
			NSDictionary* unionDict = clientRestrictions[@"union"];
			if(unionDict && [unionDict isKindOfClass:NSDictionary.class])
			{
				NSDictionary* removedSystemAppBundleIDs = unionDict[@"removedSystemAppBundleIDs"];
				if(removedSystemAppBundleIDs && [removedSystemAppBundleIDs isKindOfClass:NSDictionary.class])
				{
					valuesArr = removedSystemAppBundleIDs[@"values"];
				}
			}
		}
	}

	if(!valuesArr || !valuesArr.count) return;

	NSMutableArray* valuesArrM = valuesArr.mutableCopy;
	__block BOOL changed = NO;

	[valuesArrM enumerateObjectsWithOptions:NSEnumerationReverse usingBlock:^(NSString* value, NSUInteger idx, BOOL *stop)
	{
		if(![value hasPrefix:@"com.apple."])
		{
			[valuesArrM removeObjectAtIndex:idx];
			changed = YES;
		}
	}];

	if(!changed) return;

	NSMutableDictionary* clientTruthDictionaryM = (__bridge_transfer NSMutableDictionary*)CFPropertyListCreateDeepCopy(kCFAllocatorDefault, (__bridge CFDictionaryRef)clientTruthDictionary, kCFPropertyListMutableContainersAndLeaves);
	
	clientTruthDictionaryM[@"com.apple.lsd.appremoval"][@"clientRestrictions"][@"union"][@"removedSystemAppBundleIDs"][@"values"] = valuesArrM;

	[clientTruthDictionaryM writeToURL:clientTruthURL error:nil];
}


int main(int argc, char *argv[], char *envp[]) {
	@autoreleasepool {
		if (argc < 2 || !argv[1]) return 2;
		NSString* action = [NSString stringWithUTF8String:argv[1]];
		SCHPreparePaths();

		// Scheduler actions don't need MobileContainerManager and may be
		// invoked by launchd directly, so handle them before it loads.
		if ([action isEqualToString:@"schedulefire"]) {
			NSString* label = (argc > 2 && argv[2]) ? [NSString stringWithUTF8String:argv[2]] : @"com.son3ra1n.andromeda.scheduler";
			int result = SCHDoScheduleFire(label);
			fflush(stderr);
			return result;
		} else if ([action isEqualToString:@"schedulerloop"]) {
			NSString* label = (argc > 2 && argv[2]) ? [NSString stringWithUTF8String:argv[2]] : @"com.son3ra1n.andromeda.scheduler";
			SCHDoSchedulerLoop(label);
			return 0;
		} else if ([action isEqualToString:@"installdaemon"]) {
			if (argc < 5 || !argv[2] || !argv[3] || !argv[4]) return 2;
			int result = SCHDoInstallDaemon([NSString stringWithUTF8String:argv[2]], [NSString stringWithUTF8String:argv[3]], [NSString stringWithUTF8String:argv[4]]);
			fflush(stderr);
			return result;
		} else if ([action isEqualToString:@"uninstalldaemon"]) {
			NSString* label = (argc > 2 && argv[2]) ? [NSString stringWithUTF8String:argv[2]] : @"com.son3ra1n.andromeda.scheduler";
			int result = SCHDoUninstallDaemon(label);
			fflush(stderr);
			return result;
		} else if ([action isEqualToString:@"setlocation"]) {
			if (argc < 5 || !argv[2] || !argv[3] || !argv[4]) return 2;
			int result = SCHDoSetLocation(atof(argv[2]), atof(argv[3]), atof(argv[4]));
			fflush(stderr);
			return result;
		} else if ([action isEqualToString:@"seedtask"]) {
			if (argc < 4 || !argv[2] || !argv[3]) return 2;
			int result = SCHDoSeedTask([NSString stringWithUTF8String:argv[2]], [NSString stringWithUTF8String:argv[3]]);
			fflush(stderr);
			return result;
		} else if ([action isEqualToString:@"installschedules"]) {
			if (argc < 4 || !argv[2] || !argv[3]) return 2;
			NSString* src = [NSString stringWithUTF8String:argv[2]];
			NSString* dst = [NSString stringWithUTF8String:argv[3]];
			SCHEnsureDirectory([dst stringByDeletingLastPathComponent]);
			BOOL ok = SCHCopyOverwrite(src, dst);
			if (ok) SCHSetPermissions(dst, 0644);
			SCHLog(ok ? @"installschedules: done" : @"installschedules: FAILED");
			fflush(stderr);
			return ok ? 0 : 1;
		}

        [[NSFileManager defaultManager] createDirectoryAtPath:@"/var/mobile/testrebuild" withIntermediateDirectories:true attributes:nil error:nil];

		loadMCMFramework();
        NSString* source = (argc > 2 && argv[2]) ? [NSString stringWithUTF8String:argv[2]] : @"";
        NSString* destination = (argc > 3 && argv[3]) ? [NSString stringWithUTF8String:argv[3]] : @"";


        if ([action isEqual: @"writedata"]) {
			[source writeToFile:destination atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } else if ([action isEqual: @"filemove"]) {
            [[NSFileManager defaultManager] moveItemAtPath:source toPath:destination error:nil];
        } else if ([action isEqual: @"filecopy"]) {
            [[NSFileManager defaultManager] copyItemAtPath:source toPath:destination error:nil];
        } else if ([action isEqual: @"makedirectory"]) {
            [[NSFileManager defaultManager] createDirectoryAtPath:source withIntermediateDirectories:true attributes:nil error:nil];
        } else if ([action isEqual: @"removeitem"]) {
            [[NSFileManager defaultManager] removeItemAtPath:source error:nil];
        } else if ([action isEqual: @"permissionset"]) {
            NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
            [dict setObject:[NSNumber numberWithInt:511]  forKey:NSFilePosixPermissions];
            [[NSFileManager defaultManager] setAttributes:dict ofItemAtPath:source error:nil];
        } else if ([action isEqual: @"daemonperm"]) {
            NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
            [dict setObject:[NSNumber numberWithInt:644]  forKey:NSFilePosixPermissions];
            [[NSFileManager defaultManager] setAttributes:dict ofItemAtPath:source error:nil];
        } else if ([action isEqual: @"rebuildiconcache"]) {
            cleanRestrictions();
            [[LSApplicationWorkspace defaultWorkspace] _LSPrivateRebuildApplicationDatabasesForSystemApps:YES internal:YES user:YES];
            refreshAppRegistrations();
            killall(@"backboardd");
        }

        return 0;
    }
}
