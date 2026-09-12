import '../models/xray_type.dart';

class XRayData {
  static const List<XRayType> initialXRayTypes = [
    // --- DENTAL: 2D X-RAYS ---
    XRayType(
      id: 'den_01',
      name: 'Periapical (IOPA)',
      category: 'Dental',
      modality: '2D X-Ray',
      views: ['Standard'],
      tags: ['tooth', 'root canal', 'abscess'],
      basePrice: 50.0,
      reportPrice: 20.0,
      inputRequired: {
        'type': 'tooth_selector',
        'mode': 'single_or_multiple',
        'instruction': 'Select specific tooth/teeth.'
      },
    ),
    XRayType(
      id: 'den_02',
      name: 'Bitewing',
      category: 'Dental',
      modality: '2D X-Ray',
      views: ['Right', 'Left', 'Anterior'],
      tags: ['cavities', 'interproximal'],
      basePrice: 60.0,
      reportPrice: 25.0,
      inputRequired: {
        'type': 'tooth_selector',
        'mode': 'range_or_quadrant',
        'instruction': 'Select quadrant or tooth range (e.g., Molars).'
      },
    ),
    XRayType(
      id: 'den_03',
      name: 'Occlusal',
      category: 'Dental',
      modality: '2D X-Ray',
      views: ['Upper Arch', 'Lower Arch'],
      tags: ['impacted', 'floor of mouth'],
      basePrice: 70.0,
      reportPrice: 30.0,
      inputRequired: {
        'type': 'arch_selector',
        'mode': 'single_arch',
        'instruction': 'Select Maxilla (Upper) or Mandible (Lower).'
      },
    ),
    XRayType(
      id: 'den_04',
      name: 'Panoramic (OPG)',
      category: 'Dental',
      modality: '2D X-Ray',
      views: ['Standard'],
      tags: ['full mouth', 'wisdom teeth', 'jaw'],
      basePrice: 150.0,
      reportPrice: 50.0,
      inputRequired: {'type': 'none'},
    ),
    XRayType(
      id: 'den_05',
      name: 'Cephalometric Lateral',
      category: 'Dental',
      modality: '2D X-Ray',
      views: ['Lateral'],
      tags: ['orthodontics', 'braces'],
      basePrice: 180.0,
      reportPrice: 60.0,
      inputRequired: {'type': 'none'},
    ),
    // --- DENTAL: CBCT (3D) ---
    XRayType(
      id: 'den_cbct_s',
      name: 'CBCT - Small FOV (5x5cm)',
      category: 'Dental',
      modality: '3D CBCT',
      views: ['3D Volume'],
      tags: ['single tooth', 'endo', 'implant'],
      basePrice: 200.0,
      reportPrice: 80.0,
      inputRequired: {
        'type': 'tooth_selector',
        'mode': 'single_selection',
        'instruction': 'Select target tooth (ROI center).'
      },
    ),
    XRayType(
      id: 'den_cbct_m_quad',
      name: 'CBCT - Medium FOV (Quadrant)',
      category: 'Dental',
      modality: '3D CBCT',
      views: ['3D Volume'],
      tags: ['implants', 'bridge'],
      basePrice: 250.0,
      reportPrice: 100.0,
      inputRequired: {
        'type': 'quadrant_selector',
        'mode': 'single_quadrant',
        'instruction': 'Select specific Quadrant (UR, UL, LL, LR).'
      },
    ),
    XRayType(
      id: 'den_cbct_m_arch',
      name: 'CBCT - Medium FOV (Single Arch)',
      category: 'Dental',
      modality: '3D CBCT',
      views: ['3D Volume'],
      tags: ['full arch', 'all on 4'],
      basePrice: 300.0,
      reportPrice: 100.0,
      inputRequired: {
        'type': 'arch_selector',
        'mode': 'single_arch',
        'instruction': 'Select Maxilla (Upper) or Mandible (Lower).'
      },
    ),
    XRayType(
      id: 'den_cbct_biarch',
      name: 'CBCT - Large FOV (Both Arches)',
      category: 'Dental',
      modality: '3D CBCT',
      views: ['3D Volume'],
      tags: ['bimax', 'ortho', 'airway'],
      basePrice: 400.0,
      reportPrice: 120.0,
      inputRequired: {'type': 'none'},
    ),
    XRayType(
      id: 'den_cbct_tmj',
      name: 'CBCT - TMJ Series',
      category: 'Dental',
      modality: '3D CBCT',
      views: ['Open Mouth', 'Closed Mouth'],
      tags: ['joint', 'pain', 'clicking'],
      basePrice: 350.0,
      reportPrice: 100.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'multi_side',
        'instruction': 'Select Left, Right, or Bilateral.'
      },
    ),
    // --- BODY: HEAD & NECK ---
    XRayType(
      id: 'head_skull',
      name: 'Skull Series',
      category: 'Head & Neck',
      modality: '2D X-Ray',
      views: ['AP', 'Lateral', "Towne's"],
      tags: ['fracture', 'trauma'],
      basePrice: 120.0,
      reportPrice: 40.0,
      inputRequired: {'type': 'none'},
    ),
    XRayType(
      id: 'head_pns',
      name: 'Paranasal Sinuses (PNS)',
      category: 'Head & Neck',
      modality: '2D X-Ray',
      views: ['Waters', 'Caldwell'],
      tags: ['sinusitis', 'blocked nose'],
      basePrice: 100.0,
      reportPrice: 30.0,
      inputRequired: {'type': 'none'},
    ),
    // --- BODY: CHEST & ABDOMEN ---
    XRayType(
      id: 'chest_cxr',
      name: 'Chest X-Ray',
      category: 'Chest & Abdomen',
      modality: '2D X-Ray',
      views: ['PA', 'Lateral'],
      tags: ['lungs', 'heart', 'pneumonia'],
      basePrice: 100.0,
      reportPrice: 30.0,
      inputRequired: {'type': 'none'},
    ),
    // --- BODY: SPINE ---
    XRayType(
      id: 'spine_c',
      name: 'Cervical Spine',
      category: 'Spine',
      modality: '2D X-Ray',
      views: ['AP', 'Lateral', 'Peg'],
      tags: ['neck pain', 'whiplash'],
      basePrice: 150.0,
      reportPrice: 40.0,
      inputRequired: {'type': 'none'},
    ),
    XRayType(
      id: 'spine_l',
      name: 'Lumbar Spine',
      category: 'Spine',
      modality: '2D X-Ray',
      views: ['AP', 'Lateral', 'Oblique'],
      tags: ['lower back pain', 'disc'],
      basePrice: 150.0,
      reportPrice: 40.0,
      inputRequired: {'type': 'none'},
    ),
    // --- BODY: UPPER LIMB ---
    XRayType(
      id: 'up_shld',
      name: 'Shoulder Series',
      category: 'Upper Limb',
      modality: '2D X-Ray',
      views: ['AP', 'Axillary', 'Y-View'],
      tags: ['dislocation', 'fracture'],
      basePrice: 120.0,
      reportPrice: 30.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Shoulder.'
      },
    ),
    XRayType(
      id: 'up_elb',
      name: 'Elbow',
      category: 'Upper Limb',
      modality: '2D X-Ray',
      views: ['AP', 'Lateral'],
      tags: ['arm', 'joint'],
      basePrice: 100.0,
      reportPrice: 30.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Elbow.'
      },
    ),
    XRayType(
      id: 'up_wrist',
      name: 'Wrist',
      category: 'Upper Limb',
      modality: '2D X-Ray',
      views: ['PA', 'Lateral', 'Oblique'],
      tags: ['hand', 'fracture'],
      basePrice: 100.0,
      reportPrice: 30.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Wrist.'
      },
    ),
    XRayType(
      id: 'up_scaph',
      name: 'Scaphoid Series (Wrist)',
      category: 'Upper Limb',
      modality: '2D X-Ray',
      views: ['PA Ulnar Deviation', 'Oblique'],
      tags: ['snuffbox pain', 'navicular'],
      basePrice: 120.0,
      reportPrice: 30.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Wrist.'
      },
    ),
    XRayType(
      id: 'up_hand',
      name: 'Hand / Finger',
      category: 'Upper Limb',
      modality: '2D X-Ray',
      views: ['PA', 'Oblique', 'Lateral'],
      tags: ['fracture', 'digits'],
      basePrice: 90.0,
      reportPrice: 25.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Hand.'
      },
    ),
    // --- BODY: LOWER LIMB ---
    XRayType(
      id: 'low_hip',
      name: 'Hip Joint',
      category: 'Lower Limb',
      modality: '2D X-Ray',
      views: ['AP', 'Frog-Leg Lateral'],
      tags: ['fracture', 'arthritis'],
      basePrice: 120.0,
      reportPrice: 40.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Hip.'
      },
    ),
    XRayType(
      id: 'low_knee',
      name: 'Knee Series',
      category: 'Lower Limb',
      modality: '2D X-Ray',
      views: ['AP', 'Lateral', 'Skyline'],
      tags: ['joint', 'knee cap', 'pain'],
      basePrice: 120.0,
      reportPrice: 40.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Knee.'
      },
    ),
    XRayType(
      id: 'low_ank',
      name: 'Ankle Series',
      category: 'Lower Limb',
      modality: '2D X-Ray',
      views: ['AP', 'Lateral', 'Mortise'],
      tags: ['sprain', 'fracture'],
      basePrice: 120.0,
      reportPrice: 40.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Ankle.'
      },
    ),
    XRayType(
      id: 'low_foot',
      name: 'Foot',
      category: 'Lower Limb',
      modality: '2D X-Ray',
      views: ['AP', 'Oblique', 'Lateral'],
      tags: ['toes', 'metatarsals'],
      basePrice: 100.0,
      reportPrice: 30.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'single_side',
        'instruction': 'Select Left or Right Foot.'
      },
    ),
    // --- SPECIALIZED / CONTRAST ---
    XRayType(
      id: 'con_hsg',
      name: 'Hysterosalpingogram (HSG)',
      category: 'Contrast/Functional',
      modality: 'Fluoroscopy',
      views: ['AP', 'Oblique'],
      tags: ['uterus', 'infertility'],
      basePrice: 500.0,
      reportPrice: 150.0,
      inputRequired: {'type': 'none'},
    ),
    XRayType(
      id: 'con_ivp',
      name: 'IVP (Intravenous Pyelogram)',
      category: 'Contrast/Functional',
      modality: 'Fluoroscopy',
      views: ['Timed Series'],
      tags: ['kidney', 'dye'],
      basePrice: 600.0,
      reportPrice: 150.0,
      inputRequired: {'type': 'none'},
    ),
    XRayType(
      id: 'mammo',
      name: 'Mammography',
      category: "Women's Health",
      modality: 'Mammography',
      views: ['CC', 'MLO'],
      tags: ['breast', 'screening'],
      basePrice: 200.0,
      reportPrice: 80.0,
      inputRequired: {
        'type': 'side_selector',
        'mode': 'multi_side',
        'instruction': 'Select Left, Right, or Bilateral.'
      },
    ),
  ];

  static const Map<String, dynamic> referenceData = {
    'quadrants': [
      {'id': 'UR', 'name': 'Upper Right', 'fdi_range': '11-18'},
      {'id': 'UL', 'name': 'Upper Left', 'fdi_range': '21-28'},
      {'id': 'LL', 'name': 'Lower Left', 'fdi_range': '31-38'},
      {'id': 'LR', 'name': 'Lower Right', 'fdi_range': '41-48'}
    ],
    // Teeth map would be quite large, 
    // maybe we can implement it as a helper function instead of a massive static list 
    // if we need it for the UI later.
  };
}
