import 'package:flutter/material.dart';
import '../../../widgets/basics.dart';
import '../../../theme/app_theme.dart';
import '../../core/api.dart';
import '../../core/language.dart';
import '../../core/components.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage(this.api, {super.key});
  final ErpApi api;
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final input = TextEditingController();
  late Future<Json> settings = widget.api.assistantSettings();
  final turns = <({String question, Json answer})>[];
  bool busy = false;
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> ask(String text) async {
    final question = text.trim();
    if (question.isEmpty || busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      input.text = question;
    });
    final recent = turns.take(3).toList().reversed;
    final history = <Json>[
      for (final turn in recent)
        {
          'question': turn.question,
          'answer': turn.answer
              .label('summary', '')
              .characters
              .take(700)
              .toString(),
        },
    ];
    try {
      final answer = await widget.api.ask(
        question,
        history,
        turns.firstOrNull?.answer['contextQuestion'],
      );
      if (!mounted) return;
      if (answer['summary'] is! String) throw invalidReply;
      input.clear();
      setState(() => turns.insert(0, (question: question, answer: answer)));
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Words('Ask DexLanka')),
    body: SafeArea(
      child: FutureBuilder<Json>(
        future: settings,
        builder: (_, response) {
          if (response.hasError) {
            return Center(
              child: RetryCard(
                message: response.error.toString(),
                retry: () => setState(() {
                  settings = widget.api.assistantSettings();
                }),
              ),
            );
          }
          if (!response.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (response.data!['enabled'] != true) {
            return const Center(
              child: Words('Ask ERP is disabled for this workspace.'),
            );
          }
          final options = turns.isEmpty ? response.data! : turns.first.answer;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Txt(
                      'Ask about your workspace',
                      weight: bold,
                      size: 21,
                    ),
                    const SizedBox(height: 6),
                    Txt(
                      'Answers come from Ask ERP with your current permissions. Questions do not post changes.',
                      color: context.colors.text2,
                    ),
                    if (response.data!['openRouter'] == true)
                      const Txt(
                        'This ERP may use an external model. Keep sensitive information out of questions.',
                      ),
                    const SizedBox(height: 12),
                    for (final turn in turns) ...[
                      DexCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Txt(
                              turn.question,
                              weight: semi,
                              color: context.colors.aiInk,
                            ),
                            const SizedBox(height: 10),
                            SelectableText(turn.answer.label('summary')),
                            for (final fact
                                in turn.answer['facts'] as List? ?? [])
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Words(
                                  '${fact["label"]}  ·  ${fact["value"]}',
                                ),
                              ),
                            if (turn.answer['explanation'] != null)
                              Words(turn.answer.label('explanation', '')),
                            for (final step
                                in turn.answer['steps'] as List? ?? [])
                              Words('• $step'),
                            if (turn.answer['notice'] != null)
                              Words(turn.answer.label('notice', '')),
                            if ((turn.answer['sources'] as List?)?.isNotEmpty ==
                                true)
                              ExpansionTile(
                                title: const Words('Sources'),
                                children: [
                                  for (final source in turn.answer['sources'])
                                    ListTile(
                                      title: Words(source['label']),
                                      subtitle: Words(source['path'] ?? ''),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    for (final suggestion
                        in (options['suggestions'] as List? ?? [])
                            .whereType<String>()
                            .take(5))
                      TextButton(
                        onPressed: busy ? null : () => ask(suggestion),
                        child: Words(suggestion),
                      ),
                  ],
                ),
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null) Txt(error!, color: context.colors.dangerInk),
              Padding(
                padding: const EdgeInsets.all(14),
                child: TextField(
                  controller: input,
                  enabled: !busy,
                  maxLength: 500,
                  maxLines: 3,
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: ask,
                  decoration: InputDecoration(
                    hintText: tr('Ask a question'),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: tr('Ask'),
                      icon: const Icon(Icons.send),
                      onPressed: busy ? null : () => ask(input.text),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
