<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Patient extends Model
{
    use BelongsToClinic;

    protected $guarded = [];

    protected function casts(): array
    {
        return [
            'birth_date' => 'date',
            'is_pregnant' => 'boolean',
            'is_archived' => 'boolean',
            'oral_examination' => 'array',
            'dental_chart' => 'array',
            'surface_statuses' => 'array',
            'primary_teeth' => 'array',
            'tooth_doctors' => 'array',
        ];
    }

    protected static function booted(): void
    {
        static::created(function (Patient $p) {
            if (! $p->file_no) {
                $p->forceFill(['file_no' => 'P-'.str_pad((string) $p->id, 5, '0', STR_PAD_LEFT)])->saveQuietly();
            }
        });
    }

    public function assignedDoctor(): BelongsTo { return $this->belongsTo(User::class, 'assigned_doctor_id'); }
    public function creator(): BelongsTo { return $this->belongsTo(User::class, 'created_by'); }
    public function conditions(): BelongsToMany
    {
        return $this->belongsToMany(MedicalCondition::class, 'patient_conditions')->withPivot('notes', 'added_at');
    }
    public function appointments(): HasMany { return $this->hasMany(Appointment::class); }
    public function plans(): HasMany { return $this->hasMany(TreatmentPlan::class); }
    public function payments(): HasMany { return $this->hasMany(Payment::class); }
    public function prescriptions(): HasMany { return $this->hasMany(Prescription::class); }
    public function followUps(): HasMany { return $this->hasMany(FollowUp::class); }
    public function files(): HasMany { return $this->hasMany(PatientFile::class); }

    public function totalCharges(): float
    {
        return (float) TreatmentPlanItem::whereIn('treatment_plan_id', $this->plans()->select('id'))->sum('cost');
    }

    public function totalPaid(): float
    {
        return (float) $this->payments()->sum('amount');
    }

    /** Positive = the patient still owes this much. */
    public function balance(): float
    {
        return round($this->totalCharges() - $this->totalPaid(), 2);
    }

    public function scopeSearch($query, ?string $term)
    {
        $term = trim((string) $term);
        if ($term === '') {
            return $query;
        }
        $like = '%'.str_replace(['%', '_'], ['\%', '\_'], $term).'%';

        return $query->where(fn ($q) => $q->where('name', 'like', $like)->orWhere('phone', 'like', $like)->orWhere('file_no', 'like', $like));
    }
}
