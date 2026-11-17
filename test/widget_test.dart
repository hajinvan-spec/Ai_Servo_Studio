import 'dart:io';

import 'package:ai_servo_studio/engineering/parameter_project.dart';
import 'package:ai_servo_studio/main.dart';
import 'package:ai_servo_studio/sigma_csv.dart';
import 'package:flutter/foundation.dart';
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

  testWidgets('saves and reopens a project with the active axis snapshots', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 860);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final scratch = Directory.systemTemp.createTempSync('servo-project-test-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final savedFile = File('${scratch.path}/project.json');
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'getSavePath' => savedFile.path,
        'openFile' => [savedFile.path],
        _ => throw MissingPluginException(),
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const ServoStudioApp());
    await _waitForCsv(tester);
    await tester.tap(find.text('프로젝트'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('현재 파라미터 사용').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('현재 파라미터 사용').last);
    await tester.pumpAndSettle();
    expect(find.text('차이가 없습니다'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('프로젝트 저장'));
      await tester.pump();
    });
    await _waitForCsv(tester);
    expect(find.text('프로젝트를 저장했습니다.'), findsOneWidget);
    expect(
      ParameterProject.decode(savedFile.readAsStringSync()).candidate,
      isNotNull,
    );

    await tester.enterText(find.byType(TextField), '미저장 이름');
    await tester.runAsync(() async {
      await tester.tap(find.text('프로젝트 열기'));
      await tester.pump();
    });
    await _waitForCsv(tester);
    expect(find.text('새 프로젝트'), findsOneWidget);
    expect(find.text('차이가 없습니다'), findsOneWidget);
  });

  testWidgets('shows parsed trace metrics and interactive simulation', (
    tester,
  ) async {
    final scratch = Directory.systemTemp.createTempSync('servo-trace-test-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final trace = File('${scratch.path}/trace.csv')
      ..writeAsStringSync(
        [
          'time_s,speed_rpm',
          for (var i = 0; i < 16; i++) '${i / 128},3',
        ].join('\n'),
      );
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => [trace.path]);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const ServoStudioApp());
    await _waitForCsv(tester);
    await tester.tap(find.text('트레이스'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('트레이스 CSV 열기'));
      await tester.pump();
    });
    await _waitForCsv(tester);
    expect(find.text('RMS  3.000'), findsOneWidget);
    expect(find.text('측정 파형'), findsOneWidget);
    await tester.tap(find.text('시뮬레이션'));
    await tester.pumpAndSettle();
    expect(find.text('스텝 응답 시뮬레이션'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));
    await tester.tapAt(
      tester.getTopRight(find.byType(Slider).last) - const Offset(70, -20),
    );
    await tester.pumpAndSettle();
    expect(find.text('감쇠비 0.70'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
