<?php

namespace App\Models;

use App\Support\ClinicContext;
use App\Support\Permissions;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;

class User extends Authenticatable
{
    use HasFactory, Notifiable;

    protected $fillable = [
        'name', 'email', 'password', 'role', 'clinic_id', 'extra_permissions', 'phone', 'specialty', 'is_active', 'must_change_password',
    ];

    protected $hidden = ['password', 'remember_token'];

    /** Same defaults as the table, so a freshly created model behaves like one loaded back. */
    protected $attributes = ['is_active' => true, 'must_change_password' => false];

    protected function casts(): array
    {
        return [
            'password' => 'hashed',
            'extra_permissions' => 'array',
            'is_active' => 'boolean',
            'must_change_password' => 'boolean',
            'last_login_at' => 'datetime',
        ];
    }

    public function clinic(): BelongsTo { return $this->belongsTo(Clinic::class); }

    public function roleLabel(): string
    {
        return $this->role === Permissions::SUPER_ADMIN ? 'المدير العام' : (Permissions::ROLES[$this->role] ?? $this->role);
    }

    public function isDoctor(): bool
    {
        return Permissions::isDoctor($this->role);
    }

    public function isSuperAdmin(): bool
    {
        return $this->role === Permissions::SUPER_ADMIN;
    }

    /** Staff of the current clinic. (Users are not globally scoped: logging in has to find them by email first.) */
    public function scopeOfCurrentClinic($query)
    {
        return $query->where('users.clinic_id', ClinicContext::id() ?? 0);
    }

    public function scopeDoctors($query)
    {
        return $query->ofCurrentClinic()->whereIn('role', ['doctor', 'dentist'])->where('is_active', true)->orderBy('name');
    }

    /** A URL such as /users/5 can only ever reach someone of the current clinic. */
    public function resolveRouteBinding($value, $field = null)
    {
        return $this->newQuery()->ofCurrentClinic()->where($field ?? $this->getRouteKeyName(), $value)->first();
    }
}
