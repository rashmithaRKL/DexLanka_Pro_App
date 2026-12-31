import 'dart:async';

import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../navigation/reveal.dart';
import '../state/app_state.dart';
import '../state/transfer.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../widgets/basics.dart';
import '../widgets/effects.dart';

/// Assistant sheet. The answers are scripted demo data, matched by keyword.
void showAskAtlas(BuildContext context, {AiTopic? topic, Rect? origin}) =>
    showAtlasSheet<void>(context, origin: origin, heightFactor: 0.88, builder: (_) => _AskAtlasSheet(topic: topic));

/// Finds the scripted answer for a typed question.
AiTopic? topicForQuestion(String question) {
  final text = question.toLowerCase();
  if (RegExp('delete|remove|erase').hasMatch(text)) return AiTopic.deletion;
  if (RegExp('run out|stock|14 days|forecast').hasMatch(text)) return AiTopic.stock;
  if (RegExp('margin|profit|gross').hasMatch(text)) return AiTopic.margin;
  if (RegExp('branch|compare|store|location').hasMatch(text)) return AiTopic.branches;
  return null;
}

class _AskAtlasSheet extends StatefulWidget {
  const _AskAtlasSheet({this.topic});

  final AiTopic? topic;

  @override
  State<_AskAtlasSheet> createState() => _AskAtlasSheetState();
}

class _AskAtlasSheetState extends State<_AskAtlasSheet> {
  static const _stageCount = 4;

  final _input = TextEditingController();
  AiAnswer? _answer;
  String _question = '';

