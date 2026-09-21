<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * The clinic's data model, ported from the Flutter clinic app (patient record with dental chart and oral
 * examination, treatment plans with payments, prescriptions, queue/appointments, follow-ups, files).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('settings', function (Blueprint $table) {
            $table->string('name', 60)->primary();
            $table->text('value')->nullable();
        });

        Schema::create('patients', function (Blueprint $table) {
            $table->id();
            $table->string('file_no', 20)->nullable()->unique();
            $table->string('name', 160)->index();
            $table->unsignedSmallInteger('age')->nullable();
            $table->date('birth_date')->nullable();
            $table->enum('sex', ['male', 'female']);
            $table->string('phone', 30)->nullable()->index();
            $table->string('email', 190)->nullable();
            $table->string('address')->nullable();
            $table->string('occupation', 120)->nullable();
            $table->string('marital_status', 20)->default('single');
            $table->boolean('is_pregnant')->default(false);
            $table->string('referral_doctor', 120)->nullable();
            $table->text('medical_history')->nullable();
            $table->text('allergies')->nullable();
            $table->text('drug_sensitivity')->nullable();
            $table->text('current_medications')->nullable();
            // Oral / dental examination
            $table->text('chief_complaint')->nullable();
            $table->text('diagnosis')->nullable();
            $table->text('additional_exam_notes')->nullable();
            $table->json('oral_examination')->nullable();   // item => healthy|pathological|attention
            $table->json('dental_chart')->nullable();       // FDI tooth number => status
            $table->json('surface_statuses')->nullable();   // tooth => { surface => status }
            $table->json('primary_teeth')->nullable();      // tooth numbers marked as primary
            $table->json('tooth_doctors')->nullable();      // tooth => doctor name
            $table->foreignId('assigned_doctor_id')->nullable()->constrained('users')->nullOnDelete();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->boolean('is_archived')->default(false)->index();
            $table->timestamps();
        });

        Schema::create('medical_conditions', function (Blueprint $table) {
            $table->id();
            $table->string('name', 120);
            $table->enum('type', ['general', 'oral'])->default('general');
            $table->boolean('is_active')->default(true);
            $table->unique(['name', 'type']);
        });

        Schema::create('patient_conditions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->foreignId('medical_condition_id')->constrained()->cascadeOnDelete();
            $table->string('notes')->nullable();
            $table->timestamp('added_at')->nullable();
            $table->unique(['patient_id', 'medical_condition_id']);
        });

        Schema::create('appointments', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->foreignId('doctor_id')->nullable()->constrained('users')->nullOnDelete();
            $table->dateTime('starts_at')->index();
            $table->dateTime('ends_at');
            $table->enum('status', ['scheduled', 'confirmed', 'arrived', 'in_progress', 'completed', 'cancelled', 'no_show'])
                ->default('scheduled')->index();
            $table->string('room', 40)->nullable();
            $table->string('reason')->nullable();
            $table->text('notes')->nullable();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->index(['doctor_id', 'starts_at']);
        });

        Schema::create('queue_entries', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->date('queue_date')->index();
            $table->unsignedSmallInteger('number');
            $table->string('service_type', 80)->nullable();
            $table->enum('status', ['waiting', 'in_progress', 'done', 'cancelled'])->default('waiting');
            $table->timestamps();
            $table->unique(['queue_date', 'number']);
        });

        Schema::create('services', function (Blueprint $table) {
            $table->id();
            $table->string('name', 160);
            $table->decimal('cost', 12, 2)->default(0);              // price charged to the patient
            $table->decimal('expense', 12, 2)->default(0);           // the clinic's own cost
            $table->decimal('doctor_percentage', 5, 2)->default(0);  // doctor's share, 0-100
            $table->boolean('is_active')->default(true);
            $table->timestamps();
        });

        Schema::create('treatment_plans', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->foreignId('doctor_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('title', 160);
            $table->json('tooth_ids')->nullable();
            $table->text('notes')->nullable();
            $table->enum('status', ['planned', 'in_progress', 'completed', 'cancelled'])->default('planned');
            $table->date('planned_on');
            $table->timestamps();
        });

        Schema::create('treatment_plan_items', function (Blueprint $table) {
            $table->id();
            $table->foreignId('treatment_plan_id')->constrained()->cascadeOnDelete();
            $table->foreignId('service_id')->nullable()->constrained()->nullOnDelete();
            $table->string('name', 160);
            $table->string('tooth_id', 10)->nullable();
            $table->decimal('cost', 12, 2)->default(0);
            $table->decimal('expense', 12, 2)->default(0);
            $table->decimal('doctor_percentage', 5, 2)->default(0);
            $table->boolean('is_done')->default(false);
            $table->date('done_on')->nullable();
        });

        Schema::create('payments', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->foreignId('treatment_plan_id')->nullable()->constrained()->nullOnDelete();
            $table->decimal('amount', 12, 2);                        // always in the clinic currency (IQD)
            $table->enum('currency', ['IQD', 'USD'])->default('IQD');
            $table->decimal('exchange_rate', 12, 4)->nullable();     // IQD per 1 USD when paid in USD
            $table->decimal('original_amount', 12, 2)->nullable();   // the USD amount when paid in USD
            $table->enum('method', ['cash', 'card', 'transfer'])->default('cash');
            $table->date('paid_on')->index();
            $table->string('notes')->nullable();
            $table->foreignId('received_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('drugs', function (Blueprint $table) {
            $table->id();
            $table->string('name', 160)->index();
            $table->string('category', 80)->nullable();
            $table->string('instructions')->nullable();
            $table->boolean('pregnancy_warning')->default(false);
            $table->boolean('is_active')->default(true);
            $table->timestamps();
        });

        Schema::create('prescriptions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->foreignId('doctor_id')->nullable()->constrained('users')->nullOnDelete();
            $table->date('prescribed_on');
            $table->text('notes')->nullable();
            $table->timestamps();
        });

        Schema::create('prescription_items', function (Blueprint $table) {
            $table->id();
            $table->foreignId('prescription_id')->constrained()->cascadeOnDelete();
            $table->foreignId('drug_id')->nullable()->constrained()->nullOnDelete();
            $table->string('drug_name', 190);
            $table->string('dose', 120)->nullable();
            $table->string('frequency', 120)->nullable();
            $table->string('duration', 120)->nullable();
            $table->string('instructions')->nullable();
            $table->unsignedSmallInteger('sort_order')->default(0);
        });

        Schema::create('follow_ups', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->string('title', 160);
            $table->text('description')->nullable();
            $table->date('scheduled_on')->index();
            $table->boolean('is_completed')->default(false);
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('patient_files', function (Blueprint $table) {
            $table->id();
            $table->foreignId('patient_id')->constrained()->cascadeOnDelete();
            $table->enum('kind', ['photo', 'radiograph', 'model3d', 'document'])->default('photo');
            $table->string('original_name', 190);
            $table->string('path');
            $table->string('mime', 100)->nullable();
            $table->unsignedBigInteger('size')->default(0);
            $table->json('tooth_tags')->nullable();
            $table->string('notes')->nullable();
            $table->foreignId('uploaded_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('expenses', function (Blueprint $table) {
            $table->id();
            $table->string('description', 190);
            $table->decimal('amount', 12, 2);
            $table->date('spent_on')->index();
            $table->string('category', 40)->default('other');
            $table->enum('method', ['cash', 'card', 'transfer'])->default('cash');
            $table->text('notes')->nullable();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('activity_logs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $table->string('user_name', 120)->nullable();
            $table->string('action', 60)->index();
            $table->string('subject_type', 40)->nullable();
            $table->unsignedBigInteger('subject_id')->nullable();
            $table->string('description')->nullable();
            $table->string('ip', 45)->nullable();
            $table->timestamp('created_at')->nullable()->index();
        });
    }

    public function down(): void
    {
        foreach ([
            'activity_logs', 'expenses', 'patient_files', 'follow_ups', 'prescription_items', 'prescriptions', 'drugs',
            'payments', 'treatment_plan_items', 'treatment_plans', 'services', 'queue_entries', 'appointments',
            'patient_conditions', 'medical_conditions', 'patients', 'settings',
        ] as $t) {
            Schema::dropIfExists($t);
        }
    }
};
