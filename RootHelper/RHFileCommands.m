#import "RHFileCommands.h"
#import "RHSystem.h"
#import "TSUtil.h"
#import "uicache.h"

BOOL SCHCopyOverwrite(NSString* source, NSString* destination)
{
	NSFileManager* manager = [NSFileManager defaultManager];
	if (source.length == 0 || destination.length == 0) return NO;
	if ([source isEqualToString:destination]) return [manager fileExistsAtPath:destination];
	// Read + write instead of NSFileManager copyItem: copying from a
	// TrollStore app bundle into the hidden RootHide jailbreak root trips
	// up copyfile(2), while plain reads and writes work in both namespaces.
	NSData* contents = [NSData dataWithContentsOfFile:source];
	if (!contents) {
		SCHLog([NSString stringWithFormat:@"copy failed: cannot read %@", source]);
		return NO;
	}
	[manager removeItemAtPath:destination error:nil];
	NSError* error = nil;
	BOOL ok = [contents writeToFile:destination options:NSDataWritingAtomic error:&error];
	if (!ok) {
		SCHLog([NSString stringWithFormat:@"copy failed %@ -> %@: %@", source, destination, error.localizedDescription]);
		return NO;
	}
	return YES;
}

void SCHSetPermissions(NSString* path, NSUInteger permissions)
{
	[[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @(permissions)} ofItemAtPath:path error:nil];
}

BOOL SCHEnsureDirectory(NSString* path)
{
	if (path.length == 0) return NO;
	NSError* error = nil;
	BOOL ok = [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&error];
	if (!ok) SCHLog([NSString stringWithFormat:@"failed to create directory %@: %@", path, error.localizedDescription]);
	return ok;
}

id SCHReadJSONArrayAtPath(NSString* path)
{
	NSData* data = [NSData dataWithContentsOfFile:path];
	if (!data) return nil;
	NSError* error = nil;
	id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
	if (error) SCHLog([NSString stringWithFormat:@"failed to parse %@: %@", path, error.localizedDescription]);
	return object;
}

NSSet<NSString*>* immutableAppBundleIdentifiers(void)
{
	NSMutableSet* systemAppIdentifiers = [NSMutableSet new];

	LSEnumerator* enumerator = [LSEnumerator enumeratorForApplicationProxiesWithOptions:0];
	LSApplicationProxy* appProxy;
	while(appProxy = [enumerator nextObject])
	{
		if(appProxy.installed)
		{
			if(![appProxy.bundleURL.path hasPrefix:@"/private/var/containers"])
			{
				[systemAppIdentifiers addObject:appProxy.bundleIdentifier.lowercaseString];
			}
		}
	}

	return systemAppIdentifiers.copy;
}

void refreshAppRegistrations()
{
	registerPath((char*)trollStoreAppPath().UTF8String, 0, YES);

	for(NSString* appPath in trollStoreInstalledAppBundlePaths())
	{
		registerPath((char*)appPath.UTF8String, 0, YES);
	}
}

// Apparently there is some odd behaviour where TrollStore installed apps sometimes get restricted
// This works around that issue at least and is triggered when rebuilding icon cache
void cleanRestrictions(void)
{
	NSString* clientTruthPath = @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles/ClientTruth.plist";
	NSURL* clientTruthURL = [NSURL fileURLWithPath:clientTruthPath];
	NSDictionary* clientTruthDictionary = [NSDictionary dictionaryWithContentsOfURL:clientTruthURL];

	if(!clientTruthDictionary) return;

	NSArray* valuesArr;

	NSDictionary* lsdAppRemoval = clientTruthDictionary[@"com.apple.lsd.appremoval"];
	if(lsdAppRemoval && [lsdAppRemoval isKindOfClass:NSDictionary.class])
	{
		NSDictionary* clientRestrictions = lsdAppRemoval[@"clientRestrictions"];
		if(clientRestrictions && [clientRestrictions isKindOfClass:NSDictionary.class])
		{
			NSDictionary* unionDict = clientRestrictions[@"union"];
			if(unionDict && [unionDict isKindOfClass:NSDictionary.class])
			{
				NSDictionary* removedSystemAppBundleIDs = unionDict[@"removedSystemAppBundleIDs"];
				if(removedSystemAppBundleIDs && [removedSystemAppBundleIDs isKindOfClass:NSDictionary.class])
				{
					valuesArr = removedSystemAppBundleIDs[@"values"];
				}
			}
		}
	}

	if(!valuesArr || !valuesArr.count) return;

	NSMutableArray* valuesArrM = valuesArr.mutableCopy;
	__block BOOL changed = NO;

	[valuesArrM enumerateObjectsWithOptions:NSEnumerationReverse usingBlock:^(NSString* value, NSUInteger idx, BOOL *stop)
	{
		if(![value hasPrefix:@"com.apple."])
		{
			[valuesArrM removeObjectAtIndex:idx];
			changed = YES;
		}
	}];

	if(!changed) return;

	NSMutableDictionary* clientTruthDictionaryM = (__bridge_transfer NSMutableDictionary*)CFPropertyListCreateDeepCopy(kCFAllocatorDefault, (__bridge CFDictionaryRef)clientTruthDictionary, kCFPropertyListMutableContainersAndLeaves);

	clientTruthDictionaryM[@"com.apple.lsd.appremoval"][@"clientRestrictions"][@"union"][@"removedSystemAppBundleIDs"][@"values"] = valuesArrM;

	[clientTruthDictionaryM writeToURL:clientTruthURL error:nil];
}

