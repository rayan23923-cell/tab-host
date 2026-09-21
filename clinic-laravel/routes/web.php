<?php

use App\Http\Controllers\AccountController;
use App\Http\Controllers\ActivityLogController;
use App\Http\Controllers\AppointmentController;
use App\Http\Controllers\ClinicController;
use App\Http\Controllers\Auth\LoginController;
use App\Http\Controllers\DashboardController;
use App\Http\Controllers\DrugController;
use App\Http\Controllers\ExpenseController;
use App\Http\Controllers\FollowUpController;
use App\Http\Controllers\PatientClinicalController;
use App\Http\Controllers\PatientController;
use App\Http\Controllers\PatientFileController;
use App\Http\Controllers\PaymentController;
use App\Http\Controllers\PrescriptionController;
use App\Http\Controllers\QueueController;
use App\Http\Controllers\ReportController;
use App\Http\Controllers\ServiceController;
use App\Http\Controllers\SettingController;
use App\Http\Controllers\TreatmentPlanController;
use App\Http\Controllers\UserController;
use Illuminate\Support\Facades\Route;

Route::middleware('guest')->group(function () {
    Route::get('/login', [LoginController::class, 'show'])->name('login');
    Route::post('/login', [LoginController::class, 'store'])->name('login.store');
});

