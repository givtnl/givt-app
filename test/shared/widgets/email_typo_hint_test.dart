import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/l10n/arb/app_localizations.dart';
import 'package:givt_app/shared/design_system/components/input/fun_input.dart';
import 'package:givt_app/shared/design_system/components/input/input_form_field.dart';
import 'package:givt_app/utils/util.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'applies a suggestion, dismisses it, and still allows submit',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final changes = <String>[];
      String? submitted;

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              FunInput(
                controller: controller,
                hintText: 'E-mail address',
                showEmailTypoHint: true,
                onChanged: changes.add,
              ),
              TextButton(
                onPressed: () => submitted = controller.text,
                child: const Text('Continue'),
              ),
            ],
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'test@gnail.com');
      await tester.pump();

      expect(find.textContaining('Did you mean'), findsOneWidget);
      expect(find.textContaining('test@gmail.com'), findsOneWidget);

      await tester.tap(find.byKey(const Key('email-typo-suggestion')));
      await tester.pump();

      expect(controller.text, 'test@gmail.com');
      expect(changes.last, 'test@gmail.com');
      expect(find.textContaining('Did you mean'), findsNothing);

      await tester.enterText(find.byType(TextField), 'test@gmial.com');
      await tester.pump();
      expect(find.textContaining('Did you mean'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(submitted, 'test@gmial.com');
      expect(find.textContaining('Did you mean'), findsOneWidget);

      await tester.tap(find.byKey(const Key('email-typo-dismiss')));
      await tester.pump();

      expect(controller.text, 'test@gmial.com');
      expect(find.textContaining('Did you mean'), findsNothing);

      // Stays dismissed after blur for the same email.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(find.textContaining('Did you mean'), findsNothing);

      // Re-evaluates once the user edits to a different typo.
      await tester.enterText(find.byType(TextField), 'test@gnail.com');
      await tester.pump();
      expect(find.textContaining('test@gmail.com'), findsOneWidget);
    },
  );

  testWidgets('shows an unfinished prefix only after blur', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrap(
        FunInput(
          controller: controller,
          hintText: 'E-mail address',
          showEmailTypoHint: true,
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'test@gmail.co');
    await tester.pump();
    expect(find.textContaining('Did you mean'), findsNothing);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    expect(find.textContaining('test@gmail.com'), findsOneWidget);
  });

  testWidgets(
    'accepting a syntax fix updates form validation',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final formKey = GlobalKey<FormState>();

      await tester.pumpWidget(
        _wrap(
          Form(
            key: formKey,
            child: InputFormField(
              controller: controller,
              hintText: 'E-mail address',
              showEmailTypoHint: true,
              semanticsIdentifier: 'Email-Input',
              validator: (value) {
                if (value == null ||
                    value.isEmpty ||
                    !Util.emailRegEx.hasMatch(value)) {
                  return 'Invalid e-mail address';
                }
                return null;
              },
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'example@gmail..com');
      await tester.pump();
      expect(find.text('Invalid e-mail address'), findsOneWidget);
      expect(formKey.currentState!.validate(), isFalse);

      await tester.tap(find.byKey(const Key('email-typo-suggestion')));
      await tester.pump();

      expect(controller.text, 'example@gmail.com');
      expect(formKey.currentState!.validate(), isTrue);
      expect(find.text('Invalid e-mail address'), findsNothing);
    },
  );

  testWidgets('does not show a hint on read-only fields', (tester) async {
    final controller = TextEditingController(text: 'test@gnail.com');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrap(
        FunInput(
          controller: controller,
          hintText: 'E-mail address',
          readOnly: true,
          showEmailTypoHint: true,
        ),
      ),
    );

    expect(find.textContaining('Did you mean'), findsNothing);
  });
}

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}
