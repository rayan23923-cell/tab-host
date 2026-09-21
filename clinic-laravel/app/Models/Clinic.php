<?php

namespace App\Models;

use App\Support\ClinicContext;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Clinic extends Model
{
    protected $guarded = [];

    protected function casts(): array
    {
        return ['is_active' => 'boolean', 'deactivated_at' => 'datetime', 'server_checked_at' => 'datetime', 'server_online_at' => 'datetime'];
    }

    public function users(): HasMany { return $this->hasMany(User::class); }

    public function activate(): void
    {
        $this->update(['is_active' => true, 'deactivated_at' => null, 'deactivation_reason' => null]);
    }

    public function deactivate(?string $reason = null): void
    {
        $this->update(['is_active' => false, 'deactivated_at' => now(), 'deactivation_reason' => $reason]);
    }

    /** Counts for the super admin's overview. Reads across the clinic's data without becoming a member of it. */
    public function stats(): array
    {
        $id = $this->id;
        $count = fn (string $model) => $model::withoutGlobalScopes()->where('clinic_id', $id)->count();

        return [
            'users' => User::where('clinic_id', $id)->count(),
            'patients' => $count(Patient::class),
            'appointments' => $count(Appointment::class),
            'last_activity' => ActivityLog::withoutGlobalScopes()->where('clinic_id', $id)->max('created_at'),
        ];
    }

    public static function current(): ?self
    {
        $id = ClinicContext::id();

        return $id ? static::find($id) : null;
    }
}
