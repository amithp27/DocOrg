// Explicit development-only entry point, not a document intake route.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_device_spool_probe.dart';
import 'package:vault_crypto/experimental_device_stream_probe.dart';

void main() => runApp(const MaterialApp(home: _Probe()));

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  String status = 'Synthetic 100 MiB encryption test. No documents are used.';
  bool busy = false;

  Future<void> run() async {
    setState(() {
      busy = true;
      status = 'Running synthetic encryption and decryption…';
    });
    try {
      await runSyntheticDeviceStreamProbe();
      if (mounted) {
        setState(() => status = 'PASS: synthetic 100 MiB crypto roundtrip');
      }
    } catch (_) {
      if (mounted) setState(() => status = 'INCONCLUSIVE or failed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> runStaged() async {
    setState(() {
      busy = true;
      status = 'Running synthetic encrypted storage test…';
    });
    try {
      const channel = MethodChannel('docsafe.synthetic.probe');
      final path = await channel.invokeMethod<String>('privateTestDirectory');
      if (path == null || path.isEmpty) throw StateError('No test directory');
      await runSyntheticDeviceSpoolProbe(Directory(path));
      if (mounted) {
        setState(() => status = 'PASS: synthetic 100 MiB encrypted storage');
      }
    } catch (_) {
      if (mounted) setState(() => status = 'INCONCLUSIVE or failed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsets.all(24), child: Text(status)),
          ElevatedButton(
            onPressed: busy ? null : run,
            child: const Text('Start crypto test'),
          ),
          ElevatedButton(
            onPressed: busy ? null : runStaged,
            child: const Text('Start encrypted storage test'),
          ),
        ],
      ),
    ),
  );
}
