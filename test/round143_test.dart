// Round 143: SmartVyapari name and icon.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/shell.dart';

void main() {
  testWidgets('Logo shows the SmartVyapari icon', (t) async {
    await t.pumpWidget(const MaterialApp(home: Center(child: Logo(size: 40))));
    final img = t.widget<Image>(find.byType(Image));
    expect((img.image as AssetImage).assetName, 'assets/icon/app_icon.png');
    expect(img.width, 40);
  });

  test('app name is SmartVyapari on Android, Windows and Linux', () {
    // round 144: the label is the app_name string (SmartVyapari)
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), contains('android:label="@string/app_name"'));
    expect(File('android/app/src/main/res/values/strings.xml').readAsStringSync(), contains('<string name="app_name" translatable="false">SmartVyapari</string>'));
    expect(File('windows/runner/main.cpp').readAsStringSync(), contains('L"SmartVyapari"'));
    expect(File('windows/runner/Runner.rc').readAsStringSync(), contains('"ProductName", "SmartVyapari"'));
    expect(File('linux/runner/my_application.cc').readAsStringSync(), contains('gtk_window_set_title(window, "SmartVyapari")'));
    expect(File('lib/main.dart').readAsStringSync(), contains("title: 'SmartVyapari'"));
  });
}
