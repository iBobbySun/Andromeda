#import <Foundation/Foundation.h>
#import <math.h>
#import <stdio.h>
#import "RHRouteMath.h"
#import "RHSchedulerMath.h"

// Host-side CLI tests for the pure Foundation math extracted from RootHelper
// (RHSchedulerMath.m and RHRouteMath.m). Run through RootHelperTests/run_tests.sh;
// the vectors come from the repo-level TestVectors directory so the Swift
// AndromedaCore tests and the Objective-C daemon math stay in lockstep.

static NSUInteger gPassed = 0;
static NSUInteger gFailed = 0;

static void RecordResult(BOOL passed, NSString *section, NSString *name, NSString *detail)
{
	if (passed) {
		gPassed++;
		return;
	}
	gFailed++;
	fprintf(stdout, "FAIL [%s] %s: %s\n", section.UTF8String, name.UTF8String, detail.UTF8String);
}

static BOOL CloseEnough(double actual, double expected, double tolerance)
{
	return fabs(actual - expected) <= tolerance;
}

static NSString *StringValue(NSDictionary *dictionary, NSString *key, NSString *fallback)
{
	id value = dictionary[key];
	return [value isKindOfClass:[NSString class]] ? value : fallback;
}

static id LoadJSON(NSString *path)
{
	NSData *data = [NSData dataWithContentsOfFile:path];
	if (!data) {
		fprintf(stderr, "error: cannot read %s\n", path.UTF8String);
		return nil;
	}
	NSError *error = nil;
	id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
	if (![object isKindOfClass:[NSDictionary class]]) {
		fprintf(stderr, "error: invalid JSON object at %s: %s\n", path.UTF8String, error.localizedDescription.UTF8String);
		return nil;
	}
	return object;
}

static NSDate *ParseISOString(NSString *string)
{
	if (![string isKindOfClass:[NSString class]]) return nil;
	NSISO8601DateFormatter *formatter = [[NSISO8601DateFormatter alloc] init];
	formatter.formatOptions = NSISO8601DateFormatWithInternetDateTime;
	return [formatter dateFromString:string];
}

static void PrintSectionSummary(NSString *section, NSUInteger passed, NSUInteger total)
{
	printf("%s: %lu/%lu passed\n", section.UTF8String, (unsigned long)passed, (unsigned long)total);
}

// MARK: - Scheduler vectors

static void RunScheduleVectors(NSString *path)
{
	NSDictionary *root = LoadJSON(path);
	if (!root) {
		RecordResult(NO, @"schedule", @"load", [NSString stringWithFormat:@"could not load %@", path]);
		PrintSectionSummary(@"schedule", 0, 1);
		return;
	}

	NSString *timezoneName = StringValue(root, @"timezone", @"Asia/Shanghai");
	NSTimeZone *timeZone = [NSTimeZone timeZoneWithName:timezoneName] ?: [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
	NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
	calendar.timeZone = timeZone;
	calendar.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];

	NSArray *cases = [root[@"cases"] isKindOfClass:[NSArray class]] ? root[@"cases"] : @[];
	NSUInteger total = 0;
	NSUInteger failedBefore = gFailed;

	for (id entry in cases) {
		if (![entry isKindOfClass:[NSDictionary class]]) continue;
		NSDictionary *vector = entry;
		total++;

		NSString *name = StringValue(vector, @"name", @"(unnamed)");
		NSMutableDictionary *task = [NSMutableDictionary dictionary];
		task[@"repeat"] = StringValue(vector, @"repeat", @"daily");
		task[@"hour"] = [vector[@"hour"] isKindOfClass:[NSNumber class]] ? vector[@"hour"] : @0;
		task[@"minute"] = [vector[@"minute"] isKindOfClass:[NSNumber class]] ? vector[@"minute"] : @0;
		task[@"weekdays"] = [vector[@"weekdays"] isKindOfClass:[NSArray class]] ? vector[@"weekdays"] : @[];
		for (NSString *key in @[@"year", @"month", @"day"]) {
			if ([vector[key] isKindOfClass:[NSNumber class]]) task[key] = vector[key];
		}

		NSDate *now = ParseISOString(vector[@"now"]);
		if (!now) {
			RecordResult(NO, @"schedule", name, [NSString stringWithFormat:@"invalid now timestamp %@", vector[@"now"]]);
			continue;
		}

		NSDate *candidate = RHMostRecentCandidate(task, now, calendar);
		id expectedValue = vector[@"expected"];

		if (expectedValue == nil || expectedValue == [NSNull null]) {
			BOOL passed = candidate == nil;
			NSString *detail = passed ? @"" : [NSString stringWithFormat:@"expected null, got %@", candidate];
			RecordResult(passed, @"schedule", name, detail);
			continue;
		}

		NSDate *expected = ParseISOString(expectedValue);
		if (!expected) {
			RecordResult(NO, @"schedule", name, [NSString stringWithFormat:@"invalid expected timestamp %@", expectedValue]);
			continue;
		}
		if (!candidate) {
			RecordResult(NO, @"schedule", name, [NSString stringWithFormat:@"expected %@, got null", expectedValue]);
			continue;
		}

		NSTimeInterval delta = [candidate timeIntervalSinceDate:expected];
		BOOL passed = fabs(delta) < 1e-6;
		NSString *detail = passed ? @"" : [NSString stringWithFormat:@"expected %@, got %@ (delta %.3f s)", expectedValue, candidate, delta];
		RecordResult(passed, @"schedule", name, detail);
	}

	PrintSectionSummary(@"schedule", total - (gFailed - failedBefore), total);
}

