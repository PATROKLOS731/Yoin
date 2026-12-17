import 'package:flutter_test/flutter_test.dart';
import 'package:yoin/main.dart';

void main() {
  test('YoinApp widget can be instantiated', () {
    const app = YoinApp();
    expect(app, isA<YoinApp>());
  });
}