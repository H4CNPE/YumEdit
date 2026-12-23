# YumEdit 2.0.0 Prerelease (build 27)

- 漏洞利用更新为 Splork（hotd0g）。iOS 27.3 及以上通过 VoiceShortcuts 书签解析取得 App Group 父目录权限，再以单 App Group 竞争获取 MobileGestalt Caches 的读写 token；iOS 26、27.0–27.2 继续使用 App Group `Library/Caches` 查询路线。
- 保留 2.0.0 的机型与字段策略、多语言、备份校验及恢复行为，未改动写入的字段内容。
- 27.3+ 需要签名包含 VoiceShortcuts 的 mach-lookup 例外。该路线尚未在真机验证。
