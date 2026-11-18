import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'engineering/parameter_file.dart';
import 'engineering/parameter_project.dart';
import 'engineering/trace_overlap.dart';
import 'sigma_csv.dart';
import 'studio_files.dart';
import 'workspaces/analysis_workspaces.dart';
import 'workspaces/gateway_workspace.dart';
import 'workspaces/parameter_grid.dart';
import 'workspaces/project_workspace.dart';
import 'workspaces/sigmawin_shell.dart';

void main() => runApp(const ServoStudioApp());

class ServoStudioApp extends StatelessWidget {
  const ServoStudioApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AI Servo Studio',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: headerBlue),
      scaffoldBackgroundColor: Colors.white,
      dividerColor: winLine,
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.zero),
      ),
    ),
    home: const _StudioShell(),
  );
}

enum _Document {
  menu('Menu'),
  parameters('Edit Parameters'),
  trace('Trace'),
  project('Project'),
  simulation('Simulation'),
  online('Controller Monitor');

  const _Document(this.title);
  final String title;
}

class _StudioShell extends StatefulWidget {
  const _StudioShell();

  @override
  State<_StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<_StudioShell> {
  final _project = GlobalKey<ProjectWorkspaceState>();
  final _gateway = GlobalKey<GatewayWorkspaceState>();
  final _trace = GlobalKey<TraceWorkspaceState>();
  TraceCapture? _tuningTrace;
  ParameterSnapshot? _usbParameters;
  String? _onlineController;
  final _documents = <_Document>{};
  _Document? _document;
  ParameterSnapshot? _snapshot;
  String? _error;
  bool _home = true;
  bool _loading = true;
  bool _checkedBundle = false;
  bool _showDevices = true;
  int _axis = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checkedBundle) return;
    _checkedBundle = true;
    _loadBundle(DefaultAssetBundle.of(context));
  }

  Future<void> _loadBundle(AssetBundle bundle) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle);
      if (!manifest.listAssets().contains(sigmaAssetPath)) return;
      final data = await bundle.load(sigmaAssetPath);
      await _loadSnapshot('SigmaX_Parameters.csv', Uint8List.sublistView(data));
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openParameterFile() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final file = await openFile(acceptedTypeGroups: parameterFileTypes);
      if (file == null) return;
      await _loadSnapshot(file.name, await file.readAsBytes());
      if (mounted) _open(_Document.parameters);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadSnapshot(String source, Uint8List bytes) async {
    final catalog = await compute(parseParameterFile, (
      name: source,
      bytes: bytes,
    ));
    if (!mounted) return;
    setState(() {
      _snapshot = ParameterSnapshot(source, catalog);
      _axis = 0;
    });
  }

  void _showError(Object error) {
    if (mounted) {
      setState(() {
        _error = error is FormatException
            ? error.message
            : 'Could not open the parameter file.';
      });
    }
  }

  Future<void> _startOffline() async {
    final model = await showDialog<int>(
      context: context,
      builder: (_) =>
          SelectOfflineModel(axes: _snapshot?.catalog.axes ?? const []),
    );
    if (model == null || !mounted) return;
    setState(() {
      _axis = model;
      _home = false;
      _document = null;
    });
  }

  void _open(_Document document) => setState(() {
    _home = false;
    _documents.add(document);
    _document = document;
  });

  void _close(_Document document) {
    if (document == _Document.online) _gateway.currentState?.disconnect();
    setState(() {
      _documents.remove(document);
      if (_document == document) _document = _documents.lastOrNull;
    });
  }

  void _connectOnline() => _open(_Document.online);

  void _disconnectOnline() => _gateway.currentState?.disconnect();

  void _openProjectFile() {
    _open(_Document.project);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _project.currentState?.openProject(),
    );
  }

  void _saveProject() {
    _open(_Document.project);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _project.currentState?.saveProject(),
    );
  }

  void _stage(
    ParameterSnapshot baseline,
    ParameterSnapshot candidate,
    int axis, {
    required bool save,
  }) {
    _open(_Document.project);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final work = _project.currentState;
      if (work == null) return;
      work.stageEditorSnapshots(baseline, candidate, axis);
      if (save && supportsDesktopSave) work.saveProject();
    });
  }

  void _openSnapshot(ParameterSnapshot snapshot, int axis) {
    _snapshot = snapshot;
    _axis = axis;
    _open(_Document.parameters);
  }

  void _about() => showAboutDialog(
    context: context,
    applicationName: 'AI Servo Studio',
    applicationVersion: '1.0',
    children: const [Text('SigmaWin+ Ver.7 offline workspace')],
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyO, meta: true):
          _openParameterFile,
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _windowBar(),
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              if (_error case final error?)
                MaterialBanner(
                  content: Text(error),
                  actions: [
                    TextButton(
                      onPressed: () => setState(() => _error = null),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              Expanded(
                child: IndexedStack(
                  index: _home ? 0 : 1,
                  children: [
                    ExcludeFocus(
                      excluding: !_home,
                      child: SigmaHome(
                        startOffline: _loading ? null : _startOffline,
                        connectOnline: _connectOnline,
                        openProject: _openProjectFile,
                        openParameter: _openParameterFile,
                        saveProject: _saveProject,
                        showAbout: _about,
                      ),
                    ),
                    ExcludeFocus(excluding: _home, child: _mainWorkspace()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _windowBar() => SizedBox(
    height: 32,
    child: Row(
      children: [
        IconButton(
          tooltip: 'Home',
          onPressed: () => setState(() => _home = !_home),
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.home, size: 20, color: headerBlue),
        ),
        const Expanded(
          child: Text(
            'AI Servo Studio',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12),
          ),
        ),
        if (!_home) ...[
          if (!_showDevices)
            IconButton(
              tooltip: 'Show SERVOPACK list',
              onPressed: () => setState(() => _showDevices = true),
              icon: const Icon(Icons.view_sidebar_outlined, size: 17),
            ),
          WinButton('Menu', onPressed: () => _open(_Document.menu)),
          const SizedBox(width: 5),
          PopupMenuButton<_Document>(
            tooltip: 'Tools',
            padding: EdgeInsets.zero,
            onSelected: _open,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _Document.project, child: Text('Project')),
              PopupMenuItem(
                value: _Document.simulation,
                child: Text('Simulation'),
              ),
            ],
          ),
        ] else
          const SizedBox(width: 48),
      ],
    ),
  );

  Widget _mainWorkspace() {
    final snapshot = _snapshot;
    final axes = snapshot?.catalog.axes ?? const <SigmaAxis>[];
    return LayoutBuilder(
      builder: (context, size) => Row(
        children: [
          if (_showDevices && size.maxWidth >= 850) _deviceList(axes),
          Expanded(
            child: ColoredBox(
              color: workBlue,
              child: Column(
                children: [
                  if (_documents.isNotEmpty) _documentTabs(),
                  Expanded(
                    child: IndexedStack(
                      index: _document == null ? 0 : _document!.index + 1,
                      children: [
                        const SizedBox.expand(),
                        ExcludeFocus(
                          excluding: _document != _Document.menu,
                          child: SigmaFunctionMenu(
                            axes: axes,
                            selectedAxis: _axis,
                            onAxis: (axis) => setState(() => _axis = axis),
                            openParameters: () => _open(_Document.parameters),
                            openTrace: () => _open(_Document.trace),
                            openTuningAnalysis: () =>
                                _open(_Document.simulation),
                            connectOnline: _connectOnline,
                            disconnectOnline: _disconnectOnline,
                            controllerOnline: _onlineController != null,
                          ),
                        ),
                        ExcludeFocus(
                          excluding: _document != _Document.parameters,
                          child: ParameterGrid(
                            key: ObjectKey(snapshot),
                            snapshot: snapshot,
                            axis: _axis,
                            onAxis: (axis) => setState(() => _axis = axis),
                            onImport: _loading ? null : _openParameterFile,
                            onProjectOpen: _openProjectFile,
                            onStage: _stage,
                            onReadUsb:
                                _gateway.currentState?.canReadUsbParameters ==
                                    true
                                ? () =>
                                      _gateway.currentState?.readUsbParameters()
                                : null,
                            onWriteUsb:
                                _gateway.currentState?.canWriteUsbSnapshot(
                                      snapshot,
                                    ) ==
                                    true
                                ? (number, expected, value) async {
                                    final gateway = _gateway.currentState;
                                    if (gateway == null || snapshot == null) {
                                      return 'USB 연결을 확인하세요.';
                                    }
                                    return gateway.writeUsbParameter(
                                      snapshot,
                                      number,
                                      expected,
                                      value,
                                    );
                                  }
                                : null,
                          ),
                        ),
                        ExcludeFocus(
                          excluding: _document != _Document.trace,
                          child: TraceWorkspace(
                            key: _trace,
                            usbModel: _gateway.currentState?.isUsbOnline == true
                                ? _onlineController
                                : null,
                            onStartUsbTrace:
                                _gateway.currentState?.isUsbOnline == true
                                ? () {
                                    _connectOnline();
                                    _gateway.currentState?.startUsbTrace();
                                  }
                                : null,
                            onTuning: (capture) {
                              _tuningTrace = capture;
                              _open(_Document.simulation);
                            },
                          ),
                        ),
                        ExcludeFocus(
                          excluding: _document != _Document.project,
                          child: Material(
                            color: Colors.white,
                            child: ProjectWorkspace(
                              key: _project,
                              activeSnapshot: snapshot,
                              onOpenSnapshot: _openSnapshot,
                            ),
                          ),
                        ),
                        ExcludeFocus(
                          excluding: _document != _Document.simulation,
                          child: Material(
                            color: Colors.white,
                            child: SimulationWorkspace(
                              measuredTrace: _tuningTrace,
                              usbParameters: _usbParameters,
                            ),
                          ),
                        ),
                        ExcludeFocus(
                          excluding: _document != _Document.online,
                          child: GatewayWorkspace(
                            key: _gateway,
                            onConnectionChanged: (device) =>
                                setState(() => _onlineController = device),
                            onParameters: (snapshot) {
                              _usbParameters = snapshot;
                              _openSnapshot(snapshot, 0);
                            },
                            onTrace: (capture) {
                              _open(_Document.trace);
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) =>
                                    _trace.currentState?.openCapture(capture),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _deviceList(List<SigmaAxis> axes) => Container(
    width: 196,
    color: navy,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: workBlue,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Row(
              children: [
                WinButton(
                  'Save',
                  icon: Icons.save,
                  onPressed: supportsDesktopSave ? _saveProject : null,
                ),
                const Spacer(),
                WinButton(
                  '‹',
                  onPressed: () => setState(() => _showDevices = false),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(5),
            children: [
              if (_onlineController case final model?)
                Material(
                  color: workBlue,
                  child: ListTile(
                    dense: true,
                    textColor: Colors.white,
                    title: Text(model, overflow: TextOverflow.ellipsis),
                    subtitle: const Text('ONLINE'),
                    onTap: _connectOnline,
                  ),
                ),
              for (final (index, axis) in axes.indexed)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.all(6),
                  color: index == _axis ? workBlue : headerBlue,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              axis.model,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'SERVOPACK Menu',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 31,
                              height: 26,
                            ),
                            onPressed: () {
                              _axis = index;
                              _open(_Document.menu);
                            },
                            icon: const Icon(
                              Icons.table_view,
                              color: Colors.white,
                              size: 19,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        axis.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 3),
                      ColoredBox(
                        color: Color(0xFFEDEDED),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            identical(_snapshot, _usbParameters) &&
                                    _usbParameters != null
                                ? 'USB SNAPSHOT'
                                : 'OFFLINE',
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(5),
          child: Align(
            alignment: Alignment.centerLeft,
            child: WinButton('Add', icon: Icons.add, onPressed: _startOffline),
          ),
        ),
      ],
    ),
  );

  Widget _documentTabs() => Material(
    color: const Color(0xFFD4D4D4),
    child: SizedBox(
      height: 28,
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final document in _documents)
              Container(
                color: document == _document
                    ? Colors.white
                    : const Color(0xFFE6E6E6),
                margin: const EdgeInsets.only(right: 2),
                child: Row(
                  children: [
                    InkWell(
                      onTap: () => _open(document),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        child: Text(
                          document.title,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => _close(document),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close,
                          size: 13,
                          semanticLabel: 'Close ${document.title}',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