#pragma mark - CLI commands

static NSString* RHFileArgument(int argc, char* argv[], int index)
{
	if (index >= argc || !argv[index]) return @"";
	NSString *value = [NSString stringWithUTF8String:argv[index]];
	return value ?: @"";
}

int RHCommandWriteData(int argc, char* argv[])
{
	NSString* source = RHFileArgument(argc, argv, 2);
	NSString* destination = RHFileArgument(argc, argv, 3);
	BOOL ok = [source writeToFile:destination atomically:YES encoding:NSUTF8StringEncoding error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandFileMove(int argc, char* argv[])
{
	NSString* source = RHFileArgument(argc, argv, 2);
	NSString* destination = RHFileArgument(argc, argv, 3);
	BOOL ok = [[NSFileManager defaultManager] moveItemAtPath:source toPath:destination error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandFileCopy(int argc, char* argv[])
{
	NSString* source = RHFileArgument(argc, argv, 2);
	NSString* destination = RHFileArgument(argc, argv, 3);
	BOOL ok = [[NSFileManager defaultManager] copyItemAtPath:source toPath:destination error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandMakeDirectory(int argc, char* argv[])
{
	NSString* path = RHFileArgument(argc, argv, 2);
	BOOL ok = [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:true attributes:nil error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandRemoveItem(int argc, char* argv[])
{
	NSString* path = RHFileArgument(argc, argv, 2);
	NSFileManager *fm = [NSFileManager defaultManager];
	// Treating nonexistent paths as success preserves Cleaner and optional
	// file cleanup (e.g. disabled.migrated) while still surfacing real errors.
	if (![fm fileExistsAtPath:path]) {
		return RHExitCodeSuccess;
	}
	BOOL ok = [fm removeItemAtPath:path error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandPermissionSet(int argc, char* argv[])
{
	NSString* path = RHFileArgument(argc, argv, 2);
	NSMutableDictionary* dict = [[NSMutableDictionary alloc] init];
	[dict setObject:[NSNumber numberWithInt:511] forKey:NSFilePosixPermissions];
	BOOL ok = [[NSFileManager defaultManager] setAttributes:dict ofItemAtPath:path error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandDaemonPerm(int argc, char* argv[])
{
	NSString* path = RHFileArgument(argc, argv, 2);
	NSMutableDictionary* dict = [[NSMutableDictionary alloc] init];
	// Octal file mode; the previous decimal literal 644 was actually 01204.
	[dict setObject:[NSNumber numberWithInt:0644] forKey:NSFilePosixPermissions];
	BOOL ok = [[NSFileManager defaultManager] setAttributes:dict ofItemAtPath:path error:nil];
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}

int RHCommandRebuildIconCache(int argc, char* argv[])
{
	(void)argc;
	(void)argv;
	cleanRestrictions();
	[[LSApplicationWorkspace defaultWorkspace] _LSPrivateRebuildApplicationDatabasesForSystemApps:YES internal:YES user:YES];
	refreshAppRegistrations();
	killall(@"backboardd");
	return RHExitCodeSuccess;
}

int RHCommandInstallSchedules(int argc, char* argv[])
{
	if (argc < 4 || !argv[2] || !argv[3]) return RHExitCodeUsage;
	NSString* src = [NSString stringWithUTF8String:argv[2]];
	NSString* dst = [NSString stringWithUTF8String:argv[3]];
	SCHEnsureDirectory([dst stringByDeletingLastPathComponent]);
	BOOL ok = SCHCopyOverwrite(src, dst);
	if (ok) SCHSetPermissions(dst, 0644);
	SCHLog(ok ? @"installschedules: done" : @"installschedules: FAILED");
	return ok ? RHExitCodeSuccess : RHExitCodeFailure;
}