// MARK: - Route vectors

@interface RHTestRoute : NSObject
@property (nonatomic, assign) RHCoordinate *coords;
@property (nonatomic, assign) double *cumulative;
@property (nonatomic, assign) NSUInteger count;
@property (nonatomic, assign) double total;
@end

@implementation RHTestRoute
- (void)dealloc
{
	free(_coords);
	free(_cumulative);
}
@end

static NSMutableDictionary<NSString *, RHTestRoute *> *LoadRoutes(NSDictionary *root)
{
	NSDictionary *rawRoutes = [root[@"routes"] isKindOfClass:[NSDictionary class]] ? root[@"routes"] : @{};
	NSMutableDictionary<NSString *, RHTestRoute *> *routes = [NSMutableDictionary dictionary];

	for (NSString *name in rawRoutes) {
		NSArray *points = rawRoutes[name];
		if (![points isKindOfClass:[NSArray class]]) continue;

		NSUInteger capacity = points.count;
		RHCoordinate *coords = capacity > 0 ? calloc(capacity, sizeof(RHCoordinate)) : NULL;
		double *cumulative = capacity > 0 ? calloc(capacity, sizeof(double)) : NULL;
		NSUInteger validCount = 0;

		for (id point in points) {
			if (![point isKindOfClass:[NSDictionary class]]) continue;
			id latitude = point[@"latitude"];
			id longitude = point[@"longitude"];
			if (![latitude isKindOfClass:[NSNumber class]] || ![longitude isKindOfClass:[NSNumber class]]) continue;
			coords[validCount].latitude = [latitude doubleValue];
			coords[validCount].longitude = [longitude doubleValue];
			validCount++;
		}

		RHTestRoute *route = [[RHTestRoute alloc] init];
		route.coords = coords;
		route.cumulative = cumulative;
		route.count = validCount;
		route.total = RHRouteCumulativeDistances(coords, validCount, cumulative);
		routes[name] = route;
	}
	return routes;
}

static void RunRouteTotals(NSDictionary *root, NSDictionary<NSString *, RHTestRoute *> *routes)
{
	NSDictionary *totals = [root[@"routeTotals"] isKindOfClass:[NSDictionary class]] ? root[@"routeTotals"] : @{};
	NSUInteger total = 0;
	NSUInteger failedBefore = gFailed;

	for (NSString *name in totals) {
		total++;
		RHTestRoute *route = routes[name];
		double expected = [totals[name] doubleValue];
		if (!route) {
			RecordResult(NO, @"routeTotals", name, @"route not found");
			continue;
		}
		BOOL passed = CloseEnough(route.total, expected, 1e-6);
		NSString *detail = passed ? @"" : [NSString stringWithFormat:@"expected %.9f, got %.9f", expected, route.total];
		RecordResult(passed, @"routeTotals", name, detail);
	}
	PrintSectionSummary(@"routeTotals", total - (gFailed - failedBefore), total);
}

