<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class TreatmentPlanItem extends Model
{
    use BelongsToClinic;

    public $timestamps = false;

    protected $guarded = [];

    protected function casts(): array
    {
        return ['is_done' => 'boolean', 'done_on' => 'date', 'cost' => 'float', 'expense' => 'float', 'doctor_percentage' => 'float'];
    }

    public function plan(): BelongsTo { return $this->belongsTo(TreatmentPlan::class, 'treatment_plan_id'); }

    /** What the doctor earns from this item: their percentage of what is left after the clinic's expense. */
    public function doctorShare(): float
    {
        return round(max(0, $this->cost - $this->expense) * $this->doctor_percentage / 100, 2);
    }
}
