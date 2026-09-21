<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class TreatmentPlan extends Model
{
    use BelongsToClinic;

    public const STATUSES = ['planned' => 'مخططة', 'in_progress' => 'قيد التنفيذ', 'completed' => 'مكتملة', 'cancelled' => 'ملغاة'];

    protected $guarded = [];

    protected function casts(): array
    {
        return ['planned_on' => 'date', 'tooth_ids' => 'array'];
    }

    public function patient(): BelongsTo { return $this->belongsTo(Patient::class); }
    public function doctor(): BelongsTo { return $this->belongsTo(User::class, 'doctor_id'); }
    public function items(): HasMany { return $this->hasMany(TreatmentPlanItem::class); }
    public function payments(): HasMany { return $this->hasMany(Payment::class); }

    public function total(): float { return (float) $this->items()->sum('cost'); }
    public function paid(): float { return (float) $this->payments()->sum('amount'); }
    public function remaining(): float { return round($this->total() - $this->paid(), 2); }
}
