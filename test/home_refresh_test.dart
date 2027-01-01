import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/home_refresh.dart';

void main() {
  final cached = [
    {
      'media': {'tmdb_id': 1, 'title': 'Cached', 'type': 'movie'},
    },
  ];
  final fresh = [
    {
      'media': {'tmdb_id': 2, 'title': 'Fresh', 'type': 'movie'},
    },
  ];

  test('a failed refresh keeps the rows already shown', () {
    expect(
      rowsOnRefresh(previous: cached, fresh: fresh, failed: true),
      same(cached),
    );
  });

  test('a successful empty answer clears the rows', () {
    expect(
      rowsOnRefresh(previous: cached, fresh: const [], failed: false),
      isEmpty,
    );
  });

  test('a successful answer replaces the rows', () {
    expect(
      rowsOnRefresh(previous: cached, fresh: fresh, failed: false),
      same(fresh),
    );
  });
}