static void RunRouteCases(NSDictionary *root, NSDictionary<NSString *, RHTestRoute *> *routes)
{
	NSArray *cases = [root[@"cases"] isKindOfClass:[NSArray class]] ? root[@"cases"] : @[];
	NSUInteger total = 0;
	NSUInteger failedBefore = gFailed;

	for (id entry in cases) {
		if (![entry isKindOfClass:[NSDictionary class]]) continue;
		NSDictionary *vector = entry;
		total++;

		NSString *name = StringValue(vector, @"name", @"(unnamed)");
		NSString *routeName = StringValue(vector, @"route", @"");
		RHTestRoute *route = routes[routeName];
		NSDictionary *expected = [vector[@"expected"] isKindOfClass:[NSDictionary class]] ? vector[@"expected"] : nil;
		if (!route || !expected) {
			RecordResult(NO, @"routeInterpolation", name, [NSString stringWithFormat:@"missing route or expected values (%@)", routeName]);
			continue;
		}

		double targetDistance = [vector[@"targetDistance"] doubleValue];
		double progress = -1.0;
		BOOL finished = NO;
		RHCoordinate coordinate = RHRouteCoordinateAtDistance(
			route.coords, route.count, route.cumulative, route.total, targetDistance, &progress, &finished
		);

		double expectedLatitude = [expected[@"latitude"] doubleValue];
		double expectedLongitude = [expected[@"longitude"] doubleValue];
		double expectedProgress = [expected[@"progress"] doubleValue];
		BOOL expectedFinished = [expected[@"finished"] boolValue];

		BOOL passed = CloseEnough(coordinate.latitude, expectedLatitude, 1e-9)
			&& CloseEnough(coordinate.longitude, expectedLongitude, 1e-9)
			&& CloseEnough(progress, expectedProgress, 1e-9)
			&& finished == expectedFinished;

		NSString *detail = passed ? @"" : [NSString stringWithFormat:
			@"expected (%.12f, %.12f, progress %.12f, finished %d), got (%.12f, %.12f, progress %.12f, finished %d)",
			expectedLatitude, expectedLongitude, expectedProgress, expectedFinished,
			coordinate.latitude, coordinate.longitude, progress, finished];
		RecordResult(passed, @"routeInterpolation", name, detail);
	}

	PrintSectionSummary(@"routeInterpolation", total - (gFailed - failedBefore), total);
}

static void RunSpeedCases(NSDictionary *root)
{
	NSArray *cases = [root[@"speedCases"] isKindOfClass:[NSArray class]] ? root[@"speedCases"] : @[];
	NSUInteger total = 0;
	NSUInteger failedBefore = gFailed;

	for (id entry in cases) {
		if (![entry isKindOfClass:[NSDictionary class]]) continue;
		NSDictionary *vector = entry;
		total++;

		NSString *mode = StringValue(vector, @"mode", @"");
		double multiplier = [vector[@"multiplier"] doubleValue];
		double expectedBase = [vector[@"expectedBaseSpeed"] doubleValue];
		double expectedEffective = [vector[@"expectedEffectiveSpeed"] doubleValue];

		double baseSpeed = RHBaseSpeedForTravelMode(mode);
		double effectiveSpeed = RHEffectiveSpeed(mode, multiplier);
		BOOL passed = CloseEnough(baseSpeed, expectedBase, 1e-9)
			&& CloseEnough(effectiveSpeed, expectedEffective, 1e-9);
		NSString *detail = passed ? @"" : [NSString stringWithFormat:
			@"expected base %.12f / effective %.12f, got base %.12f / effective %.12f",
			expectedBase, expectedEffective, baseSpeed, effectiveSpeed];
		NSString *name = [NSString stringWithFormat:@"%@_x%.2f", mode, multiplier];
		RecordResult(passed, @"speed", name, detail);
	}

	struct { const char *name; double input; double expected; } clampCases[] = {
		{ "clamp_below_minimum", 0.01, 0.1 },
		{ "clamp_within_range", 2.5, 2.5 },
		{ "clamp_above_maximum", 99.0, 10.0 },
	};
	for (size_t index = 0; index < sizeof(clampCases) / sizeof(clampCases[0]); index++) {
		total++;
		double actual = RHClampSpeedMultiplier(clampCases[index].input);
		BOOL passed = CloseEnough(actual, clampCases[index].expected, 1e-9);
		NSString *detail = passed ? @"" : [NSString stringWithFormat:
			@"expected %.12f, got %.12f", clampCases[index].expected, actual];
		RecordResult(passed, @"speed", [NSString stringWithUTF8String:clampCases[index].name], detail);
	}

	PrintSectionSummary(@"speed", total - (gFailed - failedBefore), total);
}

int main(int argc, char *argv[])
{
	@autoreleasepool {
		if (argc < 3) {
			fprintf(stderr, "usage: %s <schedule_candidates.json> <route_interpolation.json>\n", argv[0]);
			return 2;
		}

		NSString *schedulePath = [NSString stringWithUTF8String:argv[1]];
		NSString *routePath = [NSString stringWithUTF8String:argv[2]];

		RunScheduleVectors(schedulePath);

		NSDictionary *routeRoot = LoadJSON(routePath);
		if (!routeRoot) {
			RecordResult(NO, @"routes", @"load", [NSString stringWithFormat:@"could not load %@", routePath]);
			PrintSectionSummary(@"routes", 0, 1);
		} else {
			NSMutableDictionary<NSString *, RHTestRoute *> *routes = LoadRoutes(routeRoot);
			RunRouteTotals(routeRoot, routes);
			RunRouteCases(routeRoot, routes);
			RunSpeedCases(routeRoot);
		}

		printf("RootHelperTests: %lu passed, %lu failed\n", (unsigned long)gPassed, (unsigned long)gFailed);
		return gFailed == 0 ? 0 : 1;
	}
}
