//
//  ALAccess.h
//  AppLanguagePoC
//
//  Minimal wrappers around the two sandbox-escape routes copied from YumEdit:
//    ALRouteWorseQuery -> forcequitOS/worse_query
//    ALRouteSplork    -> huami1314/splork (hotd0g shim / VoiceShortcuts bookmark)
//
//  This file only grants access. It never writes to a target path.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ALRoute) {
    ALRouteWorseQuery = 1,
    ALRouteSplork = 2,
};

@interface ALGrantResult : NSObject
@property (nonatomic) ALRoute route;
@property (nonatomic, copy) NSString *target;
@property (nonatomic) BOOL ok;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic) int64_t handle;
@end

/// Acquires a sandbox extension for `target` with the selected route.
/// `target` must be an existing file or directory.
FOUNDATION_EXPORT ALGrantResult * _Nullable ALAcquireAccess(ALRoute route, NSString *target);

/// Splork only. Grants `target` without the prefix restrictions of ALAcquireAccess
/// (tries a path bookmark when the path can be stat'd, then the LocalStorage
/// fid=<inode> route). Used for paths such as /private/var/MobileAsset and
/// /private/var/containers/Shared/SystemGroup. Grants access; never writes.
FOUNDATION_EXPORT ALGrantResult * _Nullable ALAcquireSplorkArbitrary(NSString *target);

/// App Groups actually present in this process's code signature.
FOUNDATION_EXPORT NSArray<NSString *> *ALAvailableAppGroups(void);

/// Human-readable OS version and build, used for on-device reporting.
FOUNDATION_EXPORT NSString *ALOperatingSystemVersionString(void);
FOUNDATION_EXPORT NSString *ALOperatingSystemBuildString(void);

/// Releases every handle acquired by ALAcquireAccess (Splork scopes are consumed
/// process-wide and are intentionally kept for the lifetime of the process).
FOUNDATION_EXPORT void ALReleaseAllGrants(void);

NS_ASSUME_NONNULL_END
