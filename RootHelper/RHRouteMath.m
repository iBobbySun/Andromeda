#import "RHRouteMath.h"
#import <math.h>

double RHBaseSpeedForTravelMode(NSString *travelMode)
{
	if ([travelMode isEqualToString:@"Walking"]) return 5.0 / 3.6;
	if ([travelMode isEqualToString:@"Cycling"]) return 20.0 / 3.6;
	return 50.0 / 3.6;
}

double RHClampSpeedMultiplier(double multiplier)
{
	return MIN(MAX(multiplier, 0.1), 10.0);
}

double RHEffectiveSpeed(NSString *travelMode, double speedMultiplier)
{
	return MAX(RHBaseSpeedForTravelMode(travelMode) * speedMultiplier, 0.1);
}

double RHHaversineMeters(double lat1, double lon1, double lat2, double lon2)
{
	const double radius = 6371000.0;
	double dLat = (lat2 - lat1) * M_PI / 180.0;
	double dLon = (lon2 - lon1) * M_PI / 180.0;
	double rLat1 = lat1 * M_PI / 180.0;
	double rLat2 = lat2 * M_PI / 180.0;
	double a = sin(dLat / 2.0) * sin(dLat / 2.0) + cos(rLat1) * cos(rLat2) * sin(dLon / 2.0) * sin(dLon / 2.0);
	double c = 2.0 * atan2(sqrt(a), sqrt(MAX(0.0, 1.0 - a)));
	return radius * c;
}

double RHRouteCumulativeDistances(const RHCoordinate *coords, NSUInteger count, double *outCumulative)
{
	if (count == 0) return 0.0;
	if (outCumulative) outCumulative[0] = 0.0;
	if (count == 1 || !coords) return 0.0;

	double total = 0.0;
	for (NSUInteger index = 1; index < count; index++) {
		double segment = RHHaversineMeters(
			coords[index - 1].latitude, coords[index - 1].longitude,
			coords[index].latitude, coords[index].longitude
		);
		total += segment;
		if (outCumulative) outCumulative[index] = total;
	}
	return total;
}

RHCoordinate RHRouteCoordinateAtDistance(
	const RHCoordinate *coords,
	NSUInteger pointCount,
	const double *cumulativeDistances,
	double totalDistance,
	double targetDistance,
	double *outProgress,
	BOOL *outFinished)
{
	RHCoordinate origin = { 0.0, 0.0 };
	if (pointCount < 2 || !coords || !cumulativeDistances) {
		if (outProgress) *outProgress = 1.0;
		if (outFinished) *outFinished = YES;
		return origin;
	}

	if (totalDistance <= 0.0 || targetDistance >= totalDistance) {
		if (outProgress) *outProgress = 1.0;
		if (outFinished) *outFinished = YES;
		return coords[pointCount - 1];
	}

	if (targetDistance <= 0.0) {
		if (outProgress) *outProgress = 0.0;
		if (outFinished) *outFinished = NO;
		return coords[0];
	}

	NSUInteger lo = 0;
	NSUInteger hi = pointCount - 1;
	while (lo + 1 < hi) {
		NSUInteger mid = lo + (hi - lo) / 2;
		if (cumulativeDistances[mid] <= targetDistance) {
			lo = mid;
		} else {
			hi = mid;
		}
	}

	double d0 = cumulativeDistances[lo];
	double d1 = cumulativeDistances[hi];
	double segment = d1 - d0;
	double t = segment > 0.0 ? (targetDistance - d0) / segment : 0.0;
	t = MIN(1.0, MAX(0.0, t));

	RHCoordinate result = {
		.latitude = coords[lo].latitude + (coords[hi].latitude - coords[lo].latitude) * t,
		.longitude = coords[lo].longitude + (coords[hi].longitude - coords[lo].longitude) * t,
	};

	if (outProgress) *outProgress = MIN(1.0, MAX(0.0, targetDistance / MAX(totalDistance, 1.0)));
	if (outFinished) *outFinished = NO;
	return result;
}
