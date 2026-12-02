# SpentTrackerWidget（iOS 主屏小组件）

本目录的 Swift 源码已写好，但 **Windows 上没有 Xcode，无法编译，也未自动改 `Runner.xcodeproj/project.pbxproj`**。
需要在 Mac 上用 Xcode 完成工程集成后才能编译验证。

## App Group 标识（必须与 Dart 侧一致）

```
group.com.spenttracker.spent_tracker
```

## Mac / Xcode 收尾步骤

1. 用 Xcode 打开 `ios/Runner.xcworkspace`。
2. **File → New → Target… → Widget Extension**：
   - Product Name 填 `SpentTrackerWidget`；
   - 取消勾选 “Include Configuration App Intent”，语言选 Swift；
   - 创建时若提示 Activate scheme，选 **Activate**。
3. 删除 Xcode 自动生成的模板 Swift 文件，把本目录的
   `SpentTrackerWidget.swift` 拖入该 target（勾选 target  membership）。
4. 开启 App Group：
   - 主 App target（Runner）→ Signing & Capabilities → **+ Capability → App Groups**，
     添加 `group.com.spenttracker.spent_tracker`；
   - Widget target 同样添加同一个 App Group。
   - 两个 target 的 Provisioning Profile 需包含该 App Group（个人免费账号可能受限，
     你当前走 iLoader/SideStore 自签，需确认其支持共享容器）。
5. 确认 Widget target 的 `supportedFamilies` 为 small / medium（源码已设）。
6. 真机运行 Runner，回到桌面添加小组件，记一笔账后观察数字是否刷新。

## 数据链路

主 App（Dart）通过 `home_widget` 把整份快照 JSON 写入 App Group 的
`UserDefaults`（key = `widget_data`），并调用 `HomeWidget.updateWidget`
触发 `WidgetCenter` 刷新；本 Extension 只读该 JSON 并渲染，不做任何浮点运算。

> 若 `home_widget` 在 iOS 上未自动触发刷新，确认主 App 已调用
> `HomeWidget.setAppGroupId("group.com.spenttracker.spent_tracker")`
> （`WidgetService.init()` 已做）。
