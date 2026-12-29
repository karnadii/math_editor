/// One canonical symbol registry behind classification, typed names,
/// Unicode aliases and the calculator layer.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void main() {
  final registry = MathSymbolRegistry.standard;

  group('canonical identities and aliases', () {
    test('relations resolve their LaTeX and Unicode aliases', () {
      for (final alias in <String>[r'\le', r'\leq', '≤']) {
        check(
          registry.canonicalize(alias),
          because: 'canonical for $alias',
        ).equals(r'\le');
        check(
          registry.classify(alias),
          because: 'kind for $alias',
        ).equals(SymbolKind.relation);
      }
      for (final alias in <String>[r'\ge', r'\geq', '≥']) {
        check(registry.canonicalize(alias)).equals(r'\ge');
      }
      for (final alias in <String>[r'\ne', r'\neq', '≠']) {
        check(registry.canonicalize(alias)).equals(r'\ne');
      }
    });

    test("the Unicode escapes are the seed", () {
      const expected = <String, String>{
        '~': r'\sim',
        '±': r'\pm',
        '≤': r'\le',
        '≥': r'\ge',
        '≠': r'\ne',
        '≈': r'\approx',
        '·': r'\cdot',
        '°': r'\degree',
        '→': r'\to',
        'π': r'\pi',
        '∞': r'\infty',
        '×': r'\times',
        '÷': r'\div',
        '−': '-',
      };
      for (final entry in expected.entries) {
        check(
          registry.canonicalize(entry.key),
          because: entry.key,
        ).equals(entry.value);
      }
    });

    test('degree keeps the editor canonical and the portable forms', () {
      // `\degree` is the editor's canonical typed identity
      // (KaTeX extension), while `^\circ` and a decoded `°` stay available
      // for hosts that need portable LaTeX. The codec preserves source
      // spelling; only typed input canonicalizes through the registry.
      check(registry.canonicalize('°')).equals(r'\degree');
      check(registry.typedName('degree')).equals(r'\degree');

      final unicode = LatexCodec.decode('90°');
      check(unicode.root.children.last).isA<SymbolNode>();
      check((unicode.root.children.last as SymbolNode).value).equals('°');
      check(LatexCodec.encode(unicode)).equals('90°');

      final portable = LatexCodec.decode(r'90^{\circ}');
      check(portable.root.children.last).isA<ScriptNode>();
      check(LatexCodec.encode(portable)).equals(r'90^{\circ}');
    });

    test('canonical values are their own identity', () {
      for (final value in <String>[
        r'\le',
        r'\ge',
        r'\ne',
        r'\sim',
        r'\pi',
        r'\infty',
        '+',
        '(',
        ')',
        ',',
      ]) {
        check(registry.canonicalize(value), because: value).equals(value);
      }
    });

    test('unknown values pass through and classify as variables', () {
      check(registry.canonicalize('hostName')).equals('hostName');
      check(registry.classify('hostName')).equals(SymbolKind.variable);
    });
  });

  group('categories, precedence and spoken keys', () {
    test('operators carry precedence and associativity', () {
      final plus = registry.lookup('+')!;
      check(plus.category).equals(MathSymbolCategory.operator);
      check(plus.precedence).equals(1);
      check(plus.associativity).equals(MathAssociativity.left);

      for (final value in <String>['-', r'\pm', r'\mp']) {
        final entry = registry.lookup(value)!;
        check(entry.precedence, because: value).equals(1);
        check(
          entry.associativity,
          because: value,
        ).equals(MathAssociativity.left);
      }

      for (final value in <String>['*', r'\times', r'\cdot', r'\div']) {
        final entry = registry.lookup(value)!;
        check(entry.precedence, because: value).equals(2);
        check(
          entry.associativity,
          because: value,
        ).equals(MathAssociativity.left);
      }

      final power = registry.lookup('^')!;
      check(power.precedence).equals(3);
      check(power.associativity).equals(MathAssociativity.right);
    });

    test('relations bind looser than arithmetic', () {
      for (final value in <String>[r'\le', r'\neq', r'\sim', '=']) {
        final entry = registry.lookup(value)!;
        check(
          entry.category,
          because: value,
        ).equals(MathSymbolCategory.relation);
        check(entry.precedence, because: value).equals(0);
      }
    });

    test('constants and functions have identities', () {
      final pi = registry.lookup(r'\pi')!;
      check(pi.category).equals(MathSymbolCategory.constant);
      check(pi.spokenKey).equals('pi');

      check(
        registry.lookup(r'\infty')!.category,
      ).equals(MathSymbolCategory.constant);
      check(
        registry.lookup(r'\sin')!.category,
      ).equals(MathSymbolCategory.function);
      check(registry.lookup(r'\sin')!.spokenKey).equals('sine');
    });

    test('aliases keep the semantic spoken key', () {
      check(registry.lookup(r'\ne')!.spokenKey).equals('not_equal');
      check(registry.lookup(r'\neq')!.spokenKey).equals('not_equal');
    });

    test('every entry has a semantic spoken key', () {
      for (final definition in registry.definitions) {
        check(
          definition.spokenKey,
          because: definition.canonicalLatex,
        ).isNotEmpty;
      }
    });

    test(
      'the decimal point and division slash carry calculator identities',
      () {
        final dot = registry.lookup('.')!;
        check(dot.kind).equals(SymbolKind.number);
        check(dot.category).equals(MathSymbolCategory.number);
        check(dot.spokenKey).equals('decimal_point');

        final slash = registry.lookup('/')!;
        check(slash.kind).equals(SymbolKind.operator);
        check(slash.category).equals(MathSymbolCategory.operator);
        check(slash.precedence).equals(2);
        check(slash.associativity).equals(MathAssociativity.left);
      },
    );

    test('delimiters and punctuation keep their kinds', () {
      check(registry.classify('(')).equals(SymbolKind.open);
      check(registry.classify(')')).equals(SymbolKind.close);
      check(registry.classify(',')).equals(SymbolKind.punctuation);
      check(
        registry.lookup(',')!.category,
      ).equals(MathSymbolCategory.punctuation);
    });
  });

  group('built-in functions and typed names', () {
    test('built-in names expose their canonical LaTeX', () {
      for (final name in <String>[
        'sin',
        'cos',
        'tan',
        'arcsin',
        'log',
        'ln',
        'exp',
      ]) {
        check(registry.typedName(name), because: name).equals('\\$name');
        check(
          registry.builtInFunctionNames.contains(name),
          because: name,
        ).isTrue;
      }
    });

    test('Greek names and constants convert to their canonical identity', () {
      check(registry.typedName('pi')).equals(r'\pi');
      check(registry.typedName('theta')).equals(r'\theta');
      check(registry.typedName('epsilon')).equals(r'\epsilon');
      check(registry.typedName('psi')).equals(r'\psi');
      check(registry.typedName('varpi')).equals(r'\varpi');
      check(registry.typedName('infinity')).equals(r'\infty');
    });

    test('uppercase Greek names convert when KaTeX spells them', () {
      for (final name in <String>[
        'Gamma',
        'Delta',
        'Theta',
        'Lambda',
        'Xi',
        'Pi',
        'Sigma',
        'Upsilon',
        'Phi',
        'Psi',
        'Omega',
      ]) {
        check(registry.typedName(name), because: name).equals('\\$name');
      }
      check(registry.typedName('Alpha')).isNull;
    });

    test('unknown typed names stay unresolved', () {
      check(registry.typedName('notasymbol')).isNull;
      check(registry.typedName('sinh')).equals(r'\sinh');
    });
  });

  group('classification is one table', () {
    test('every canonical identity round-trips through classify', () {
      for (final definition in registry.definitions) {
        check(
          registry.classify(definition.canonicalLatex),
          because: definition.canonicalLatex,
        ).equals(definition.kind);
      }
    });

    test('symbols typed from Unicode classify as their canonical alias', () {
      for (final entry in const <String, String>{
        '±': r'\pm',
        '≠': r'\ne',
        '≈': r'\approx',
        '→': r'\to',
        '∞': r'\infty',
      }.entries) {
        check(
          registry.classify(entry.key),
          because: entry.key,
        ).equals(registry.classify(entry.value));
      }
    });
  });

  group('host extension', () {
    test(
      'a host can add a constant or function without replacing the table',
      () {
        final extended = registry.extend(<MathSymbolDefinition>[
          MathSymbolDefinition(
            canonicalLatex: r'\foo',
            kind: SymbolKind.variable,
            category: MathSymbolCategory.function,
            typedNames: <String>['foo'],
            spokenKey: 'foo',
          ),
        ]);
        check(extended.typedName('foo')).equals(r'\foo');
        check(extended.classify(r'\foo')).equals(SymbolKind.variable);
        check(registry.typedName('foo')).isNull;
      },
    );

    test('a host can replace the table entirely', () {
      final custom = MathSymbolRegistry(<MathSymbolDefinition>[
        MathSymbolDefinition(
          canonicalLatex: 'x',
          kind: SymbolKind.variable,
          category: MathSymbolCategory.variable,
          spokenKey: 'x',
        ),
      ]);
      check(custom.classify('x')).equals(SymbolKind.variable);
      check(custom.classify('+')).equals(SymbolKind.variable);
      check(custom.typedName('x')).equals('x');
    });
  });
}
