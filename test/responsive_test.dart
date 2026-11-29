import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_app/ui/responsive.dart';

void main() {
  group('Responsive breakpoints and grid helpers', () {
    test('catalogColumns scales from phone to foldable and tablet', () {
      expect(Responsive.catalogColumns(390), 2);
      expect(Responsive.catalogColumns(599), 2);
      expect(Responsive.catalogColumns(600), 3);
      expect(Responsive.catalogColumns(839), 3);
      expect(Responsive.catalogColumns(840), 4);
      expect(Responsive.catalogColumns(1099), 4);
      expect(Responsive.catalogColumns(1100), 5);
    });

    test('statColumns and badgeColumns scale at medium and expanded widths', () {
      expect(Responsive.statColumns(400), 2);
      expect(Responsive.statColumns(700), 4);

      expect(Responsive.badgeColumns(400), 3);
      expect(Responsive.badgeColumns(700), 4);
      expect(Responsive.badgeColumns(900), 5);
    });

    test('bannerAdWidth clamps between 320 and 728', () {
      expect(Responsive.bannerAdWidth(280), 320);
      expect(Responsive.bannerAdWidth(390.8), 390);
      expect(Responsive.bannerAdWidth(1024), 728);
    });

    testWidgets('constrainSheet caps sheet width on wide screens', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1000, 800)),
            child: Scaffold(
              body: Responsive.constrainSheet(
                const SizedBox(width: double.infinity, height: 100),
              ),
            ),
          ),
        ),
      );

      final box = tester.renderObject<RenderBox>(find.byType(SizedBox));
      expect(box.size.width, Responsive.maxSheetWidth);
    });
  });
}
