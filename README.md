# Defilade Optimizer

适用于 Windows Steam 版 Defilade 的非官方性能优化插件。**自己掉帧，自己装；多人联机同步慢，房主装。** 不要求全员安装，不改变联机协议或补给规则。

[下载最新版插件](https://github.com/AsterleedsGuild0/DefiladeOptimizer/releases/latest) · [下载含 DFL 的整合包](https://github.com/AsterleedsGuild0/DefiladeBundle/releases/latest)

## 怎么装？

1. 关闭游戏。在 Steam 库右键 **Defilade → 管理 → 浏览本地文件**，打开 `Defilade.exe` 所在目录。
2. 已安装 **DFL API 2** 的玩家，下载最新版插件里的 `DefiladeOptimizer-v版本号.zip`。没装 DFL 可直接选整合包，按整合包说明安装。
3. 使用纯插件包时，把 ZIP 里的 `dfl` 文件夹合并到游戏目录。确认目录结构是 `dfl/plugins/defilade_optimizer/plugin.json`，不要放进 `mods`。
4. 从 Steam 启动游戏，在主菜单的 DFL 插件列表里找到 **Defilade Optimizer**。

## 卡顿时开哪个选项？

创建或加入房间后，在**房间设置**里调整。开战前设置即可，选择会自动保存。

| 遇到的情况 | 开启选项 | 谁来开 | 默认 |
| --- | --- | --- | --- |
| 单位多、爆炸多时掉帧 | 基础性能优化 | 自己 | 开 |
| 基础优化后仍掉帧，愿意降低画质 | 极致性能模式 | 自己 | 关 |
| 载具多时，整场战斗运算变慢 | 多核处理载具计算（实验） | 房主 | 关 |
| 画面还算流畅，但好友看到单位瞬移、状态更新慢 | 提高联机上传上限（实验） | 房主 | 关 |

**画质只影响自己的电脑。** 极致模式包含基础优化，会进一步简化草地、阴影和远景细节，可能增加加载时间和显存占用。

- **多核处理载具计算**：让多个 CPU 核心分担载具计算。至少需要 4 个逻辑处理器。若载具行为或同步异常，请自行关闭。
- **提高联机上传上限**：仅在支持 Steam 连接配置时显示。目标是每名客机 1 MiB/s。3 名客机满速合计约需 25 Mbps 上传，另有协议开销。房主上传带宽不足时反而可能更卡，遇到这种情况请关闭并重建房间。

## 还是卡？怎么收集日志？

房主和遇到卡顿的玩家按 `Win + R`，输入以下路径并回车：

```text
%APPDATA%\Godot\app_userdata\Defilade\
```

- **双方都复制** `defilade_optimizer_window.jsonl`。
- **房主再复制** `defilade_optimizer_battle.jsonl`（如果有）。
- 记下卡顿时间、地图、人数和谁是房主。日志达到约 4 MiB 后会覆盖，建议尽快复制。

网络诊断默认开启，日志只保存在本机，不记录聊天、玩家名、IP 或 Steam ID。关闭方法和字段说明见 [详细排查指南](INSTALL.md#和好友排查联机卡顿)。

## 更新、卸载与常见问题

- **更新或卸载**：关闭游戏，替换或移除 `dfl/plugins/defilade_optimizer` 文件夹即可。保留其他插件和共用的 DFL 文件。
- **看不到开关？** 先确认已进入房间。只有房主能看到实验选项。如果基础优化也没出现，检查安装路径和 DFL 是否启用，再查看 `dfl.log` 和 `logs/godot.log`。
- **想开前线 2v8？** 本插件不增加房间人数，请使用 [Dynamic Teams](https://github.com/AsterleedsGuild0/DefiladeMutiPlayer)。
- **需要密码回车修复或大厅独立滚动？** 请使用 [Defilade Lobby UI](https://github.com/AsterleedsGuild0/DefiladeLobbyUI)。

[构建与发布](RELEASING.md) · [MIT 许可](LICENSE)
