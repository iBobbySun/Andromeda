#import <Foundation/Foundation.h>

/// Process exit codes shared by the RootHelper CLI commands.
typedef NS_ENUM(int, RHExitCode) {
	RHExitCodeSuccess = 0,
	RHExitCodeFailure = 1,
	RHExitCodeUsage = 2,
};
