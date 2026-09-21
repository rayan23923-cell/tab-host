<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Every clinic becomes independent: its own users, patients, prices, drugs, settings and files.
 *
 * Existing rows (the single clinic that used the system until now) are moved into one "default clinic", so an
 * installed system keeps working untouched. Rows carry clinic_id; the application refuses to read or write
 * anything without a clinic (App\Support\ClinicContext / App\Models\Concerns\BelongsToClinic).
 */
return new class extends Migration
{
    /** Tables that hold a clinic's own data. */
    private const TENANT_TABLES = [
        'patients', 'medical_conditions', 'appointments', 'queue_entries', 'services', 'treatment_plans',
        'treatment_plan_items', 'payments', 'drugs', 'prescriptions', 'prescription_items', 'follow_ups',
        'patient_files', 'expenses',
    ];

    public function up(): void
    {
        Schema::create('clinics', function (Blueprint $table) {
            $table->id();
            $table->string('name', 160);
            $table->string('phone', 60)->nullable();
            $table->string('address')->nullable();
            $table->text('notes')->nullable();
            $table->boolean('is_active')->default(true)->index();
            $table->timestamp('deactivated_at')->nullable();
            $table->string('deactivation_reason')->nullable();
            $table->timestamps();
        });

        $oldName = Schema::hasTable('settings') ? DB::table('settings')->where('name', 'clinic_name')->value('value') : null;
        $now = now();
        $defaultId = DB::table('clinics')->insertGetId([
            'name' => $oldName ?: 'العيادة الرئيسية',
            'is_active' => true,
            'created_at' => $now,
            'updated_at' => $now,
        ]);

        $sqlite = DB::getDriverName() === 'sqlite';
        foreach ([...self::TENANT_TABLES, 'users', 'activity_logs'] as $tableName) {
            Schema::table($tableName, function (Blueprint $table) {
                $table->unsignedBigInteger('clinic_id')->nullable()->index();
            });
            DB::table($tableName)->update(['clinic_id' => $defaultId]);
            if (! $sqlite) {
                Schema::table($tableName, function (Blueprint $table) use ($tableName) {
                    $fk = $table->foreign('clinic_id')->references('id')->on('clinics');
                    in_array($tableName, ['users', 'activity_logs'], true) ? $fk->nullOnDelete() : $fk->cascadeOnDelete();
                });
            }
        }

        // What used to be unique for the whole system is now unique inside one clinic.
        Schema::table('medical_conditions', function (Blueprint $table) {
            $table->dropUnique(['name', 'type']);
            $table->unique(['clinic_id', 'name', 'type']);
        });
        Schema::table('queue_entries', function (Blueprint $table) {
            $table->dropUnique(['queue_date', 'number']);
            $table->unique(['clinic_id', 'queue_date', 'number']);
        });

        // Settings belong to a clinic too.
        Schema::create('clinic_settings', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('clinic_id')->index();
            $table->string('name', 60);
            $table->text('value')->nullable();
            $table->unique(['clinic_id', 'name']);
        });
        if (Schema::hasTable('settings')) {
            foreach (DB::table('settings')->get() as $row) {
                DB::table('clinic_settings')->insert(['clinic_id' => $defaultId, 'name' => $row->name, 'value' => $row->value]);
            }
            Schema::drop('settings');
        }
    }

    public function down(): void
    {
        Schema::create('settings', function (Blueprint $table) {
            $table->string('name', 60)->primary();
            $table->text('value')->nullable();
        });
        Schema::dropIfExists('clinic_settings');
        // Dropping the clinic_id columns and the clinics table is left to a database restore: the data of several
        // clinics cannot be merged back into a single-clinic schema.
    }
};
