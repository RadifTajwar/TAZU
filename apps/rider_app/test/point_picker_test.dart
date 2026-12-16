import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/widgets/point_picker.dart';
import 'package:tazu_core/tazu_core.dart';

const chankharpul = GeoPoint(23.7236, 90.3985);
const moghbazar = GeoPoint(23.7521, 90.4054);
const nearChankharpul = GeoPoint(23.7240, 90.3990);
const nearMoghbazar = GeoPoint(23.7515, 90.4050);

void main() {
  test('first tap sets the pickup, second the dropoff', () {
    final p = PointPicker();
    expect(p.next, PointTarget.pickup);
    expect(p.tap(chankharpul), PointTarget.pickup);
    expect(p.next, PointTarget.dropoff);
    expect(p.tap(moghbazar), PointTarget.dropoff);
    expect(p.complete, isTrue);
    expect(p.next, isNull);
  });

  test('with both set, a tap moves the nearer pin (the pickup can be moved, not only the dropoff)', () {
    final p = PointPicker(pickup: chankharpul, dropoff: moghbazar);
    expect(p.tap(nearChankharpul), PointTarget.pickup);
    expect(p.pickup, nearChankharpul);
    expect(p.dropoff, moghbazar);
    expect(p.tap(nearMoghbazar), PointTarget.dropoff);
    expect(p.dropoff, nearMoghbazar);
  });

  test('choosing a row makes the next tap set that point, once', () {
    final p = PointPicker(pickup: chankharpul, dropoff: moghbazar);
    p.select(PointTarget.pickup);
    expect(p.next, PointTarget.pickup);
    expect(p.tap(nearMoghbazar), PointTarget.pickup); // even though it is next to the dropoff
    expect(p.selected, isNull);
    p.select(PointTarget.dropoff);
    p.select(PointTarget.dropoff); // pressing again unselects
    expect(p.selected, isNull);
  });

  test('clearing a point makes the next tap set it again', () {
    final p = PointPicker(pickup: chankharpul, dropoff: moghbazar);
    p.clear(PointTarget.pickup);
    expect(p.pickup, isNull);
    expect(p.complete, isFalse);
    expect(p.next, PointTarget.pickup);
    p.tap(nearChankharpul);
    expect(p.pickup, nearChankharpul);
    p.clearAll();
    expect(p.isEmpty, isTrue);
  });

  test('undo steps back through every change', () {
    final p = PointPicker();
    expect(p.canUndo, isFalse);
    p
      ..tap(chankharpul)
      ..tap(moghbazar)
      ..tap(nearMoghbazar)
      ..clear(PointTarget.pickup);
    p.undo();
    expect((p.pickup, p.dropoff), (chankharpul, nearMoghbazar));
    p.undo();
    expect((p.pickup, p.dropoff), (chankharpul, moghbazar));
    p.undo();
    p.undo();
    expect(p.isEmpty, isTrue);
    expect(p.canUndo, isFalse);
    p.undo(); // nothing left: no error
  });

  test('clearing what is already empty is not an undo step', () {
    final p = PointPicker()..clear(PointTarget.dropoff);
    p.clearAll();
    expect(p.canUndo, isFalse);
  });
}
