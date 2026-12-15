import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/app_controller.dart';
import 'package:grind_tracker/data/docs.dart';
import 'package:grind_tracker/data/store.dart';

import 'helpers.dart';

final mon = Day(2026, 12, 14);
DateTime at(Day d, int h, [int m = 0]) =>
    DateTime(d.year, d.month, d.day, h, m);

/// Lets the stream events reach the other device.
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// One device: its own folder for the local copy, sharing [cloud].
class Device {
  final Directory dir;
  final String name;
  final MemoryRemote cloud;
  final String uid;
  late SyncStore store;
  late AppController c;
  static final all = <Device>[];

  Device(this.dir, this.name, this.cloud, {this.uid = 'u1'});

  FileStore get file => FileStore(File('${dir.path}/grind_data.json'));

  Future<AppController> open(FakeClock clock, {FakeIdle? idle}) async {
    store = SyncStore(
      remote: cloud.connect(),
      local: FileStore(File('${dir.path}/grind_data.json')),
      accountFile: File('${dir.path}/sync_account.txt'),
      uid: uid,
    );
    c = AppController(
      store: store,
      clock: clock.call,
      device: name,
      idle: idle ?? FakeIdle(),
    );
    await c.init();
    all.add(this);
    return c;
  }

  /// Waits for pending writes to the local copy.
  static Future<void> flushAll() async {
    await settle();
    for (final d in all) {
      d.c.dispose();
      await d.store.local.flush().catchError((Object _) {});
    }
    all.clear();
  }
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('grind'));
  tearDown(() async {
    await Device.flushAll();
    await tmp.delete(recursive: true);
  });

  Future<Directory> folder(String n) => Directory('${tmp.path}/$n').create();

  group('documents', () {
    test('data round-trips through documents', () async {
      final clock = FakeClock(at(mon, 9));
      final c = await makeController(clock);
      await c.addMilestone('INS');
      final m = c.milestones.single;
      final t = c.newTask(m.id)..title = 'שלום world';
      await c.saveTask(t);
      await c.start(taskId: t.id);
      clock.advance(const Duration(hours: 2));
      await c.pause();
      await c.addManual(at(mon, 7), at(mon, 8));
      await c.changeRules(c.todaySettings.copyWith(dailyGoalMinutes: 300));
      await c.chooseCover(mon.previous, CoverChoice.debt);

      final docs = toDocs(c.data, ledger: c.ledger);
      expect(docs.keys, contains(settingsPath));
      expect(docs.keys, contains(timerPath));
      expect(docs.keys.where((k) => k.startsWith('sessions/')), hasLength(2));
      expect(docs.keys, contains('tasks/${t.id}'));

      final stored = jsonDecode(jsonEncode(docs)) as Map<String, dynamic>;
      final back = fromDocs({
        for (final e in stored.entries) e.key: e.value as Map<String, dynamic>,
      });
      final a = c.data.toJson(), b = back.toJson();
      // Sessions come back in any order.
      for (final j in [a, b]) {
        (j['sessions'] as List).sort(
          (x, y) => (x['id'] as String).compareTo(y['id'] as String),
        );
      }
      expect(jsonEncode(b), jsonEncode(a));
    });

    test('numbers compare by value and key order does not matter', () {
      expect(deepEquals({'a': 2, 'b': 1}, {'b': 1.0, 'a': 2.0}), isTrue);
      expect(
        deepEquals(
          {
            'a': [1, 2],
          },
          {
            'a': [1, 3],
          },
        ),
        isFalse,
      );
      expect(
        diffDocs(
          {
            'tasks/a': {'x': 1},
            'tasks/b': {'x': 1},
          },
          {
            'tasks/a': {'x': 1.0},
            'tasks/c': {'x': 2},
          },
        ),
        {
          'tasks/c': {'x': 2},
          'tasks/b': null,
        },
      );
    });

    test('finished days are cached as day documents', () async {
      final clock = FakeClock(at(mon, 9));
      final c = await makeController(clock);
      clock.now = at(mon.next, 9);
      await c.addManual(at(mon.next, 6), at(mon.next, 7));
      final docs = toDocs(c.data, ledger: c.ledger);
      // Missed, and still waiting to see whether today pays the debt.
      expect(docs['days/$mon']!['state'], 'debtPending');
      expect(docs.containsKey('days/${mon.next}'), isFalse); // still running
    });
  });

  group('two devices', () {
    test('a change on one device shows up on the other', () async {
      final cloud = MemoryRemote();
      final clock = FakeClock(at(mon, 9));
      final laptop = await Device(
        await folder('l'),
        'laptop',
        cloud,
      ).open(clock);
      final phone = await Device(await folder('p'), 'phone', cloud).open(clock);
      expect(phone.data.firstDay, laptop.data.firstDay);

      await laptop.addMilestone('INS');
      await settle();
      expect(phone.milestones.single.title, 'INS');

      await phone.addManual(at(mon, 7), at(mon, 8));
      await settle();
      expect(laptop.data.sessions.single.manual, isTrue);
      expect(laptop.data.sessions.single.device, 'phone');
    });

    test('only changed documents are written', () async {
      final cloud = MemoryRemote();
      final clock = FakeClock(at(mon, 9));
      final c = await Device(await folder('l'), 'laptop', cloud).open(clock);
      await c.addMilestone('INS');
      final t = c.newTask(c.milestones.single.id)..title = 'one';
      await c.saveTask(t);
      final before = cloud.writes;
      final t2 = c.taskById(t.id)!.copy()..title = 'two';
      await c.saveTask(t2);
      expect(cloud.writes - before, 1);
      expect(cloud.docs['tasks/${t.id}']!['title'], 'two');
    });

    test('a device does not hear back its own writes', () async {
      final cloud = MemoryRemote();
      final clock = FakeClock(at(mon, 9));
      final d = Device(await folder('l'), 'laptop', cloud);
      final c = await d.open(clock);
      var heard = 0;
      d.store.remoteChanges.listen((_) => heard++);
      await c.addMilestone('INS');
      await c.start();
      await settle();
      expect(heard, 0);
    });

    test('the local copy follows the cloud, for offline use', () async {
      final cloud = MemoryRemote();
      final clock = FakeClock(at(mon, 9));
      final laptop = Device(await folder('l'), 'laptop', cloud);
      final phone = Device(await folder('p'), 'phone', cloud);
      await laptop.open(clock);
      await phone.open(clock);
      await laptop.c.addMilestone('INS');
      await settle();
      await phone.store.local.flush();
      final onPhone = await phone.file.load();
      expect(onPhone!.milestones.single.title, 'INS');
    });
  });

  group('first sign-in', () {
    test(
      'data already on the laptop is moved up to an empty account',
      () async {
        final dir = await folder('l');
        final clock = FakeClock(at(mon, 9));
        // Phase 2: local only.
        final local = AppController(
          store: FileStore(File('${dir.path}/grind_data.json')),
          clock: clock.call,
        );
        await local.init();
        await local.addMilestone('INS');
        await local.addManual(at(mon, 7), at(mon, 8));
        await (local.store as FileStore).flush();

        final cloud = MemoryRemote();
        final c = await Device(dir, 'laptop', cloud).open(clock);
        expect(c.milestones.single.title, 'INS');
        expect(
          cloud.docs.keys.where((k) => k.startsWith('milestones/')),
          hasLength(1),
        );
        expect(
          cloud.docs.keys.where((k) => k.startsWith('sessions/')),
          hasLength(1),
        );
        expect(File('${dir.path}/sync_account.txt').readAsStringSync(), 'u1');
      },
    );

    test(
      'an account with data wins; the old local file is kept aside',
      () async {
        final cloud = MemoryRemote();
        final clock = FakeClock(at(mon, 9));
        final laptop = await Device(
          await folder('l'),
          'laptop',
          cloud,
        ).open(clock);
        await laptop.addMilestone('From the cloud');

        final pdir = await folder('p');
        final old = AppController(
          store: FileStore(File('${pdir.path}/grind_data.json')),
          clock: clock.call,
        );
        await old.init();
        await old.addMilestone('Only on this device');
        await (old.store as FileStore).flush();

        final phone = await Device(pdir, 'phone', cloud).open(clock);
        expect(phone.milestones.single.title, 'From the cloud');
        final kept = pdir.listSync().whereType<File>().where(
          (f) => f.path.contains('before-sync'),
        );
        expect(kept, hasLength(1));
      },
    );

    test(
      "another account's local data is not moved into a new account",
      () async {
        final dir = await folder('l');
        final clock = FakeClock(at(mon, 9));
        final first = Device(dir, 'laptop', MemoryRemote(), uid: 'u1');
        await first.open(clock);
        await first.c.addMilestone('u1 data');
        await first.store.local.flush();

        final fresh = MemoryRemote();
        final second = await Device(
          dir,
          'laptop',
          fresh,
          uid: 'u2',
        ).open(clock);
        expect(second.milestones, isEmpty);
        expect(
          fresh.docs.keys.where((k) => k.startsWith('milestones/')),
          isEmpty,
        );
      },
    );
  });

  group('one timer across devices', () {
    test(
      'starting on the phone while the laptop runs asks to move it',
      () async {
        final cloud = MemoryRemote();
        final clock = FakeClock(at(mon, 9));
        final laptop = await Device(
          await folder('l'),
          'laptop',
          cloud,
        ).open(clock);
        final phone = await Device(
          await folder('p'),
          'phone',
          cloud,
        ).open(clock);

        await laptop.start();
        await settle();
        expect(phone.running, isTrue);
        expect(phone.timerElsewhere, isTrue);

        clock.advance(const Duration(hours: 1));
        expect(await phone.start(), 'laptop');
        expect(phone.timer!.device, 'laptop'); // nothing changed yet

        await phone.moveTimerHere();
        await settle();
        expect(laptop.timer!.device, 'phone');
        expect(laptop.timerElsewhere, isTrue);
        final s = laptop.data.sessions.single;
        expect(s.device, 'laptop');
        expect(s.end, at(mon, 10));

        clock.advance(const Duration(hours: 1));
        await phone.stop();
        await settle();
        expect(laptop.timer, isNull);
        expect(laptop.ledger.todayRecord!.workedMinutes, 120);
        expect(laptop.data.sessions.map((s) => s.device).toList()..sort(), [
          'laptop',
          'phone',
        ]);
      },
    );

    test('the phone can pause the laptop timer', () async {
      final cloud = MemoryRemote();
      final clock = FakeClock(at(mon, 9));
      final laptop = await Device(
        await folder('l'),
        'laptop',
        cloud,
      ).open(clock);
      final phone = await Device(await folder('p'), 'phone', cloud).open(clock);
      await laptop.start();
      await settle();
      clock.advance(const Duration(minutes: 40));
      await phone.pause();
      await settle();
      expect(laptop.running, isFalse);
      expect(laptop.data.sessions.single.device, 'laptop');
      // A paused timer is simply taken over by whoever resumes it.
      expect(await phone.start(), isNull);
      expect(phone.timer!.device, 'phone');
    });

    test('laptop idle detection leaves a timer on the phone alone', () async {
      final cloud = MemoryRemote();
      final clock = FakeClock(at(mon, 9));
      final idle = FakeIdle();
      final laptop = await Device(
        await folder('l'),
        'laptop',
        cloud,
      ).open(clock, idle: idle);
      final phone = await Device(await folder('p'), 'phone', cloud).open(clock);
      await phone.start();
      await settle();
      idle.value = const Duration(minutes: 30);
      clock.advance(const Duration(minutes: 30));
      laptop.tick();
      await settle();
      expect(laptop.idlePrompt, isNull);
      expect(phone.running, isTrue);
    });

    test(
      'kept idle time is saved even if the timer was stopped elsewhere',
      () async {
        final cloud = MemoryRemote();
        final clock = FakeClock(at(mon, 9));
        final idle = FakeIdle();
        final laptop = await Device(
          await folder('l'),
          'laptop',
          cloud,
        ).open(clock, idle: idle);
        final phone = await Device(
          await folder('p'),
          'phone',
          cloud,
        ).open(clock);
        await laptop.start();
        clock.advance(const Duration(minutes: 20));
        idle.value = const Duration(minutes: 10);
        laptop.tick(); // paused at 09:10
        await settle();
        await phone.stop();
        await settle();
        clock.advance(const Duration(minutes: 5));
        idle.value = Duration.zero;
        laptop.tick(); // back at 09:25
        await laptop.answerIdle(keep: true);
        await settle();
        expect(laptop.timer, isNull);
        expect(phone.data.sessions.where((s) => s.idleKept), hasLength(1));
        expect(phone.ledger.todayRecord!.workedMinutes, 25);
      },
    );
  });
}
