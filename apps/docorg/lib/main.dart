import 'package:flutter/material.dart';

void main() => runApp(const DocSafeApp());

const ink = Color(0xFF0E0D1B);
const panel = Color(0xFF1B192C);
const muted = Color(0xFFB7B3CA);
const violet = Color(0xFFA77AFF);

class DocSafeApp extends StatelessWidget {
  const DocSafeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DocSafe',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: violet,
        brightness: Brightness.dark,
        surface: panel,
      ),
      useMaterial3: true,
      fontFamily: 'sans-serif',
    ),
    home: const WalletPage(),
  );
}

class SampleDocument {
  const SampleDocument(this.title, this.subtitle, this.icon, this.color);
  final String title, subtitle;
  final IconData icon;
  final Color color;
}

const samples = [
  SampleDocument(
    'Passport',
    'Identity · Sample document',
    Icons.public_rounded,
    Color(0xFFBDA1FF),
  ),
  SampleDocument(
    'Driving licence',
    'Identity · Sample document',
    Icons.badge_outlined,
    Color(0xFFFFC5AC),
  ),
  SampleDocument(
    'Travel itinerary',
    'Travel · Sample document',
    Icons.flight_takeoff_rounded,
    Color(0xFFA7D8E3),
  ),
];

class WalletPage extends StatefulWidget {
  const WalletPage({super.key});
  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  String search = '';
  @override
  Widget build(BuildContext context) {
    final shown = samples
        .where((d) => d.title.toLowerCase().contains(search.toLowerCase()))
        .toList();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: violet,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.layers_rounded, color: ink),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'DocSafe',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.5,
                        ),
                      ),
                    ),
                    const Text(
                      'PREVIEW',
                      style: TextStyle(
                        color: muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 42),
                const Text(
                  'YOUR SPACE',
                  style: TextStyle(
                    color: violet,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    letterSpacing: 1.7,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Everything you need,\nin one place.',
                  style: TextStyle(
                    fontSize: 32,
                    height: 1.16,
                    letterSpacing: -1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'A little more organised, wherever life takes you.',
                  style: TextStyle(color: muted, height: 1.5),
                ),
                const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF743CBD), Color(0xFF443292)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.auto_awesome_outlined,
                        color: Colors.white,
                        size: 23,
                      ),
                      const SizedBox(height: 26),
                      const Text(
                        'A calmer way to keep\nwhat matters close.',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Explore your sample wallet below',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .78),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Your documents',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const AddPage(),
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add'),
                      style: FilledButton.styleFrom(
                        backgroundColor: violet,
                        foregroundColor: ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (value) => setState(() => search = value),
                  decoration: InputDecoration(
                    hintText: 'Search documents',
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: panel,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (shown.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No sample documents found.',
                      style: TextStyle(color: muted),
                    ),
                  ),
                for (final doc in shown) ...[
                  Material(
                    color: panel,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => DetailPage(doc: doc),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: doc.color.withValues(alpha: .15),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(doc.icon, color: doc.color),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    doc.subtitle,
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 18),
                const Text(
                  'Preview only · Sample information · Nothing is saved',
                  style: TextStyle(color: muted, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DetailPage extends StatelessWidget {
  const DetailPage({super.key, required this.doc});
  final SampleDocument doc;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: ink,
      title: const Text('Document'),
      centerTitle: true,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Container(
                height: 210,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF743CBD), Color(0xFF353078)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(doc.icon, color: Colors.white, size: 32),
                      const Spacer(),
                      const Text(
                        'SAMPLE DOCUMENT',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        doc.title,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                doc.title,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'A fictional example to explore the layout.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 28),
              const Text(
                'DETAILS',
                style: TextStyle(
                  color: violet,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Column(
                  children: [
                    _DetailRow('Name', 'Alex Morgan'),
                    Divider(height: 32),
                    _DetailRow('Document number', '•••• •••• 1234'),
                    Divider(height: 32),
                    _DetailRow('Status', 'Sample only'),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'This is a design preview. Document storage and security are still being built.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const AddPage()),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Add a document'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: muted)),
      ),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

class AddPage extends StatelessWidget {
  const AddPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: ink,
      title: const Text('Add document'),
      centerTitle: true,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              const Text(
                'Make space for\nwhat matters.',
                style: TextStyle(
                  fontSize: 32,
                  height: 1.16,
                  letterSpacing: -1,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Choose a category to see how adding a document will feel.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 28),
              for (final doc in samples) ...[
                Material(
                  color: panel,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => AddDraftPage(doc: doc),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Icon(doc.icon, color: doc.color),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              doc.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          const Icon(Icons.arrow_forward_rounded, color: muted),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 24),
              const Text(
                'Preview only. File selection and saving are not available yet. Please use fictional information.',
                style: TextStyle(color: muted, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AddDraftPage extends StatelessWidget {
  const AddDraftPage({super.key, required this.doc});
  final SampleDocument doc;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: ink,
      title: const Text('New document'),
      centerTitle: true,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Icon(doc.icon, color: doc.color, size: 44),
              const SizedBox(height: 20),
              Text(
                'Add ${doc.title.toLowerCase()}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Give this document a name you’ll recognise.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 28),
              TextField(
                decoration: InputDecoration(
                  labelText: 'Document name',
                  hintText: 'e.g. My ${doc.title.toLowerCase()}',
                  filled: true,
                  fillColor: panel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.upload_file_rounded, color: violet),
                    SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'File selection is coming soon',
                        style: TextStyle(color: muted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'This is a preview. Nothing you enter will be saved.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 24),
              OutlinedButton(
                onPressed: () =>
                    Navigator.popUntil(context, (route) => route.isFirst),
                child: const Text('Back to wallet'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
