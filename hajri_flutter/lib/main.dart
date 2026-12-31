import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'admin.dart';
import 'extras.dart';
import 'rules.dart';
import 'screens.dart';
import 'store.dart';

const ink = Color(0xFF0C1030), blue = Color(0xFF3347FF), lime = Color(0xFFC9FF5A), red = Color(0xFFFF375F), bg = Color(0xFFEEF0F7);
const support = String.fromEnvironment('SUPPORT_WHATSAPP');
final navigator = GlobalKey<NavigatorState>();
late final ChangeNotifierProvider<Store> store;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: const String.fromEnvironment('SUPABASE_URL'), anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'));
  final prefs = await SharedPreferences.getInstance();
  final data = Store(prefs);
  // Sync waits while a dialog or pushed screen is open, so an edit is never applied to an old copy.
  data.uiBusy = () => navigator.currentState?.canPop() ?? false;
  data.onLogout = () => navigator.currentState?.popUntil((r) => r.isFirst);
  data.checkSubscription();
  store = ChangeNotifierProvider((_) => data);
  runApp(ProviderScope(child: MaterialApp(
    title: 'Hajri',
    navigatorKey: navigator,
    theme: ThemeData(colorSchemeSeed: blue, scaffoldBackgroundColor: bg,
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52))),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
    // Wraps every route, so taps in dialogs also count as activity.
    builder: (_, child) => IdleGuard(child: child!),
    home: const Root())));
}

class IdleGuard extends ConsumerStatefulWidget {
  const IdleGuard({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<IdleGuard> createState() => _IdleGuardState();
}

class _IdleGuardState extends ConsumerState<IdleGuard> {
  Timer? idle;
  void bump() { idle?.cancel(); idle = Timer(const Duration(minutes: 5), () => ref.read(store).logout()); }
  @override
  void initState() { super.initState(); bump(); }
  @override
  void dispose() { idle?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Listener(onPointerDown: (_) => bump(), onPointerMove: (_) => bump(), child: widget.child);
}

Future<void> leaveClass(BuildContext context, Store s) async {
  if (!await confirm(context, 'Sign this phone out of the class account?')) return;
  final error = await s.classSignOut();
  if (error != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
}

class Root extends ConsumerWidget {
  const Root({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(store);
    if (!s.signedIn) {
      return EntryForm(key: const ValueKey('class'), title: 'Sign in your class', labels: const ['Email', 'Password'], secret: const [false, true], action: (v) => s.classSignIn(v[0], v[1]));
    }
    final leave = TextButton(onPressed: () => leaveClass(context, s), child: const Text('Sign out of class account'));
    if (!s.allowed) {
      return Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Subscription needed, or connect to the internet to check it.', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        if (support.isNotEmpty) FilledButton(onPressed: () => launchUrl(waLink(support, 'I want to renew Hajri'), mode: LaunchMode.externalApplication), child: const Text('Renew on WhatsApp')),
        const SizedBox(height: 8),
        FilledButton.tonal(onPressed: s.checkSubscription, child: const Text('Check again')),
        TextButton(child: const Text('Download my data (owner)'), onPressed: () async {
          if (await ownerPin(context, s, 'Download all data')) await exportExcel(s);
        }),
        leave,
      ])))));
    }
    if (s.at == null) {
      return Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Text('Loading your class data...'), leave])));
    }
    if (s.teacher == null) {
      return EntryForm(key: const ValueKey('pin'), title: 'Hajri', footer: 'Crafted by @zyrac__', extra: leave, labels: const ['Username', 'PIN'], secret: const [false, true], action: (v) => s.login(v[0], v[1]));
    }
    if (s.teacher == 0 && s.db['pins']['owner'] == '1111') {
      return EntryForm(key: const ValueKey('setup'), title: 'Set your owner PIN', labels: const ['New PIN (6 to 8 digits)', 'Repeat PIN'], secret: const [true, true], action: (v) async {
        if (!validOwnerPin(v[0]) || v[0] != v[1]) return 'Use a harder PIN and type it twice';
        s.db['pins']['owner'] = v[0];
        s.log('Owner', 'Changed owner login');
        await s.changed();
        return null;
      });
    }
    return const Shell();
  }
}

class EntryForm extends StatefulWidget {
  const EntryForm({super.key, required this.title, required this.labels, required this.secret, required this.action, this.footer, this.extra});
  final String title;
  final String? footer;
  final Widget? extra;
  final List<String> labels;
  final List<bool> secret;
  final Future<String?> Function(List<String>) action;
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  late final fields = List.generate(widget.labels.length, (_) => TextEditingController());
  String? error;
  bool busy = false;
  Future<void> submit() async {
    setState(() => busy = true);
    final e = await widget.action([for (final f in fields) f.text]);
    if (mounted) setState(() { busy = false; error = e; });
  }
  @override
  void dispose() { for (final f in fields) { f.dispose(); } super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: ink, body: SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24),
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w800)),
      for (var i = 0; i < fields.length; i++) Padding(padding: const EdgeInsets.only(top: 12), child: TextField(controller: fields[i], obscureText: widget.secret[i], autocorrect: false,
        keyboardType: widget.labels[i].contains('PIN') ? TextInputType.number : widget.labels[i] == 'Email' ? TextInputType.emailAddress : null,
        decoration: InputDecoration(hintText: widget.labels[i]))),
      Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(error ?? '', style: const TextStyle(color: lime))),
      FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'Please wait...' : 'Continue')),
      if (widget.extra != null) widget.extra!,
      if (widget.footer != null) Padding(padding: const EdgeInsets.only(top: 24), child: Text(widget.footer!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54))),
    ]))))));
}

