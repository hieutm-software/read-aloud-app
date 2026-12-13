import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:read_aloud_app/main.dart';

void main() {
  testWidgets('ReadAloudApp renders control center and toggles', (tester) async {
    await tester.pumpWidget(const ReadAloudApp());
    await tester.pump();

    expect(find.text('VocaBook'), findsOneWidget);
    expect(find.text('Bật thanh nổi đọc truyện'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Tự động bấm nút Chương tiếp'),
      200,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Lọc ký hiệu đọc truyện'), findsOneWidget);
    expect(find.text('Tự động bấm nút Chương tiếp'), findsOneWidget);
  });
}
