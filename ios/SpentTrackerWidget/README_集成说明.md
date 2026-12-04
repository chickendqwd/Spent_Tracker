# SpentTrackerWidget（iOS 主屏小组件）

Swift 源码与 Xcode 工程集成均已就绪，由 GitHub Actions（`macos-latest`）编译验证；
本机是 Windows，无法本地编译。

## 已完成的工程集成

- Target：`SpentTrackerWidget`（WidgetKit extension，small / medium）
- Bundle ID：`com.spenttracker.spentTracker.SpentTrackerWidget`
- 目录：`ios/SpentTrackerWidget/`（`Widget.swift` 视图与读数据，`WidgetBundle.swift` 入口，`Info.plist`）
- App Group：`group.com.spenttracker.spent_tracker`
  - 主 App：`ios/Runner/Runner.entitlements`
  - 小组件：`ios/SpentTrackerWidget.entitlements`
- 小组件 target 的构建设置来自 `ios/Flutter/HomeWidget.xcconfig`（只 include `Generated.xcconfig`，版本号跟随 Flutter）
- Runner 的 Build Phases 已加入 `Embed Foundation Extensions`

## 数据链路

主 App（Dart）通过 `home_widget` 把整份快照 JSON 写入 App Group 的
`UserDefaults`（key = `widget_data`），并调用 `HomeWidget.updateWidget`
触发刷新；本 Extension 只读该 JSON 并渲染，不做浮点运算。

## 仍需注意：真机启用受签名限制

在真机上让小组件真正读到数据，需要 **App Group 权限**，免费 Apple ID（Personal Team）
签不了 App Group；用 SideStore 免费证书自签时，小组件会显示占位内容。
要真正启用，需要付费 Apple Developer Program 账号（$99/年）后重新签名。

本仓库只保证「工程结构正确、能编译」；真机效果未验证。
