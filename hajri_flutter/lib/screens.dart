import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin.dart';
import 'extras.dart';
import 'main.dart';
import 'rules.dart';
import 'store.dart';

Future<bool> confirm(BuildContext context, String text) async =>
    await showDialog<bool>(context: context, builder: (c) => AlertDialog(content: Text(text), actions: [
      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
      TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes'))])) ?? false;

Future<List<String>?> ask(BuildContext context, String title, List<String> labels) async {
  final fields = [for (final _ in labels) TextEditingController()];
  return showDialog<List<String>>(context: context, builder: (c) => AlertDialog(
    title: Text(title),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < labels.length; i++) TextField(controller: fields[i], decoration: InputDecoration(labelText: labels[i]),
        obscureText: labels[i].contains('PIN'),
        keyboardType: RegExp('PIN|digits|Amount|phone|UTR|Due day').hasMatch(labels[i]) ? TextInputType.number : null,
        readOnly: labels[i].startsWith('Due date') || labels[i].startsWith('Start time'),
        onTap: () async {
          if (labels[i].startsWith('Due date')) {
            final d = await showDatePicker(context: c, initialDate: DateTime.now(), firstDate: DateTime(2024), lastDate: DateTime(2035));
            if (d != null) fields[i].text = d.toIso8601String().substring(0, 10);
          } else if (labels[i].startsWith('Start time')) {
            final t = await showTimePicker(context: c, initialTime: TimeOfDay.now());
            if (t != null) fields[i].text = '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';
          }
        })])),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
      TextButton(onPressed: () => Navigator.pop(c, [for (final f in fields) f.text]), child: const Text('Save'))]));
}

Future<void> done(
  BuildContext c,
  Store s,
  String? error, [
  String? logText,
]) async {
  if (error != null) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(error)));
    return;
  }
  if (logText != null) s.log(s.teacher == 0 ? 'Owner' : 'Teacher', logText);
  await s.changed();
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(store), owner = s.teacher == 0;
    final pages = <(String, IconData, Widget)>[
      if (owner) ('Home', Icons.home_outlined, const Home()),
      ('Attendance', Icons.fact_check_outlined, const Attendance()),
      ('Fees', Icons.currency_rupee, const Fees()),
      ('Students', Icons.people_outline, const Students()),
      if (owner) ('Batches', Icons.grid_view, const Batches()),
      if (owner) ('Settings', Icons.settings_outlined, const Settings()),
    ];
    if (tab >= pages.length) tab = 0;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final pending = !same(s.db, s.base);
    final body = Column(children: [
      if (pending || s.error != null) Material(color: lime, child: SafeArea(bottom: false, child: Padding(padding: const EdgeInsets.all(8),
        child: Center(child: Text(pending ? 'Saved on this phone. Will sync when online.' : 'Offline. Showing saved data.'))))),
      Expanded(child: IndexedStack(index: tab, children: [for (final p in pages) p.$3])),
    ]);
    return Scaffold(
      body: !wide ? body : Row(children: [
        NavigationRail(selectedIndex: tab, indicatorColor: lime, labelType: NavigationRailLabelType.all, onDestinationSelected: (i) => setState(() => tab = i),
          destinations: [for (final p in pages) NavigationRailDestination(icon: Icon(p.$2), label: Text(p.$1))]),
        Expanded(child: body)]),
      bottomNavigationBar: wide ? null : NavigationBar(selectedIndex: tab, indicatorColor: lime, onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [for (final p in pages) NavigationDestination(icon: Icon(p.$2), label: p.$1)]));
  }
}

List visibleStudents(Store s) => [
  for (final x in s.db['students'] as List)
    if (s.teacher == 0 ||
        batchesFor(s.db, s.teacher!).any((b) => b['id'] == x['batch']))
      x,
];

