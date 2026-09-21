<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;

class Service extends Model
{
    use BelongsToClinic;

    protected $guarded = [];

    protected function casts(): array
    {
        return ['cost' => 'float', 'expense' => 'float', 'doctor_percentage' => 'float', 'is_active' => 'boolean'];
    }
}
