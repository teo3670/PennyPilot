import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/local/data_wipe.dart';
import '../../../localization/generated/app_localizations.dart';

/// Replaces the running app with a [WipeApp]. Set in `main.dart`.
final startWipeProvider =
    Provider<void Function(Locale locale)>((ref) => throw UnimplementedError());

/// Shown instead of the app while all data is deleted, so that no screen or
/// provider can still be using the databases.
class WipeApp extends StatelessWidget {
  final Locale? locale;
  final Future<void> Function() wipe;

  /// Starts the app again.
  final Future<void> Function() onFinished;

  const WipeApp(
      {this.locale, required this.wipe, required this.onFinished, super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PennyPilot',
        locale: locale,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(null),
        darkTheme: AppTheme.darkTheme(null),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: _WipeScreen(wipe: wipe, onFinished: onFinished),
      );
}

enum _Status { running, done, failed }

class _WipeScreen extends StatefulWidget {
  final Future<void> Function() wipe;
  final Future<void> Function() onFinished;
  const _WipeScreen({required this.wipe, required this.onFinished});

  @override
  State<_WipeScreen> createState() => _WipeScreenState();
}

class _WipeScreenState extends State<_WipeScreen> {
  var _status = _Status.running;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    var status = _Status.done;
    try {
      // Let the previous screens go away before their databases close.
      await WidgetsBinding.instance.endOfFrame;
      await widget.wipe();
    } catch (error) {
      debugPrint('Wipe failed ($error)');
      status = _Status.failed;
    }
    if (mounted) setState(() => _status = status);
  }

  void _retry() {
    setState(() => _status = _Status.running);
    unawaited(_run());
  }

  Future<void> _finish() async {
    final failed = _status == _Status.failed;
    setState(() => _status = _Status.running);
    // Without this the next launch would delete data entered from now on.
    if (failed) await DataWipe.cancel();
    await widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _status == _Status.running
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    Text(
                      _status == _Status.done
                          ? l10n.wipeSuccessMessage
                          : l10n.wipeFailedMessage,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_status == _Status.failed)
                      FilledButton(
                          onPressed: _retry, child: Text(l10n.tryAgain)),
                    if (_status == _Status.failed)
                      TextButton(
                          onPressed: _finish, child: Text(l10n.continueText))
                    else
                      FilledButton(
                          onPressed: _finish, child: Text(l10n.continueText)),
                  ],
                ),
        ),
      ),
    );
  }
}
