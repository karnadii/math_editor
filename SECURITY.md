# Security

Please report a vulnerability privately, not in a public issue: open the
[Security tab](https://github.com/karnadii/math_editor/security) and choose
**Report a vulnerability**. If that isn't available, open an issue that only
says you have a security report, and we will arrange a private channel.

Please include the package and its version, the LaTeX or the calls that cause
the problem, and what happens.

Fixes go to the latest version.

## What counts

- The LaTeX reader limits the length and nesting of its input. A way around
  these limits, a crash or a hang is in scope.
- `math_editor_core` and `flutter_math_editor` don't calculate anything. What an
  app does with an exported expression is up to the app.
- Please report problems in other packages, such as `math_expressions`, to their
  own projects.
