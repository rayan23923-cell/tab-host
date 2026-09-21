<?php

namespace Database\Seeders;

use App\Models\Clinic;
use App\Support\ClinicDefaults;
use Illuminate\Database\Seeder;

/** Starting reference data for every clinic that exists. Safe to run more than once. */
class DatabaseSeeder extends Seeder
{
    public function run(): void
    {
        Clinic::all()->each(fn (Clinic $clinic) => ClinicDefaults::seed($clinic));
    }
}
