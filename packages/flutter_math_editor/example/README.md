# Math editor example

An app to try `flutter_math_editor`: one large field with sample formulas and
evaluation, a list of three expressions that share the keyboard, and a field for
numbers only. The switches at the end of the page turn on the keyboard's
pointing stick and its radial menu, or hand the typing to the phone's own
keyboard.

```sh
flutter run
```

The integration tests drive the same app:

```sh
flutter test integration_test/app_test.dart -d macos   # or linux, or a phone
```

For Chrome, start `chromedriver --port=4444` and run:

```sh
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/app_test.dart -d chrome --headless
```
