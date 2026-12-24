import 'date_key.dart';
import 'time_of_day_key.dart';

/// Time source abstraction enabling deterministic unit & widget testing.
abstract class Clock {
  const Clock();

  DateTime now();

  DateKey today() => DateKey.fromDateTime(now());

  TimeOfDayKey nowTime() => TimeOfDayKey.fromDateTime(now());

  int nowMs() => now().millisecondsSinceEpoch;
}

class SystemClock extends Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

/// Mutable deterministic clock for tests.
class FakeClock extends Clock {
  FakeClock(this._current);

  DateTime _current;

  @override
  DateTime now() => _current;

  void setNow(DateTime next) => _current = next;

  void advance(Duration duration) => _current = _current.add(duration);
}
