@TestOn('browser')
library;

import 'package:azo_clinic/services/local_db_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('local cache works in the browser without SQLite', () async {
    final db = LocalDbService();
    await db.saveMasterData('pharmacy_drugs', {'id': 'd1', 'clinicId': 'c1', 'name': 'solotik'}, isSynced: false);
    expect(await db.getMasterData('pharmacy_drugs', 'c1'), [{'id': 'd1', 'clinicId': 'c1', 'name': 'solotik'}]);
    expect(await db.getUnsyncedMasterDataIds('pharmacy_drugs', 'c1'), {'d1'});
    await db.updateMasterDataSyncStatus('pharmacy_drugs', 'd1', true);
    expect(await db.getUnsyncedMasterDataIds('pharmacy_drugs', 'c1'), isEmpty);
    expect(await db.isTableEmpty('pharmacy_drugs', clinicId: 'c1'), isFalse);
    await db.reconcileMasterData('pharmacy_drugs', 'c1', []);
    expect(await db.isMasterDataEmpty('pharmacy_drugs', 'c1'), isTrue);

    await db.saveMasterData('pharmacy_categories', {'id': 'form_Tablet', 'type': 'form', 'name': 'Tablet'});
    expect(await db.getPharmacyCategoryNames('form'), ['Tablet']);

    await db.saveEntity('notes', {'id': 'n1', 'clinicId': 'c1'});
    expect(await db.getUnsyncedEntityIds('notes', 'c1'), {'n1'});
    await db.deleteEntity('notes', 'n1');
    expect(await db.isEntityCacheEmpty('notes', 'c1'), isTrue);
  });
}
