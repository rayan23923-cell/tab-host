/// The guide overlay drawn over the live camera preview for a given [PhotoTemplate] — kept
/// deliberately generic (an oval for a face/portrait framing, a rounded frame for an
/// intraoral/occlusal shot) rather than exact per-pose illustrations, which would need real
/// artwork for each of the 13 poses below.
enum PhotoTemplateGuide { face, teeth, none }

/// One standardized dental-photography shot type, modeled after the fixed shot list dental
/// photography apps guide a clinician through (portraits, smiles, retracted intraoral views,
/// occlusal views) plus a "Freestyle" catch-all with no guide at all.
class PhotoTemplate {
  final String id;
  final String label;
  final PhotoTemplateGuide guide;

  const PhotoTemplate(this.id, this.label, this.guide);
}

const List<PhotoTemplate> kPhotoTemplates = [
  PhotoTemplate('portrait_no_smile', 'Portrait No Smile', PhotoTemplateGuide.face),
  PhotoTemplate('portrait_smile', 'Portrait Smile', PhotoTemplateGuide.face),
  PhotoTemplate('profile', 'Profile', PhotoTemplateGuide.face),
  PhotoTemplate('smile_frontal', 'Smile Frontal', PhotoTemplateGuide.face),
  PhotoTemplate('smile_right', 'Smile Right', PhotoTemplateGuide.face),
  PhotoTemplate('smile_left', 'Smile Left', PhotoTemplateGuide.face),
  PhotoTemplate('retracted_anterior_closed', 'Retracted Anterior Closed', PhotoTemplateGuide.teeth),
  PhotoTemplate('retracted_anterior_open', 'Retracted Anterior Open', PhotoTemplateGuide.teeth),
  PhotoTemplate('retracted_right', 'Retracted Right', PhotoTemplateGuide.teeth),
  PhotoTemplate('retracted_left', 'Retracted Left', PhotoTemplateGuide.teeth),
  PhotoTemplate('occlusal_upper', 'Occlusal Upper', PhotoTemplateGuide.teeth),
  PhotoTemplate('occlusal_lower', 'Occlusal Lower', PhotoTemplateGuide.teeth),
  PhotoTemplate('freestyle', 'Freestyle', PhotoTemplateGuide.none),
];
