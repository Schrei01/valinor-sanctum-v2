import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../domain/credit_policy.dart';

/// One modal and one native warning sound per rejected credit attempt.
class CreditAlertListener extends StatefulWidget {
  const CreditAlertListener({
    super.key,
    required this.alert,
    required this.child,
  });
  final ValueListenable<CreditBlock?> alert;
  final Widget child;
  @override
  State<CreditAlertListener> createState() => _CreditAlertListenerState();
}

class _CreditAlertListenerState extends State<CreditAlertListener> {
  bool _showing = false;
  @override
  void initState() {
    super.initState();
    widget.alert.addListener(_alert);
  }

  @override
  void didUpdateWidget(CreditAlertListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.alert != widget.alert) {
      oldWidget.alert.removeListener(_alert);
      widget.alert.addListener(_alert);
    }
  }

  void _alert() {
    final block = widget.alert.value;
    if (block == null || _showing || !mounted) return;
    _showing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      unawaited(_sound());
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          key: const Key('credit-block-dialog'),
          icon: Icon(
            Icons.credit_card_off,
            color: Theme.of(context).colorScheme.error,
          ),
          title: const Text('Crédito bloqueado'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(child: Text(block.message)),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
      _showing = false;
    });
  }

  Future<void> _sound() async {
    try {
      await const MethodChannel(
        'valinor/alerts',
      ).invokeMethod<void>('creditBlocked');
    } on PlatformException {
      await SystemSound.play(SystemSoundType.alert);
    } on MissingPluginException {
      await SystemSound.play(SystemSoundType.alert);
    }
  }

  @override
  void dispose() {
    widget.alert.removeListener(_alert);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