  /// Number of finished steps. The answer shows after the last one.
  int _stage = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.topic != null) _run(widget.topic!);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _run(AiTopic topic, {String? question}) {
    _timer?.cancel();
    _answer = aiAnswers.firstWhere((answer) => answer.topic == topic);
    _question = question ?? _answer!.question;
    _stage = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 480), (timer) {
      setState(() => _stage++);
      if (_stage >= _stageCount) timer.cancel();
    });
  }

  void _send() {
    final question = _input.text.trim();
    if (question.isEmpty) return;
    final topic = topicForQuestion(question);
    if (topic == null) {
      return context.readApp.showToast('This prototype answers stock, margin, branch and policy questions',
          icon: AppIcons.info, tone: Tone.ai);
    }
    _input.clear();
    FocusScope.of(context).unfocus();
    setState(() => _run(topic, question: question));
  }

  void _reset() {
    _timer?.cancel();
    setState(() => _answer = null);
  }

  void _act(AiAction action) {
    final nav = context.nav;
    final app = context.readApp;
    Navigator.of(context).pop();
    switch (action) {
      case AiAction.draftTransfer:
        nav.openTransfer(Transfer(isDraftedByAi: true, items: [TransferItem(productById('esp'), 400)]));
      case AiAction.draftPriceUpdate:
        app.showToast('Draft price list PL-2026-12 created · it applies only after approval',
            icon: AppIcons.editNote, tone: Tone.ai);
      case AiAction.openInsights:
        nav.goToTab(AppTab.insights);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final company = context.app.company;
    final answer = _answer;
    return Column(
      children: [
        const SheetHandle(),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
          child: Row(
            children: [
              IconTile(AppIcons.autoAwesome,
                  size: 34, iconSize: 20, filled: true, background: c.ai, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Txt('Ask Atlas', size: 16, weight: semi),
                    Txt('${company.isGroup ? 'Atlas Holdings · all companies' : company.label} · Owner',
                        size: 11.5, color: c.text2, maxLines: 1),
                  ],
                ),
              ),
              _headerButton(AppIcons.editSquare, 'New question', _reset),
              _headerButton(AppIcons.close, 'Close', () => Navigator.of(context).maybePop()),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: answer == null ? _suggestions() : _conversation(answer),
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: c.subtle, borderRadius: BorderRadius.circular(12)),
                  child: TextField(
                    controller: _input,
                    onSubmitted: (_) => _send(),
                    textInputAction: TextInputAction.send,
                    style: Txt.style(context, size: 14.5, color: c.text),
                    decoration: InputDecoration.collapsed(
                      hintText: 'Ask about stock, sales, margins…',
                      hintStyle: Txt.style(context, size: 14.5, color: c.text3),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tap(
                label: 'Send',
                onTap: _send,
                child: IconTile(AppIcons.arrowUpward,
                    size: 44, iconSize: 22, radius: 12, background: c.ai, color: Colors.white),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _headerButton(IconData icon, String label, VoidCallback onTap) => Tap(
        label: label,
        onTap: onTap,
        child: SizedBox.square(dimension: 40, child: Icon(icon, size: 22, color: context.colors.text2)),
      );

  Widget _suggestions() {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Txt(
          'I answer from your ledgers and stock records — every figure links to its source. I can draft actions; only you can confirm them.',
          height: 1.5,
          color: c.text2,
        ),
        for (final suggestion in aiAnswers)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Tap(
              onTap: () => setState(() => _run(suggestion.topic)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
                child: IconLine(AppIcons.northEast, suggestion.question,
                    size: 14, weight: medium, color: c.text, iconColor: c.aiInk),
              ),
            ),
          ),
      ],
    );
  }

  Widget _conversation(AiAnswer answer) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FractionallySizedBox(
            widthFactor: 0.82,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: c.ink,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(16),
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(4),
                  ),
                ),
                child: Txt(_question, height: 1.4, color: c.onInk),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final (i, step) in answer.steps.indexed) _step(answer, i, step),
        if (_stage >= _stageCount) ...[const SizedBox(height: 8), Appear(child: _answerCard(answer))],
      ],
    );
  }

  Widget _step(AiAnswer answer, int index, String text) {
    final c = context.colors;
    final isDone = _stage > index;
    final isRunning = _stage == index;
    final isBlocked = answer.isBlocked && index == answer.steps.length - 1;
    final color = !isDone ? c.text3 : (isBlocked ? c.dangerInk : c.okInk);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          if (isDone)
            Icon(isBlocked ? AppIcons.block : AppIcons.checkCircle, size: 17, color: color)
          else if (isRunning)
            Spinner(size: 17, color: color)
          else
            Icon(AppIcons.radioButtonUnchecked, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(child: Txt(text, size: 12.5, color: color)),
        ],
      ),
    );
  }

  Widget _answerCard(AiAnswer answer) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Txt(answer.answer, height: 1.55),
              if (answer.rows.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
                  child: DividedColumn(
                    children: [
                      for (final row in answer.rows)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            children: [
                              Expanded(child: Txt(row.label, size: 12.5, weight: semi)),
                              const SizedBox(width: 10),
                              Txt(row.detail, size: 12.5, color: c.text2),
                              const SizedBox(width: 10),
                              ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 60),
                                child: Txt(row.value,
                                    size: 12.5,
                                    weight: semi,
                                    align: TextAlign.right,
                                    color: row.isNegative ? c.dangerInk : c.text),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final source in answer.sources)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: c.bg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.line),
                      ),
                      child: Txt(source, size: 11.5),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(height: 1, color: c.line),
              const SizedBox(height: 8),
              Txt('Confidence: ${answer.confidence} · data as of 6:45 AM', size: 11.5, color: c.text2),
            ],
          ),
        ),
        if (answer.proposal != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.aiTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.ai),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Txt('Proposed: ${answer.proposal}', size: 13, weight: semi, color: c.aiInk),
                const SizedBox(height: 6),
                Txt('Nothing changes until you review and confirm.', size: 12, color: c.text2),
                const SizedBox(height: 10),
                Tap(
                  onTap: () => _act(answer.action!),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(color: c.ai, borderRadius: BorderRadius.circular(10)),
                    child: Txt(answer.action == AiAction.openInsights ? 'Open' : 'Review draft',
                        size: 13, weight: semi, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
