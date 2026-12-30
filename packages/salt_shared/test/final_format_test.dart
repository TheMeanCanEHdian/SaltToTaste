/// The door of `RecipeYamlCodec.decode` over every file of the extraction's
/// final format: `SALT_FINAL_DIR` holds the five source folders of
/// 2026-12-29, each with `recipes/`; skipped when it is absent (as on CI). The
/// rules are the comments of the codec's functions, their single cases are in
/// `final_format_door_test.dart`.
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const _sources = ['nyt', 'dp', 'wfd', 'atk', 'chefsteps'];

/// One file: its plain YAML, and what the door made of it.
class _Doc {
  _Doc(this.source, File file) : name = file.uri.pathSegments.last {
    final text = file.readAsStringSync();
    yaml = yamlToPlain(loadYaml(text))! as Map<String, Object?>;
    try {
      recipe = RecipeYamlCodec.decode(text).recipe;
    } on FormatException catch (error) {
      refusal = error;
    }
  }

  final String source;
  final String name;
  late final Map<String, Object?> yaml;
  Recipe? recipe;
  FormatException? refusal;
}

final _mark = RegExp(r' ?\[[\^@][0-9]+\]');
final _opens = RegExp(r'^[(\p{L}]', unicode: true);

/// Walks the model's own map beside the file's: every key the model holds must
/// be the file's value, but for the differences named in [_value] and [_map],
/// each of which is counted.
class _Comparison {
  final counts = <String, int>{};
  final faults = <String>[];

  void _count(String what, [int by = 1]) =>
      counts[what] = (counts[what] ?? 0) + by;

  void _map(Map<String, Object?> file, Map<String, Object?> model, String at) {
    for (final MapEntry(:key, value: held) in model.entries) {
      Object? own = file[key];
      switch (key) {
        case 'schema_version':
          own = 2;
        case 'hero' || 'image' when own is Map:
          _count(key == 'hero' ? 'main pictures' : 'technique pictures');
          own = own['path'];
        case 'prep_notes' when own == null:
          own = _note(file['callouts']);
          if (own != null) {
            _count(at.isEmpty ? 'recipe notes' : 'section notes');
          }
        case 'raw' when file['footnote_numbers'] != null:
          _count('circled digits');
          own = '$own'.split(RegExp(' ?[①②③④⑤⑥⑦⑧⑨⑩]')).join();
        case 'amounts':
          final amounts = own! as List;
          final whole = [
            for (final a in amounts.cast<Map<String, Object?>>())
              if (a['plus'] == null) a,
          ];
          if (whole.length != amounts.length) _count('lines with `plus`');
          own = whole;
        case 'steps' when own != null:
          final entries = (own as List).cast<Map<String, Object?>>();
          final printed = [
            for (final s in entries)
              if (!_wordless(s)) s,
          ];
          final headings = printed.where((s) => s['text'] == '').length;
          if (headings > 0) _count('heading-only steps', headings);
          if (printed.length != entries.length) {
            _count('steps left out', entries.length - printed.length);
            own = [
              for (final (i, s) in printed.indexed) {...s, 'number': i + 1},
            ];
          }
          own = _underHeadings(own.cast());
        case 'prep' || 'cook' when file['${key}Time'] != null:
          final minutes = file['${key}Time']! as int;
          if (own == null && minutes > 0) {
            _count('$key minutes');
            own = minutes;
          }
        case 'quantity' when own == null:
          _count('null quantities');
          own = '';
        case 'serves' when own == null && held != null:
          // Not the door's: `_deriveServes`, as for an old document.
          _count('serves read from the text');
          own = parseServings(file['servings'] as String?)?.toMap();
      }
      _value(own, held, '$at.$key');
    }
  }

  void _value(Object? own, Object? held, String at) {
    if (held is Map<String, Object?> && own is Map<String, Object?>?) {
      _map(own ?? const {}, held, at);
    } else if (held is List && own is List && held.length == own.length) {
      for (var i = 0; i < held.length; i++) {
        _value(own[i], held[i], '$at[$i]');
      }
    } else if (own is String) {
      final parts = own.split(_mark);
      if (parts.length > 1) {
        _count('marks', parts.length - 1);
        own = parts
            .reduce((a, b) => _opens.hasMatch(b) ? '$a $b' : '$a$b')
            .trim();
      }
      if (held != own) faults.add('$at: "$held" for "$own"');
      if (held is String && held.contains(_mark)) faults.add('$at: a mark');
    } else if (own == null) {
      // A key the file does not write is the model's own default.
      if (held != null && held != false && !(held is List && held.isEmpty)) {
        faults.add('$at: $held for nothing');
      }
    } else if (held != own) {
      faults.add('$at: $held for $own');
    }
  }

  /// The steps with the heading of each run as the label of its first step,
  /// where that has none.
  List<Map<String, Object?>> _underHeadings(List<Map<String, Object?>> steps) {
    final out = <Map<String, Object?>>[];
    Object? above;
    for (final s in steps) {
      final opens = s['heading'] != above && (s['heading'] ?? '') != '';
      above = s['heading'];
      if (opens) {
        _count(s['label'] == null ? 'run headings' : 'run headings lost');
      }
      out.add(opens ? {...s, 'label': s['label'] ?? above} : s);
    }
    return out;
  }

  /// Entries 3 ("Step 3") and 40 of the French Country Bread, and an entry
  /// with no heading at all.
  static bool _wordless(Map<String, Object?> step) =>
      step['kind'] != null &&
      step['text'] == '' &&
      (step['label'] == null ||
          RegExp(r'^Step [0-9]+$').hasMatch('${step['label']}'));

