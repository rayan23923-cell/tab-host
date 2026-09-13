import 'package:flutter/material.dart';
import 'dart:io';
import '../../models/cosmetic_service.dart';
import '../../models/drawing_stroke.dart';
import '../../providers/cosmetic_provider.dart';
import '../../providers/l10n_provider.dart';
import 'face_map_widget.dart';
import 'fullscreen_anatomy_map.dart';
import 'cosmetic_visit_sheet.dart';
import 'cosmetic_session_sheet.dart';
import 'cosmetic_image_comparison.dart';
import '../../providers/permission_provider.dart';
import '../../services/clinic_system_api_service.dart';
import 'package:provider/provider.dart';

/// Renders a before/after photo whether [path] is still only on local device storage or has
/// been uploaded to clinic-system — mirrors `_patientFileImage` in patient_details_screen.dart.
Widget _sessionCardImage(String path, {double? width, double? height, BoxFit? fit}) {
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return Image.network(api.absoluteFileUrl(path), width: width, height: height, fit: fit, headers: api.fileAuthHeaders);
  }
  return Image.file(File(path), width: width, height: height, fit: fit);
}

class CosmeticSessionCard extends StatelessWidget {
  final CosmeticSession session;
  final String patientSex;
  final CosmeticProvider provider;

  const CosmeticSessionCard({
    super.key, 
    required this.session, 
    required this.provider,
    this.patientSex = 'female'
  });

