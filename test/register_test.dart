import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewsmart_mobile/core/utils/validators.dart';
import 'package:sewsmart_mobile/modules/auth/screens/register_screen.dart';

void main() {
  test('a new password needs every kind of character', () {
    expect(Validators.passwordProblem('Aa@1'), contains('8 characters'));
    expect(Validators.passwordProblem('hina@1234'), contains('uppercase'));
    expect(Validators.passwordProblem('HINA@1234'), contains('lowercase'));
    expect(Validators.passwordProblem('Hina@hina'), contains('number'));
    expect(Validators.passwordProblem('Hina 1234'), contains('special'));
    expect(Validators.passwordProblem('Hina@1234'), isNull);
  });

  testWidgets('the sign-up form limits the phone and needs the city', (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));

    Finder field(String hint) =>
        find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);
    final phone = field('Phone number (e.g. 03001234567)');
    String phoneText() => tester.widget<TextField>(phone).controller!.text;

    await tester.enterText(phone, '+92 300 1234567');
    expect(phoneText(), '03001234567');
    await tester.enterText(phone, '0300-abc12345678999');
    expect(phoneText(), '03001234567');

    await tester.enterText(field('Full Name'), 'Hina Malik');
    await tester.enterText(field('Email address'), 'hina@example.com');
    await tester.enterText(field('Password'), 'hina1234');
    await tester.enterText(field('Confirm Password'), 'hina1234');

    Future<void> submit() async {
      await tester.tap(find.text('Register Account'));
      await tester.pump(const Duration(milliseconds: 300));
    }

    await submit();
    expect(find.text('Please fill in all required fields'), findsOneWidget);
    await tester.enterText(field('City'), 'Multan');
    await submit();
    expect(find.text('Password must have an uppercase letter'), findsOneWidget);
  });
}
