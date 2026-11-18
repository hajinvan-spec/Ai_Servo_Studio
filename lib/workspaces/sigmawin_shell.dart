import 'package:material_ui/material_ui.dart';

import '../sigma_csv.dart';

const workBlue = Color(0xFF07568C);
const navy = Color(0xFF062B4D);
const headerBlue = Color(0xFF155282);
const activeCyan = Color(0xFF72C5D3);
const gridGold = Color(0xFFF3AE20);
const winLine = Color(0xFF9EABBA);

class WinButton extends StatelessWidget {
  const WinButton(this.label, {super.key, this.icon, this.onPressed});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: Colors.black,
      disabledForegroundColor: const Color(0xFF8B8B8B),
      backgroundColor: const Color(0xFFEAEAEA),
      disabledBackgroundColor: const Color(0xFFF3F3F3),
      minimumSize: const Size(0, 28),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const RoundedRectangleBorder(side: BorderSide(color: winLine)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 5)],
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    ),
  );
}

class SigmaHome extends StatefulWidget {
  const SigmaHome({
    super.key,
    required this.startOffline,
    required this.connectOnline,
    required this.openProject,
    required this.openParameter,
    required this.saveProject,
    required this.showAbout,
  });
  final VoidCallback? startOffline;
  final VoidCallback connectOnline;
  final VoidCallback openProject;
  final VoidCallback openParameter;
  final VoidCallback saveProject;
  final VoidCallback showAbout;

  @override
  State<SigmaHome> createState() => _SigmaHomeState();
}

class _SigmaHomeState extends State<SigmaHome> {
  var _section = 'Start';

