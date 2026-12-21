#import <Foundation/Foundation.h>
#import "RHCommand.h"

#define kAndromedaSchedulerProtocolVersion 4

/// schedule-state.json helpers.
NSMutableDictionary* SCHReadState(void);
BOOL SCHWriteState(NSDictionary* state);
NSString* SCHTaskID(NSDictionary* task);

/// Scheduler core (also invoked by the launchd daemon loop).
int SCHDoScheduleFire(NSString* label);
int SCHDoSchedulerLoop(NSString* label);
int SCHDoSeedTask(NSString* taskID, NSString* isoTimestamp);
int SCHDoSetLocation(double latitude, double longitude, double altitude);

/// CLI command handlers (argv[1] dispatch).
int RHCommandScheduleFire(int argc, char* argv[]);
int RHCommandSchedulerLoop(int argc, char* argv[]);
int RHCommandSeedTask(int argc, char* argv[]);
int RHCommandSetLocation(int argc, char* argv[]);
