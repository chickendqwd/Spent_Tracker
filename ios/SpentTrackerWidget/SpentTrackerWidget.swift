import WidgetKit
import SwiftUI

// MARK: - 快照模型（字段与 Dart 侧 WidgetSnapshot 一致）

struct Snapshot: Codable {
    let monthExpense: String
    let monthIncome: String
    let balance: String
    let budgetTotal: String?
    let budgetUsedPct: Double?
    let currencySymbol: String
    let updatedAt: String
    let locale: String
}

// MARK: - 数据读取

struct Provider: TimelineProvider {
    let appGroupID = "group.com.spenttracker.spent_tracker"
    let dataKey = "widget_data"

    func placeholder(in context: Context) -> Snapshot {
        Snapshot(
            monthExpense: "0.00", monthIncome: "0.00", balance: "0.00",
            budgetTotal: nil, budgetUsedPct: nil, currencySymbol: "$",
            updatedAt: "", locale: "en"
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (Snapshot) -> Void) {
        completion(load() ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Snapshot>) -> Void) {
        let current = load() ?? placeholder(in: context)
        // 主 App 通过 home_widget 写入时会触发 WidgetCenter 刷新；
        // 这里再给一个 15 分钟后的兜底刷新。
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        completion(Timeline(entries: [current], policy: .after(next)))
    }

    private func load() -> Snapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let raw = defaults.string(forKey: dataKey),
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }
}

// MARK: - 视图

struct WidgetView: View {
    let s: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Spent Tracker")
                .font(.system(size: 14, weight: .bold))
            row(label: localized("expense"), value: s.currencySymbol + s.monthExpense)
            row(label: localized("income"), value: s.currencySymbol + s.monthIncome)
            row(label: localized("balance"),
                value: s.currencySymbol + s.balance,
                valueColor: s.balance.hasPrefix("-") ? .red : .green)

            if let pct = s.budgetUsedPct, let total = s.budgetTotal {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: min(max(pct, 0), 1))
                        .tint(.red)
                    Text(localized("budget") + " " + s.currencySymbol + total)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
            if !s.updatedAt.isEmpty {
                Text(localized("updated") + " " + s.updatedAt)
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }

    private func row(label: String, value: String, valueColor: Color = .primary) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(valueColor)
        }
    }

    private func localized(_ key: String) -> String {
        let table: [String: [String: String]] = [
            "zh": ["expense": "支出", "income": "收入", "balance": "结余", "budget": "预算", "updated": "更新于"],
            "ja": ["expense": "支出", "income": "収入", "balance": "残高", "budget": "予算", "updated": "更新"]
        ]
        return table[s.locale]?[key] ?? NSLocalizedString(key, comment: "")
    }
}

// MARK: - Widget 配置

@main
struct SpentTrackerWidget: Widget {
    let kind: String = "SpentTrackerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { s in
            WidgetView(s: s)
        }
        .configurationDisplayName("Spent Tracker")
        .description("Monthly spending, income and budget at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