Route::middleware(['auth', 'active'])->group(function () {
    Route::post('/logout', [LoginController::class, 'destroy'])->name('logout');

    // Reachable even while a password change is forced.
    Route::get('/account/password', [AccountController::class, 'password'])->name('account.password');
    Route::put('/account/password', [AccountController::class, 'updatePassword'])->name('account.password.update');

    Route::middleware('password.fresh')->group(function () {
        Route::get('/', DashboardController::class)->name('dashboard');

        // Patients
        Route::get('/patients', [PatientController::class, 'index'])->name('patients.index')->middleware('can:patients.view');
        Route::get('/patients/create', [PatientController::class, 'create'])->name('patients.create')->middleware('can:patients.create');
        Route::post('/patients', [PatientController::class, 'store'])->name('patients.store')->middleware('can:patients.create');
        Route::get('/patients/{patient}', [PatientController::class, 'show'])->name('patients.show')->middleware('can:patients.view');
        Route::get('/patients/{patient}/edit', [PatientController::class, 'edit'])->name('patients.edit')->middleware('can:patients.edit');
        Route::put('/patients/{patient}', [PatientController::class, 'update'])->name('patients.update')->middleware('can:patients.edit');
        Route::post('/patients/{patient}/archive', [PatientController::class, 'archive'])->name('patients.archive')->middleware('can:patients.archive');
        Route::post('/patients/{patient}/restore', [PatientController::class, 'restore'])->name('patients.restore')->middleware('can:patients.archive');
        Route::put('/patients/{patient}/clinical', [PatientClinicalController::class, 'update'])->name('patients.clinical')->middleware('can:patients.clinical');

        // Appointments and the waiting queue
        Route::get('/appointments', [AppointmentController::class, 'index'])->name('appointments.index')->middleware('can:appointments.manage');
        Route::get('/appointments/create', [AppointmentController::class, 'create'])->name('appointments.create')->middleware('can:appointments.manage');
        Route::post('/appointments', [AppointmentController::class, 'store'])->name('appointments.store')->middleware('can:appointments.manage');
        Route::get('/appointments/{appointment}/edit', [AppointmentController::class, 'edit'])->name('appointments.edit')->middleware('can:appointments.manage');
        Route::put('/appointments/{appointment}', [AppointmentController::class, 'update'])->name('appointments.update')->middleware('can:appointments.manage');
        Route::patch('/appointments/{appointment}/status', [AppointmentController::class, 'status'])->name('appointments.status')->middleware('can:appointments.manage');
        Route::delete('/appointments/{appointment}', [AppointmentController::class, 'destroy'])->name('appointments.destroy')->middleware('can:appointments.manage');

        Route::get('/queue', [QueueController::class, 'index'])->name('queue.index')->middleware('can:queue.manage');
        Route::post('/queue', [QueueController::class, 'store'])->name('queue.store')->middleware('can:queue.manage');
        Route::patch('/queue/{entry}', [QueueController::class, 'update'])->name('queue.update')->middleware('can:queue.manage');

        // Treatment plans, charges and payments
        Route::post('/patients/{patient}/plans', [TreatmentPlanController::class, 'store'])->name('plans.store')->middleware('can:plans.manage');
        Route::get('/plans/{plan}', [TreatmentPlanController::class, 'show'])->name('plans.show')->middleware('can:plans.view');
        Route::patch('/plans/{plan}', [TreatmentPlanController::class, 'update'])->name('plans.update')->middleware('can:plans.manage');
        Route::patch('/plan-items/{item}/toggle', [TreatmentPlanController::class, 'toggleItem'])->name('plans.items.toggle')->middleware('can:plans.manage');
        Route::delete('/plans/{plan}', [TreatmentPlanController::class, 'destroy'])->name('plans.destroy')->middleware('can:plans.manage');
        Route::post('/patients/{patient}/payments', [PaymentController::class, 'store'])->name('payments.store')->middleware('can:payments.manage');
        Route::get('/payments/{payment}/receipt', [PaymentController::class, 'receipt'])->name('payments.receipt')->middleware('can:plans.view');
        Route::delete('/payments/{payment}', [PaymentController::class, 'destroy'])->name('payments.destroy')->middleware('can:payments.manage');

        // Prescriptions and the drug list
        Route::get('/patients/{patient}/prescriptions/create', [PrescriptionController::class, 'create'])->name('prescriptions.create')->middleware('can:prescriptions.manage');
        Route::post('/patients/{patient}/prescriptions', [PrescriptionController::class, 'store'])->name('prescriptions.store')->middleware('can:prescriptions.manage');
        Route::get('/prescriptions/{prescription}', [PrescriptionController::class, 'show'])->name('prescriptions.show')->middleware('can:prescriptions.manage');
        Route::delete('/prescriptions/{prescription}', [PrescriptionController::class, 'destroy'])->name('prescriptions.destroy')->middleware('can:prescriptions.manage');
        Route::resource('drugs', DrugController::class)->except(['show'])->middleware('can:drugs.manage');

        // Follow-ups and files
        Route::post('/patients/{patient}/follow-ups', [FollowUpController::class, 'store'])->name('followups.store')->middleware('can:followups.manage');
        Route::patch('/follow-ups/{followUp}/toggle', [FollowUpController::class, 'toggle'])->name('followups.toggle')->middleware('can:followups.manage');
        Route::delete('/follow-ups/{followUp}', [FollowUpController::class, 'destroy'])->name('followups.destroy')->middleware('can:followups.manage');
        Route::post('/patients/{patient}/files', [PatientFileController::class, 'store'])->name('files.store')->middleware('can:files.manage');
        Route::get('/files/{file}', [PatientFileController::class, 'show'])->name('files.show')->middleware('can:files.manage');
        Route::delete('/files/{file}', [PatientFileController::class, 'destroy'])->name('files.destroy')->middleware('can:files.manage');

        // The super admin's clinic management
        Route::get('/clinics', [ClinicController::class, 'index'])->name('clinics.index')->middleware('can:clinics.manage');
        Route::get('/clinics/create', [ClinicController::class, 'create'])->name('clinics.create')->middleware('can:clinics.manage');
        Route::post('/clinics', [ClinicController::class, 'store'])->name('clinics.store')->middleware('can:clinics.manage');
        Route::get('/clinics/{clinic}', [ClinicController::class, 'show'])->name('clinics.show')->middleware('can:clinics.manage');
        Route::get('/clinics/{clinic}/edit', [ClinicController::class, 'edit'])->name('clinics.edit')->middleware('can:clinics.manage');
        Route::put('/clinics/{clinic}', [ClinicController::class, 'update'])->name('clinics.update')->middleware('can:clinics.manage');
        Route::post('/clinics/check-servers', [ClinicController::class, 'checkAllServers'])->name('clinics.servers.check-all')->middleware('can:clinics.manage');
        Route::post('/clinics/{clinic}/server/check', [ClinicController::class, 'checkServer'])->name('clinics.server.check')->middleware('can:clinics.manage');
        Route::post('/clinics/{clinic}/toggle', [ClinicController::class, 'toggle'])->name('clinics.toggle')->middleware('can:clinics.manage');
        Route::post('/clinics/{clinic}/admins/{user}/reset-password', [ClinicController::class, 'resetAdminPassword'])->name('clinics.admins.reset')->middleware('can:clinics.manage');

        // Administration of the user's own clinic
        Route::resource('services', ServiceController::class)->except(['show'])->middleware('can:services.manage');
        Route::resource('expenses', ExpenseController::class)->except(['show'])->middleware('can:expenses.manage');
        Route::get('/reports', [ReportController::class, 'index'])->name('reports.index')->middleware('can:reports.view');
        Route::resource('users', UserController::class)->except(['show', 'destroy'])->middleware('can:users.manage');
        Route::post('/users/{user}/reset-password', [UserController::class, 'resetPassword'])->name('users.reset-password')->middleware('can:users.manage');
        Route::get('/settings', [SettingController::class, 'edit'])->name('settings.edit')->middleware('can:settings.manage');
        Route::put('/settings', [SettingController::class, 'update'])->name('settings.update')->middleware('can:settings.manage');
        Route::get('/activity', [ActivityLogController::class, 'index'])->name('activity.index')->middleware('can:logs.view');
    });
});
