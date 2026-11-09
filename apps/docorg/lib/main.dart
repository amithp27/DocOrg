import 'package:flutter/material.dart';

void main() => runApp(const DocOrgApp());

/// First build milestone: no document intake or storage is enabled yet.
class DocOrgApp extends StatelessWidget {
  const DocOrgApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DocOrg',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF100F1F),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF8B5CF6),
        brightness: Brightness.dark,
        surface: const Color(0xFF1B182C),
      ),
      useMaterial3: true,
    ),
    home: const _Welcome(),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.folder_outlined, size: 48),
                const SizedBox(height: 24),
                Text('DocOrg', style: Theme.of(context).textTheme.displaySmall),
                const SizedBox(height: 12),
                Text(
                  'Your documents. Close at hand.',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 24),
                const Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Development build'),
                        SizedBox(height: 12),
                        Text(
                          'Document storage is being built. '
                          'This version cannot save documents yet.',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
