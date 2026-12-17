import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

/// A workspace preference, independent of sales and debt records.
/// Remount on the Bogotá date change so a dismissal lasts only one day.
class DailyAlerts extends StatefulWidget {
  DailyAlerts({
    required this.databasePath,
    required this.day,
    required this.child,
  }) : super(key: ValueKey((databasePath, day)));
  final String databasePath;
  final DateTime day;
  final Widget child;
  @override
  State<DailyAlerts> createState() => _DailyAlertsState();
}

class _DailyAlertsState extends State<DailyAlerts> {
  final hidden = <String>{};
  File? get file => path.isAbsolute(widget.databasePath)
      ? File('${widget.databasePath}.alerts')
      : null;
  String get date => widget.day.toIso8601String().split('T').first;
  @override
  void initState() {
    super.initState();
    try {
      final prefs = file;
      if (prefs != null && prefs.existsSync() && prefs.lengthSync() < 1024) {
        final lines = prefs.readAsLinesSync();
        if (lines.isNotEmpty && lines.first == date) {
          hidden.addAll(lines.skip(1));
        }
      }
    } on FileSystemException {
      /* Keep alerts visible when preferences are unreadable. */
    } on FormatException {
      /* Discard malformed preferences. */
    }
  }

  void close(String id) {
    setState(() => hidden.add(id));
    try {
      file?.writeAsStringSync([date, ...hidden].join('\n'), flush: true);
    } on FileSystemException {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'El aviso se ocultó. Puede volver a aparecer si reinicias la aplicación.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => _AlertScope(
    hidden: Set.unmodifiable(hidden),
    close: close,
    child: widget.child,
  );
}

class _AlertScope extends InheritedWidget {
  const _AlertScope({
    required this.hidden,
    required this.close,
    required super.child,
  });
  final Set<String> hidden;
  final ValueChanged<String> close;
  @override
  bool updateShouldNotify(_AlertScope oldWidget) =>
      hidden.length != oldWidget.hidden.length;
}

class DailyAlertBanner extends StatelessWidget {
  const DailyAlertBanner({
    super.key,
    required this.id,
    required this.title,
    required this.icon,
    required this.color,
    required this.onOpen,
  });
  final String id, title;
  final IconData icon;
  final Color color;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_AlertScope>();
    if (scope?.hidden.contains(id) ?? false) return const SizedBox.shrink();
    return Material(
      key: ValueKey(id),
      color: color,
      child: ListTile(
        dense: true,
        leading: Icon(icon),
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.chevron_right),
            if (scope != null)
              IconButton(
                key: ValueKey('close-$id'),
                tooltip: 'Ocultar por hoy',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => scope.close(id),
              ),
          ],
        ),
        onTap: onOpen,
      ),
    );
  }
}
