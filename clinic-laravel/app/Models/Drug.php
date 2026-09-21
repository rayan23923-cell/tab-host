<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;

class Drug extends Model
{
    use BelongsToClinic;

    protected $guarded = [];

    protected function casts(): array
    {
        return ['pregnancy_warning' => 'boolean', 'is_active' => 'boolean'];
    }
}
