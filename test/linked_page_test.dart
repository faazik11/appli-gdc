import 'dart:typed_data';

import 'package:appli_gdc/widgets/linked_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// PNG 1x1 transparent
final _png = Uint8List.fromList([
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, //
  137, 0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78, 68, //
  174, 66, 96, 130,
]);

void main() {
  testWidgets('toucher un titre du sommaire mène à la page du chant', (tester) async {
    int? target;
    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 400,
        height: 800,
        child: LinkedPage(
          image: _png,
          ratio: 2,
          links: const [
            (page: 0, x: 0.1, y: 0.2, w: 0.8, h: 0.1, target: 5),
            (page: 0, x: 0.1, y: 0.5, w: 0.8, h: 0.1, target: 9),
          ],
          onLink: (p) => target = p,
        ),
      ),
    ));
    final box = tester.getRect(find.byType(AspectRatio));
    await tester.tapAt(box.topLeft + Offset(box.width / 2, box.height * 0.55));
    expect(target, 9);
    await tester.tapAt(box.topLeft + Offset(box.width / 2, box.height * 0.25));
    expect(target, 5);
    target = null;
    await tester.tapAt(box.topLeft + Offset(box.width / 2, box.height * 0.9));
    expect(target, isNull);
  });
}
