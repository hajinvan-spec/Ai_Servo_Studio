import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';

const csvFiles = XTypeGroup(
  label: 'CSV',
  extensions: ['csv'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);

const _parameterFiles = XTypeGroup(
  label: 'Parameter CSV / USR / USRS',
  extensions: ['csv', 'usr', 'usrs'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);

const _iosParameterFiles = XTypeGroup(
  label: 'Parameter CSV / USR / USRS',
  uniformTypeIdentifiers: ['public.data'],
);

List<XTypeGroup> get parameterFileTypes =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? const [_iosParameterFiles]
    : const [_parameterFiles];

const projectFiles = XTypeGroup(
  label: 'AI Servo Studio',
  extensions: ['json'],
  uniformTypeIdentifiers: ['public.json'],
);

const traceFiles = XTypeGroup(
  label: 'Trace CSV / STD',
  extensions: ['csv', 'std'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);

const iosTraceFiles = XTypeGroup(
  label: 'Trace CSV / STD',
  uniformTypeIdentifiers: ['public.data'],
);

bool get supportsDesktopSave =>
    !kIsWeb &&
    switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => true,
      _ => false,
    };
