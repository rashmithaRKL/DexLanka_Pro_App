import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../navigation/reveal.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../widgets/basics.dart';

void showApprovalSheet(BuildContext context, Approval approval, {bool startWithReject = false, Rect? origin}) =>
    showAtlasSheet<void>(
      context,
      origin: origin,
      builder: (_) => _ApprovalSheet(approval, startWithReject: startWithReject),
    );

/// Opens the oldest pending approval, or says that there is none.
void openNextApproval(BuildContext context, {Rect? origin}) {
  final app = context.readApp;
  if (app.pendingApprovals.isEmpty) {
    app.showToast('No approvals waiting', icon: AppIcons.taskAlt);
  } else {
    showApprovalSheet(context, app.pendingApprovals.first, origin: origin);
  }
}

class _ApprovalSheet extends StatefulWidget {
  const _ApprovalSheet(this.approval, {required this.startWithReject});

  final Approval approval;
  final bool startWithReject;

  @override
  State<_ApprovalSheet> createState() => _ApprovalSheetState();
}

class _ApprovalSheetState extends State<_ApprovalSheet> {
  static const _reasons = [
    'Price too high',
    'Not needed now',
    'Wrong supplier or customer',
    'Needs more detail',
  ];

  late bool _isReject = widget.startWithReject;
  String? _reason;
  bool _isBusy = false;
  Timer? _timer;

  bool get _canConfirm => !_isReject || _reason != null;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _confirm() {
    final app = context.readApp;
    final approval = widget.approval;
    if (!_canConfirm) {
      return app.showToast('Pick a reason so the requester knows what to change',
          icon: AppIcons.error, tone: Tone.danger);
    }
    setState(() => _isBusy = true);
    _timer = Timer(const Duration(milliseconds: 850), () {
      Navigator.of(context).pop();
      app
        ..resolveApproval(approval)
        ..showToast(
          _isReject
              ? '${approval.id} rejected · returned with reason'
              : '${approval.id} approved · ${approval.requestedBy.split(' · ').first} notified',
          icon: AppIcons.taskAlt,
          tone: _isReject ? Tone.warn : Tone.ok,
        );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final approval = widget.approval;
    return SheetBody(
      children: [
        Txt('${approval.kind} · ${approval.id}', size: 11, mono: true, weight: medium, color: c.text2),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Txt(approval.party, size: 18, weight: semi)),
            const SizedBox(width: 10),
            Txt(approval.amount, size: 17, weight: semi),
          ],
        ),
        const SizedBox(height: 8),
        Txt('${approval.what} · ${approval.requestedBy}', size: 13, height: 1.35, color: c.text2),
        const SizedBox(height: 14),
        SlidingTabs(
          labels: const ['Approve', 'Reject'],
          index: _isReject ? 1 : 0,
          onChanged: (i) {
            if (!_isBusy) setState(() => _isReject = i == 1);
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_isReject
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Txt('Reason · sent to the requester', size: 13, weight: semi),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final reason in _reasons)
                            ChoicePill(
                              label: reason,
                              height: 38,
                              isSelected: _reason == reason,
                              onTap: () => setState(() => _reason = reason),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 14),
        const IconLine(AppIcons.historyEdu, 'Logged to the audit trail with your name, time and device.'),
        const SizedBox(height: 12),
        AtlasButton(
          '${_isReject ? 'Reject' : 'Approve'} ${approval.id}',
          height: 52,
          isBusy: _isBusy,
          kind: !_canConfirm
              ? ButtonKind.disabled
              : _isReject
                  ? ButtonKind.danger
                  : ButtonKind.primary,
          onTap: _confirm,
        ),
      ],
    );
  }
}
