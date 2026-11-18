import 'dart:io';

import 'package:ai_servo_studio/engineering/parameter_project.dart';
import 'package:ai_servo_studio/engineering/trace_analysis.dart';
import 'package:ai_servo_studio/main.dart';
import 'package:ai_servo_studio/sigma_csv.dart';
import 'package:ai_servo_studio/workspaces/sigmawin_shell.dart';
import 'package:ai_servo_studio/workspaces/signal_chart.dart';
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
    for (var i = 0; i < 300; i++) {
      if (find.byType(LinearProgressIndicator).evaluate().isEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    fail('CSV operation did not finish');
  });
  await tester.pumpAndSettle();
}

Future<void> _startOffline(WidgetTester tester) async {
  await tester.tap(find.text('Start SigmaWin+ offline.'));
  await tester.pumpAndSettle();
  expect(find.text('Select SERVOPACK Model'), findsOneWidget);
  await tester.tap(find.text('Axis A'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(WinButton, 'Add'));
  await tester.pumpAndSettle();
}

Future<void> _openFunction(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(WinButton, 'Menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _openTool(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Tools'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'opens a multi-axis USRS from Home and distinguishes missing cells',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('servo-usrs-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/test.usrs')
        ..writeAsStringSync(
          'File-Spec,2\nFileType,User Parameters Data File\nSERVO-TYPE,SGD7S-120A20A\n'
          'AXIS-NUM,2\nUserPrmCnt,2\nUserPrm,880,17,2,1\n'
          'UserPrm,100,0,2,0\nUserPrmCnt-2,1\nUserPrm-2,880,24,4,0\n',
        );
      const channel = MethodChannel('plugins.flutter.io/file_selector');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => [file.path]);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Open a parameter file.'));
        await tester.pump();
      });
      await _waitForCsv(tester);
      expect(find.text('Pn880'), findsOneWidget);
      await tester.longPress(find.text('17'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Storage Size  2 bytes'), findsOneWidget);
      expect(find.textContaining('BTO Flag  1'), findsOneWidget);
      await tester.tap(find.widgetWithText(WinButton, 'Close'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('24'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Axis B'), findsWidgets);
      expect(find.textContaining('Storage Size  4 bytes'), findsOneWidget);
      await tester.tap(find.widgetWithText(WinButton, 'Close'));
      await tester.pumpAndSettle();
      final absent = find.byTooltip('Parameter absent from this axis');
      expect(absent, findsOneWidget);
      await tester.longPress(absent);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Parameter absent from this axis'),
        findsWidgets,
      );
      expect(find.textContaining('Raw value'), findsNothing);
    },
  );

  testWidgets('overlays two imported records from History in selection order', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = Directory.systemTemp.createTempSync('servo-overlap-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final files = [
      for (final name in ['old.csv', 'new.csv'])
        File('${dir.path}/$name')..writeAsStringSync(
          [
            'time_s,speed_rpm',
            for (var i = 0; i < 10; i++) '$i,${name == 'old.csv' ? 3 : 5}',
          ].join('\n'),
        ),
    ];
    var opened = 0;
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => [files[opened++].path],
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const ServoStudioApp());
    await _waitForCsv(tester);
    await _startOffline(tester);
    await _openFunction(tester, 'Trace');
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(WinButton, 'Open'));
        await tester.pump();
      });
      await _waitForCsv(tester);
    }
    final boxes = find.byType(Checkbox);
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    expect(
      find.text('Select at least two records in History.'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      await tester.tap(boxes.last);
      for (
        var i = 0;
        i < 200 && find.text('Reference · old.csv').evaluate().isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Overlap'), findsOneWidget);
    expect(find.text('Reference · old.csv'), findsOneWidget);
    final chart = tester.widget<SignalChart>(
      find.byWidgetPredicate(
        (widget) => widget is SignalChart && widget.label == 'Overlap Graph',
      ),
    );
    expect(chart.series.map((curve) => curve.points.first.dy), [3, 5]);
    expect(chart.independentScales, isFalse);
  });

  testWidgets(
    'opens the controller gateway from Connect without claiming a device is online',
    (tester) async {
      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      await tester.tap(find.text('Connect the SERVOPACK.'));
      await tester.pumpAndSettle();
      expect(find.text('Connect through Device Gateway'), findsOneWidget);
      expect(find.text('OFFLINE').hitTestable(), findsOneWidget);

      await tester.tap(find.text('주소와 토큰 찾기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('같은 컴퓨터의 기본 주소 입력'));
      await tester.pumpAndSettle();
      expect(find.text('http://127.0.0.1:8765'), findsOneWidget);
      expect(find.text('OFFLINE').hitTestable(), findsOneWidget);
      await tester.tap(find.text('주소와 토큰 찾기'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'http://192.0.2.1:8765');
      await tester.enterText(fields.at(1), 'local_test_token_for_gateway_1234');
      await tester.tap(find.widgetWithText(WinButton, 'Connect'));
      await tester.pumpAndSettle();
      expect(find.textContaining('HTTPS 게이트웨이 주소'), findsOneWidget);
      expect(find.text('CONTROLLER ONLINE'), findsNothing);
    },
  );

  testWidgets(
    'marks USB online from live reads and clears it on a failed poll',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(1160, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('ai_servo_studio/usb');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var connected = true;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'hasSigmaUsb') return connected;
        expect(call.method, 'readSigmaUsbSnapshot');
        expect(call.arguments, 1);
        reads++;
        if (!connected) throw PlatformException(code: 'not_found');
        return {
          'model': 'SGD7S-R90A20A',
          'words': [0, 0, 6, 0],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      await tester.tap(find.text('Connect the SERVOPACK.'));
      await tester.pumpAndSettle();
      final check = find.text('USB 인식 확인');
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text('USB 인식됨 · YASKAWA SIGMA SERIES'), findsOneWidget);
      expect(find.text('USB ONLINE'), findsNothing);
      await tester.tap(find.widgetWithText(WinButton, 'USB 연결'));
      await tester.pumpAndSettle();
      expect(find.text('USB ONLINE'), findsOneWidget);
      expect(find.text('ONLINE'), findsOneWidget);
      expect(find.text('SGD7S-R90A20A · 국번 1'), findsOneWidget);
      expect(find.text('0x0006'), findsOneWidget);
      expect(reads, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(reads, 2);

      connected = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('USB OFFLINE'), findsOneWidget);
      expect(find.text('ONLINE'), findsNothing);
      expect(find.textContaining('Last successful sample'), findsOneWidget);
      expect(reads, 3);
      await tester.tap(find.widgetWithText(WinButton, 'USB 연결 해제'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(reads, 3);
    },
  );

  testWidgets(
    'uses the offline model and SERVOPACK menu before opening the parameter grid',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      expect(find.text('Open a parameter file.'), findsOneWidget);
      await _startOffline(tester);
      expect(find.text('OFFLINE'), findsOneWidget);
      await _openFunction(tester, 'Edit Parameters');
      expect(find.textContaining('950 / 950'), findsOneWidget);
      expect(find.text('No.'), findsOneWidget);
      expect(find.text('Unit'), findsOneWidget);
      expect(find.text('0：Use CCW as the forward direction.'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('− Pn000'), findsOneWidget);
      await tester.tap(find.text('− Pn000'));
      await tester.pumpAndSettle();
      expect(find.text('0：Use CCW as the forward direction.'), findsNothing);
      await tester.tap(find.text('+ Pn000'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      expect(find.text('0：Use CCW as the forward direction.'), findsNothing);
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '00000000 h apos');
      await tester.pumpAndSettle();
      expect(find.text('00000000 H：APOS'), findsWidgets);
      await tester.tap(find.text('Function Selection(Pn0xx-)'));
      await tester.pumpAndSettle();
      expect(find.text('No parameters match.'), findsOneWidget);
    },
  );

  testWidgets('opens a parameter file from Home without a bundled export', (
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
    await tester.runAsync(() async {
      await tester.tap(find.text('Open a parameter file.'));
      await tester.pump();
    });
    await _waitForCsv(tester);
    expect(find.textContaining('950 / 950'), findsOneWidget);
  });

  testWidgets(
    'commits a verified value in the grid and stages only the changed snapshot',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      await _startOffline(tester);
      await _openFunction(tester, 'Edit Parameters');
      await tester.enterText(find.byType(TextField), 'Pn100');
      await tester.pumpAndSettle();
      await tester.tap(find.text('400'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text('400'));
      await tester.pumpAndSettle();
      final editor = find.byType(TextField).last;
      await tester.enterText(editor, '9');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('원본값은 10~20000 범위여야 합니다.'), findsOneWidget);
      await tester.enterText(editor, '500');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('500'), findsOneWidget);
      await tester.tap(find.text('Compare\nand Apply'));
      await tester.pumpAndSettle();
      expect(find.text('차이 1개'), findsOneWidget);
      expect(find.textContaining('기준  400\n비교  500'), findsOneWidget);
    },
  );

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
    await _startOffline(tester);
    await _openTool(tester, 'Project');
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
    await _startOffline(tester);
    await _openFunction(tester, 'Trace');
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(WinButton, 'Open'));
      await tester.pump();
    });
    await _waitForCsv(tester);
    expect(find.text('RMS  3.000'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SignalChart && widget.label == 'Trace Graph',
      ),
      findsOneWidget,
    );
    final graph = find.byWidgetPredicate(
      (widget) => widget is SignalChart && widget.label == 'Trace Graph',
    );
    await tester.tap(find.widgetWithText(WinButton, 'Cursor'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(graph));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cursor  '), findsOneWidget);
    await tester.tap(find.widgetWithText(WinButton, 'Zoom In'));
    await tester.pumpAndSettle();
    final bounds = tester.getRect(graph);
    await tester.tapAt(
      Offset(bounds.left + bounds.width * 0.35, bounds.center.dy),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(
      Offset(bounds.left + bounds.width * 0.65, bounds.center.dy),
    );
    await tester.pumpAndSettle();
    expect(find.text('Display All'), findsOneWidget);
    await tester.tap(find.widgetWithText(WinButton, 'Display All'));
    await tester.pumpAndSettle();
    expect(find.text('Zoom In'), findsOneWidget);
    await _openTool(tester, 'Simulation');
    expect(find.text('스텝 응답 시뮬레이션'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));
    await tester.tapAt(
      tester.getTopRight(find.byType(Slider).last) - const Offset(70, -20),
    );
    await tester.pumpAndSettle();
    expect(find.text('감쇠비 0.70'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'validates edits and creates a candidate without a source CSV write',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      await _startOffline(tester);
      await _openTool(tester, 'Project');
      await tester.tap(find.text('현재 파라미터 사용').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('비교값 편집'));
      await tester.pumpAndSettle();
      final entry = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(find.text('환산값 40.0 Hz'), findsOneWidget);
      await tester.enterText(entry, '9');
      await tester.pumpAndSettle();
      expect(find.text('원본값은 10~20000 범위여야 합니다.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, '비교 스냅샷에 반영'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(entry, '500');
      await tester.pumpAndSettle();
      expect(find.text('환산값 50.0 Hz'), findsOneWidget);
      await tester.tap(find.text('비교 스냅샷에 반영'));
      await tester.pumpAndSettle();
      expect(find.text('차이 1개'), findsOneWidget);
      expect(find.textContaining('기준  400\n비교  500'), findsOneWidget);
    },
  );

  testWidgets(
    'imports noncanonical trace data using selected columns and units',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scratch = Directory.systemTemp.createTempSync(
        'servo-mapped-trace-test-',
      );
      addTearDown(() => scratch.deleteSync(recursive: true));
      final trace = File('${scratch.path}/trace.csv')
        ..writeAsStringSync(
          [
            'Time,Feedback',
            for (var i = 0; i < 16; i++) '${i * 2},3',
          ].join('\n'),
        );
      const channel = MethodChannel('plugins.flutter.io/file_selector');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => [trace.path]);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(const ServoStudioApp());
      await _waitForCsv(tester);
      await _startOffline(tester);
      await _openFunction(tester, 'Trace');
      final dialog = find.byType(AlertDialog);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(WinButton, 'Open'));
        for (
          var attempt = 0;
          attempt < 200 && dialog.evaluate().isEmpty;
          attempt++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('트레이스 CSV 열 지정'), findsOneWidget);
      await tester.tap(find.widgetWithText(DropdownButton<int>, '시간 열 선택'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('1 · Time').last);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(
        find.widgetWithText(DropdownButton<TraceTimeUnit>, '시간 단위 선택'),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('ms'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.widgetWithText(CheckboxListTile, '2 · Feedback'));
      await tester.pump();
      final apply = find.widgetWithText(FilledButton, '가져오기');
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      await tester.runAsync(() async {
        await tester.tap(apply);
        await tester.pump(const Duration(milliseconds: 250));
      });
      await _waitForCsv(tester);
      expect(find.text('Sampling  500.0 Hz'), findsOneWidget);
      expect(find.text('RMS  3.000'), findsOneWidget);
    },
  );
}
