/// Retained mainly for grouping/semantics now that every template (bar Freestyle) has its own
/// [PhotoTemplate.assetPath] guide — a face/portrait framing vs. an intraoral/occlusal one.
enum PhotoTemplateGuide { face, teeth, none }

// The two guide-art viewBox shapes actually shipped (see assets/dental_guides/): a tall
// portrait frame for face shots, a wide frame for mouth close-ups.
const double _kFaceGuideAspectRatio = 670 / 880;
const double _kMouthGuideAspectRatio = 670 / 490;

/// One standardized dental-photography shot type, modeled after the fixed shot list dental
/// photography apps guide a clinician through (portraits, smiles, retracted intraoral views,
/// occlusal views) plus a "Freestyle" catch-all with no guide at all.
class PhotoTemplate {
  final String id;
  final String label;
  final PhotoTemplateGuide guide;

  /// SVG guide overlay drawn over the live camera preview for this shot, or null for no guide
  /// (Freestyle). Two ids reuse another template's artwork where no exact guide was supplied —
  /// see [flipVertical] for occlusal_lower, which mirrors occlusal_upper's.
  final String? assetPath;
  final double aspectRatio;
  final bool flipVertical;

  const PhotoTemplate(
    this.id,
    this.label,
    this.guide, {
    this.assetPath,
    this.aspectRatio = 1.0,
    this.flipVertical = false,
  });
}

const List<PhotoTemplate> kPhotoTemplates = [
  PhotoTemplate(
    'portrait_no_smile', 'Portrait No Smile', PhotoTemplateGuide.face,
    assetPath: 'assets/dental_guides/portrait_no_smile.svg', aspectRatio: _kFaceGuideAspectRatio,
  ),
  // No dedicated "smile" portrait guide was supplied — positioning is identical to the
  // no-smile portrait, only the patient's expression differs, so it reuses that artwork.
  PhotoTemplate(
    'portrait_smile', 'Portrait Smile', PhotoTemplateGuide.face,
    assetPath: 'assets/dental_guides/portrait_no_smile.svg', aspectRatio: _kFaceGuideAspectRatio,
  ),
  PhotoTemplate(
    'profile', 'Profile', PhotoTemplateGuide.face,
    assetPath: 'assets/dental_guides/profile.svg', aspectRatio: _kFaceGuideAspectRatio,
  ),
  PhotoTemplate(
    'smile_frontal', 'Smile Frontal', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/smile_frontal.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'smile_right', 'Smile Right', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/smile_right.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'smile_left', 'Smile Left', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/smile_left.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'retracted_anterior_closed', 'Retracted Anterior Closed', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/retracted_anterior_closed.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'retracted_anterior_open', 'Retracted Anterior Open', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/retracted_anterior_open.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'retracted_right', 'Retracted Right', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/retracted_right.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'retracted_left', 'Retracted Left', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/retracted_left.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  PhotoTemplate(
    'occlusal_upper', 'Occlusal Upper', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/occlusal_upper.svg', aspectRatio: _kMouthGuideAspectRatio,
  ),
  // No dedicated "lower" guide was supplied either — occlusal_upper's frame mirrors sensibly
  // for the lower arch, so it's reused flipped vertically rather than left unguided.
  PhotoTemplate(
    'occlusal_lower', 'Occlusal Lower', PhotoTemplateGuide.teeth,
    assetPath: 'assets/dental_guides/occlusal_upper.svg', aspectRatio: _kMouthGuideAspectRatio, flipVertical: true,
  ),
  PhotoTemplate('freestyle', 'Freestyle', PhotoTemplateGuide.none),
];
