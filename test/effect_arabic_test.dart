import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';

/// A look name is translated only when the whole name is known. A name left in
/// English reads deliberate; half a name in Arabic reads careless.
void main() {
  test('whole names and the leave warning read in Arabic', () {
    appLang.value = Lang.ar;
    final RegExp arabic = RegExp(r'[\u0600-\u06FF]');
    expect(effectText('This look will be lost.'), 'سيُفقد هذا التأثير.');
    for (final String n in <String>['Dreamy', 'Fairy', 'Hydrangea', 'Bridal', 'Cozy']) {
      expect(effectText(n), matches(arabic), reason: n);
    }
    expect(effectText('Hydrangea'), 'أورتانسيا');
    expect(effectText('Bridal'), 'زفاف');
    expect(effectText('Cozy'), 'دافئ');
    expect(effectText('Pixel Art'), 'فن البكسل');
    expect(effectText('Sun Café'), 'مقهى الشمس');
    expect(effectText('Bar Chic'), 'بار أنيق');
    appLang.value = Lang.en;
    expect(effectText('Dreamy'), 'Dreamy');
  });

  test('a name that is not known stays whole and in English', () {
    appLang.value = Lang.ar;
    // never word salad: an unknown compound name is returned untouched
    for (final String n in <String>['Anime: Santa Claus', 'Cartoon: Kids in Forest', 'Hillray']) {
      expect(effectText(n), n, reason: n);
    }
  });
}
