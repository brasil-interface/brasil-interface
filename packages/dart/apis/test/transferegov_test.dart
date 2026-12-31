import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/transferegov.dart' as transferegov;
import 'package:test/test.dart';

void main() {
  test('rejects lone surrogate in beneficiaryCnpj', () {
    expect(
      () => transferegov.listActionPlans(
        const transferegov.ActionPlanQuery(beneficiaryCnpj: '12\uD80034'),
      ),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.field,
          'field',
          'beneficiaryCnpj',
        ),
      ),
    );
  });
}
