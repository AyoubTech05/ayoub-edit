import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/services.dart';

/// Every service tile must have its own route. The default branch of the tap
/// switch pops the screen, which from the outside looks like a tap that did
/// nothing, so a service without a case is a dead tap.
void main() {
  test('every service key is routed by its own case', () {
    final String src = File('lib/services.dart').readAsStringSync();
    final List<String> missing = <String>[];
    int total = 0;
    for (final ServiceSection s in kServiceSections) {
      for (final Service it in s.items) {
        total++;
        if (!src.contains("case '${it.key}':")) missing.add(it.key);
      }
    }
    print('ROUTES $total services, missing: ${missing.isEmpty ? "none" : missing.join(", ")}');
    expect(missing, isEmpty, reason: 'these service tiles fall through to the default pop');
  });

  test('no service key is duplicated', () {
    final List<String> keys = <String>[
      for (final ServiceSection s in kServiceSections)
        for (final Service it in s.items) it.key
    ];
    final Set<String> dupes = keys.toSet().where((String k) => keys.where((String o) => o == k).length > 1).toSet();
    print('ROUTES ${keys.length} keys, duplicates: ${dupes.isEmpty ? "none" : dupes.join(", ")}');
    expect(dupes, isEmpty);
  });
}
