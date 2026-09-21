<?php

namespace Tests\Feature;

use App\Models\ActivityLog;
use App\Models\Appointment;
use App\Models\Clinic;
use App\Models\Drug;
use App\Models\Expense;
use App\Models\FollowUp;
use App\Models\MedicalCondition;
use App\Models\Patient;
use App\Models\PatientFile;
use App\Models\Payment;
use App\Models\Prescription;
use App\Models\QueueEntry;
use App\Models\Service;
use App\Models\Setting;
use App\Models\TreatmentPlan;
use App\Models\User;
use App\Support\ClinicContext;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

/** Clinics are independent: their staff, patients, prices, files and settings never meet. */
class MultiClinicTest extends TestCase
{
    use RefreshDatabase;

    private Clinic $a;
    private Clinic $b;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        $this->a = $this->clinic();
        $this->b = $this->otherClinic('عيادة ب');
    }

    /** Builds a full set of records inside clinic B and returns their ids. */
    private function buildClinicB(): array
    {
        return $this->inClinic($this->b, function () {
            $doctor = User::create(['name' => 'د. ب', 'email' => 'doc-b@clinic.test', 'password' => 'Correct-Horse-9', 'role' => 'doctor', 'clinic_id' => $this->b->id, 'is_active' => true]);
            $patient = Patient::create(['name' => 'مريض عيادة ب', 'sex' => 'male', 'age' => 40]);
            $appointment = Appointment::create(['patient_id' => $patient->id, 'doctor_id' => $doctor->id, 'starts_at' => now()->addDay(), 'ends_at' => now()->addDay()->addMinutes(30)]);
            $plan = TreatmentPlan::create(['patient_id' => $patient->id, 'title' => 'خطة ب', 'planned_on' => today()]);
            $item = $plan->items()->create(['name' => 'حشوة ب', 'cost' => 50000]);
            $payment = Payment::create(['patient_id' => $patient->id, 'treatment_plan_id' => $plan->id, 'amount' => 10000, 'paid_on' => today()]);
            $rx = Prescription::create(['patient_id' => $patient->id, 'prescribed_on' => today()]);
            $rx->items()->create(['drug_name' => 'دواء ب']);
            $followUp = FollowUp::create(['patient_id' => $patient->id, 'title' => 'متابعة ب', 'scheduled_on' => today()]);
            Storage::disk('local')->put('patients/'.$patient->id.'/b.jpg', 'x');
            $file = PatientFile::create(['patient_id' => $patient->id, 'kind' => 'photo', 'original_name' => 'b.jpg', 'path' => 'patients/'.$patient->id.'/b.jpg', 'mime' => 'image/jpeg', 'size' => 1]);
            $drug = Drug::create(['name' => 'دواء خاص بعيادة ب']);
            $service = Service::create(['name' => 'خدمة خاصة بعيادة ب', 'cost' => 1]);
            $expense = Expense::create(['description' => 'مصروف ب', 'amount' => 5, 'spent_on' => today(), 'category' => 'other']);
            $queue = QueueEntry::create(['patient_id' => $patient->id, 'queue_date' => today(), 'number' => 1]);
            Setting::put('clinic_name', 'اسم عيادة ب');

            return compact('doctor', 'patient', 'appointment', 'plan', 'item', 'payment', 'rx', 'followUp', 'file', 'drug', 'service', 'expense', 'queue');
        });
    }

    // ---------------------------------------------------------------- reading
    public function test_a_clinic_sees_only_its_own_records_in_every_list(): void
    {
        $this->buildClinicB();
        $this->actingAsRole('admin');
        $mine = $this->makePatient(['name' => 'مريض عيادة أ']);
        Drug::create(['name' => 'دواء عيادة أ']);

        $this->get('/patients')->assertSee('مريض عيادة أ')->assertDontSee('مريض عيادة ب');
        $this->get('/drugs')->assertSee('دواء عيادة أ')->assertDontSee('دواء خاص بعيادة ب');
        $this->get('/services')->assertDontSee('خدمة خاصة بعيادة ب');
        $this->get('/expenses')->assertDontSee('مصروف ب');
        $this->get('/users')->assertDontSee('doc-b@clinic.test');
        $this->get('/queue')->assertDontSee('مريض عيادة ب');
        $this->get('/appointments?date='.now()->addDay()->toDateString())->assertDontSee('مريض عيادة ب');
        $this->get('/reports')->assertOk();
        $this->assertSame(1, Patient::count());
        $this->assertSame($mine->id, Patient::first()->id);
    }

    public function test_search_never_crosses_clinics(): void
    {
        $this->buildClinicB();
        $this->actingAsRole('admin');

        $this->get('/patients?q='.urlencode('عيادة ب'))->assertDontSee('مريض عيادة ب');
    }

    public function test_the_dashboard_and_settings_are_per_clinic(): void
    {
        $this->buildClinicB();
        $admin = $this->actingAsRole('admin');
        Setting::put('clinic_name', 'اسم عيادة أ');
        Setting::flush();

        $this->get('/')->assertSee('اسم عيادة أ')->assertDontSee('اسم عيادة ب');

        $adminB = $this->inClinic($this->b, fn () => User::create(['name' => 'مدير ب', 'email' => 'admin-b@clinic.test', 'password' => 'Correct-Horse-9', 'role' => 'admin', 'clinic_id' => $this->b->id]));
        $this->logoutNow();
        Setting::flush();
        $this->actingAs($adminB)->get('/')->assertSee('اسم عيادة ب')->assertDontSee('اسم عيادة أ');
    }

    // ---------------------------------------------------------------- reaching a record of another clinic by its URL
    public function test_records_of_another_clinic_cannot_be_opened_or_changed_by_url(): void
    {
        $b = $this->buildClinicB();
        $this->actingAsRole('admin');

        $requests = [
            ['get', route('patients.show', $b['patient'])],
            ['get', route('patients.edit', $b['patient'])],
            ['put', route('patients.update', $b['patient']), ['name' => 'x', 'sex' => 'male', 'marital_status' => 'single']],
            ['post', route('patients.archive', $b['patient'])],
            ['put', route('patients.clinical', $b['patient']), ['diagnosis' => 'x']],
            ['get', route('appointments.edit', $b['appointment'])],
            ['patch', route('appointments.status', $b['appointment']), ['status' => 'arrived']],
            ['delete', route('appointments.destroy', $b['appointment'])],
            ['get', route('plans.show', $b['plan'])],
            ['patch', route('plans.update', $b['plan']), ['status' => 'completed']],
            ['patch', route('plans.items.toggle', $b['item'])],
            ['delete', route('plans.destroy', $b['plan'])],
            ['get', route('payments.receipt', $b['payment'])],
            ['delete', route('payments.destroy', $b['payment'])],
            ['post', route('payments.store', $b['patient']), ['amount' => 5, 'currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString()]],
            ['post', route('plans.store', $b['patient']), ['title' => 'x', 'planned_on' => today()->toDateString(), 'items' => [['name' => 'a', 'cost' => 1]]]],
            ['get', route('prescriptions.create', $b['patient'])],
            ['get', route('prescriptions.show', $b['rx'])],
            ['delete', route('prescriptions.destroy', $b['rx'])],
            ['patch', route('followups.toggle', $b['followUp'])],
            ['delete', route('followups.destroy', $b['followUp'])],
            ['post', route('followups.store', $b['patient']), ['title' => 'x', 'scheduled_on' => today()->toDateString()]],
            ['get', route('files.show', $b['file'])],
            ['delete', route('files.destroy', $b['file'])],
            ['get', route('drugs.edit', $b['drug'])],
            ['delete', route('drugs.destroy', $b['drug'])],
            ['get', route('services.edit', $b['service'])],
            ['delete', route('services.destroy', $b['service'])],
            ['get', route('expenses.edit', $b['expense'])],
            ['delete', route('expenses.destroy', $b['expense'])],
            ['get', route('users.edit', $b['doctor'])],
            ['put', route('users.update', $b['doctor']), ['name' => 'x', 'email' => 'x@x.test', 'role' => 'admin', 'is_active' => 1]],
            ['post', route('users.reset-password', $b['doctor'])],
            ['patch', route('queue.update', $b['queue']), ['status' => 'done']],
        ];

        foreach ($requests as $request) {
            [$method, $url] = $request;
            $this->{$method}($url, $request[2] ?? [])->assertNotFound();
        }

        // Nothing of clinic B changed.
        $this->inClinic($this->b, function () use ($b) {
            $this->assertSame('مريض عيادة ب', Patient::find($b['patient']->id)->name);
            $this->assertFalse(Patient::find($b['patient']->id)->is_archived);
            $this->assertSame('doctor', User::find($b['doctor']->id)->role);
            $this->assertNotNull(Payment::find($b['payment']->id));
            $this->assertNotNull(PatientFile::find($b['file']->id));
            $this->assertSame('scheduled', Appointment::find($b['appointment']->id)->status);
        });
        Storage::disk('local')->assertExists($b['file']->path);
    }

    // ---------------------------------------------------------------- writing across clinics through form fields
    public function test_a_form_cannot_point_at_another_clinics_records(): void
    {
        $b = $this->buildClinicB();
        $this->actingAsRole('reception');
        $ownDoctor = $this->makeUser('doctor');
        $start = now()->addDays(2)->setTime(10, 0)->format('Y-m-d\TH:i');

        $this->post('/appointments', ['patient_id' => $b['patient']->id, 'doctor_id' => $ownDoctor->id, 'starts_at' => $start, 'duration' => 30, 'status' => 'scheduled'])->assertSessionHasErrors('patient_id');
        $this->post('/appointments', ['patient_id' => $this->makePatient()->id, 'doctor_id' => $b['doctor']->id, 'starts_at' => $start, 'duration' => 30, 'status' => 'scheduled'])->assertSessionHasErrors('doctor_id');
        $this->post('/queue', ['patient_id' => $b['patient']->id])->assertSessionHasErrors('patient_id');
        $this->post('/patients', ['name' => 'x', 'sex' => 'male', 'marital_status' => 'single', 'assigned_doctor_id' => $b['doctor']->id])->assertSessionHasErrors('assigned_doctor_id');
        $this->assertSame(0, Appointment::count());
    }

    public function test_plan_prescription_and_clinical_fields_cannot_use_another_clinics_data(): void
    {
        $b = $this->buildClinicB();
        $this->actingAsRole('admin');
        $patient = $this->makePatient();

        $this->post(route('plans.store', $patient), ['title' => 'x', 'planned_on' => today()->toDateString(), 'doctor_id' => $b['doctor']->id, 'items' => [['name' => 'a', 'cost' => 1]]])->assertSessionHasErrors('doctor_id');
        $this->post(route('plans.store', $patient), ['title' => 'x', 'planned_on' => today()->toDateString(), 'items' => [['name' => 'a', 'cost' => 1, 'service_id' => $b['service']->id]]])->assertSessionHasErrors('items.0.service_id');
        $this->post(route('prescriptions.store', $patient), ['prescribed_on' => today()->toDateString(), 'doctor_id' => $b['doctor']->id, 'items' => [['drug_name' => 'x']]])->assertSessionHasErrors('doctor_id');
        $foreignCondition = $this->inClinic($this->b, fn () => MedicalCondition::create(['name' => 'حالة عيادة ب', 'type' => 'general']));
        $this->put(route('patients.clinical', $patient), ['conditions' => [$foreignCondition->id]])->assertSessionHasErrors('conditions.0');
        $planOfB = $b['plan'];
        $this->post(route('payments.store', $patient), ['amount' => 5, 'currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString(), 'treatment_plan_id' => $planOfB->id])->assertSessionHasErrors('treatment_plan_id');
    }

    public function test_a_new_record_is_stamped_with_the_creating_users_clinic(): void
    {
        $this->actingAsRole('reception');

        $this->post('/patients', ['name' => 'مريض جديد', 'sex' => 'female', 'marital_status' => 'single']);

        $this->assertSame($this->a->id, Patient::withoutGlobalScopes()->firstWhere('name', 'مريض جديد')->clinic_id);
    }

    public function test_without_a_clinic_nothing_is_readable_and_nothing_can_be_written(): void
    {
        $this->makePatient();
        ClinicContext::setFallback(null);

        $this->assertSame(0, Patient::count(), 'no clinic means no rows, not all rows');
        $this->expectException(\LogicException::class);
        Patient::create(['name' => 'x', 'sex' => 'male']);
    }

    public function test_conditions_queue_numbers_and_file_numbers_do_not_collide_between_clinics(): void
    {
        $this->inClinic($this->a, fn () => MedicalCondition::create(['name' => 'السكري', 'type' => 'general']));
        $this->inClinic($this->b, fn () => MedicalCondition::create(['name' => 'السكري', 'type' => 'general']));
        $pa = $this->makePatient();
        $pb = $this->inClinic($this->b, fn () => Patient::create(['name' => 'ب', 'sex' => 'male']));
        $this->inClinic($this->a, fn () => QueueEntry::create(['patient_id' => $pa->id, 'queue_date' => today(), 'number' => 1]));
        $this->inClinic($this->b, fn () => QueueEntry::create(['patient_id' => $pb->id, 'queue_date' => today(), 'number' => 1]));

        $this->assertSame(2, MedicalCondition::withoutGlobalScopes()->where('name', 'السكري')->count());
        $this->assertSame(2, QueueEntry::withoutGlobalScopes()->where('number', 1)->count());
        $this->assertNotSame($pa->file_no, $pb->file_no);
    }

    // ---------------------------------------------------------------- staff accounts
    public function test_an_email_belongs_to_one_clinic_only(): void
    {
        $this->buildClinicB();
        $this->actingAsRole('admin');

        $this->post('/users', ['name' => 'x', 'email' => 'doc-b@clinic.test', 'role' => 'reception', 'password' => 'Temp-Password-1', 'password_confirmation' => 'Temp-Password-1'])->assertSessionHasErrors('email');
    }

    public function test_a_clinic_admin_cannot_create_a_super_admin_or_grant_the_system_permission(): void
    {
        $this->actingAsRole('admin');
        $base = ['name' => 'x', 'email' => 'new@clinic.test', 'password' => 'Temp-Password-1', 'password_confirmation' => 'Temp-Password-1'];

        $this->post('/users', $base + ['role' => 'super_admin'])->assertSessionHasErrors('role');
        $this->post('/users', $base + ['role' => 'reception', 'extra_permissions' => ['clinics.manage']])->assertSessionHasErrors('extra_permissions.0');
        $this->assertSame(0, User::where('email', 'new@clinic.test')->count());
    }

    public function test_the_system_permission_cannot_be_obtained_by_a_clinic_user_even_by_direct_data_edit(): void
    {
        $user = $this->makeUser('admin', ['extra_permissions' => ['clinics.manage']]);

        $this->actingAs($user)->get('/clinics')->assertForbidden();
        $this->post('/clinics', [])->assertForbidden();
    }

    // ---------------------------------------------------------------- the super admin
    public function test_the_super_admin_manages_clinics_but_cannot_touch_clinic_data(): void
    {
        $b = $this->buildClinicB();
        $super = $this->actingAsRole('super_admin');

        $this->get('/')->assertRedirect(route('clinics.index'));
        $this->get('/clinics')->assertOk()->assertSee('عيادة ب');
        $this->get(route('clinics.show', $this->b))->assertOk()->assertSee('doc-b@clinic.test')->assertDontSee('مريض عيادة ب');
        $this->get('/patients')->assertForbidden();
        $this->get('/settings')->assertForbidden();
        $this->get('/users')->assertForbidden();
        $this->get(route('patients.show', $b['patient']))->assertNotFound(); // no clinic, so the record does not exist for them
        $this->assertSame(0, Patient::count(), 'the super admin has no clinic, so no patient rows');
        $this->assertTrue($super->isSuperAdmin());
    }

    public function test_the_super_admin_creates_a_clinic_with_its_administrator_and_starting_data(): void
    {
        $this->actingAsRole('super_admin');

        $this->post('/clinics', [
            'name' => 'عيادة النور', 'phone' => '0770000000', 'address' => 'بغداد',
            'admin_name' => 'مدير النور', 'admin_email' => 'noor-admin@clinic.test',
            'admin_password' => 'Temp-Password-1', 'admin_password_confirmation' => 'Temp-Password-1',
        ])->assertRedirect();

        $clinic = Clinic::firstWhere('name', 'عيادة النور');
        $admin = User::firstWhere('email', 'noor-admin@clinic.test');
        $this->assertTrue($clinic->is_active);
        $this->assertSame($clinic->id, $admin->clinic_id);
        $this->assertSame('admin', $admin->role);
        $this->assertTrue($admin->must_change_password);
        $this->inClinic($clinic, function () {
            $this->assertGreaterThan(0, Service::count());
            $this->assertGreaterThan(0, MedicalCondition::count());
            $this->assertSame('عيادة النور', Setting::get('clinic_name'));
            $this->assertSame(0, Patient::count());
        });
        $this->assertTrue(ActivityLog::withoutGlobalScopes()->where('action', 'clinic.create')->exists());

        // The new clinic's administrator works inside it and sees nothing of the others.
        $this->logoutNow();
        $this->makePatient(['name' => 'مريض العيادة الأولى']);
        $this->post('/login', ['email' => 'noor-admin@clinic.test', 'password' => 'Temp-Password-1'])->assertRedirect();
        $this->get(route('account.password'))->assertOk();
    }

    public function test_clinic_creation_is_validated(): void
    {
        $this->actingAsRole('super_admin');
        $this->makeUser('admin', ['email' => 'taken@clinic.test']);

        $this->post('/clinics', ['name' => '', 'admin_name' => '', 'admin_email' => 'bad', 'admin_password' => 'short'])->assertSessionHasErrors(['name', 'admin_name', 'admin_email', 'admin_password']);
        $this->post('/clinics', ['name' => 'x', 'admin_name' => 'y', 'admin_email' => 'taken@clinic.test', 'admin_password' => 'Temp-Password-1', 'admin_password_confirmation' => 'Temp-Password-1'])->assertSessionHasErrors('admin_email');
        $this->assertSame(2, Clinic::count(), 'a rejected form creates nothing');
    }

    public function test_deactivating_a_clinic_blocks_its_staff_and_ends_their_sessions_but_keeps_the_data(): void
    {
        $staff = $this->makeUser('reception');
        $this->makePatient(['name' => 'مريض محفوظ']);
        $otherStaff = $this->inClinic($this->b, fn () => User::create(['name' => 'موظف ب', 'email' => 'staff-b@clinic.test', 'password' => 'Correct-Horse-9', 'role' => 'admin', 'clinic_id' => $this->b->id]));

        // A staff member is logged in when the clinic is switched off.
        $this->actingAs($staff)->get('/patients')->assertOk();
        $this->logoutNow();

        $super = $this->makeUser('super_admin');
        $this->actingAs($super)->post(route('clinics.toggle', $this->a), ['reason' => 'اشتراك منتهٍ'])->assertRedirect();
        $this->assertFalse($this->a->fresh()->is_active);
        $this->assertSame('اشتراك منتهٍ', $this->a->fresh()->deactivation_reason);
        $this->logoutNow();

        // Their open session is thrown out on the next request...
        $staff = $staff->fresh(); // as a real request would load it: the clinic is no longer active
        $this->actingAs($staff)->get('/patients')->assertRedirect('/login');
        $this->assertGuest();
        // ...they cannot log in again, even with the right password...
        $this->post('/login', ['email' => $staff->email, 'password' => 'Correct-Horse-9'])->assertSessionHasErrors('email');
        $this->assertStringContainsString('معطّلة', session('errors')->first('email'));
        $this->assertGuest();
        // ...the other clinic is not affected...
        $this->post('/login', ['email' => 'staff-b@clinic.test', 'password' => 'Correct-Horse-9'])->assertRedirect();
        $this->assertAuthenticatedAs($otherStaff);
        $this->logoutNow();
        // ...and nothing was deleted.
        $this->assertSame(1, Patient::withoutGlobalScopes()->where('clinic_id', $this->a->id)->count());
    }

    public function test_reactivating_a_clinic_lets_its_staff_back_in(): void
    {
        $staff = $this->makeUser('admin');
        $this->a->deactivate('اختبار');
        $this->post('/login', ['email' => $staff->email, 'password' => 'Correct-Horse-9'])->assertSessionHasErrors('email');

        $this->actingAs($this->makeUser('super_admin'))->post(route('clinics.toggle', $this->a))->assertRedirect();
        $this->logoutNow();

        $this->assertTrue($this->a->fresh()->is_active);
        $this->assertNull($this->a->fresh()->deactivation_reason);
        $this->post('/login', ['email' => $staff->email, 'password' => 'Correct-Horse-9'])->assertRedirect();
        $this->assertAuthenticatedAs($staff);
    }

    public function test_only_the_super_admin_can_switch_clinics_on_and_off(): void
    {
        $this->actingAsRole('admin');

        $this->post(route('clinics.toggle', $this->b))->assertForbidden();
        $this->assertTrue($this->b->fresh()->is_active);
    }

    public function test_the_super_admin_resets_a_clinic_admins_password(): void
    {
        $adminB = $this->inClinic($this->b, fn () => User::create(['name' => 'مدير ب', 'email' => 'admin-b@clinic.test', 'password' => 'Correct-Horse-9', 'role' => 'admin', 'clinic_id' => $this->b->id]));
        $doctorB = $this->inClinic($this->b, fn () => User::create(['name' => 'طبيب ب', 'email' => 'doc-b@clinic.test', 'password' => 'Correct-Horse-9', 'role' => 'doctor', 'clinic_id' => $this->b->id]));
        $this->actingAsRole('super_admin');

        $this->post(route('clinics.admins.reset', [$this->b, $adminB->id]))->assertSessionHas('temporary_password');
        $this->assertTrue($adminB->fresh()->must_change_password);
        $this->post(route('clinics.admins.reset', [$this->b, $doctorB->id]))->assertNotFound();
        $this->post(route('clinics.admins.reset', [$this->a, $adminB->id]))->assertNotFound();
    }

    public function test_the_super_admin_sees_the_activity_of_all_clinics_and_clinics_only_their_own(): void
    {
        $this->inClinic($this->a, fn () => ActivityLog::record('patient.create', null, 'نشاط عيادة أ', $this->a->id));
        $this->inClinic($this->b, fn () => ActivityLog::record('patient.create', null, 'نشاط عيادة ب', $this->b->id));

        $this->actingAsRole('admin');
        $this->get('/activity')->assertSee('نشاط عيادة أ')->assertDontSee('نشاط عيادة ب');
        $this->logoutNow();

        $this->actingAsRole('super_admin');
        $this->get('/activity')->assertSee('نشاط عيادة أ')->assertSee('نشاط عيادة ب');
    }

    public function test_the_super_admin_command(): void
    {
        $this->artisan('clinic:super', ['email' => 'root@platform.test', '--password' => 'Long-Enough-Pass-1'])->assertSuccessful();

        $root = User::firstWhere('email', 'root@platform.test');
        $this->assertSame('super_admin', $root->role);
        $this->assertNull($root->clinic_id);
        $this->makeUser('reception', ['email' => 'staff@platform.test']);
        $this->artisan('clinic:super', ['email' => 'staff@platform.test', '--password' => 'Long-Enough-Pass-1'])->assertFailed();
    }

    public function test_the_admin_command_needs_a_clinic_when_there_are_several(): void
    {
        $this->artisan('clinic:admin', ['email' => 'a@x.test', '--password' => 'Long-Enough-Pass-1'])->assertFailed();
        $this->artisan('clinic:admin', ['email' => 'a@x.test', '--clinic' => $this->b->id, '--password' => 'Long-Enough-Pass-1'])->assertSuccessful();

        $this->assertSame($this->b->id, User::firstWhere('email', 'a@x.test')->clinic_id);
    }
}
