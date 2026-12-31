import 'package:flutter/material.dart';

import 'phrases.dart';

const languages = {'en': 'English', 'si': 'සිංහල', 'ta': 'தமிழ்'};

/// The chosen language. The app rebuilds from its root when it changes.
String language = 'en';

/// Screens keep English wording and translate it when it is shown. Records from
/// the ERP, and wording without a translation, stay as they are.
String tr(String text) {
  if (language == 'en' || text.isEmpty) return text;
  return text.splitMapJoin(
    RegExp(r'\s*·\s*|\n+'),
    onNonMatch: (part) => _find(part) ?? part,
  );
}

String? _pick(String key) => switch (phrases[key]) {
  null => null,
  final found => language == 'si' ? found.$1 : found.$2,
};

String? _find(String text) {
  final exact = _pick(text) ?? _pick(text.replaceAll('_', ' '));
  if (exact != null || text.length > 120) return exact;
  for (final (pattern, key) in _patterns) {
    final match = pattern.firstMatch(text);
    if (match == null) continue;
    var out = _pick(key)!;
    for (var i = 1; i <= match.groupCount; i++) {
      final value = match[i]!;
      final inner =
          _pick(value) ??
          _pick('${value[0].toUpperCase()}${value.substring(1)}');
      out = out.replaceAll('{${i - 1}}', inner ?? value);
    }
    return out;
  }
  return null;
}

/// Wording around a value. One that starts with the value only accepts a number or
/// code there, so that a product called "Ready to eat" is left alone.
final _patterns = [
  for (final key in phrases.keys)
    if (key.contains('{0}'))
      (
        RegExp(
          '^${RegExp.escape(key).replaceAll(r'\{', '{').replaceAll(r'\}', '}').replaceAll(RegExp(r'\{\d\}'), key.startsWith('{') ? r'([^\s\d]*\d\S*(?: \S{1,6})?)' : '(.+)')}\$',
        ),
        key,
      ),
];

/// Text in the chosen language.
class Words extends StatelessWidget {
  const Words(this.text, {super.key, this.style, this.overflow});
  final String text;
  final TextStyle? style;
  final TextOverflow? overflow;
  @override
  Widget build(BuildContext context) =>
      Text(tr(text), style: style, overflow: overflow);
}

class LanguagePicker extends StatelessWidget {
  const LanguagePicker(this.change, {super.key});
  final ValueChanged<String> change;
  @override
  Widget build(BuildContext context) => DropdownButton<String>(
    value: language,
    items: [
      for (final entry in languages.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (value) {
      if (value != null && value != language) change(value);
    },
  );
}