class Fees extends ConsumerWidget {
  const Fees({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(store), owner = s.teacher == 0;
    final names = {for (final x in visibleStudents(s)) x['id']: '${x['name']}'};
    final fees = [
      for (final f in s.db['fees'] as List)
        if (names.containsKey(f['sid'])) f as Map,
    ];
    final day = istDate(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Fees')),
      floatingActionButton: owner
          ? FloatingActionButton.extended(
              heroTag: 'fee',
              label: const Text('Create fees'),
              onPressed: () async {
                final v = await ask(context, 'Fees for all students', [
                  'Amount',
                  'Due date',
                ]);
                if (v == null || !context.mounted) return;
                final amount = int.tryParse(v[0]) ?? 0;
                await done(
                  context,
                  s,
                  createFees(s.db, amount, v[1], null),
                  'Created fees of $amount, due ${v[1]}',
                );
              },
            )
          : null,
      body: fees.isEmpty
          ? const Center(child: Text('No fees yet'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              children: [
                for (final f in fees)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${names[f['sid']]}  ₹${f['amt']}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Due ${f['due']}, ${f['status'] == 'due'
                                ? 'unpaid'
                                : f['status'] == 'check'
                                ? 'UTR ${f['utr']} to approve'
                                : 'paid'}',
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (f['status'] == 'due') TextButton(child: const Text('Send QR'), onPressed: () {
  if (s.db['upi'] == 'yourname@bank') { done(context, s, 'Set the UPI ID in Settings first'); return; }
  Navigator.push(context, MaterialPageRoute(builder: (_) => ShareCard(qr: upiLink(s.db, f['amt'] as num, names[f['sid']]!),
    lines: ['${s.db['payee']}', '₹${f['amt']}', 'Fee for ${names[f['sid']]}, due ${f['due']}', 'UPI ID: ${s.db['upi']}'],
    text: 'Fee of ₹${f['amt']} for ${names[f['sid']]}. UPI ID: ${s.db['upi']}')));
}),
if (f['status'] == 'paid') TextButton(child: const Text('Receipt'), onPressed: () {
  final no = receiptNo(f['id'] as int);
  Navigator.push(context, MaterialPageRoute(builder: (_) => ShareCard(
    lines: ['${s.db['payee']}', '₹${f['amt']}', 'Fee receipt $no', 'Received from ${names[f['sid']]}', 'Due ${f['due']}', 'Paid on ${f['paidAt'] ?? 'not recorded'}', '${f['utr']}'.isEmpty ? 'Cash or manual entry' : 'UTR ${f['utr']}'],
    text: 'Receipt $no: ₹${f['amt']} received for ${names[f['sid']]}. Thank you.')));
}),
if (f['status'] == 'due')
                                TextButton(
                                  child: const Text('Save UTR'),
                                  onPressed: () async {
                                    final v = await ask(
                                      context,
                                      'UPI reference',
                                      ['12-digit UTR'],
                                    );
                                    if (v != null && context.mounted)
                                      await done(
                                        context,
                                        s,
                                        submitUtr(s.db, f, v[0]),
                                        'Saved UTR ${v[0]}',
                                      );
                                  },
                                ),
                              if (owner && f['status'] != 'paid')
                                TextButton(
                                  child: Text(
                                    f['status'] == 'check'
                                        ? 'Approve'
                                        : 'Cash received',
                                  ),
                                  onPressed: () async {
                                    final how = f['status'] == 'check'
                                        ? 'Marked paid'
                                        : 'Cash received';
                                    if (!await confirm(context, '$how: ₹${f['amt']} for ${names[f['sid']]}?')) return;
              markPaid(f, day);
                                    await done(
                                      context,
                                      s,
                                      null,
                                      '$how: ${f['amt']} for ${names[f['sid']]}',
                                    );
                                  },
                                ),
                              if (owner && f['status'] == 'check')
                                TextButton(
                                  child: const Text('Reject'),
                                  onPressed: () async {
                                    if (!await confirm(context, 'Reject this payment of ₹${f['amt']}?')) return;
              rejectFee(f);
                                    await done(
                                      context,
                                      s,
                                      null,
                                      'Rejected payment: ${names[f['sid']]}',
                                    );
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class Students extends ConsumerStatefulWidget {
  const Students({super.key});
  @override
  ConsumerState<Students> createState() => _StudentsState();
}

class _StudentsState extends ConsumerState<Students> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(store), owner = s.teacher == 0;
    final batchName = {
      for (final b in s.db['batches'] as List) b['id']: '${b['name']}',
    };
    final list = visibleStudents(s)
        .where(
          (x) => '${x['name']}'.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Students')),
      floatingActionButton: owner
          ? FloatingActionButton.extended(
              heroTag: 'student',
              label: const Text('Add student'),
              onPressed: () async {
                final batch = await showDialog<int>(
                  context: context,
                  builder: (c) => SimpleDialog(
                    title: const Text('Choose batch'),
                    children: [
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, 0),
                        child: const Text('No batch'),
                      ),
                      for (final e in batchName.entries)
                        SimpleDialogOption(
                          onPressed: () => Navigator.pop(c, e.key as int),
                          child: Text(e.value),
                        ),
                    ],
                  ),
                );
                if (batch == null || !context.mounted) return;
                final v = await ask(context, 'New student', [
                  'Name',
                  'Parent phone (10 digits)',
                ]);
                if (v != null && context.mounted)
                  await done(context, s, addStudent(s.db, v[0], v[1], batch));
              },
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (v) => setState(() => query = v),
              decoration: const InputDecoration(hintText: 'Search name'),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
              children: [
                for (final x in list)
                  Card(
                    child: ListTile(
                      title: Text('${x['name']}'),
                      subtitle: Text(
                        '${batchName[x['batch']] ?? 'No batch'}  ${x['phone'] ?? ''}',
                      ),
  onTap: !owner ? null : () async {
    final v = await ask(context, 'Edit ${x['name']}', ['New name (blank keeps it)', 'Parent phone (10 digits)']);
    if (v == null || !context.mounted) return;
    if (v[1].isNotEmpty && !RegExp(r'^[0-9]{10}$').hasMatch(v[1])) return done(context, s, 'Phone needs 10 digits');
    if (v[0].trim().isNotEmpty) x['name'] = v[0].trim();
    if (v[1].isNotEmpty) x['phone'] = v[1];
    await done(context, s, null);
  },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class Batches extends ConsumerWidget {
  const Batches({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(store);
    final teachers = s.db['teachers'] as List;
    final names = {for (final t in teachers) t['id']: '${t['name']}'};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Batches and teachers'),
        actions: [
          TextButton(
            child: const Text('+ Batch'),
            onPressed: () async {
              final v = await ask(context, 'New batch', [
                'Name',
                'Start time (HH:MM)',
              ]);
              if (v != null && context.mounted)
                await done(context, s, addBatch(s.db, v[0], v[1]));
            },
          ),
          TextButton(
            child: const Text('+ Teacher'),
            onPressed: () async {
              final v = await ask(context, 'New teacher', [
                'Name',
                'Username',
                'PIN',
              ]);
              if (v != null && context.mounted)
                await done(
                  context,
                  s,
                  addTeacher(s.db, v[0], v[1], v[2]),
                  'Added teacher ${v[0]}',
                );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final b in s.db['batches'] as List)
            Card(
              child: ListTile(
                title: Text('${b['name']}'),
                subtitle: Text(
                  '${b['time']}, ${names[b['teacher']] ?? 'No teacher'}',
                ),
                trailing: const Icon(Icons.edit),
                onTap: () async {
                  final id = await showDialog<int>(
                    context: context,
                    builder: (c) => SimpleDialog(
                      title: const Text('Assign teacher'),
                      children: [
                        SimpleDialogOption(
                          onPressed: () => Navigator.pop(c, 0),
                          child: const Text('No teacher'),
                        ),
                        for (final t in teachers)
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(c, t['id'] as int),
                            child: Text('${t['name']}'),
                          ),
                      ],
                    ),
                  );
                  if (id == null || !context.mounted) return;
                  b['teacher'] = id;
                  await done(context, s, null);
                },
              ),
            ),
        ],
      ),
    );
  }
}