  @override
  Widget build(BuildContext context) {
    final actions = switch (_section) {
      'Start' => <(String, VoidCallback?)>[
        ('Connect the SERVOPACK.', widget.connectOnline),
        ('Start SigmaWin+ offline.', widget.startOffline),
        ('Open a project file.', widget.openProject),
        ('Open a parameter file.', widget.openParameter),
      ],
      'Save' => [('Save As', widget.saveProject)],
      'Help' => [('About AI Servo Studio', widget.showAbout)],
      _ => <(String, VoidCallback?)>[('Set Language', null)],
    };
    return ColoredBox(
      color: headerBlue,
      child: Align(
        alignment: Alignment.topLeft,
        child: Container(
          margin: const EdgeInsets.all(4),
          width: 400,
          height: 390,
          padding: const EdgeInsets.all(5),
          color: const Color(0xFF0B3D6D),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 148,
                child: Material(
                  color: Colors.white,
                  child: ListView(
                    padding: const EdgeInsets.all(3),
                    children: [
                      for (final section in [
                        'Start',
                        'Save',
                        'Options',
                        'Help',
                      ])
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          selected: _section == section,
                          selectedTileColor: activeCyan,
                          selectedColor: Colors.black,
                          title: Text(
                            section,
                            style: const TextStyle(fontSize: 13),
                          ),
                          onTap: () => setState(() => _section = section),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Material(
                  color: const Color(0xFF0B3D6D),
                  child: ListView(
                    padding: const EdgeInsets.only(left: 5),
                    children: [
                      for (final (label, action) in actions)
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          textColor: Colors.white,
                          enabled: action != null,
                          title: Text(
                            label,
                            style: TextStyle(
                              fontSize: 13,
                              color: action == null
                                  ? Colors.white54
                                  : Colors.white,
                            ),
                          ),
                          onTap: action,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SelectOfflineModel extends StatefulWidget {
  const SelectOfflineModel({super.key, required this.axes});
  final List<SigmaAxis> axes;

  @override
  State<SelectOfflineModel> createState() => _SelectOfflineModelState();
}

class _SelectOfflineModelState extends State<SelectOfflineModel> {
  int? _selected;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text(
      'Select SERVOPACK Model',
      style: TextStyle(color: headerBlue),
    ),
    content: SizedBox(
      width: 660,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Selected SERVOPACK Model   ${_selected == null ? '—' : widget.axes[_selected!].model}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 15),
          Container(
            color: navy,
            padding: const EdgeInsets.all(4),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (i, axis) in widget.axes.indexed)
                  _AxisTile(
                    axis: axis,
                    selected: i == _selected,
                    onTap: () => setState(() => _selected = i),
                  ),
              ],
            ),
          ),
          if (widget.axes.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Open a parameter CSV to load a model and its axes.'),
            ),
        ],
      ),
    ),
    actions: [
      WinButton(
        'Add',
        onPressed: _selected == null
            ? null
            : () => Navigator.pop(context, _selected),
      ),
      WinButton('Cancel', onPressed: () => Navigator.pop(context)),
    ],
  );
}

class _AxisTile extends StatelessWidget {
  const _AxisTile({
    required this.axis,
    required this.selected,
    required this.onTap,
  });
  final SigmaAxis axis;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? const Color(0xFF25D9E7) : Colors.white,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 152,
        height: 100,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        axis.name,
                        style: const TextStyle(fontSize: 16, color: headerBlue),
                      ),
                    ),
                    const Icon(
                      Icons.developer_board,
                      color: Color(0xFF6C7070),
                      size: 42,
                    ),
                  ],
                ),
              ),
            ),
            ColoredBox(
              color: selected
                  ? const Color(0xFF006167)
                  : const Color(0xFF5F5F5F),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Text(
                  axis.model,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SigmaFunctionMenu extends StatelessWidget {
  const SigmaFunctionMenu({
    super.key,
    required this.axes,
    required this.selectedAxis,
    required this.onAxis,
    required this.openParameters,
    required this.openTrace,
    required this.openTuningAnalysis,
    required this.connectOnline,
    required this.disconnectOnline,
    required this.controllerOnline,
  });
  final List<SigmaAxis> axes;
  final int selectedAxis;
  final ValueChanged<int> onAxis;
  final VoidCallback openParameters;
  final VoidCallback openTrace;
  final VoidCallback openTuningAnalysis;
  final VoidCallback connectOnline;
  final VoidCallback disconnectOnline;
  final bool controllerOnline;

  @override
  Widget build(BuildContext context) {
    final panels = <(String, List<(String, VoidCallback?)>)>[
      (
        'Basic Functions',
        [
          ('Edit Parameters', openParameters),
          ('Software Reset', null),
          ('Set Up Wizard', null),
          ('SigmaLINK II Settings', null),
          ('Assistant', null),
          ('Product Information', null),
        ],
      ),
      (
        'Troubleshooting',
        [
          ('Display Alarm', controllerOnline ? connectOnline : null),
          ('Alarm Trace', null),
          ('Reset Motor Type Alarm', null),
        ],
      ),
      (
        'Tuning',
        [
          ('Tuning Analysis', openTuningAnalysis),
          ('Multi-Axis Simultaneous Tuning', null),
          ('System Tuning', null),
          ('Tuning-less Level Setting', null),
          ('Direct Parameter Setting', null),
        ],
      ),
      (
        'Encoder Setting',
        [
          ('Reset Absolute Encoder', null),
          ('Multi-turn Limit Setup', null),
          ('Search Origin', null),
          ('Zero Point Position Setting', null),
          ('Detect Polarity', null),
          ('Write Motor Parameters', null),
        ],
      ),
      ('Operation', [('Jog', null), ('Program JOG Operation', null)]),
      (
        'Diagnostic',
        [
          ('Mechanical Analysis', null),
          ('Error Detection', null),
          ('EasyFFT', null),
          ('Ripple Compensation', null),
          ('Vibration Monitor', null),
        ],
      ),
      (
        'Table Program',
        [
          ('Edit Program Table', null),
          ('Edit Zone Table', null),
          ('Edit Jog Speed Table', null),
        ],
      ),
      (
        'Monitor',
        [
          ('Trace', openTrace),
          ('Real Time Trace', null),
          ('Monitor', controllerOnline ? connectOnline : null),
          ('Life Monitor', null),
          ('CDO Monitor', null),
        ],
      ),
      (
        'Others',
        [
          ('Adjust the Speed and Torque Reference Offset', null),
          ('Adjust the Analog Monitor Output', null),
          ('Adjust the Motor Current Detection Offset', null),
          ('Parameter Converter', null),
        ],
      ),
    ];
    return ColoredBox(
      color: const Color(0xFFF3F3F3),
      child: LayoutBuilder(
        builder: (context, size) {
          final columns = size.maxWidth < 540 ? 2 : 3;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(7),
                      child: Row(
                        children: [
                          WinButton('Connect', onPressed: connectOnline),
                          const SizedBox(width: 5),
                          WinButton(
                            'Disconnect',
                            onPressed: controllerOnline
                                ? disconnectOnline
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              axes.isEmpty ? 'Menu' : axes[selectedAxis].model,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: headerBlue,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 110,
                      margin: const EdgeInsets.fromLTRB(6, 0, 6, 5),
                      padding: const EdgeInsets.all(4),
                      color: navy,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: axes.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 5),
                        itemBuilder: (_, i) => _AxisTile(
                          axis: axes[i],
                          selected: i == selectedAxis,
                          onTap: () => onAxis(i),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: 140,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                  ),
                  itemCount: panels.length,
                  itemBuilder: (_, i) {
                    final (title, items) = panels[i];
                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: winLine),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ColoredBox(
                            color: const Color(0xFFDDDDDD),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Text(
                                title,
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              children: [
                                for (final (label, action) in items)
                                  InkWell(
                                    onTap: action,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 5,
                                      ),
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: action == null
                                              ? Colors.black38
                                              : Colors.black,
                                          decoration: action == null
                                              ? null
                                              : TextDecoration.underline,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