  @override
  Widget build(BuildContext context) {
    final s = session;
    final provider = context.watch<CosmeticProvider>();
    final permissions = context.watch<PermissionProvider>();
    final currentUser = permissions.currentUser;
    final bool isStaffRestricted = currentUser != null && 
        currentUser.defaultRole != UserRole.admin && 
        currentUser.defaultRole != UserRole.doctor;

    final visits = (session.visits).where((v) { // Changed session.visits to session.visits (assuming it's not nullable)
      if (!isStaffRestricted) return true;
      return v.staffId == currentUser.id;
    }).toList();

    if (isStaffRestricted && visits.isEmpty) return const SizedBox();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 2,
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _getServiceLabel(context, s.type),
                style: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal.shade800, fontSize: 12),
              ),
            ),
            const Spacer(),
            Text(
              '${s.priceUSD}\$',
              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black, fontSize: 16),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.calendar_today, size: 14, color: Colors.grey),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${context.read<L10nProvider>().translate("date_label")}: ${s.date.toString().split(' ')[0]}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: s.remainingUSD <= 0 ? Colors.green.shade50 : Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    s.remainingUSD <= 0 
                        ? context.read<L10nProvider>().translate('paid_status') 
                        : context.read<L10nProvider>().translate('due_status').replaceFirst('{amount}', s.remainingUSD.toString()),
                    style: TextStyle(
                      fontSize: 11, 
                      fontWeight: FontWeight.bold, 
                      color: s.remainingUSD <= 0 ? Colors.green.shade700 : Colors.orange.shade700
                    ),
                  ),
                ),
              ],
            ),
            if (s.priceUSD > 0) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (s.priceUSD - s.remainingUSD) / s.priceUSD,
                  backgroundColor: Colors.grey.shade200,
                  color: Colors.green.shade400,
                  minHeight: 6,
                ),
              ),
            ],
            const Divider(height: 16),
            if (s is LaserSession) ...[
              _buildDetailRow(Icons.location_on_outlined, '${context.read<L10nProvider>().translate("area_label")}: ${s.area}'),
              _buildDetailRow(Icons.settings_outlined, '${context.read<L10nProvider>().translate("machine_label")}: ${s.machine}'),
              _buildDetailRow(Icons.bolt, '${context.read<L10nProvider>().translate("settings")}: ${s.fluence}J/cm² - ${s.pulseDuration}ms - ${s.spotSize}mm'),
            ],
            if (s is BotoxSession) ...[
              _buildDetailRow(Icons.branding_watermark_outlined, '${context.read<L10nProvider>().translate("brand_label")}: ${s.brand}'),
              _buildDetailRow(Icons.replay_outlined, '${context.read<L10nProvider>().translate("retouch_label")}: ${s.isRetouch ? context.read<L10nProvider>().translate("yes_label") : context.read<L10nProvider>().translate("no_label")}'),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: s.areas.entries.map((e) => Chip(
                  label: Text('${e.key}: ${e.value}u', style: const TextStyle(fontSize: 10)),
                  backgroundColor: Colors.teal.shade50,
                  padding: EdgeInsets.zero,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                )).toList(),
              ),
            ],
            if (s is FillerSession) ...[
              _buildDetailRow(Icons.branding_watermark_outlined, '${context.read<L10nProvider>().translate("brand_label")}: ${s.brand}'),
              _buildDetailRow(Icons.straighten, '${context.read<L10nProvider>().translate("volume_label")}: ${s.volume}ml'),
              _buildDetailRow(Icons.qr_code, '${context.read<L10nProvider>().translate("batch_number_label")}: ${s.batchNumber}'),
            ],
            if (s is SkinCareSession) ...[
              _buildDetailRow(Icons.auto_awesome, '${context.read<L10nProvider>().translate("type_label")}: ${s.treatmentType}'),
              if (s.cocktail != null)
                _buildDetailRow(Icons.science_outlined, '${context.read<L10nProvider>().translate("cocktail_serums_label")}: ${s.cocktail}'),
            ],
            const SizedBox(height: 4),
            _buildDetailRow(Icons.note_alt_outlined, '${context.read<L10nProvider>().translate("notes")}: ${s.notes}'),

            // Show Map button if session has a drawing
            if (_hasDrawing(s))
              _buildMapButton(context, _getDrawing(s)!, _getSelectedPoints(s)),

            // Visits History
            if (visits.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(context.read<L10nProvider>().translate('visit_history_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
              const SizedBox(height: 8),
              ...visits.map((v) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                        Row(
                          children: [
                            Text(v.date.toString().split(' ')[0], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            const Spacer(),
                            if (v.paymentUSD > 0)
                              Text('${v.paymentUSD}\$', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.edit, size: 14, color: Colors.blue),
                              onPressed: () => _showEditVisit(context, v),
                              constraints: const BoxConstraints(),
                              padding: EdgeInsets.zero,
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 14, color: Colors.red),
                              onPressed: () => _confirmDeleteVisit(context, v.id),
                              constraints: const BoxConstraints(),
                              padding: EdgeInsets.zero,
                            ),
                          ],
                        ),
                          if (v.notes != null && v.notes!.isNotEmpty)
                            Text(v.notes!, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          Row(
                            children: [
                              if (v.strokeCount != null) ...[
                                Icon(Icons.bolt, size: 12, color: Colors.orange.shade700),
                                const SizedBox(width: 2),
                                Text(
                                  context.read<L10nProvider>().translate('pulses_label').replaceFirst('{count}', v.strokeCount.toString()),
                                  style: TextStyle(
                                    fontSize: 11, 
                                    fontWeight: FontWeight.bold,
                                    color: (s is LaserSession && provider.getMaxStrokes(s.machine) > 0 && v.strokeCount! > provider.getMaxStrokes(s.machine))
                                        ? Colors.red : Colors.orange.shade900,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (v.startTime != null) ...[
                                const Icon(Icons.access_time, size: 12, color: Colors.grey),
                                const SizedBox(width: 2),
                                Text(
                                  '${v.startTime!.format(context)}${v.endTime != null ? " - ${v.endTime!.format(context)}" : ""}',
                                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (v.staffName != null && v.staffName!.isNotEmpty) ...[
                                const Icon(Icons.person_outline, size: 12, color: Colors.grey),
                                const SizedBox(width: 2),
                                Text(v.staffName!, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                              ],
                            ],
                          ),
                          if (v.anatomyDrawing != null)
                            _buildMapButton(context, v.anatomyDrawing!, v.selectedPoints),
                          
                          _buildVisitImages(context, v),
                  ],
                ),
              )),
            ],

            const Divider(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showEditSession(context),
                  icon: const Icon(Icons.edit, size: 16),
                  label: Text(context.read<L10nProvider>().translate('edit'), style: const TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: Colors.teal,
                    side: BorderSide(color: Colors.teal.shade200),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () => _showAddVisit(context),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(context.read<L10nProvider>().translate('add_visit_btn'), style: const TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showAddVisit(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => CosmeticVisitSheet(
        session: session,
        provider: provider,
        patientSex: patientSex,
      ),
    );
  }

  void _showEditSession(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => CosmeticSessionSheet(
        type: session.type,
        provider: provider,
        patientId: session.patientId,
        patientSex: patientSex,
        existingSession: session,
      ),
    );
  }

  void _showEditVisit(BuildContext context, CosmeticVisit visit) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => CosmeticVisitSheet(
        session: session,
        provider: provider,
        patientSex: patientSex,
        existingVisit: visit,
      ),
    );
  }

  void _confirmDeleteVisit(BuildContext context, String visitId) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('delete_visit_title')),
        content: Text(l10n.translate('delete_visit_confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: () {
              provider.removeVisitFromSession(session.id, visitId);
              Navigator.pop(context);
            },
            child: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: Colors.teal.shade300),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  String _getServiceLabel(BuildContext context, CosmeticServiceType type) {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    switch (type) {
      case CosmeticServiceType.laser: return l10n.translate('laser_tab').toUpperCase();
      case CosmeticServiceType.botox: return l10n.translate('botox_tab').toUpperCase();
      case CosmeticServiceType.filler: return l10n.translate('filler_tab').toUpperCase();
      case CosmeticServiceType.skinCare: return l10n.translate('skin_care_tab').toUpperCase();
    }
  }

  bool _hasDrawing(CosmeticSession s) {
    if (s is LaserSession) return s.anatomyDrawing != null;
    if (s is BotoxSession) return s.anatomyDrawing != null;
    if (s is FillerSession) return s.anatomyDrawing != null;
    if (s is SkinCareSession) return s.anatomyDrawing != null;
    return false;
  }

  AnatomyDrawing? _getDrawing(CosmeticSession s) {
    if (s is LaserSession) return s.anatomyDrawing;
    if (s is BotoxSession) return s.anatomyDrawing;
    if (s is FillerSession) return s.anatomyDrawing;
    if (s is SkinCareSession) return s.anatomyDrawing;
    return null;
  }

  List<String> _getSelectedPoints(CosmeticSession s) {
    if (s is FillerSession) return s.injectionPoints;
    if (s is LaserSession) return s.injectionPoints;
    if (s is SkinCareSession) return s.injectionPoints;
    if (s is BotoxSession) return s.areas.keys.toList();
    return [];
  }

  Widget _buildMapButton(BuildContext context, AnatomyDrawing drawing, [List<String>? selectedPoints]) {
    final l10n = context.read<L10nProvider>();
    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: OutlinedButton.icon(
        icon: const Icon(Icons.map_outlined, size: 16),
        label: Text(drawing.anatomyType == AnatomyType.face ? l10n.translate('view_face_map') : l10n.translate('view_body_map'), style: const TextStyle(fontSize: 12)),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          foregroundColor: Colors.teal,
          side: BorderSide(color: Colors.teal.shade200),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => FullscreenAnatomyMap(
                sex: patientSex,
                drawing: drawing,
                selectedPoints: selectedPoints ?? [],
                onDrawingChanged: (_) {}, 
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildVisitImages(BuildContext context, CosmeticVisit v) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (v.beforeImagePaths.isNotEmpty)
              Expanded(
                child: _buildImageStrip(context.read<L10nProvider>().translate('before_label'), v.beforeImagePaths),
              ),
            if (v.afterImagePaths.isNotEmpty) ...[
              if (v.beforeImagePaths.isNotEmpty) const SizedBox(width: 8),
              Expanded(
                child: _buildImageStrip(context.read<L10nProvider>().translate('after_label'), v.afterImagePaths),
              ),
            ],
          ],
        ),
        if (v.beforeImagePaths.isNotEmpty && v.afterImagePaths.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8.0),
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => CosmeticImageComparison(
                      beforeImages: v.beforeImagePaths,
                      afterImages: v.afterImagePaths,
                      title: '${context.read<L10nProvider>().translate("comparison_title_prefix")} ${v.date.toString().split(' ')[0]}',
                    ),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.teal.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.teal.withOpacity(0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.compare, size: 14, color: Colors.teal),
                    const SizedBox(width: 6),
                    Text(context.read<L10nProvider>().translate('compare_photos_btn'), style: const TextStyle(fontSize: 10, color: Colors.teal, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildImageStrip(String label, List<String> paths) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 9, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        SizedBox(
          height: 48,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: paths.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 6.0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: _sessionCardImage(paths[index], width: 48, height: 48, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
