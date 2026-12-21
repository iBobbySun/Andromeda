#import "RHRoutePlayer.h"
#import "RHFileCommands.h"
#import "RHScheduler.h"
#import "RHSystem.h"
#import <math.h>
#import <stdint.h>
#import <stdlib.h>
#import <time.h>

BOOL SCHHasStopRouteSignal(void)
{
	return access(SCHStopRouteSignalPath().UTF8String, F_OK) == 0;
}

int SCHConsumeStopRouteSignal(void)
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

	_coords = (RHCoordinate*)calloc(raw.count, sizeof(RHCoordinate));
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
		_coords[count].latitude = lat;
		_coords[count].longitude = lon;
		count++;
	}

	if (count < 2) {
		free(_coords); _coords = NULL;
		free(_cumulativeDistances); _cumulativeDistances = NULL;
		SCHLog([NSString stringWithFormat:@"route load failed: fewer than 2 valid points in %@", path]);
		return NO;
	}

	_pointCount = count;
	_totalDistance = RHRouteCumulativeDistances(_coords, count, _cumulativeDistances);
	return YES;
}

- (CLLocationCoordinate2D)coordinateAtDistance:(double)targetDist outProgress:(double*)outProgress outFinished:(BOOL*)outFinished
{
	RHCoordinate coordinate = RHRouteCoordinateAtDistance(
		_coords, _pointCount, _cumulativeDistances, _totalDistance, targetDist, outProgress, outFinished
	);
	return CLLocationCoordinate2DMake(coordinate.latitude, coordinate.longitude);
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
		self.speedMultiplier = RHClampSpeedMultiplier(newMultiplier);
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
SCHActiveRoute* gActiveRoute = nil;
static time_t gLastActiveRouteWrite = 0;

NSDictionary* SCHActiveRouteDictionary(SCHActiveRoute* route, double progress, double lat, double lon)
{
	NSDate* now = [NSDate date];
	NSDate* estEnd = [now dateByAddingTimeInterval:[route remainingDuration]];
	double safeMultiplier = route.speedMultiplier > 0.0
		? route.speedMultiplier
		: RHClampSpeedMultiplier(route.speedMps / MAX(RHBaseSpeedForTravelMode(route.travelMode), 0.1));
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

void SCHClearActiveRoute(NSMutableDictionary* state, BOOL stopSim, NSString* reason, BOOL persistState)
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
		? RHClampSpeedMultiplier(speedMultiplierOverride)
		: ([task[@"routeSpeedMultiplier"] isKindOfClass:[NSNumber class]]
			? RHClampSpeedMultiplier([task[@"routeSpeedMultiplier"] doubleValue])
			: RHClampSpeedMultiplier(speedMps / MAX(RHBaseSpeedForTravelMode(travelMode), 0.1)));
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

BOOL SCHStartRouteTask(NSDictionary* task, NSDate* candidate, NSDate* now, NSMutableDictionary* state, NSString** outSummary)
{
	return SCHStartRouteTaskWithOverrides(task, candidate, now, state, -1.0, 0.0, 0.0, NO, outSummary);
}

void SCHConsumeRouteControl(void)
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
			? RHClampSpeedMultiplier([speedMultObj doubleValue])
			: route.speedMultiplier;
		double newMps = [speedMpsObj isKindOfClass:[NSNumber class]]
			? MAX([speedMpsObj doubleValue], 0.1)
			: RHEffectiveSpeed(route.travelMode, newMult);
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

void SCHStepActiveRoute(void)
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

void SCHRestoreActiveRouteIfNeeded(void)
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
