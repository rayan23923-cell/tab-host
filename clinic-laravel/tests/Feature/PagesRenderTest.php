<?php

namespace Tests\Feature;

use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/** Every screen opens without a template or query error, for the role that owns it. */
class PagesRenderTest extends TestCase
{
    use RefreshDatabase;

    public function test_all_screens_render_for_an_admin(): void
    {
        $this->seed(DatabaseSeeder::class);
        $admin = $this->actingAsRole('admin');
        $patient = $this->makePatient();

        $urls = [
            '/', '/patients', '/patients/create', "/patients/{$patient->id}", "/patients/{$patient->id}/edit",
            '/appointments', '/appointments/create', '/queue', '/drugs', '/drugs/create', '/services', '/services/create',
            '/expenses', '/expenses/create', '/reports', '/users', '/users/create', "/users/{$admin->id}/edit", '/settings',
            '/activity', '/account/password', "/patients/{$patient->id}/prescriptions/create",
        ];
        foreach ($urls as $url) {
            $this->get($url)->assertOk();
        }
    }

    public function test_the_dashboard_shows_todays_work(): void
    {
        $doctor = $this->actingAsRole('doctor');
        $patient = $this->makePatient(['name' => 'مريض اليوم']);
        \App\Models\Appointment::create(['patient_id' => $patient->id, 'doctor_id' => $doctor->id, 'starts_at' => today()->setTime(11, 0), 'ends_at' => today()->setTime(11, 30)]);
        \App\Models\Appointment::create(['patient_id' => $this->makePatient(['name' => 'مريض طبيب آخر'])->id, 'doctor_id' => $this->makeUser('doctor')->id, 'starts_at' => today()->setTime(12, 0), 'ends_at' => today()->setTime(12, 30)]);

        $this->get('/')->assertOk()->assertSee('مريض اليوم')
            ->assertViewHas('appointments', fn ($list) => $list->count() === 1 && $list->first()->patient->name === 'مريض اليوم');
    }

    public function test_error_pages_are_in_arabic(): void
    {
        $this->actingAsRole('admin');
        $this->get('/no-such-page')->assertNotFound()->assertSee('الصفحة المطلوبة غير موجودة');
    }

    public function test_the_health_endpoint_is_public(): void
    {
        $this->get('/up')->assertOk();
    }
}
