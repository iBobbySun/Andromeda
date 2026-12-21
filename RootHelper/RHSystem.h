#import <Foundation/Foundation.h>

/// Default launchd label used by the scheduled-location daemon.
FOUNDATION_EXPORT NSString* const kAndromedaSchedulerLabel;

/// Resolves the scheduler directory (App Group container or legacy folder)
/// and the jailbreak root prefix. Must be called once at startup.
void SCHPreparePaths(void);

/// Scheduler directory and file paths (schedules.json, schedule-state.json,
/// daemon-heartbeat.json, daemon.log, stop-route-signal, route-control.json).
NSString* SCHSchedulerDir(void);
NSString* SCHSchedulerFile(NSString* name);
NSString* SCHSchedulesPath(void);
NSString* SCHStatePath(void);
NSString* SCHHeartbeatPath(void);
NSString* SCHLogPath(void);
NSString* SCHStopRouteSignalPath(void);
NSString* SCHRouteControlPath(void);

/// Rootless / RootHide jailbreak prefix ("/var/jb", "/var/containers/.../.jbroot-...", or "").
NSString* SCHJailbreakPrefix(void);
NSString* SCHHelperDestPath(void);
NSString* SCHPlistDestPath(NSString* label);

/// ISO-8601 helpers and daemon file logging.
NSString* SCHISOString(NSDate* date);
NSDate* SCHDateFromISO(NSString* string);
void SCHLog(NSString* message);

/// LocationSimulation injection via the runtime-resolved CLSimulationManager class.
BOOL SCHExecuteSetLocationEx(double latitude, double longitude, double altitude, double horizontalAccuracy, BOOL postTimezone);
BOOL SCHExecuteSetLocation(double latitude, double longitude, double altitude);
BOOL SCHExecuteStop(void);

/// Fresh heartbeat => the app is actively replaying a route in the foreground
/// and its 1 Hz route timer would immediately overwrite whatever we set here.
BOOL SCHAppRouteSimulationActive(void);
