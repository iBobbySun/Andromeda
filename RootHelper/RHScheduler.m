#import "RHScheduler.h"
#import "RHDaemonInstaller.h"
#import "RHFileCommands.h"
#import "RHRouteMath.h"
#import "RHRoutePlayer.h"
#import "RHSchedulerMath.h"
#import "RHSystem.h"
#import <math.h>
#import <stdlib.h>
#import <sys/stat.h>
#import <time.h>
#import <unistd.h>

NSMutableDictionary* SCHReadState(void)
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

BOOL SCHWriteState(NSDictionary* state)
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

NSString* SCHTaskID(NSDictionary* task)
{
	return [task[@"id"] isKindOfClass:[NSString class]] ? task[@"id"] : @"";
}

int SCHDoScheduleFire(NSString* label)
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
				? RHClampSpeedMultiplier([matchingActiveTask[@"routeSpeedMultiplier"] doubleValue])
				: RHClampSpeedMultiplier(taskSpeedMps / MAX(RHBaseSpeedForTravelMode(gActiveRoute.travelMode), 0.1));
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
		NSDate* candidate = RHMostRecentCandidate(task, now, calendar);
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
int SCHDoSchedulerLoop(NSString* label)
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

int SCHDoSetLocation(double latitude, double longitude, double altitude)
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

int SCHDoSeedTask(NSString* taskID, NSString* isoTimestamp)
{
	NSMutableDictionary* state = SCHReadState();
	NSMutableDictionary* lastFired = [state[@"lastFiredByID"] mutableCopy];
	lastFired[taskID] = isoTimestamp.length > 0 ? isoTimestamp : SCHISOString([NSDate date]);
	state[@"lastFiredByID"] = lastFired;
	return SCHWriteState(state) ? 0 : 1;
}

#pragma mark - CLI commands

static NSString* RHSchedulerLabelFromArguments(int argc, char* argv[])
{
	if (argc > 2 && argv[2]) {
		return [NSString stringWithUTF8String:argv[2]];
	}
	return kAndromedaSchedulerLabel;
}

int RHCommandScheduleFire(int argc, char* argv[])
{
	int result = SCHDoScheduleFire(RHSchedulerLabelFromArguments(argc, argv));
	return result;
}

int RHCommandSchedulerLoop(int argc, char* argv[])
{
	SCHDoSchedulerLoop(RHSchedulerLabelFromArguments(argc, argv));
	return RHExitCodeSuccess;
}

int RHCommandSeedTask(int argc, char* argv[])
{
	int result = SCHDoSeedTask([NSString stringWithUTF8String:argv[2]], [NSString stringWithUTF8String:argv[3]]);
	return result;
}

int RHCommandSetLocation(int argc, char* argv[])
{
	int result = SCHDoSetLocation(atof(argv[2]), atof(argv[3]), atof(argv[4]));
	return result;
}
