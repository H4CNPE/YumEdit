// SPDX-License-Identifier: GPL-3.0-only
//
//  CacheTokenAccess.h
//  Splork
//
//  Unified MobileGestalt cache access built on top of the upstream hotd0g PoC.
//  Works with a single ordinary App Group:
//
//  iOS <= 27.2: symlink the App Group's Library/Caches to the MobileGestalt Caches
//               directory, then issue class 7 / part 3 with type3 flags
//               (0x8100000000) and consume the returned scope.
//
//  iOS 27.3+:  hotd0g PhotosFileProvider grants write access to
//               /private/var/mobile/Containers/Shared/AppGroup. During a single
//               class 7 / part 3 query (0xA300000000), swap the App Group
//               container root to a symlink pointing at the MobileGestalt container after
//               verify and before token encoding. The resulting type3 token
//               covers the MobileGestalt Caches directory. No private entitlements.
//
//  Both paths produce the same handle: com.apple.app-sandbox.read-write over
//  .../systemgroup.com.apple.mobilegestaltcache/Library/Caches.

#ifndef CacheTokenAccess_h
#define CacheTokenAccess_h

#import <Foundation/Foundation.h>

// YumEdit bridge: acquire a consumed read-write scope for the MobileGestalt
// Caches directory. On iOS <= 27.2 this uses the App Group Library/Caches
// query; on iOS 27.3+ it uses hotd0g to grant the App Group parent, then the
// single-App-Group race that issues the MobileGestalt token.
// The caller owns the returned handle and must release it.
int64_t hd_cache_acquire_handle(void);
void hd_cache_release_handle(int64_t handle);

NSDictionary *hd_cache_read_info(void);
NSDictionary *hd_cache_rw_test(void);
NSDictionary *hd_cache_write_region(NSString *code);
NSDictionary *hd_cache_restore_backup(void);

#endif /* CacheTokenAccess_h */
