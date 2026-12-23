# 普通话听写故障调查报告

**记录日期：**2026 年 12 月 7 日  
**设备：**iPhone 15 Pro Max（iPhone16,2，t8130），iOS 27.0.1（24A446）  
**当前状态：**用户确认普通话听写已恢复。

## 事件与恢复经过

YumEdit 实验曾将 MobileGestalt 中的设备身份从 iPhone16,2 / D84AP / t8130 改为 iPhone18,2 / V54AP / t8150。之后设备取得了版本为 `3100.50009.81816.13.303353,0` 的普通话 Assistant 语音资源。恢复真实机型后，普通话听写仍无法启动。

用户尝试过关闭并重新开启听写、还原所有设置，均未解决。2026 年 12 月 7 日“还原所有设置”后的一次实时控制台观察，仍出现与此前相同的 E5RT 错误、Quasar 异常和 `EARErrorDomain Code=200`。随后用户抹掉所有内容和设置、恢复 Finder 加密本地备份，并在完成设置和重启后确认普通话听写可用。最后一次成功测试没有保存可复查的系统日志或语音资源版本。

## 已核实的证据

| 事项 | 证据 | 可以得出的结论 |
| --- | --- | --- |
| 伪装和恢复记录 | [实验记录](~/Downloads/YumEdit-firmware-analysis/inspection/ExperimentOperation-iPhone16,2.plist)、[恢复前缓存](~/Downloads/YumEdit-firmware-analysis/inspection/PreRestore.plist)、[原始备份](~/Downloads/YumEdit-firmware-analysis/inspection/OriginalMobileGestalt.plist)；[恢复代码](YumEdit/ContentView.swift#L855) | 原始备份与实验记录完全一致。恢复前缓存与原始备份恰有 25 个字段不同，且这 25 个字段全部等于记录的伪装值。实验策略为“全部恢复”；代码会将这些字段写回原值。用户随后看到 Audio Product 为 iPhone16,2。没有取得恢复后的完整缓存，故不能逐项证实 25 个字段在最终设备状态中全部相等。 |
| 已安装资源在重启后仍被报告 | [重启后的资源选择日志，第 7929 行](~/Downloads/YumEdit-firmware-analysis/reboot-sys/mobileasset-selection.log#L7929)、[第 10048–10050 行](~/Downloads/YumEdit-firmware-analysis/reboot-sys/mobileasset-selection.log#L10048) | MobileAsset 载入持久化资源描述，并在真实机型请求中报告已安装的 `…81816…` 普通话资源。 |
| 资源查询冲突 | [资源选择日志，第 10689–10707 行](~/Downloads/YumEdit-firmware-analysis/reboot-sys/mobileasset-selection.log#L10689)、[受控查询结果](~/Downloads/YumEdit-firmware-analysis/reboot-sys/pallas-controlled-comparison.json) | Pallas 对报告 `…81816…` 已安装版本的请求返回 409 和 `MAAutoAsset Downgrade detected`；相同真实机型参数但不报告已安装版本的对照查询返回 200 和 `…81616…` 资源。对照查询没有在设备上安装资源。409 解释了重新获取适配版本为何受阻，不能单独证明听写失败的直接原因。 |
| 听写失败阶段 | [本地语音日志，第 191–242 行](~/Downloads/YumEdit-firmware-analysis/24A446/asr-evidence/yum-local-asr-restored.log#L191)、[异常记录](~/Downloads/YumEdit-firmware-analysis/24A446/asr-evidence/yum-asr-exceptions.json) | 系统先从 MA 找到 Assistant 与 Hammer 资源；随后 E5RT 报错、Quasar 抛出 C++ 异常，最终无法创建 `EARSpeechRecognizer`，错误码 200。符号化栈指向 `EspressoV2Plan::LoadNetworkBundle`，其失败分支涉及创建预编译计算操作。底层错误内容被日志隐去。 |
| 资源包的硬件变体 | [Assistant 文件清单，第 10–26 行](~/Downloads/YumEdit-firmware-analysis/24A446/asr-evidence/assistant-file-list.txt#L10) | 取得的 Assistant 包中 VAD 和 encoder 的预编译文件位于 `H18.bundle`。这与真实设备的硬件世代不一致，但尚无直接证据证明这一点就是 E5RT 报错的具体条件。 |

## 结论与边界

**确定：**恢复真实机型与“还原所有设置”都没有立即恢复普通话听写；当时的失败发生在语音资源已被找到之后、识别器初始化期间。抹掉设备并恢复备份后的最终状态中，用户已确认听写恢复。

**最符合证据的解释：**伪装期间获得的语音资源或其 MobileAsset/UAF 管理状态，在恢复 MobileGestalt 后仍然保留；完整抹掉与后续设置流程使系统重新建立了可用状态。这是解释，不是已经完成的因果证明。没有成功后的资源版本、完整日志和逐步对照，无法区分“抹掉”“恢复备份”“重新下载资源”或最后一次重启各自的作用。

**未证实：**409 是否为根因；`H18.bundle` 是否直接导致 E5RT 失败；系统是否存在不抹掉设备即可定向修复该资源的受支持入口。故意让听写进程崩溃没有验证，也不能根据本次结果推断它会触发自修复。

## 后续记录建议

保持当前可用状态。若再次复现，优先只读记录当时的普通话资源版本、MobileGestalt 实际身份字段、`localspeechrecognition` 错误链和 MobileAsset 查询响应；先取得可比较证据，再考虑任何写入或清理操作。
