# FacilityApex

Roblox 脚本，单文件 Luau，用于游戏 `[念力 + 变形] 森林`（Universe `10769201300`）。

## 一行注入

把下面 URL 中的 `USER` / `REPO` 换成你的 GitHub 用户名与仓库名，粘贴到注入器执行：

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/USER/REPO/main/FacilityApex.luau"))()
```

或者直接用注入器的「加载本地文件」打开 `FacilityApex.luau`。

## 菜单与快捷键

按 **F1** 打开 / 隐藏菜单；所有快捷键都可在 `按键 Keys` 页改绑为任意键盘键或鼠标键。

| 功能 | 默认键 |
| --- | --- |
| 显示 / 隐藏菜单 | `F1` |
| ESP 透视 | `F2` |
| Aimbot 自动锁头 | `Q` |
| Silent Aim 静默弹道 | `RightAlt` |
| Triggerbot 自动开火 | `RightControl` |
| Door Bypass 无卡开门 | `B` |
| Fly 飞行 | `X` |
| Aimbot FOV -10 / +10 | `F5` / `F6` |
| Silent FOV -20 / +20 | `[` / `]`（或 `Shift + 滚轮`） |
| Apex Strike 天启处决 | `F8` |
| 兑换全部礼包码 | `F9` |

## 功能

- 五个双语分页：战斗 Combat / 视觉 Visuals / 数据 Data / 按键 Keys / 预设 Presets
- 战斗目标筛选：警察 / 科学家 / 管理员视为同一阵营，互不锁定；可选隔墙不瞄
- 静默自瞄：独立可调的青色范围圈、准心最近可见目标优先，覆盖枪械与超能力远程
- 自动锁头、Triggerbot、飞行（角色朝向跟随视角）、无卡开门、ESP、本地数据调节
- 自动存档 `FacilityApexConfig.json` + 3 套预设（仅存本地设置，不含账号凭据）

## 注意

此仓库只应包含 `FacilityApex.luau` 与本文档；不要把个人配置 `FacilityApexConfig.json`、逆向源码缓存或截图提交到公开仓库。
