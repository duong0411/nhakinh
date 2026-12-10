import 'package:flutter_test/flutter_test.dart';
import 'package:nhakinh/main.dart';

void main() {
  testWidgets('app boots', (tester) async {
    await tester.pumpWidget(const NhaKinhApp());
    expect(find.byType(NhaKinhApp), findsOneWidget);
  });
}