class Attendance extends ConsumerStatefulWidget {
  const Attendance({super.key});
  @override
  ConsumerState<Attendance> createState() => _AttendanceState();
}

class _AttendanceState extends ConsumerState<Attendance> {
  int? batch;
  DateTime picked = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(store);
    final batches = [...batchesFor(s.db, s.teacher ?? -1), if (s.teacher == 0 && studentsIn(s.db, 0, 0).isNotEmpty) {'id': 0, 'name': 'No batch'}];
    if (!batches.any((b) => b['id'] == batch)) batch = batches.isEmpty ? null : batches.first['id'] as int;
    final students = batch == null ? [] : studentsIn(s.db, s.teacher ?? -1, batch!);
    final day = picked.toIso8601String().substring(0, 10);
    final saved = Map<String, dynamic>.from(s.db['attendance'][day] ?? {});
    // Unsaved taps live in the store, so changing batch, date or logging out does not lose them.
    final key = '$day|$batch';
    final draft = s.drafts[key] ?? <String, String>{};
    String mark(dynamic st) => draft['${st['id']}'] ?? saved['${st['id']}'] ?? 'P';
    final absent = students.where((x) => mark(x) == 'A').length;

    return Scaffold(
      appBar: AppBar(title: const Text('Attendance'), actions: [
        TextButton.icon(icon: const Icon(Icons.calendar_today), label: Text(day), onPressed: () async {
          final d = await showDatePicker(context: context, initialDate: picked, firstDate: DateTime(2024), lastDate: DateTime.now());
          if (d != null) setState(() => picked = d);
        }),
        IconButton(icon: const Icon(Icons.logout), tooltip: 'Log out', onPressed: () async {
          if (s.drafts.isNotEmpty && !await confirm(context, 'Some attendance is not saved. It stays only while the app is open. Log out?')) return;
          s.logout();
        }),
      ]),
      body: Column(children: [
        if (s.error != null) Text(s.error!, style: const TextStyle(color: red)),
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          for (final b in batches) Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text('${b['name']}${s.drafts.containsKey('$day|${b['id']}') ? ' •' : ''}'), selected: b['id'] == batch,
            onSelected: (_) => setState(() => batch = b['id'] as int)))])),
        Padding(padding: const EdgeInsets.all(8), child: Text('${students.length - absent} present, $absent absent', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
        if (draft.isNotEmpty) const Text('Unsaved changes', style: TextStyle(color: red, fontWeight: FontWeight.w700)),
        Expanded(child: students.isEmpty ? const Center(child: Text('No students in your batches yet.')) : ListView(padding: const EdgeInsets.all(12), children: [
          for (final st in students) Card(color: mark(st) == 'A' ? red : Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: ListTile(minVerticalPadding: 16, title: Text('${st['name']}', style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text(mark(st) == 'A' ? 'Absent' : 'Present'),
              onTap: () => setState(() => s.drafts.putIfAbsent(key, () => {})['${st['id']}'] = mark(st) == 'A' ? 'P' : 'A')))])),
      ]),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(
        onPressed: students.isEmpty ? null : () async {
          final marks = {for (final x in students) '${x['id']}': mark(x)};
          final away = [for (final x in students) if (marks['${x['id']}'] == 'A') x];
          final changedMarks = students.where((x) => saved['${x['id']}'] != null && saved['${x['id']}'] != marks['${x['id']}']).length;
          s.db['attendance'][day] = {...saved, ...marks};
          if (changedMarks > 0 || day != DateTime.now().toIso8601String().substring(0, 10)) {
            s.log(s.teacher == 0 ? 'Owner' : 'Teacher', 'Changed attendance for $day: $changedMarks saved marks changed');
          }
          s.drafts.remove(key);
          await s.changed();
          if (!context.mounted) return;
          if (away.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Attendance saved')));
            return;
          }
          final missing = away.where((x) => '${x['phone'] ?? ''}'.isEmpty).length;
          await showModalBottomSheet<void>(context: context, builder: (_) => SafeArea(child: ListView(shrinkWrap: true, children: [
            ListTile(title: const Text('Attendance saved. Tell absent parents:'), subtitle: missing == 0 ? null : Text('$missing without a phone number. Add it under Students.')),
            for (final x in away) '${x['phone'] ?? ''}'.isEmpty
              ? ListTile(title: Text('${x['name']}'), subtitle: const Text('No phone number'), trailing: const Icon(Icons.phone_disabled, color: red))
              : ListTile(title: Text('${x['name']}'), trailing: const Icon(Icons.send), onTap: () => openWhatsApp('${x['phone']}', '${x['name']} was absent from class on $day.')),
          ])));
        },
        child: Text('Save attendance, $absent absent')))),
    );
  }
}
