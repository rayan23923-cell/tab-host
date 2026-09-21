<?php

namespace Tests\Feature;

use App\Models\FollowUp;
use App\Models\PatientFile;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class FilesAndFollowUpsTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
    }

    public function test_a_photo_is_stored_privately_and_served_only_to_staff(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->post(route('files.store', $patient), ['kind' => 'photo', 'file' => UploadedFile::fake()->image('smile.jpg', 200, 200)])->assertSessionHasNoErrors();

        $file = PatientFile::first();
        Storage::disk('local')->assertExists($file->path);
        $this->assertStringStartsWith('patients/'.$patient->id.'/', $file->path);
        $this->assertNotSame('smile.jpg', basename($file->path), 'stored under a random name, never the client-supplied one');
        $this->get(route('files.show', $file))->assertOk()->assertHeader('X-Content-Type-Options', 'nosniff');

        auth()->logout();
        $this->get(route('files.show', $file))->assertRedirect('/login');
    }

    public function test_an_stl_scan_is_accepted_and_downloaded_not_displayed(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->post(route('files.store', $patient), ['kind' => 'model3d', 'file' => UploadedFile::fake()->createWithContent('upper.stl', 'solid x endsolid x')])->assertSessionHasNoErrors();

        $file = PatientFile::first();
        $this->assertSame('model/stl', $file->mime);
        $this->assertStringContainsString('attachment', $this->get(route('files.show', $file))->headers->get('Content-Disposition'));
    }

    public function test_wrong_extensions_for_the_chosen_kind_are_rejected(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->post(route('files.store', $patient), ['kind' => 'photo', 'file' => UploadedFile::fake()->create('virus.php', 5)])->assertSessionHasErrors('file');
        $this->post(route('files.store', $patient), ['kind' => 'model3d', 'file' => UploadedFile::fake()->image('not-a-model.jpg')])->assertSessionHasErrors('file');
        $this->post(route('files.store', $patient), ['kind' => 'photo', 'file' => UploadedFile::fake()->create('big.jpg', 70000)])->assertSessionHasErrors('file');
        $this->assertSame(0, PatientFile::count());
    }

    public function test_deleting_a_file_removes_it_from_disk(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();
        $this->post(route('files.store', $patient), ['kind' => 'document', 'file' => UploadedFile::fake()->create('report.pdf', 20, 'application/pdf')]);
        $file = PatientFile::first();

        $this->delete(route('files.destroy', $file))->assertRedirect();

        Storage::disk('local')->assertMissing($file->path);
        $this->assertSame(0, PatientFile::count());
    }

    public function test_accountant_cannot_touch_files(): void
    {
        $this->actingAsRole('accountant');
        $patient = $this->makePatient();

        $this->post(route('files.store', $patient), ['kind' => 'photo', 'file' => UploadedFile::fake()->image('a.jpg')])->assertForbidden();
    }

    public function test_follow_ups_can_be_added_completed_and_removed(): void
    {
        $this->actingAsRole('reception');
        $patient = $this->makePatient();

        $this->post(route('followups.store', $patient), ['title' => 'إزالة الغرز', 'scheduled_on' => today()->addWeek()->toDateString()])->assertRedirect();
        $f = FollowUp::first();
        $this->patch(route('followups.toggle', $f));
        $this->assertTrue($f->fresh()->is_completed);
        $this->get('/')->assertOk();
        $this->delete(route('followups.destroy', $f));
        $this->assertSame(0, FollowUp::count());
    }
}
