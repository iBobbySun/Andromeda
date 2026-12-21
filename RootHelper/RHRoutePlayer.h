#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>
#import "RHRouteMath.h"

/// stop-route-signal helpers shared by the route player and scheduler loop.
BOOL SCHHasStopRouteSignal(void);
int SCHConsumeStopRouteSignal(void);

/// Offline route player for a single scheduled route task. Coordinates are
/// stored as plain RHCoordinate values and converted to CLLocationCoordinate2D
/// at the CoreLocation boundary.
@interface SCHActiveRoute : NSObject {
@public
	RHCoordinate* _coords;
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

/// Global single-slot active route guarantees at most one scheduled task
/// executes at a time.
extern SCHActiveRoute* gActiveRoute;

NSDictionary* SCHActiveRouteDictionary(SCHActiveRoute* route, double progress, double lat, double lon);
void SCHClearActiveRoute(NSMutableDictionary* state, BOOL stopSim, NSString* reason, BOOL persistState);
BOOL SCHStartRouteTask(NSDictionary* task, NSDate* candidate, NSDate* now, NSMutableDictionary* state, NSString** outSummary);
void SCHConsumeRouteControl(void);
void SCHStepActiveRoute(void);
void SCHRestoreActiveRouteIfNeeded(void);