  static String? _note(Object? callouts) {
    final notes = <String>[];
    for (final c
        in (callouts as List? ?? const []).cast<Map<String, Object?>>()) {
      if (c['role'] == null) continue;
      final heading = [?c['label'], ?c['lead']].join(' ');
      notes.add(switch (heading) {
        '' => '${c['text']}',
        _ when '.?!…:'.contains(heading[heading.length - 1]) =>
          '$heading ${c['text']}',
        _ => '$heading: ${c['text']}',
      });
    }
    return notes.isEmpty ? null : notes.join('\n\n');
  }
}

void main() {
  final root = Platform.environment['SALT_FINAL_DIR'];
  if (root == null || !Directory(root).existsSync()) {
    test(
      'final-format tests (skipped: folder absent)',
      () {},
      skip: 'final-format folders not present; set SALT_FINAL_DIR',
    );
    return;
  }

  late final List<_Doc> docs;
  setUpAll(() {
    docs = [
      for (final source in _sources)
        for (final file in Directory(
          '$root/$source/recipes',
        ).listSync().whereType<File>())
          if (file.path.endsWith('.yaml')) _Doc(source, file),
    ];
  });

  test('the guides are refused, every other file decodes', () {
    final files = <String, int>{};
    final guides = <String, int>{};
    for (final doc in docs) {
      files.update(doc.source, (n) => n + 1, ifAbsent: () => 1);
      final guide = doc.yaml['kind'] == 'guide';
      if (guide) guides.update(doc.source, (n) => n + 1, ifAbsent: () => 1);
      expect(
        doc.refusal,
        guide ? isA<GuideDocumentException>() : isNull,
        reason: '${doc.source}/${doc.name}',
      );
    }
    expect(files, {
      'nyt': 1998,
      'dp': 107,
      'wfd': 115,
      'atk': 1207,
      'chefsteps': 1336,
    });
    expect(guides, {'dp': 2, 'wfd': 13, 'chefsteps': 13});
  });

  test('decode, encode, decode is equal', () {
    final moved = [
      for (final doc in docs)
        if (doc.recipe case final recipe?)
          if (RecipeYamlCodec.decode(RecipeYamlCodec.encode(recipe)).recipe !=
              recipe)
            '${doc.source}/${doc.name}',
    ];
    expect(moved, isEmpty);
  });

  test('ChefSteps: every step has a heading or a text, and they count 1, 2, 3 '
      'with no gap', () {
    final headingOnly = <String>{};
    final leftOut = <String>{};
    final kinds = <Object?, int>{};
    for (final doc in docs.where((d) => d.source == 'chefsteps')) {
      final steps = doc.recipe?.steps;
      if (steps == null) continue;
      expect(steps, isNotEmpty, reason: doc.name);
      expect(
        [for (final s in steps) s.number],
        [for (var i = 1; i <= steps.length; i++) i],
        reason: doc.name,
      );
      final entries = (doc.yaml['steps']! as List).cast<Map<String, Object?>>();
      if (steps.length < entries.length) leftOut.add(doc.name);
      for (final step in steps) {
        if (step.text.isNotEmpty) continue;
        expect(step.label, isNotEmpty, reason: doc.name);
        headingOnly.add(doc.name);
      }
      for (final e in entries) {
        if (e['text'] == '' && !_Comparison._wordless(e)) {
          kinds.update(e['kind'], (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    expect(headingOnly, hasLength(319));
    expect(leftOut, hasLength(194));
    expect(kinds, {'step': 184, 'unnumbered': 291, 'tip': 55});
  });

  test('what the model holds is the file, but for the named differences', () {
    final counts = <String, Map<String, int>>{};
    final faults = <String>[];
    for (final source in _sources) {
      final comparison = _Comparison();
      for (final doc in docs.where((d) => d.source == source)) {
        final recipe = doc.recipe;
        if (recipe == null) continue;
        final before = comparison.faults.length;
        comparison._map(doc.yaml, recipe.toMap(), '');
        faults.addAll([
          for (final fault in comparison.faults.skip(before))
            '$source/${doc.name} $fault',
        ]);
      }
      counts[source] = comparison.counts;
    }
    expect(
      faults.take(20),
      isEmpty,
      reason: '${faults.length} fault(s), the first 20 printed',
    );
    expect(counts, {
      'nyt': {
        'main pictures': 1998,
        'recipe notes': 16,
        'marks': 1566,
        'lines with `plus`': 7,
        'null quantities': 220,
        'run headings': 317,
        'prep minutes': 1968,
        'cook minutes': 1958,
        'serves read from the text': 1,
      },
      'dp': {
        'main pictures': 101,
        'recipe notes': 104,
        'section notes': 2,
        'marks': 195,
        'lines with `plus`': 3,
        'circled digits': 104,
        'null quantities': 24,
      },
      'wfd': {
        'main pictures': 96,
        'recipe notes': 102,
        'section notes': 2,
        'marks': 156,
        'null quantities': 33,
        'run headings lost': 8,
      },
      'atk': {
        'main pictures': 567,
        'technique pictures': 686,
        'recipe notes': 1189,
        'section notes': 265,
        'marks': 126,
        'lines with `plus`': 9,
        'null quantities': 178,
        'run headings': 1,
        'run headings lost': 2,
        'serves read from the text': 1,
      },
      'chefsteps': {
        'main pictures': 1323,
        'recipe notes': 620,
        'marks': 4657,
        'heading-only steps': 530,
        'steps left out': 479,
        'serves read from the text': 7,
      },
    });
  });
}
