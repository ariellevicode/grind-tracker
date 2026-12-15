import 'package:grind_tracker/app_controller.dart';
import 'package:grind_tracker/data/store.dart';
import 'package:grind_tracker/platform/idle.dart';

class FakeClock {
  DateTime now;
  FakeClock(this.now);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

class FakeIdle implements IdleSource {
  Duration? value = Duration.zero;
  @override
  Duration? idleTime() => value;
}

Future<AppController> makeController(
  FakeClock clock, {
  MemoryStore? store,
  FakeIdle? idle,
}) async {
  final c = AppController(
    store: store ?? MemoryStore(),
    clock: clock.call,
    idle: idle ?? FakeIdle(),
  );
  await c.init();
  return c;
}
