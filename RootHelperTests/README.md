# RootHelperTests

Host-side tests for the Foundation-only math modules extracted from the daemon:

- `RootHelper/RHSchedulerMath.m` — `RHMostRecentCandidate`
- `RootHelper/RHRouteMath.m` — haversine distance, cumulative distances, route interpolation, speed model

The test runner reads the shared vectors in `TestVectors/` so the Objective-C math and the Swift `AndromedaCore` tests stay in lockstep. It compiles with the system `clang` against `Foundation` only; Theos, the iOS SDK, and a device are not required.

```sh
./RootHelperTests/run_tests.sh
```

The directory lives outside `RootHelper/` on purpose: `RootHelper/Makefile` collects sources with `$(wildcard *.m)`, and the test entry point must not be linked into `GeraniumRootHelper`.
