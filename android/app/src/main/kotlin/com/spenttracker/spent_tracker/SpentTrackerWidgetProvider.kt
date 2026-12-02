package com.spenttracker.spent_tracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONObject

class SpentTrackerWidgetProvider : AppWidgetProvider() {

    companion object {
        // home_widget 在 Android 端写入的 SharedPreferences 文件名
        private const val PREFS_NAME = "HomeWidgetPlugin"
        private const val DATA_KEY = "widget_data"
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(DATA_KEY, null)

        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_spent_tracker)
            bindTap(context, views)
            if (raw.isNullOrBlank()) {
                showPlaceholder(context, views)
            } else {
                runCatching { bindData(context, views, JSONObject(raw)) }
                    .onFailure { showPlaceholder(context, views) }
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun bindData(context: Context, views: RemoteViews, data: JSONObject) {
        val symbol = data.optString("currencySymbol", "")
        val locale = data.optString("locale", "en")

        views.setTextViewText(R.id.label_expense, label(locale, "expense"))
        views.setTextViewText(R.id.label_income, label(locale, "income"))
        views.setTextViewText(R.id.label_balance, label(locale, "balance"))

        views.setTextViewText(R.id.value_expense, symbol + data.optString("monthExpense", "0.00"))
        views.setTextViewText(R.id.value_income, symbol + data.optString("monthIncome", "0.00"))

        val balance = data.optString("balance", "0.00")
        views.setTextViewText(R.id.value_balance, symbol + balance)
        val negative = balance.trimStart().startsWith("-")
        views.setTextColor(
            R.id.value_balance,
            context.getColor(
                if (negative) R.color.widget_balance_negative
                else R.color.widget_balance_positive
            )
        )

        val pct = if (data.isNull("budgetUsedPct")) null else data.optDouble("budgetUsedPct", -1.0)
        val budgetTotal = if (data.isNull("budgetTotal")) null else data.optString("budgetTotal")
        if (pct == null || pct < 0 || budgetTotal.isNullOrBlank()) {
            views.setViewVisibility(R.id.budget_container, android.view.View.GONE)
        } else {
            views.setViewVisibility(R.id.budget_container, android.view.View.VISIBLE)
            views.setProgressBar(R.id.budget_progress, 100, (pct * 100).toInt(), false)
            views.setTextViewText(
                R.id.budget_text,
                label(locale, "budget") + "  " + symbol + budgetTotal
            )
        }

        val updated = data.optString("updatedAt", "")
        views.setTextViewText(
            R.id.widget_updated,
            if (updated.isBlank()) "" else label(locale, "updated") + " " + updated
        )
    }

    private fun showPlaceholder(context: Context, views: RemoteViews) {
        views.setTextViewText(R.id.value_expense, "–")
        views.setTextViewText(R.id.value_income, "–")
        views.setTextViewText(R.id.value_balance, "–")
        views.setViewVisibility(R.id.budget_container, android.view.View.GONE)
        views.setTextViewText(R.id.widget_updated, "")
    }

    private fun bindTap(context: Context, views: RemoteViews) {
        val intent = Intent(context, MainActivity::class.java)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pi = PendingIntent.getActivity(context, 0, intent, flags)
        views.setOnClickPendingIntent(R.id.widget_root, pi)
    }

    private fun label(locale: String, key: String): String {
        val map = when (locale) {
            "zh" -> mapOf(
                "expense" to "支出", "income" to "收入", "balance" to "结余",
                "budget" to "预算", "updated" to "更新于"
            )
            "ja" -> mapOf(
                "expense" to "支出", "income" to "収入", "balance" to "残高",
                "budget" to "予算", "updated" to "更新"
            )
            else -> mapOf(
                "expense" to "Expense", "income" to "Income", "balance" to "Balance",
                "budget" to "Budget", "updated" to "Updated"
            )
        }
        return map[key] ?: key
    }
}
