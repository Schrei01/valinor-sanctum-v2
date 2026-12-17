import 'package:flutter/material.dart';
import '../domain/debtors_store.dart';

class DebtDeadlineAlert extends StatelessWidget {
  const DebtDeadlineAlert({
    super.key,
    required this.people,
    required this.now,
    required this.onOpen,
  });
  final List<DebtorSummary> people;
  final DateTime now;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final due = people.where((p) => p.deadlineNotice(now) != null).toList()
      ..sort((a, b) {
        final d = a.creditDeadline!.compareTo(b.creditDeadline!);
        return d == 0
            ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
            : d;
      });
    if (due.isEmpty) return const SizedBox.shrink();
    String label(DebtorSummary p) => '${p.name} · ${p.deadlineNotice(now)}';
    return Material(
      color: const Color(0xffffe6b8),
      child: ListTile(
        key: const Key('debt-deadline-alert'),
        dense: true,
        leading: const Icon(Icons.schedule_outlined),
        title: Text(
          'Deudas por vencer · ${label(due.first)}${due.length > 1 ? " y ${due.length - 1} más" : ""}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Deudas por vencer'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Al cumplir 45 días con saldo pendiente, el crédito se bloquea hasta pagar toda la deuda.',
                    ),
                    const Divider(),
                    for (final p in due)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(p.name),
                        subtitle: Text(p.deadlineNotice(now)!),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  onOpen();
                },
                child: const Text('Ver deudores'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
