import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nhakinh/features/auth/login_screen.dart';
import 'package:nhakinh/main.dart';

void main() {
  testWidgets('app boots', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const NhaKinhApp());
    expect(find.byType(NhaKinhApp), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
