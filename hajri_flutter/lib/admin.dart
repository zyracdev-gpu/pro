import 'dart:typed_data';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'backup.dart';
import 'main.dart';
import 'rules.dart';
import 'screens.dart';
import 'store.dart';

Future<bool> exportExcel(Store s, {int? batch}) async {
  final book = Excel.createExcel();
  exportSheets(s.db, batch: batch).forEach((name, rows) {
    for (final row in rows) {
      book[name].appendRow([for (final v in row) v is int ? IntCellValue(v) : v is double ? DoubleCellValue(v) : TextCellValue('$v')]);
    }
  });
  book.delete('Sheet1');
  s.log('Owner', 'Exported ${batch == null ? 'all data' : 'a batch'} to Excel');
  final result = await Share.shareXFiles([XFile.fromData(Uint8List.fromList(book.encode()!), mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')], fileNameOverrides: ['hajri.xlsx']);
  await s.changed();
  return result.status != ShareResultStatus.dismissed;
}

Future<bool> ownerPin(BuildContext context, Store s, String what) async {
  var pin = '';
  final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(what),
    content: TextField(obscureText: true, keyboardType: TextInputType.number, onChanged: (v) => pin = v, decoration: const InputDecoration(labelText: 'Owner PIN')),
    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirm'))]));
  if (ok != true) return false;
  if (pin == s.db['pins']['owner']) return true;
  s.log('Owner', 'Failed login for owner: wrong PIN on delete');
  await s.changed();
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wrong PIN')));
  return false;
}

class Home extends ConsumerWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(store), db = s.db;
    final fees = db['fees'] as List, students = db['students'] as List, today = istDate(DateTime.now());
    final paid = [...fees.where((f) => f['status'] == 'paid'), ...(db['past'] ?? []) as List];
    final late = fees.where((f) => f['status'] == 'due' && '${f['due']}'.compareTo(today) < 0).toList();
    final days = ((db['attendance'] as Map).keys.map((k) => '$k').toList()..sort()).reversed.take(7).toList().reversed;
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text(t, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)));
    Widget tile(String a, String b, [Widget? end]) => Card(child: ListTile(title: Text(a), subtitle: Text(b), trailing: end));
    final watch = [for (final x in students) if ((attendancePct(db, x['id']) ?? 100) < 75 || late.any((f) => f['sid'] == x['id'])) x];

    final todayTab = ListView(padding: const EdgeInsets.all(12), children: [
      if (db['upi'] == 'yourname@bank') tile('Add your UPI ID', 'Settings tab'),
      if (fees.any((f) => f['status'] == 'check')) tile('Payments to approve', '${fees.where((f) => f['status'] == 'check').length} in Fees'),
      for (final b in db['batches'] as List)
        if (students.any((x) => x['batch'] == b['id'] && db['attendance'][today]?['${x['id']}'] == null)) tile('Attendance pending', '${b['name']}'),
      tile('To collect ₹${total(fees.where((f) => f['status'] != 'paid'))}', 'Collected ₹${total(paid)}, overdue ₹${total(late)}'),
      head('Attendance, last 7 saved days'),
      for (final d in days) Builder(builder: (_) {
        final m = (db['attendance'][d] as Map).values;
        final p = m.where((v) => v == 'P').length / m.length;
        return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [SizedBox(width: 90, child: Text(d)), Expanded(child: LinearProgressIndicator(value: p, minHeight: 10)), Text(' ${(p * 100).round()}%')]));
      }),
      head('Needs attention'),
      for (final x in watch) tile('${x['name']}', 'Attendance ${attendancePct(db, x['id']) ?? '-'}%, overdue ₹${total(late.where((f) => f['sid'] == x['id']))}'),
      head('Recent activity'),
      for (final l in ((db['log'] ?? []) as List).take(5)) tile('${l['text']}', '${l['who']}'),
      TextButton(child: const Text('Open audit log'), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Audit log')),
        body: ListView(children: [for (final l in (db['log'] ?? []) as List) ListTile(title: Text('${l['text']}'), subtitle: Text('${l['who']}, ${DateTime.fromMillisecondsSinceEpoch(l['t'] as int)}'))]))))),
    ]);

    final batchTab = ListView(padding: const EdgeInsets.all(12), children: [
      for (final b in db['batches'] as List) tile('${b['name']}', '${students.where((x) => x['batch'] == b['id']).length} students',
        IconButton(tooltip: 'Rename', icon: const Icon(Icons.edit), onPressed: () async {
          final v = await ask(context, 'Edit batch', ['Name', 'Start time']);
          if (v == null || v[0].trim().isEmpty || !context.mounted) return;
          b['name'] = v[0].trim();
          if (v[1].isNotEmpty) b['time'] = v[1];
          await done(context, s, null);
        })),
      head('Teacher PINs'),
      for (final t in db['teachers'] as List) tile('${t['name']}', '${t['user']}', TextButton(child: const Text('Reset PIN'), onPressed: () async {
        final v = await ask(context, 'New PIN', ['4 to 8 digits']);
        if (v == null || !context.mounted) return;
        if (!RegExp(r'^[0-9]{4,8}$').hasMatch(v[0])) return done(context, s, 'PIN needs 4 to 8 digits');
        t['pin'] = v[0];
        await done(context, s, null, 'Reset PIN for ${t['name']}');
      })),
    ]);

    Widget del(String kind, String name, Future<void> Function() run) => tile(name, kind, IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete, color: red), onPressed: () async {
      if (!await ownerPin(context, s, 'Delete $name?')) return;
      s.holding = true;
      try { await run(); } finally { s.holding = false; }
    }));
    final dataTab = ListView(padding: const EdgeInsets.all(12), children: [
      FilledButton(onPressed: () => exportExcel(s), child: const Text('Export all data')),
      for (final b in db['batches'] as List) tile('${b['name']}', 'Batch export', IconButton(tooltip: 'Export', icon: const Icon(Icons.download), onPressed: () => exportExcel(s, batch: b['id'] as int))),
      head('Delete'),
      for (final x in students) del('Student. An Excel copy is shared first', '${x['name']}', () async {
        final shared = await exportExcel(s, batch: (x['batch'] ?? 0) as int);
        if (!shared || !context.mounted || !await confirm(context, 'Have you saved the Excel file? Delete ${x['name']} now?')) return;
        deleteStudents(s.db, {x['id']}); s.log('Owner', 'Deleted student ${x['name']}'); await s.changed();
      }),
      for (final b in db['batches'] as List) del('Batch', '${b['name']}', () async { deleteBatch(s.db, b['id'] as int); s.log('Owner', 'Deleted batch ${b['name']}'); await s.changed(); }),
      for (final t in db['teachers'] as List) del('Teacher', '${t['name']}', () async { deleteTeacher(s.db, t['id'] as int); s.log('Owner', 'Deleted teacher ${t['name']}'); await s.changed(); }),
      for (final f in fees) del('Fee entry, due ${f['due']}, ${f['status']}', '₹${f['amt']} ${students.where((x) => x['id'] == f['sid']).map((x) => x['name']).join()}', () async {
        (s.db['fees'] as List).removeWhere((x) => x['id'] == f['id']); s.log('Owner', 'Deleted fee entry: ₹${f['amt']}'); await s.changed();
      }),
    ]);

    return DefaultTabController(length: 3, child: Scaffold(
      appBar: AppBar(title: const Text('Home'), bottom: const TabBar(tabs: [Tab(text: 'Today'), Tab(text: 'Batches'), Tab(text: 'Data')])),
      body: TabBarView(children: [todayTab, batchTab, dataTab])));
  }
}

