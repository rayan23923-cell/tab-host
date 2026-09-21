<?php

namespace App\Models;

use App\Support\ClinicContext;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Facades\Auth;

class ActivityLog extends Model
{
    public $timestamps = false;

    protected $guarded = [];

    protected function casts(): array
    {
        return ['created_at' => 'datetime'];
    }

    protected static function booted(): void
    {
        // A clinic sees only its own trail; someone without a clinic (the super admin) sees every clinic's.
        static::addGlobalScope('clinic', function (Builder $query) {
            if ($id = ClinicContext::id()) {
                $query->where('activity_logs.clinic_id', $id);
            }
        });
    }

    public function clinic(): BelongsTo { return $this->belongsTo(Clinic::class); }

    /** Records who did what. Never throws: a logging problem must not break the action itself. */
    public static function record(string $action, ?Model $subject = null, ?string $description = null, ?int $clinicId = null): void
    {
        try {
            $user = Auth::user();
            static::create([
                'clinic_id' => $clinicId ?? ClinicContext::id(),
                'user_id' => $user?->id,
                'user_name' => $user?->name,
                'action' => $action,
                'subject_type' => $subject ? class_basename($subject) : null,
                'subject_id' => $subject?->getKey(),
                'description' => $description ? mb_substr($description, 0, 250) : null,
                'ip' => request()?->ip(),
                'created_at' => now(),
            ]);
        } catch (\Throwable $e) {
            report($e);
        }
    }
}
