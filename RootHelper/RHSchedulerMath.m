#import "RHSchedulerMath.h"

static NSInteger RHIntValue(NSDictionary *task, NSString *key, NSInteger fallback)
{
	id value = task[key];
	if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
	return fallback;
}

NSDate * _Nullable RHMostRecentCandidate(NSDictionary *task, NSDate *now, NSCalendar *calendar)
{
	// The resident scheduler polls every few seconds, so occurrences must
	// not be treated as due before their actual time (the old launchd
	// StartCalendarInterval path needed a lead at the minute boundary).
	NSDate *effectiveNow = now;
	NSInteger hour = RHIntValue(task, @"hour", 0);
	NSInteger minute = RHIntValue(task, @"minute", 0);
	NSString *repeat = [task[@"repeat"] isKindOfClass:[NSString class]] ? task[@"repeat"] : @"daily";

	if ([repeat isEqualToString:@"once"]) {
		NSDateComponents *components = [[NSDateComponents alloc] init];
		components.year = RHIntValue(task, @"year", 0);
		components.month = RHIntValue(task, @"month", 0);
		components.day = RHIntValue(task, @"day", 0);
		components.hour = hour;
		components.minute = minute;
		components.second = 0;
		NSDate *candidate = [calendar dateFromComponents:components];
		if (!candidate || [candidate compare:effectiveNow] == NSOrderedDescending) return nil;
		return candidate;
	}

	NSInteger maxBack = [repeat isEqualToString:@"weekly"] ? 7 : 1;
	NSArray *weekdays = [task[@"weekdays"] isKindOfClass:[NSArray class]] ? task[@"weekdays"] : @[];

	for (NSInteger offset = 0; offset <= maxBack; offset++) {
		NSDate *day = (offset == 0) ? now : [calendar dateByAddingUnit:NSCalendarUnitDay value:-offset toDate:now options:0];
		if (!day) continue;
		NSDateComponents *components = [calendar components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitWeekday) fromDate:day];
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
		NSDate *candidate = [calendar dateFromComponents:components];
		if (candidate && [candidate compare:effectiveNow] != NSOrderedDescending) return candidate;
	}
	return nil;
}