/// Extra owner settings: PIN change and monthly plans.
List<Widget> ownerSettings(BuildContext context, Store s) => [
  Card(child: ListTile(leading: const Icon(Icons.download), title: const Text('Download backup'), subtitle: const Text('All class data in one file on this phone'), onTap: () => downloadBackup(context, s))),
  Card(child: ListTile(leading: const Icon(Icons.restore), title: const Text('Restore backup'), subtitle: const Text('Replace class data from a backup file'), onTap: () => restoreBackup(context, s))),
  Card(child: ListTile(title: const Text('Change owner login'), onTap: () async {
    final v = await ask(context, 'Owner login', ['Username', 'Current PIN', 'New PIN', 'Repeat new PIN']);
    if (v == null || !context.mounted) return;
    final u = v[0].trim().toLowerCase();
    if (v[1] != s.db['pins']['owner'] || !validOwnerPin(v[2]) || v[2] != v[3] || !RegExp(r'^[a-z0-9._]{3,20}$').hasMatch(u) || (s.db['teachers'] as List).any((t) => t['user'] == u)) {
      return done(context, s, 'Check the username and PINs');
    }
    s.db['user'] = u;
    s.db['pins']['owner'] = v[2];
    await done(context, s, null, 'Changed owner login');
  })),
  Card(child: ListTile(title: const Text('Add monthly fee for all students'), onTap: () async {
    final v = await ask(context, 'Monthly fee from next month', ['Amount', 'Due day (1 to 28)']);
    if (v == null || !context.mounted) return;
    final amt = int.tryParse(v[0]) ?? 0, day = int.tryParse(v[1]) ?? 0;
    if (amt <= 0 || day < 1 || day > 28) return done(context, s, 'Check the amount and day');
    ((s.db['plans'] ??= []) as List).add(<String, dynamic>{'id': newId(), 'batch': 'all', 'amt': amt, 'day': day, 'last': istDate(DateTime.now()).substring(0, 7)});
    await done(context, s, null, 'Monthly fee of ₹$amt set');
  })),
  for (final p in (s.db['plans'] ?? []) as List) Card(child: ListTile(title: Text('₹${p['amt']} monthly, day ${p['day']}'), trailing: TextButton(child: const Text('Stop'), onPressed: () async {
    (s.db['plans'] as List).remove(p);
    await done(context, s, null);
  }))),
];
