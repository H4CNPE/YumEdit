# YumEdit

**YumEdit 用于在已适配的 iPhone、iPad 上修改 MobileGestalt 销售区域，并启用 Apple Intelligence / Siri AI 相关设置。** 写入系统缓存仍有风险，使用前务必备份整机。外接屏扩展等未验证功能单独列在「高级选项」中。界面参考 SideInstaller 的深色蓝色渐变与玻璃卡片；音效为独立合成。

## 行为

- **3.0.0 正式版（build 29）：**高级选项中的「工具实现方式」可在 `bad_query`、`worse_query` 和 Splork(hotd0g) 之间切换，默认 Splork(hotd0g)；原预设二级菜单已移除。听写与 Siri AI 音色实验增加总开关和红色高风险提示，关闭时隐藏主页相关入口。关于页更新漏洞贡献者头像、X 账号、漏洞名称和 GitHub 仓库。高级选项不再提供 App 语言入口，相关研究移至独立的 YumEdit PoC。系统效果仍需真机验证，写入前请备份整机。
- **1.4.0（build 21）：**旧机型“两步一键开启苹果智能”流程已在真机验证，但目前可能导致听写失效。iPhone 13 及更早机型的设备身份校验不再因主板或芯片标识的字母大小写不同而误判；高级选项可导入原版 plist 或手填原始参数作为校验基准，恢复仍须匹配缓存指纹；主页保留可选的美版覆写策略，并更新黑色主调图标。
- **1.3.2（build 19）：**主页固定新增「覆写为美版」开关，默认开启。关闭时，原生支持机型不执行销售地区写入；旧机型第一阶段仍可写入能力字段并临时伪装，但保留原 `CountryCode / RegionInfo`，监管型号按原销售地区与临时机型匹配，第二阶段恢复真实机型与原行货监管型号。开启时写入 `LL / LL/A` 及相应美版监管型号。两阶段入口改称「两步一键开启苹果智能」，不再标记为实验性选项。主页状态卡扩大并可独立滚动，补充系统版本、硬件身份和开启方式；恢复按钮去除 `plist` 字样并与 Respring 等高。
- **1.3.1 正式版（build 17）：**旧机型能力写入参考用户提供的 Strata 变更预览：将 `CacheData` 的国行限制、非国行及生成式模型能力三个已知槽位改为目标值，同时写入 `LL/LL/A`、整数 `SiriMode=2` 和 `A62OafQ85EJAiiqKn4agtg=1`。临时机型伪装为可选项，开启时只改 `ProductType`；恢复阶段从同设备历史备份恢复真实身份，保留能力与区域字段。已写入能力值的旧设备仍可重新进入两阶段流程，必要时补做临时机型伪装。检测到两个已存在的扩图能力键值异常时，主页提供一键备份修正。恢复机型后明确警告不要进入「设置 → Siri」。实验页提供完整机型、板号、CPU、监管型号及销售地区伪装；允许从已知的仅 ProductType 伪装状态继续进行完整伪装。已补齐 iPadOS 26/27 兼容旧 iPad 的板号和芯片识别；机型名称与 ProductType 并排显示，主页信息按钮直接显示版本和构建号，并按屏幕高度填充布局。监管型号无法唯一核实的目标组合拒绝自动伪装。**两阶段效果仍需更多真机验证。**
- **1.3.0 旧机型两阶段试验：**在已映射的 iOS 27+ iPhone 11 至 iPhone 15/15 Plus 上，第一阶段核对真实机型与销售区域，备份后临时伪装为选定机型，写入 `LL`、`LL/A` 与 `SiriMode = 2`，完整重启并等待资源下载。用户确认下载完成后，第二阶段只从同设备、同 `CacheData` 和 `CacheUUID` 的可信历史备份恢复真实产品、板号、CPU 与原监管型号，保留当前销售区域和 SiriMode，再完整重启测试 Face ID、听写与 Apple Intelligence。找不到可信备份就拒绝自动恢复。**两阶段能否兼顾资源与功能尚待真机验证；下载进度本身不证明 Siri AI 已可用。**此流程不会写入或修改 `DeviceSupportsGenerativeModelSystems`。旧版 1.2.0/1.2.1 曾自动写入该字段；1.3.0 不会自动撤销既有修改。预设中的该字段快捷项已移除，直接字段编辑器仍允许用户自行编辑。
- 原生 Siri AI iPhone：按 Apple 官方型号表与真实 `hw.machine` 精确对应，只改 `CacheExtra` 的国家码、销售区域与监管型号；状态卡不把缓存中缺少 SiriMode 等显式键误报为功能关闭。
- **历史：1.2.1 旧机型方法重构，感谢 [@snow_femos](https://x.com/snow_femos) 打破长期沿用的 GestaltEdit 式硬件伪装思路。** 当时的流程不伪装产品、板号或 CPU，但自动写入 `DeviceSupportsGenerativeModelSystems = 1` 和 `SiriMode = 2`。用户在 iPhone 13 Pro 上观察到 Apple Intelligence 入口，但资源下载受阻；该旧流程已由 1.3.0 的两阶段试验取代。
- 写入前把原始 plist 保存到应用 Documents/GestaltBackups，读回验证备份；主文件参照 BQTool 的原位写入方式保留 inode，再读回验证完整数据及关键字段。写入或验证失败时尝试原位恢复原始数据。
- 1.0.0 增加恢复按钮：每次写入前都会保存独立备份，普通点击恢复最近一次由 YumEdit 保存的 MobileGestalt plist，并在恢复前另存当前缓存。1.1.1 可长按该按钮，从“文件”导入**同一设备**的 plist 再恢复，即使应用已有备份也能选择。备份本身若已被修改，恢复后也仍是修改后的状态；本工具无法凭空生成出厂 plist，也不会故意破坏缓存以触发系统重建。恢复后需重启。
- 按钮有应用内合成的轻触音效。
- 未知型号或区域字段异常时拒绝写入。新型号需核实对应美版监管型号后才能加入映射。
- iPad 原生模式：仅对 Apple 官方型号表与实际 `hw.machine` 双重匹配的 M1 及更新款 iPad 和 A17 Pro / A20 Pro iPad mini 改区域。中国大陆专有蜂窝型号映射到同系列非中国大陆蜂窝型号；Wi-Fi 型号保留原监管型号。未知组合拒绝写入。
- iPhone 13 / 14 小刘海机型增加灵动岛布局试验。使用 BQTool 已知的 `Dynamic Island` 与 `ArtworkDeviceSubType=2622` 逻辑；**这不是经核实的 iPhone 18 Pro 专用值**，不保证 18 Pro 小灵动岛外观。
- 二级 MobileGestalt 字段编辑器可查看、暂存并直接应用 `CacheExtra` 的 String、Integer、Boolean、Data 字段；集合类型只读。写入前全屏红色警告，自动备份和读回校验。编辑页提供实验性 Respring；它参考 Gester/BQTool 的 NeoSpring WebKit 方法，可能关闭打开的 App，效果不保证。
- 1.1.0 增加多种独立合成的点击、确认、警告、成功与失败音效。
- 1.1.0 的字段编辑与 BQTool 风格预设分别从主页面小按钮进入，进入前均有全屏红色警告，真正写入前再次确认。预设涵盖 AOD、开机音、充电上限、台前调度、Apple Pencil、操作按钮、车祸检测、版本伪装、AI、Siri 美区、研究设备、展示模式及已知灵动岛布局。iPadOS 模式单独修改二进制 `CacheData` 并验证标记，校验失败时拒绝写入；它有额外的全屏红色警告。
- 1.1.1 增加关闭 iPadOS 模式：只在找到与当前二进制 `CacheData` 精确对应的启用前备份时，恢复原 `CacheData` 和五个能力字段的原值；保留其他当前字段，并在写入前再次备份。若备份缺失或设备缓存已变化，则拒绝写入，需要使用同一设备的原始 plist 完整恢复。Respring 按钮可从主页面、字段编辑器、预设页进入；主屏图标快捷操作也可进入相同的风险确认页。[v1.1.1 已发布](https://github.com/H4CNPE/YumEdit/releases/tag/v1.1.1)。
- 1.1.1 更新：使用用户提供的图标；旧机型实验开关、机型菜单及二级页面补齐操作音效；贡献者页改用 [@Murkuwuwuwu](https://x.com/Murkuwuwuwu) 新账号和头像，备注“本工具使用的漏洞贡献者”。欧洲设备开关默认关闭，仅接受已列入白名单且 `CountryCode` 与 `RegionInfo` 同时匹配的销售区域；原生与旧机型 iPhone 还须匹配 Apple 公布的对应监管型号，未知组合拒绝写入。欧盟 24 种官方语言及俄语提供系统语言界面资源；翻译为机器生成，关键风险文案尚需母语审校。
- 1.1.1 还加入 iPhone Duo（`iPhone19,4`）美区映射：国行 `A3721`、欧洲 `A3720` 经销售区域交叉校验后才允许改为美版 `A3447`。主页不再显示顶部图标，强开按钮保持突出，恢复与 Respring、字段编辑与预设各自并排。
- 1.2.0 在主页新增「实验性选项」：外接屏第一阶段保存实验前完整基线，只写入五个 iPad 多任务能力、台前调度和 iPad App 能力；第二阶段须单独通过全屏红色警告，才尝试改 `CacheData` 设备类别。恢复按钮只回退这七个字段及设备类别，并拒绝覆盖实验后被其他工具改过的相关值；其他当前修改保留。每次系统缓存写入仍另存完整备份并读回校验。**尚未在 iOS 27 真机证实扩展桌面可用。**
- 1.2.1 主页面自动读取真实产品标识、缓存产品标识、监管型号与销售区域；旧机型额外显示 SiriMode 与生成式模型能力值。国行／欧版改为左右切换，目标值已写入时主按钮禁用。旧版伪装状态下，主按钮显示“恢复真实机型并启动 Apple Intelligence”。实验页独立提供“还原回对应机型并修改美版”；两条路径均只接受 YumEdit 已知的旧版伪装，遍历历史备份寻找同设备、同 CacheData、CacheUUID 且板号与 CPU 均匹配的真实身份，再用同机型美版监管型号完成写入。找不到可信备份就拒绝自动恢复；每次写入仍先备份并读回校验。
- 设备类别改为 iPad 可能影响音频、麦克风、电话与相机视频；[misakaX 的设备实测报告](https://github.com/straight-tamago/misakaX/issues/442)记录了 iPhone 12 Pro Max 上的此类故障以及短暂启动后断开的 AirPlay 扩展桌面。Apple 的[外接屏开发文档](https://developer.apple.com/documentation/UIKit/presenting-content-on-a-connected-display)也区分了镜像、应用自己的外接屏内容和受支持 iPad 的交互窗口；本实验针对的是系统扩展桌面，不能以字段写入成功代替功能验证。
- 底部信息按钮显示贡献者头像、X 链接、GitHub 仓库以及包内版本号和构建号。头像于 2026-11-10 通过公开 X 头像代理获取。

## 构建与签名

打开 `YumEdit.xcodeproj`。目标默认 Team ID 为 B2F9932GMA、Bundle ID 为 `com.hyumpix.yumedit`，App Group 为 `group.com.hyumpix.yumedit`。签名 profile 必须授权至少一个 App Group；App 会读取签名中实际授予的组名。P12 证书本身不会授予 App Group，若侧载工具移除该权限，漏洞无法运行。iPhone Duo 窗口采用最大 600pt 的居中布局。

高级选项中的「工具实现方式」可选择 `bad_query`、`worse_query` 或 Splork(hotd0g)，选择保存在本机。默认使用 Splork(hotd0g)。iOS 27.3 及以上由 Splork 先通过 VoiceShortcuts 的书签解析取得 App Group 父目录权限，再以单个 App Group 的竞争获取 MobileGestalt Caches 的读写 token；iOS 26、27.0–27.2 继续使用 App Group `Library/Caches` 查询路线。27.3+ 需要签名额外包含 `com.apple.security.exception.mach-lookup.global-name` 中的 `com.apple.siri.VoiceShortcuts.xpc` 与 `com.apple.siriactionsd.xpc`（或等价的 VoiceShortcuts 权限）；缺少时 27.3+ 无法建立连接。各路线尚未在真机逐一复现验证。

漏洞实现来源包括 [forcequitOS/bad_query](https://github.com/forcequitOS/bad_query)、[forcequitOS/worse_query](https://github.com/forcequitOS/worse_query)、[huami1314/splork](https://github.com/huami1314/splork) 及其上游 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)；项目保留 GPL-3.0 LICENSE。界面及区域写入逻辑为新实现。监管型号表依据 Apple 官方机型列表；旧版伪装识别用的硬件型号和芯片映射参考 libimobiledevice/libirecovery；SiriMode 键参考 PoomSmart/MGKeys。旧机型方案重构感谢 [@snow_femos](https://x.com/snow_femos) 的发现。尚未在所有支持机型完成实测，请先备份整机。

iPad 型号表以 [Apple 官方 iPad 型号列表](https://support.apple.com/en-us/108043) 与 [libirecovery 设备标识列表](https://github.com/libimobiledevice/libirecovery/blob/master/src/libirecovery.c) 交叉核对。`respring.html` 源于 [Gester/BQTool](https://github.com/sasobhabha/Gester) 的 MIT 授权实现，保留其原始文件内容；Gester 的版权与许可见该仓库 LICENSE。

欧洲选项使用 [Apple 官方 iPhone 型号列表](https://support.apple.com/en-us/108044) 核对监管型号；销售后缀采用保守的[社区区域代码表](https://gist.github.com/donn/0c501ab625625c381fdf3210bf0ff275)并要求两个 MobileGestalt 字段精确成对匹配。Apple 未公开完整销售后缀表，因此某些真实欧洲设备可能被拒绝；这比猜测其区域安全。

## YumEdit PoC（App Language + Dictation）

`RegionSwitch/PoC/AppLanguage` 是一个共享 bundle ID（`com.hyumpix.applanguagepoc`）的实验 App，内含两个标签页，避免额外占用一个安装名额：

- **App Language**：验证 `worse_query` 与 Splork(hotd0g) 能否读取和修改系统及每个 App 的语言偏好；不包含 `bad_query`。默认只读，写入测试需手动开启保护开关并逐次备份、读回校验和回滚。
- **Dictation**：只读听写诊断，仅使用 Splork(hotd0g)，扫描语音/助手资源、MobileAsset/UAF 元数据、`H*.bundle`、版本字符串和可读日志，保存带时间戳的报告并可与上一份快照比较。不会写入或修复系统文件。

0.2.4 起 PoC 界面已中文化，听写诊断支持 worse_query / Splork(hotd0g) 路线选择；App Language 写入后增加 CFPreferences 同步尝试，若仍不生效，cfprefsd 缓存可能需要重启设备才能清除。具体路径、签名要求和真机测试步骤见 [PoC README](PoC/AppLanguage/README.md)。该 App 尚未在真机验证；YumEdit 高级选项已移除 App 语言入口，相关研究在独立 PoC 中进行。
