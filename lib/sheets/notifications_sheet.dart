import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../navigation/reveal.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../widgets/basics.dart';
import 'ask_atlas_sheet.dart';

void showNotificationsSheet(BuildContext context) => showAtlasSheet<void>(
      context,
      builder: (_) => SheetBody(
        children: [
          const Txt('Notifications', size: 18, weight: semi),
          const SizedBox(height: 6),
          DividedColumn(
            children: [
              for (final notification in notifications)
                _NotificationRow(
                  notification,
                  // Uses the page's context, because the sheet closes first.
                  onTap: () => _open(context, notification),
                ),
            ],
          ),
        ],
      ),
    );

void _open(BuildContext context, AtlasNotification notification) {
  if (notification.productId != null) {
    context.nav.openProduct(notification.productId!, site: Site.dallas);
  } else if (notification.topic != null) {
    Navigator.of(context, rootNavigator: true).pop();
    showAskAtlas(context, topic: notification.topic);
  } else {
    context.readApp.showToast('Marked as read', icon: AppIcons.doneAll);
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow(this.notification, {required this.onTap});

  final AtlasNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tap(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(notification.icon, tone: notification.tone),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt.eyebrow(notification.priority, size: 10, color: c.inkOf(notification.tone)),
                  const SizedBox(height: 2),
                  Txt(notification.title, size: 13.5, weight: semi, height: 1.3),
                  const SizedBox(height: 2),
                  Txt(notification.subtitle, size: 11.5, color: c.text2),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
