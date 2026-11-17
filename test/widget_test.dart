import 'dart:io';

import 'package:ai_servo_studio/main.dart';
import 'package:ai_servo_studio/sigma_csv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(<String, Object>{})!;
    }
    return rootBundle.load(key);
  }
}

Future<void> _waitForCsv(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    while (find.byType(LinearProgressIndicator).evaluate().isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('searches the bundled export and filters parameter values', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ServoStudioApp());
    await _waitForCsv(tester);
    expect(find.text('950 / 950개'), findsOneWidget);

    await tester.tap(find.text('모든 값'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설명 있는 값'));
    await tester.pumpAndSettle();
    expect(find.text('512 / 950개'), findsOneWidget);

    final search = find.byType(TextField);
    // Matches the exact padded hexadecimal text and the description.
    await tester.enterText(search, '00000000 h apos');
    await tester.pumpAndSettle();
    expect(find.text('표시값'), findsOneWidget);
    expect(find.text('00000000 H：APOS'), findsOneWidget);

    await tester.tap(find.text('모든 그룹'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pn0xx').first);
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없습니다'), findsOneWidget);
  });

  testWidgets('opens a selected CSV when there is no bundled export', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'openFile');
      return [File(sigmaAssetPath).absolute.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _EmptyAssetBundle(),
        child: const ServoStudioApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('파라미터 CSV를 열어 주세요'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('CSV 열기'));
      await tester.pump();
    });
    await _waitForCsv(tester);

    expect(find.text('950 / 950개'), findsOneWidget);
    await tester.tap(find.text('Pn000.0'));
    await tester.pumpAndSettle();
    expect(find.text('Use CCW as the forward direction.'), findsOneWidget);
    await tester.tap(find.text('목록으로'));
    await tester.pumpAndSettle();
    expect(find.text('950 / 950개'), findsOneWidget);
  });
}
