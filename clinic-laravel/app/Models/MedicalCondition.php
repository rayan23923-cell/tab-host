<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;

class MedicalCondition extends Model
{
    use BelongsToClinic;

    public $timestamps = false;

    protected $guarded = [];
}
