import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/cost_provider.dart';
import '../providers/l10n_provider.dart';
import '../providers/permission_provider.dart';
import '../providers/service_provider.dart';
import '../services/doctor_share_store.dart';
import '../services/service_catalog_store.dart';
import '../widgets/treatment_entry_sheets.dart';

/// Settings > Services: the clinic's saved services and prices, with the doctors' shares one tap away.
///
/// The same list the new treatment and add-service windows offer, kept on the clinic server so
/// every device sees it. Services saved by the older version of this screen on this device become
/// the clinic's first list.
class ServicesManagementScreen extends StatefulWidget {
  const ServicesManagementScreen({super.key});

  @override
  State<ServicesManagementScreen> createState() => _ServicesManagementScreenState();
}

class _ServicesManagementScreenState extends State<ServicesManagementScreen> {
  final ServiceCatalogStore _store = ServiceCatalogStore();
  final DoctorShareStore _shares = DoctorShareStore();
  late final String _clinicId;

  @override
  void initState() {
    super.initState();
    _clinicId = context.read<PermissionProvider>().currentUser?.clinicId ?? 'main_clinic';
    _store.load(_clinicId, legacy: context.read<ServiceProvider>().services);
  }

  PriceLists _lists(PermissionProvider perms) => PriceLists(
        services: _store,
        shares: _shares,
        clinicId: _clinicId,
        canEditServices: perms.canModifyData,
        canEditPercents: canEditDoctorShares(perms),
      );

  void _openShares() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DoctorSharesScreen()));
  }

  @override
  void dispose() {
    _store.dispose();
    _shares.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perms = context.watch<PermissionProvider>();
    return ServiceCatalogSheet(
      asPage: true,
      arabic: context.watch<L10nProvider>().isArabic,
      currency: context.watch<CostProvider>().currency,
      lists: _lists(perms),
      onOpenShares: _openShares,
    );
  }
}

/// Only an admin (or whoever manages the clinic accounts) changes the doctors' shares; the
/// same rule as the new treatment window. Everyone else sees them.
bool canEditDoctorShares(PermissionProvider perms) =>
    perms.canModifyData && (perms.currentUser?.defaultRole == UserRole.admin || perms.canAccess('system_users'));

/// Settings > Doctors' shares: each doctor's fixed share, kept on the clinic server.
class DoctorSharesScreen extends StatefulWidget {
  const DoctorSharesScreen({super.key});

  @override
  State<DoctorSharesScreen> createState() => _DoctorSharesScreenState();
}

class _DoctorSharesScreenState extends State<DoctorSharesScreen> {
  final ServiceCatalogStore _store = ServiceCatalogStore();
  final DoctorShareStore _shares = DoctorShareStore();
  late final String _clinicId;

  @override
  void initState() {
    super.initState();
    _clinicId = context.read<PermissionProvider>().currentUser?.clinicId ?? 'main_clinic';
    _shares.load(_clinicId);
  }

  @override
  void dispose() {
    _store.dispose();
    _shares.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perms = context.watch<PermissionProvider>();
    return DoctorSharesSheet(
      asPage: true,
      arabic: context.watch<L10nProvider>().isArabic,
      doctors: doctorOptionsFromUsers(perms.users),
      lists: PriceLists(
        services: _store,
        shares: _shares,
        clinicId: _clinicId,
        canEditServices: false,
        canEditPercents: canEditDoctorShares(perms),
      ),
    );
  }
}
