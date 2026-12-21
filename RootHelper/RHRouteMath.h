#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Plain coordinate value (WGS-84 degrees) so route math stays Foundation-only
/// on the host. Mirrors CLLocationCoordinate2D in the daemon.
typedef struct {
	double latitude;
	double longitude;
} RHCoordinate;

/// Base speed in m/s for a route travel mode ("Walking", "Cycling",
/// otherwise "Driving"). Mirrors AndromedaCore.TravelMode.speed.
FOUNDATION_EXPORT double RHBaseSpeedForTravelMode(NSString * _Nullable travelMode);

/// Clamps a speed multiplier to [0.1, 10.0].
FOUNDATION_EXPORT double RHClampSpeedMultiplier(double multiplier);

/// Effective speed in m/s for a travel mode and multiplier.
/// Mirrors AndromedaCore.SpeedModel.effectiveSpeed.
FOUNDATION_EXPORT double RHEffectiveSpeed(NSString * _Nullable travelMode, double speedMultiplier);

/// Great-circle distance in meters (haversine, R = 6371000 m).
/// Mirrors AndromedaCore.RouteInterpolator.distanceMeters.
FOUNDATION_EXPORT double RHHaversineMeters(double lat1, double lon1, double lat2, double lon2);

/// Fills `outCumulative` (at least `count` doubles) with cumulative distances
/// starting at 0 and returns the total route distance in meters.
FOUNDATION_EXPORT double RHRouteCumulativeDistances(const RHCoordinate * _Nullable coords, NSUInteger count, double * _Nullable outCumulative);

/// Locates the point at `targetDistance` along a polyline using precomputed
/// cumulative distances. Mirrors AndromedaCore.RouteInterpolator.position and
/// the daemon's route playback interpolation.
FOUNDATION_EXPORT RHCoordinate RHRouteCoordinateAtDistance(
	const RHCoordinate * _Nullable coords,
	NSUInteger pointCount,
	const double * _Nullable cumulativeDistances,
	double totalDistance,
	double targetDistance,
	double * _Nullable outProgress,
	BOOL * _Nullable outFinished);

NS_ASSUME_NONNULL_END
