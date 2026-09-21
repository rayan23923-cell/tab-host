<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Drug extends Model
{
    protected $guarded = [];

    protected function casts(): array
    {
        return ['pregnancy_warning' => 'boolean', 'is_active' => 'boolean'];
    }
}
