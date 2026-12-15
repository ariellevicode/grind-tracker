/// Grind Tracker rules (spec section 2): days with a rollover hour,
/// productive days, streak, optional rest days, net balance, bought days
/// off, short days covered from the balance, and debt.
///
/// Pure Dart: no UI, no Firebase. See ASSUMPTIONS.md for every choice made
/// where the spec left room.
library;

export 'src/day.dart';
export 'src/ledger.dart';
export 'src/records.dart';
export 'src/settings.dart';
