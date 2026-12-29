/// The template catalog is a pure value type over `MathTemplate`s.
///
/// It owns the shipped catalog, keeps ids unique, groups in first-appearance
/// order, searches label/group/keywords case-insensitively, and filters by a
/// host's construct policy by building each template with a scratch factory.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show renderToBox;
import 'package:math_editor_core/math_editor_core.dart';

void main() {
  final catalog = MathTemplateCatalog.standard;

  group('MathTemplateCatalog.standard', () {
    test('template ids are unique and non-empty', () {
      final ids = catalog.templates.map((template) => template.id).toList();
      check(ids, because: 'templates').isNotEmpty;
      check(ids.toSet().length, because: 'unique ids').equals(ids.length);
      check(ids.where((id) => id.isEmpty).toList()).isEmpty;
    });

    test('groups follow first appearance and cover every template', () {
      final groups = catalog.groups;
      check(groups).isNotEmpty;
      final firstSeen = <String>[];
      for (final template in catalog.templates) {
        if (!firstSeen.contains(template.group)) firstSeen.add(template.group);
      }
      check(groups).deepEquals(firstSeen);
      for (final template in catalog.templates) {
        check(groups).contains(template.group);
      }
    });

    test('byId finds a known template and returns null for unknown ids', () {
      check(catalog.byId('fraction')?.label).equals('Fraction');
      check(catalog.byId('no-such-template')).isNull;
    });

    test(
      'search is case-insensitive and matches label, group and keywords',
      () {
        check(
          catalog.search('FRAC').map((template) => template.id),
          because: 'label prefix',
        ).contains('fraction');
        check(
          catalog.search('roots').map((template) => template.group),
          because: 'group name',
        ).contains('Roots');
        check(
          catalog.search('integral').map((template) => template.id),
          because: 'label',
        ).contains('integral');
        check(
          catalog.search('matrix').map((template) => template.group),
          because: 'keyword or group',
        ).contains('Matrices');
        check(catalog.search('zzzz-nothing')).isEmpty;
      },
    );

    test('multi-term search requires every term', () {
      final matches = catalog.search('square root');
      check(matches.map((template) => template.id)).contains('sqrt');
      for (final template in matches) {
        final haystack = <String>[
          template.label,
          template.group,
          template.id,
          ...template.keywords,
        ].join(' ').toLowerCase();
        check(haystack, because: template.id).contains('square');
        check(haystack, because: template.id).contains('root');
      }
    });

    test('a blank query returns the whole catalog in order', () {
      final expected = catalog.templates
          .map((template) => template.id)
          .toList();
      check(catalog.search('   ').map((template) => template.id).toList())
          .deepEquals(expected);
    });
  });

  group('ranking', () {
    List<String> idsFor(String query) =>
        catalog.search(query).map((template) => template.id).toList();

    test('the thing itself comes before what only contains its name', () {
      check(idsFor('sin').take(3).toList())
          .deepEquals(<String>['sin', 'arcsin', 'sinh']);
      check(idsFor('pi').first).equals('pi');
      check(idsFor('and').first).equals('land');
      check(idsFor('log').first).equals('log');
      check(idsFor('sigma').take(2).toList())
          .deepEquals(<String>['sigma', 'Sigma']);
    });

    test('a part of an unrelated word is no match', () {
      check(idsFor('sin').contains('cos')).isFalse;
      check(idsFor('pi').contains('Gamma')).isFalse;
    });

    test('other names people use are found', () {
      for (final (query, id) in const <(String, String)>[
        ('average', 'mean'),
        ('asin', 'arcsin'),
        ('choose', 'nCr'),
        ('<=', 'le'),
        ('!=', 'ne'),
        ('->', 'to'),
        ('iff', 'Leftrightarrow'),
        ('gradient', 'nabla'),
        ('reals', 'ℝ'),
        ('differentiate', 'derivative'),
        ('exponent', 'superscript'),
        ('trigonometry', 'tan'),
      ]) {
        check(because: query, idsFor(query)).contains(id);
      }
    });

    test('capitals choose between a capital letter and a small one', () {
      for (final query in const <String>['Gamma', 'Ga', 'Delta', 'Omega']) {
        final first = idsFor(query).first;
        check(because: query, first).startsWith(query);
      }
      check(idsFor('gamma').first).equals('gamma');
      check(idsFor('SIN').first).equals('sin');
    });

    test('signs, sizes and LaTeX names find what they stand for', () {
      for (final (query, id) in const <(String, String)>[
        ('^', 'superscript'),
        ('_', 'subscript'),
        ('/', 'fraction'),
        ('!', 'factorial'),
        ('(', 'parentheses'),
        ('×', 'times'),
        ('2x2', 'pmatrix'),
        ('2×2', 'pmatrix'),
        (r'\Gamma', 'Gamma'),
        (r'\alpha', 'alpha'),
      ]) {
        check(because: query, idsFor(query)).contains(id);
      }
      check(idsFor(r'\alpha').first).equals('alpha');
      check(idsFor(r'\').length).equals(catalog.templates.length);
    });
  });

  group('construct-policy filtering', () {
    test('MathConstructPolicy.all keeps every template', () {
      final available = catalog.availableUnder(MathConstructPolicy.all);
      check(
        available.map((template) => template.id).toList(),
        because: 'all templates under the permissive policy',
      ).deepEquals(catalog.templates.map((template) => template.id).toList());
    });

    test('the calculator policy hides text and general matrices', () {
      final ids = catalog
          .availableUnder(MathConstructPolicy.calculator)
          .map((template) => template.id)
          .toList();
      check(ids.contains('text'), because: 'text templates').isFalse;
      check(ids.contains('pmatrix'), because: 'general matrices').isFalse;
      check(ids.contains('cases'), because: 'piecewise cases stay').isTrue;
      check(ids.contains('fraction'), because: 'ordinary templates').isTrue;
      check(ids.contains('sqrt')).isTrue;
    });
  });

  group('template shape', () {
    test('every standard template builds a node and a renderable preview', () {
      final nodes = MathNodeFactory(SequentialIdGenerator());
      for (final template in catalog.templates) {
        final node = template.build(nodes);
        check(node, because: template.id).isA<MathNode>();
        if (node.slots.isNotEmpty) {
          check(
            template.slotIndex >= 0 && template.slotIndex < node.slots.length,
            because:
                '${template.id} slot index ${template.slotIndex} is '
                'inside ${node.slots.length} slots',
          ).isTrue;
        }
        check(
          () => renderToBox(template.previewLatex),
          because: '${template.id} preview is valid KaTeX',
        ).returnsNormally();
      }
    });

    test('the catalog list cannot be mutated', () {
      // A catalog keeps its own unmodifiable list; a picker cannot mutate the
      // shipped templates by accident.
      final shipped = MathTemplateCatalog.standard;
      check(
        () => shipped.templates.add(shipped.templates.first),
        because: 'templates is unmodifiable',
      ).throws<UnsupportedError>();
    });
  });
}
