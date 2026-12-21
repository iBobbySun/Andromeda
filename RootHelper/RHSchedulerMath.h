#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Most recent occurrence of a scheduled task that is already due at `now`.
/// Mirrors AndromedaCore.ScheduleEngine.mostRecentCandidate and is covered by
/// the shared TestVectors/schedule_candidates.json vectors.
///
/// `task` uses the schedules.json dictionary keys: repeat (daily / weekly /
/// once), hour, minute, weekdays (1 = Sunday ... 7 = Saturday), and year /
/// month / day for once tasks.
FOUNDATION_EXPORT NSDate * _Nullable RHMostRecentCandidate(NSDictionary *task, NSDate *now, NSCalendar *calendar);

NS_ASSUME_NONNULL_END
