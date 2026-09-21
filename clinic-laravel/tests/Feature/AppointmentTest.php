<?php

namespace Tests\Feature;

use App\Models\Appointment;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class AppointmentTest extends TestCase
{
    use RefreshDatabase;

    private function payload(array $over = []): array
    {
        return $over + [
            'patient_id' => $this->makePatient()->id,
            'doctor_id' => null,
            'starts_at' => now()->addDay()->setTime(10, 0)->format('Y-m-d\TH:i'),
            'duration' => 30,
            'status' => 'scheduled',
        ];
    }

    public function test_an_appointment_is_created_with_its_end_time(): void
    {
        $this->actingAsRole('reception');
        $doctor = $this->makeUser('doctor');

        $this->post('/appointments', $this->payload(['doctor_id' => $doctor->id, 'duration' => 45]))->assertRedirect();

        $a = Appointment::first();
        $this->assertSame(45, (int) $a->starts_at->diffInMinutes($a->ends_at));
    }

    public function test_the_same_doctor_cannot_be_double_booked(): void
    {
        $this->actingAsRole('reception');
        $doctor = $this->makeUser('doctor');
        $this->post('/appointments', $this->payload(['doctor_id' => $doctor->id]));

        $clash = $this->post('/appointments', $this->payload(['doctor_id' => $doctor->id, 'starts_at' => now()->addDay()->setTime(10, 15)->format('Y-m-d\TH:i')]));

        $clash->assertSessionHasErrors('starts_at');
        $this->assertSame(1, Appointment::count());
    }

    public function test_back_to_back_appointments_are_allowed(): void
    {
        $this->actingAsRole('reception');
        $doctor = $this->makeUser('doctor');
        $this->post('/appointments', $this->payload(['doctor_id' => $doctor->id]));

        $this->post('/appointments', $this->payload(['doctor_id' => $doctor->id, 'starts_at' => now()->addDay()->setTime(10, 30)->format('Y-m-d\TH:i')]))->assertSessionHasNoErrors();
        $this->assertSame(2, Appointment::count());
    }

    public function test_another_doctor_or_a_cancelled_slot_does_not_block(): void
    {
        $this->actingAsRole('reception');
        $d1 = $this->makeUser('doctor');
        $d2 = $this->makeUser('dentist');
        $this->post('/appointments', $this->payload(['doctor_id' => $d1->id]));

        $this->post('/appointments', $this->payload(['doctor_id' => $d2->id]))->assertSessionHasNoErrors();

        Appointment::where('doctor_id', $d1->id)->update(['status' => 'cancelled']);
        $this->post('/appointments', $this->payload(['doctor_id' => $d1->id]))->assertSessionHasNoErrors();
    }

    public function test_editing_an_appointment_does_not_clash_with_itself(): void
    {
        $this->actingAsRole('reception');
        $doctor = $this->makeUser('doctor');
        $this->post('/appointments', $this->payload(['doctor_id' => $doctor->id]));
        $a = Appointment::first();

        $this->put(route('appointments.update', $a), $this->payload(['patient_id' => $a->patient_id, 'doctor_id' => $doctor->id, 'duration' => 60]))->assertSessionHasNoErrors();
        $this->assertSame(60, (int) $a->fresh()->starts_at->diffInMinutes($a->fresh()->ends_at));
    }

    public function test_only_doctors_can_be_assigned(): void
    {
        $this->actingAsRole('reception');
        $notDoctor = $this->makeUser('accountant');

        $this->post('/appointments', $this->payload(['doctor_id' => $notDoctor->id]))->assertSessionHasErrors('doctor_id');
    }

    public function test_status_can_change_and_the_day_list_shows_it(): void
    {
        $this->actingAsRole('reception');
        $this->post('/appointments', $this->payload());
        $a = Appointment::first();

        $this->patch(route('appointments.status', $a), ['status' => 'arrived'])->assertRedirect();
        $this->patch(route('appointments.status', $a), ['status' => 'bogus'])->assertSessionHasErrors('status');
        $this->get('/appointments?date='.$a->starts_at->toDateString())->assertOk()->assertSee($a->patient->name);
        $this->assertSame('arrived', $a->fresh()->status);
    }

    public function test_the_forms_render(): void
    {
        $this->actingAsRole('reception');
        $a = Appointment::create(['patient_id' => $this->makePatient()->id, 'starts_at' => now(), 'ends_at' => now()->addMinutes(30)]);

        $this->get('/appointments/create')->assertOk();
        $this->get(route('appointments.edit', $a))->assertOk();
    }

    public function test_the_queue_numbers_patients_in_order_each_day(): void
    {
        $this->actingAsRole('reception');
        $p1 = $this->makePatient(['name' => 'الأول']);
        $p2 = $this->makePatient(['name' => 'الثاني']);

        $this->post('/queue', ['patient_id' => $p1->id]);
        $this->post('/queue', ['patient_id' => $p2->id]);

        $this->assertSame([1, 2], \App\Models\QueueEntry::orderBy('number')->pluck('number')->all());
        $entry = \App\Models\QueueEntry::first();
        $this->patch(route('queue.update', $entry), ['status' => 'in_progress'])->assertRedirect();
        $this->get('/queue')->assertOk()->assertSee('الأول');
    }
}
