<?php

namespace App\Models;

use App\Support\Permissions;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;

class User extends Authenticatable
{
    use HasFactory, Notifiable;

    protected $fillable = [
        'name', 'email', 'password', 'role', 'extra_permissions', 'phone', 'specialty', 'is_active', 'must_change_password',
    ];

    protected $hidden = ['password', 'remember_token'];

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

    public function roleLabel(): string
    {
        return Permissions::ROLES[$this->role] ?? $this->role;
    }

    public function isDoctor(): bool
    {
        return Permissions::isDoctor($this->role);
    }

    public function scopeDoctors($query)
    {
        return $query->whereIn('role', ['doctor', 'dentist'])->where('is_active', true)->orderBy('name');
    }
}
