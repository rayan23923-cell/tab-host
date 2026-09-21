<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Appointment extends Model
{
    use BelongsToClinic;

    public const STATUSES = [
        'scheduled' => 'محجوز',
        'confirmed' => 'مؤكد',
        'arrived' => 'وصل',
        'in_progress' => 'قيد المعالجة',
        'completed' => 'مكتمل',
        'cancelled' => 'ملغي',
        'no_show' => 'لم يحضر',
    ];

    /** Statuses that no longer occupy the doctor's time. */
    public const FREE_STATUSES = ['cancelled', 'no_show'];

    protected $guarded = [];

    protected function casts(): array
    {
        return ['starts_at' => 'datetime', 'ends_at' => 'datetime'];
    }

    public function patient(): BelongsTo { return $this->belongsTo(Patient::class); }
    public function doctor(): BelongsTo { return $this->belongsTo(User::class, 'doctor_id'); }

    public function statusLabel(): string
    {
        return self::STATUSES[$this->status] ?? $this->status;
    }

    /** Appointments of $doctorId that overlap [$start, $end), ignoring cancelled ones and $ignoreId. */
    public static function conflicts(int $doctorId, \DateTimeInterface $start, \DateTimeInterface $end, ?int $ignoreId = null)
    {
        return static::query()
            ->where('doctor_id', $doctorId)
            ->whereNotIn('status', self::FREE_STATUSES)
            ->where('starts_at', '<', $end)
            ->where('ends_at', '>', $start)
            ->when($ignoreId, fn ($q) => $q->where('id', '!=', $ignoreId));
    }
}
