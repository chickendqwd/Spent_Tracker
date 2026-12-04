import SwiftUI
import WidgetKit

// MARK: - 与 Dart 侧 WidgetSnapshot 一致的快照模型

struct Snapshot: Codable {
  let monthExpense: String?
  let monthIncome: String?
  let balance: String?
  let budgetTotal: String?
  let budgetUsedPct: Double?
  let currencySymbol: String?
  let updatedAt: String?
  let locale: String?

  static let empty = Snapshot(
    monthExpense: "0.00", monthIncome: "0.00", balance: "0.00",
    budgetTotal: nil, budgetUsedPct: nil, currencySymbol: "$",
    updatedAt: nil, locale: "en"
  )
}

enum WidgetShared {
  static let appGroupId = "group.com.spenttracker.spent_tracker"
  static let dataKey = "widget_data"
}

struct SpentTrackerEntry: TimelineEntry {
  let date: Date
  let snapshot: Snapshot
}

// MARK: - 数据读取（主 App 通过 home_widget 写入单个 JSON 键）

struct SpentTrackerProvider: TimelineProvider {
  func placeholder(in context: Context) -> SpentTrackerEntry {
    SpentTrackerEntry(date: Date(), snapshot: .empty)
  }

  func getSnapshot(in context: Context, completion: @escaping (SpentTrackerEntry) -> Void) {
    completion(SpentTrackerEntry(date: Date(), snapshot: load() ?? .empty))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SpentTrackerEntry>) -> Void) {
    let entry = SpentTrackerEntry(date: Date(), snapshot: load() ?? .empty)
    // 主 App 记账后会主动触发刷新，这里给 15 分钟兜底
    let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
    completion(Timeline(entries: [entry], policy: .after(next)))
  }

  private func load() -> Snapshot? {
    guard let defaults = UserDefaults(suiteName: WidgetShared.appGroupId),
          let raw = defaults.string(forKey: WidgetShared.dataKey),
          let data = raw.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(Snapshot.self, from: data)
  }
}

// MARK: - 视图

struct SpentTrackerView: View {
  let snapshot: Snapshot

  private var symbol: String { snapshot.currencySymbol ?? "" }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text("Spent Tracker")
        .font(.system(size: 14, weight: .bold))

      row(label: label("expense"), value: symbol + (snapshot.monthExpense ?? "0.00"))
      row(label: label("income"), value: symbol + (snapshot.monthIncome ?? "0.00"))

      let balanceText = symbol + (snapshot.balance ?? "0.00")
      HStack {
        Text(label("balance"))
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
        Spacer(minLength: 4)
        Text(balanceText)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(balanceText.hasPrefix("-") ? Color.red : Color.green)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
      }

      if let pct = snapshot.budgetUsedPct, let total = snapshot.budgetTotal, !total.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          ProgressView(value: min(max(pct, 0), 1))
            .tint(.red)
          Text(label("budget") + " " + symbol + total)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(.top, 1)
      }

      Spacer(minLength: 0)

      if let updated = snapshot.updatedAt, updated.isEmpty == false {
        Text(label("updated") + " " + updated)
          .font(.system(size: 9))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(14)
  }

  private func row(label: String, value: String) -> some View {
    HStack {
      Text(label)
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
      Spacer(minLength: 4)
      Text(value)
        .font(.system(size: 12, weight: .semibold))
        .minimumScaleFactor(0.7)
        .lineLimit(1)
    }
  }

  private func label(_ key: String) -> String {
    let en = ["expense": "Expense", "income": "Income", "balance": "Balance", "budget": "Budget", "updated": "Updated"]
    let zh = ["expense": "支出", "income": "收入", "balance": "结余", "budget": "预算", "updated": "更新于"]
    let ja = ["expense": "支出", "income": "収入", "balance": "残高", "budget": "予算", "updated": "更新"]
    switch snapshot.locale ?? "en" {
    case "zh": return zh[key] ?? en[key] ?? key
    case "ja": return ja[key] ?? en[key] ?? key
    default: return en[key] ?? key
    }
  }
}

// MARK: - Widget 定义（入口在 WidgetBundle.swift）

struct SpentTrackerWidget: Widget {
  let kind: String = "SpentTrackerWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SpentTrackerProvider()) { entry in
      if #available(iOSApplicationExtension 17.0, *) {
        SpentTrackerView(snapshot: entry.snapshot)
          .containerBackground(.fill.tertiary, for: .widget)
      } else {
        SpentTrackerView(snapshot: entry.snapshot)
          .background(Color(.systemBackground))
      }
    }
    .configurationDisplayName("Spent Tracker")
    .description("Monthly spending, income and budget at a glance.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}
