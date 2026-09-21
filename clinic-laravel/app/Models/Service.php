<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Service extends Model
{
    protected $guarded = [];

    protected function casts(): array
    {
        return ['cost' => 'float', 'expense' => 'float', 'doctor_percentage' => 'float', 'is_active' => 'boolean'];
    }
}
