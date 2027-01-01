# Defilade Optimizer

和好友打大规模人机时，可以在房间里为自己的电脑选择画质，也可以用本地日志区分画面掉帧、快照停顿和连接积压。这个非官方 MOD 不增加房间人数，不改联机协议，不要求好友一起安装。需要前线 2v8 请配合 [Dynamic Teams](https://github.com/AsterleedsGuild0/DefiladeMutiPlayer)。

**[下载纯插件包](https://github.com/AsterleedsGuild0/DefiladeOptimizer/releases)** · [含 DFL 的整合包](https://github.com/AsterleedsGuild0/DefiladeBundle/releases) · 需要 Windows Steam 版 Defilade 和 DFL API 2。画质优化不保证所有地图和设备都能稳定 60 FPS。

游戏更新后，只要 DFL 允许加载，插件就按可用接口启用功能，不再要求版本号完全一致。未启用的功能请查看 `dfl.log` 和 `logs/godot.log`。接口检查不能保证新版游戏行为不变。

## 首次安装

1. 关闭游戏。在 Steam 库右键 Defilade → 管理 → 浏览本地文件，找到 `Defilade.exe`。
2. 已装 DFL API 2 的玩家可直接使用现有加载器。否则请先按 [T Defilade Mods](https://github.com/Tr-st-n/T-Defilade-Mods) 的说明安装 DFL。**本插件不含加载器或游戏文件，不需要 DefiladeSE。**
3. 从安装包的 `dfl/plugins/` 中取出 `defilade_optimizer`，放到游戏目录的 `dfl/plugins/` 下。确认 `dfl/plugins/defilade_optimizer/plugin.json` 存在，不要放入 `mods`，也不用替换 DLL。
4. 从 Steam 启动游戏。主菜单的 DFL 插件列表中应出现 `Defilade Optimizer`。

## 在房间里切换

房间密码回车修复和大厅独立滚动已移至 [Defilade Lobby UI](https://github.com/AsterleedsGuild0/DefiladeLobbyUI)。画质设置无需安装该插件。

创建或加入好友房间，在房间设置中调整以下选项。**画质只影响本机**，房主不能替好友设置。选择会自动保存，换座、刷新房间和重启游戏后仍保留。请在开战前设置。

| 选项 | 默认 | 效果 |
| --- | --- | --- |
| 基础性能优化 / Basic (local) | 开 | 启用模型细节分级，减少重复抗锯齿、爆炸粒子和枪口光源投影。大规模远景时简化武器附件和动画，观看端按 20 Hz 处理快照。 |
| 极致性能模式 / Extreme (local) | 关 | 包含基础优化，进一步降低模型细节、后处理、装饰粒子、草地和远景士兵投影，简化远景机枪弹箱。保留游戏的 3D 渲染比例，不随帧率调整。 |

极致模式在加载界面按当前光照离屏预热中远景，可能增加加载时间。中景跳过无变化时的重复检查，沙漠地图提前拍摄缺失区块。超远景复用场景节点列表，分帧扫描和恢复图层，不再隔帧拍摄。退出超远景后最多保留约 90 秒的渲染缓冲区，会占用额外显存；再次拉远仍按当前地图重拍。

开启极致会同时开启基础；关闭基础会同时关闭极致。远景优化针对观看战斗的窗口，拉近镜头恢复原有附件和动画。单机独立战斗进程可启用原版载具并行计算；不降低房主战斗模拟频率，不删除 AI、弹道或烟雾遮蔽逻辑。

**多核处理载具计算（实验） / Multi-core vehicle simulation (beta)**：让多个 CPU 核心分担载具计算，减少载具较多时的模拟耗时，不保证提升画面帧率。仅房主且本机至少有 4 个逻辑处理器时显示，默认关闭。仅在模拟房主场景验证过，尚未验证 Steam 跨机器同步。若车辆行为或同步异常，请在下一局开始前关闭。

**提高联机上传上限（实验） / Raise upload limit (beta)**：默认关闭。房主开战前启用，客机不用安装。仅在支持连接配置的房主窗口显示。对每条低于目标速率的 Steam 客机连接申请 1 MiB/s，不改变 ENet、快照或补给规则。3 名客机满速合计约需 25 Mbps 上传，另有协议开销。上行不足可能更卡；关闭后重建房间以使用新连接。关闭诊断不影响提速。

## 和好友排查联机卡顿

网络诊断默认开启，独立于画质开关。打开 `%APPDATA%\Godot\app_userdata\Defilade\`：

- `defilade_optimizer.cfg`：本机设置。要关闭诊断，退出游戏后把 `[network]` 下的 `diagnostics` 改成 `false`。
- `defilade_optimizer_window.jsonl`：游戏窗口的采样。房主和客机各有一份。
- `defilade_optimizer_battle.jsonl`：仅独立战斗进程有数据。排查多人对局时，请房主同时保留这份日志。

联网战斗或本机分进程战斗中约每 5 秒写一行 JSON，单文件达到约 4 MiB 后重写。只保存在本机，不记录聊天、玩家名、IP、Steam ID 或消息正文。卡顿后请双方尽快复制日志，记下发生时间、地图、人数和哪台是房主。

| 看什么 | 如何判断 |
| --- | --- |
| `time`、`seconds`、`fps`、`hz`、`max_frame_gap_ms` | Unix 时间、采样秒数、该进程帧率、物理频率与最长帧间隔（毫秒）。战斗进程的帧率不是屏幕 FPS。 |
| `slow_frames`、`slowest` | 窗口内至少 100 毫秒的长帧数。最长一次记录结束时距采样起点的毫秒数、间隔、前后镜头缩放与渲染比例、镜头位移（米）、绘制管线编译增量和绘制调用数。同步出现不代表因果关系。 |
| `built`、`read`、`misread` | 窗口内生成、读取、解析异常的快照数。用数量除以 `seconds` 得到每秒速率。解析异常不等于网络丢包。 |
| `sent_Bps`、`received_Bps`、`mean_received_snap_bytes` | 游戏层每秒收发字节和每份已读快照的平均字节估计，不含底层重传开销。计数重置时相应指标可能缺失。 |
| `dry_ticks`、`corrections`、`jumps`、`interpolation_ms` | 客机插值数据不足、位置纠正、跳变和缓冲延迟。连续上升时对照同一时段房主的 `built`。 |
| `connections` | ENet 提供往返时间、变化和丢包比例；Steam 接口可用时提供 `ping_ms`、相邻采样延迟变化、收发速率、连接质量、待发字节及 `queue_time`（微秒）。质量不是精确丢包率。 |
| `net_ms`、`net_join_ms`、`nj_read_ms`、`nj_men_ms` | 原生性能计时已开启时才有，分别为采样期内网络、客户端应用快照、读取和士兵处理的累计毫秒。范围可能重叠，不能相加。 |

在 `connections` 中，`rate_config` 为 `accepted` 仅表示接口接受了设置，需对照 `send_rate` 和 `target_Bps`；`already_fast` 表示未调低已有速率，`max_failed` 或 `min_failed` 表示相应设置失败。`pending_delta_bytes` 为同一连接较上次采样的待发字节变化，正数表示积压增加。`estimated_queue_ms` 按待发字节除以发送速率估算，不是实测延迟。

**本机分进程也使用网络连接。** `local_session` 为真时，窗口的游戏层收发量和 `rtt_ms` 代表本机链路，不代表 Steam 上传或好友延迟。请看 `split_host`、`transport` 和 `connections` 的连接类型；ENet 的 `loopback` 标注回环连接。未提供的数据不代表零延迟或零丢包。

## 更新与卸载

- **更新**：退出游戏，用新版替换 `dfl/plugins/defilade_optimizer` 文件夹。不要覆盖其他插件或加载器。
- **排错**：没有开关时，检查 `dfl.log` 中的 `defilade_optimizer`、游戏版本、是否有重复目录，以及是否禁用了 DFL。
- **卸载**：关闭游戏，移走 `dfl/plugins/defilade_optimizer`。如需清除本机设置和日志，再删除上面列出的配置及两份日志。不要删除 Dynamic Teams 共用的 DFL 文件。

## 构建安装包

用 PowerShell 7 在仓库根目录运行 `pwsh -File .\package.ps1`，插件 ZIP 和 `SHA256SUMS.txt` 会写入 `archive/`。见[构建与预发布](RELEASING.md)。

## 许可

本插件采用 [MIT 许可](LICENSE)。
