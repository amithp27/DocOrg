import 'package:test/test.dart';
import 'package:vault_core/experimental_trip_folder.dart';

void main() {
  test('trip links multiple wallet items without copying or deleting them', () {
    final wallet = {'passport', 'visa', 'ticket', 'hotel', 'cab', 'coupon'};
    var first = ExperimentalTripFolder(id: 'trip-a', title: 'Sample trip');
    var second = ExperimentalTripFolder(id: 'trip-b', title: 'Another trip');
    for (final item in wallet) {
      first = first.link(item);
    }
    second = second.link('passport');
    expect(first.members, wallet);
    expect(first.link('passport').members.length, wallet.length);
    first = first.unlink('passport');
    expect(first.members, isNot(contains('passport')));
    expect(second.members, contains('passport'));
    expect(wallet, contains('passport'));
    expect(() => first.members.add('other'), throwsUnsupportedError);
  });

  test(
    'trip rejects invalid input and enforces a bounded membership count',
    () {
      expect(
        () => ExperimentalTripFolder(id: '', title: 'Trip'),
        throwsArgumentError,
      );
      expect(
        () => ExperimentalTripFolder(id: 'trip', title: ' '),
        throwsArgumentError,
      );
      var trip = ExperimentalTripFolder(id: 'trip', title: 'Trip');
      expect(() => trip.link(''), throwsArgumentError);
      for (var i = 0; i < ExperimentalTripFolder.maxMembers; i++) {
        trip = trip.link('item-$i');
      }
      expect(() => trip.link('extra'), throwsStateError);
      expect(
        trip.link('item-0').members.length,
        ExperimentalTripFolder.maxMembers,
      );
      trip = trip.unlink('item-0').link('extra');
      expect(trip.members, contains('extra'));
    },
  );
}
