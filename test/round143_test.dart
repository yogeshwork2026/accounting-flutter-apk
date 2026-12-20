// Round 143: SmartVyapari name and icon. round 145: checked for whichever brand is set (lib/core/brand.dart).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/shell.dart';
import 'package:plywood_accounts/core/brand.dart';

void main() {
  testWidgets('Logo shows the brand logo', (t) async {
    await t.pumpWidget(const MaterialApp(home: Center(child: Logo(size: 40))));
    if (Brand.iconLogo) {
      final img = t.widget<Image>(find.byType(Image));
      expect((img.image as AssetImage).assetName, 'assets/icon/app_icon.png');
      expect(img.width, 40);
    } else {
      expect(find.byType(Image), findsNothing);
    }
  });

  test('app name is the brand name on Android, Windows and Linux', () {
    const n = Brand.name;
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), contains('android:label="@string/app_name"'));
    expect(File('android/app/src/main/res/values/strings.xml').readAsStringSync(), contains('<string name="app_name" translatable="false">$n</string>'));
    expect(File('windows/runner/main.cpp').readAsStringSync(), contains('L"$n"'));
    expect(File('windows/runner/Runner.rc').readAsStringSync(), contains('"ProductName", "$n"'));
    expect(File('linux/runner/my_application.cc').readAsStringSync(), contains('gtk_window_set_title(window, "$n")'));
    expect(File('lib/main.dart').readAsStringSync(), contains('title: Brand.name'));
  });
}
