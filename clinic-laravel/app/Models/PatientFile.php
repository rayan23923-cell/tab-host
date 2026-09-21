<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class PatientFile extends Model
{
    use BelongsToClinic;

    public const KINDS = ['photo' => 'صورة', 'radiograph' => 'أشعة', 'model3d' => 'نموذج ثلاثي الأبعاد', 'document' => 'مستند'];

    protected $guarded = [];

    protected function casts(): array
    {
        return ['tooth_tags' => 'array'];
    }

    public function patient(): BelongsTo { return $this->belongsTo(Patient::class); }
    public function uploader(): BelongsTo { return $this->belongsTo(User::class, 'uploaded_by'); }

    public function isImage(): bool
    {
        return str_starts_with((string) $this->mime, 'image/');
    }
}
