#import "RHSystem.h"
#import <CoreLocation/CoreLocation.h>
#import <stdio.h>
#import <sys/stat.h>
#import <time.h>
#import <unistd.h>

NSString* const kAndromedaSchedulerLabel = @"com.son3ra1n.andromeda.scheduler";

static NSString *const kAndromedaLegacyDir = @"/var/mobile/Library/Andromeda";
static NSString *const kAndromedaGroupIdentifier = @"group.live.cclerc.geraniumBookmarks";

// Resolved at startup. On RootHide the app runs in a namespace where /var/jb
// is a masked, read-only symlink to /, while the real jailbreak root is
// reachable at /var/containers/Bundle/Application/.jbroot-<hash>. Both the
// app and its helper must write there, and the App Group container is the
// only filesystem location reliably shared with the launchd daemon.
static NSString* gJailbreakPrefix = nil;
static NSString* gSchedulerDir = nil;

NSString* SCHSchedulerDir(void)
{
	return gSchedulerDir ?: kAndromedaLegacyDir;
}

NSString* SCHSchedulerFile(NSString* name)
{
	return [SCHSchedulerDir() stringByAppendingPathComponent:name];
}

NSString* SCHSchedulesPath(void) { return SCHSchedulerFile(@"schedules.json"); }
NSString* SCHStatePath(void) { return SCHSchedulerFile(@"schedule-state.json"); }
NSString* SCHHeartbeatPath(void) { return SCHSchedulerFile(@"app-heartbeat"); }
NSString* SCHLogPath(void) { return SCHSchedulerFile(@"daemon.log"); }
NSString* SCHStopRouteSignalPath(void) { return SCHSchedulerFile(@"stop-route-signal"); }
NSString* SCHRouteControlPath(void) { return SCHSchedulerFile(@"route-control.json"); }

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

void SCHPreparePaths(void)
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

// Dopamine rootless jailbreaks expose /var/jb; rootful installs use "".
NSString* SCHJailbreakPrefix(void)
{
	if (!gJailbreakPrefix) {
		gJailbreakPrefix = SCHResolveJailbreakPrefix();
	}
	return gJailbreakPrefix ?: @"";
}

NSString* SCHHelperDestPath(void)
{
	return [NSString stringWithFormat:@"%@/Library/Andromeda/GeraniumRootHelper", SCHJailbreakPrefix()];
}

NSString* SCHPlistDestPath(NSString* label)
{
	return [NSString stringWithFormat:@"%@/Library/LaunchDaemons/%@.plist", SCHJailbreakPrefix(), label];
}

NSString* SCHISOString(NSDate* date)
{
	NSISO8601DateFormatter* formatter = [[NSISO8601DateFormatter alloc] init];
	formatter.formatOptions = NSISO8601DateFormatWithInternetDateTime;
	return [formatter stringFromDate:date];
}

NSDate* SCHDateFromISO(NSString* string)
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

void SCHLog(NSString* message)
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

// Mirrors Geranium/LocSim/LocSimPrivateHeaders.h (runtime-resolved class, so
// no direct linking against the private class symbol is required).
@interface CLSimulationManager : NSObject
-(void)clearSimulatedLocations;
-(void)startLocationSimulation;
-(void)stopLocationSimulation;
-(void)appendSimulatedLocation:(id)arg1 ;
-(void)flush;
@end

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

BOOL SCHExecuteSetLocationEx(double latitude, double longitude, double altitude, double horizontalAccuracy, BOOL postTimezone)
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

BOOL SCHExecuteSetLocation(double latitude, double longitude, double altitude)
{
	return SCHExecuteSetLocationEx(latitude, longitude, altitude, 5.0, YES);
}

BOOL SCHExecuteStop(void)
{
	id manager = SCHSimulationManager();
	if (!manager) return NO;
	[(CLSimulationManager*)manager stopLocationSimulation];
	[(CLSimulationManager*)manager clearSimulatedLocations];
	[(CLSimulationManager*)manager flush];
	SCHPostTimezoneUpdate();
	return YES;
}

BOOL SCHAppRouteSimulationActive(void)
{
	struct stat st;
	if (stat(SCHHeartbeatPath().UTF8String, &st) != 0) return NO;
	time_t now = time(NULL);
	return (now - st.st_mtimespec.tv_sec) < 15;
}
