import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/notification_service.dart';
import '../../l10n/l10n.dart';
import '../../state/reminder_providers.dart';

/// 记账提醒设置页（v4.1 F3）：开关 + 提醒时间。
class ReminderPage extends ConsumerWidget {
  const ReminderPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final enabled = ref.watch(reminderEnabledProvider);
    final time = ref.watch(reminderTimeProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.reminderTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.reminderEnable),
            value: enabled,
            onChanged: (value) async {
              if (value) {
                // 打开开关时才请求通知权限
                final granted =
                    await NotificationService.instance.requestPermission();
                if (!granted) return;
              }
              await ref.read(reminderEnabledProvider.notifier).set(value);
              if (context.mounted) await _reschedule(ref, context.l10n);
            },
          ),
          const Divider(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: enabled,
            title: Text(l10n.reminderTimeLabel),
            trailing: Text(
              _formatTime(context, time),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.access_time, size: 18),
            label: Text(l10n.reminderPickTime),
            onPressed: enabled
                ? () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime:
                          TimeOfDay(hour: time.hour, minute: time.minute),
                    );
                    if (picked == null) return;
                    await ref
                        .read(reminderTimeProvider.notifier)
                        .set(ReminderTime(picked.hour, picked.minute));
                    if (context.mounted) {
                      await _reschedule(ref, context.l10n);
                    }
                  }
                : null,
          ),
        ],
      ),
    );
  }

  String _formatTime(BuildContext context, ReminderTime time) {
    final tod = TimeOfDay(hour: time.hour, minute: time.minute);
    return tod.format(context);
  }

  /// 按当前设置重新调度下一次提醒。
  Future<void> _reschedule(
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    final enabled = ref.read(reminderEnabledProvider);
    final t = ref.read(reminderTimeProvider);
    final booked = ref.read(todayBookedProvider);
    await NotificationService.instance.reschedule(
      enabled: enabled,
      hour: t.hour,
      minute: t.minute,
      alreadyBookedToday: booked,
      title: l10n.reminderNotificationTitle,
      body: l10n.reminderNotificationBody,
    );
  }
}
