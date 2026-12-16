import 'package:material_ui/material_ui.dart';

import '../api/trips_api.dart';
import '../models/geo_point.dart';

/// Fills a place's name field from the map point, unless the person typed their own.
///
/// A field counts as "theirs" once its text differs from the last name filled
/// in here, so moving a pin renames it only if they never edited the name.
class PlaceNames {
  PlaceNames(this._api);

  final TripsApi _api;
  final _filled = <TextEditingController, String>{};
  final _pending = <TextEditingController, GeoPoint>{};

  Future<void> fill(TextEditingController field, GeoPoint p) async {
    final text = field.text.trim();
    if (text.isNotEmpty && text != _filled[field]) return; // typed by the person
    _pending[field] = p;
    final name = await _api.placeName(p);
    // Only the latest tap for this field, and only if nobody typed meanwhile.
    if (_pending[field] != p || name.isEmpty) return;
    final now = field.text.trim();
    if (now.isNotEmpty && now != _filled[field]) return;
    _filled[field] = name;
    field.text = name;
  }

  /// Forget a field (e.g. its point was removed), so the next point names it again.
  void forget(TextEditingController field) {
    _pending.remove(field);
    if (field.text.trim() == _filled.remove(field)) field.clear();
  }
}
