import 'package:flutter_test/flutter_test.dart';
import 'package:morow/main.dart';

void main() {
  testWidgets('App renders map screen without crashing', (tester) async {
    await tester.pumpWidget(const MorowApp());
    expect(find.text('MOROW'), findsOneWidget);
  });
}
