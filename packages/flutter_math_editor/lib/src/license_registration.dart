/// Runtime registration of the third-party license for the bundled KaTeX
/// fonts.
///
/// The license text is not embedded in Dart source: it is read verbatim from
/// the `fonts/OFL.txt` asset declared in this package's `pubspec.yaml`, so the
/// distributed text can never drift from the file shipped with the fonts.
///
/// Registration is automatic and lazy: the first `RenderMathEditable` render
/// object (mounted by both `MathView` and `MathField`) registers the license,
/// and [registerKatexFontLicense] remains available for hosts that prefer to
/// register explicitly at startup. Either way the collector is added only
/// once, and the asset is read only when an application actually enumerates
/// the licenses.
library;

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:meta/meta.dart' show visibleForTesting;

/// The namespaced asset key of the verbatim SIL Open Font License text.
///
/// Assets declared by a package are automatically prefixed with
/// `packages/<package name>/`, so this is the key `rootBundle` expects even
/// when `flutter_math_editor` is consumed as a dependency.
const String katexFontLicenseAssetKey =
    'packages/flutter_math_editor/fonts/OFL.txt';

/// Whether the license collector has been added to [LicenseRegistry].
///
/// A one-time process-wide
/// flag is the only way to keep registration idempotent without enumerating
/// the registry, which would defeat laziness by reading the asset eagerly.
bool _katexFontLicenseRegistered = false;

/// Registers the bundled KaTeX fonts' SIL Open Font License with Flutter's
/// [LicenseRegistry].
///
/// Idempotent: only the first call (explicit or from the first mounted
/// `RenderMathEditable`) adds the collector, so `showLicensePage` lists the
/// license exactly once. The collector stays lazy: the asset is only read
/// when an application actually enumerates the licenses.
void registerKatexFontLicense() {
  if (_katexFontLicenseRegistered) return;
  _katexFontLicenseRegistered = true;
  LicenseRegistry.addLicense(() async* {
    final String licenseText = await rootBundle.loadString(
      katexFontLicenseAssetKey,
    );
    yield LicenseEntryWithLineBreaks(const <String>[
      'flutter_math_editor',
    ], licenseText);
  });
}

/// Clears the one-time registration flag so tests can register again from a
/// clean slate.
///
/// Pair with `LicenseRegistry.reset()` in test `setUp`: this helper resets
/// only the flag, not the registry's collectors.
@visibleForTesting
void resetKatexFontLicenseRegistrationForTesting() {
  _katexFontLicenseRegistered = false;
}
