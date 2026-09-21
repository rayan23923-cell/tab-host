<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;

class PrescriptionItem extends Model
{
    use BelongsToClinic;

    public $timestamps = false;

    protected $guarded = [];
}
