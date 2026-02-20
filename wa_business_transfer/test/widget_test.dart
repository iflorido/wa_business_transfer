// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:wa_transfer/main.dart';

void main() {
  testWidgets('App smoke test — pantalla de inicio visible',
      (WidgetTester tester) async {
    await tester.pumpWidget(const WATransferApp());

    // La pantalla de inicio debe mostrar los botones principales
    expect(find.text('Enviar'), findsOneWidget);
    expect(find.text('Recibir'), findsOneWidget);
  });
}
