import 'package:file_selector/file_selector.dart';

const csvFiles = XTypeGroup(
  label: 'CSV',
  extensions: ['csv'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);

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
