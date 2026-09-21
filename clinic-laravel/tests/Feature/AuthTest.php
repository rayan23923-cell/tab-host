<?php

namespace Tests\Feature;

use App\Models\ActivityLog;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\RateLimiter;
use Tests\TestCase;

class AuthTest extends TestCase
{
    use RefreshDatabase;

    public function test_login_page_renders_and_guests_are_sent_to_it(): void
    {
        $this->get('/login')->assertOk()->assertSee('تسجيل الدخول');
        $this->get('/')->assertRedirect('/login');
        $this->get('/patients')->assertRedirect('/login');
    }

    public function test_valid_credentials_log_in_and_are_recorded(): void
    {
        $user = $this->makeUser('doctor');

        $this->post('/login', ['email' => $user->email, 'password' => 'Correct-Horse-9'])->assertRedirect('/');
        $this->assertAuthenticatedAs($user);
        $this->assertNotNull($user->fresh()->last_login_at);
        $this->assertTrue(ActivityLog::where('action', 'login')->exists());
    }

    public function test_wrong_password_and_unknown_email_give_the_same_message(): void
    {
        $user = $this->makeUser();

        $a = $this->from('/login')->post('/login', ['email' => $user->email, 'password' => 'nope-nope-1']);
        $b = $this->from('/login')->post('/login', ['email' => 'ghost@clinic.test', 'password' => 'nope-nope-1']);

        $a->assertSessionHasErrors('email');
        $b->assertSessionHasErrors('email');
        $this->assertSame(session('errors')->first('email'), 'بيانات الدخول غير صحيحة.');
        $this->assertGuest();
    }

    public function test_a_deactivated_account_cannot_log_in_even_with_the_right_password(): void
    {
        $user = $this->makeUser('reception', ['is_active' => false]);

        $this->post('/login', ['email' => $user->email, 'password' => 'Correct-Horse-9'])->assertSessionHasErrors('email');
        $this->assertGuest();
    }

    public function test_repeated_failures_lock_the_account_even_for_the_right_password(): void
    {
        RateLimiter::clear('login|user@lock.test|127.0.0.1');
        $user = $this->makeUser('admin', ['email' => 'user@lock.test']);

        foreach (range(1, 5) as $i) {
            $this->post('/login', ['email' => $user->email, 'password' => 'wrong-wrong-'.$i]);
        }
        $response = $this->post('/login', ['email' => $user->email, 'password' => 'Correct-Horse-9']);

        $response->assertSessionHasErrors('email');
        $this->assertStringContainsString('محاولات دخول كثيرة', session('errors')->first('email'));
        $this->assertGuest();
    }

    public function test_logout_ends_the_session(): void
    {
        $this->actingAsRole();
        $this->post('/logout')->assertRedirect('/login');
        $this->assertGuest();
    }

    public function test_a_forced_password_change_blocks_everything_else_until_done(): void
    {
        $user = $this->actingAsRole('reception', ['must_change_password' => true]);

        $this->get('/patients')->assertRedirect(route('account.password'));
        $this->get(route('account.password'))->assertOk();

        $this->put(route('account.password.update'), [
            'current_password' => 'Correct-Horse-9',
            'password' => 'A-Brand-New-Pass-7',
            'password_confirmation' => 'A-Brand-New-Pass-7',
        ])->assertRedirect(route('dashboard'));

        $this->assertFalse($user->fresh()->must_change_password);
        $this->get('/patients')->assertOk();
    }

    public function test_password_change_rules_are_enforced(): void
    {
        $this->actingAsRole();

        $this->put(route('account.password.update'), ['current_password' => 'wrong', 'password' => 'A-Brand-New-Pass-7', 'password_confirmation' => 'A-Brand-New-Pass-7'])
            ->assertSessionHasErrors('current_password');
        $this->put(route('account.password.update'), ['current_password' => 'Correct-Horse-9', 'password' => 'short1', 'password_confirmation' => 'short1'])
            ->assertSessionHasErrors('password');
        $this->put(route('account.password.update'), ['current_password' => 'Correct-Horse-9', 'password' => 'Correct-Horse-9', 'password_confirmation' => 'Correct-Horse-9'])
            ->assertSessionHasErrors('password');
    }

    public function test_pages_carry_security_headers_and_are_not_cached(): void
    {
        $response = $this->get('/login');

        $response->assertHeader('X-Frame-Options', 'DENY')->assertHeader('X-Content-Type-Options', 'nosniff');
        $this->assertStringContainsString("script-src 'self'", $response->headers->get('Content-Security-Policy'));
        $this->assertStringContainsString('no-store', $response->headers->get('Cache-Control'));
    }

    public function test_a_user_deactivated_while_logged_in_is_thrown_out_on_the_next_request(): void
    {
        $user = $this->actingAsRole('reception');
        $user->update(['is_active' => false]);

        $this->get('/patients')->assertRedirect('/login');
        $this->assertGuest();
    }
    public function test_behind_the_clinic_path_prefix_links_and_the_return_address_keep_the_prefix(): void
    {
        // Caddy strips /clinic and tells the app about it; the address remembered for after login must include it.
        $this->withHeaders(['X-Forwarded-Prefix' => '/clinic'])->get('/patients')->assertRedirect();

        $this->assertSame('/clinic/patients', parse_url(session('url.intended'), PHP_URL_PATH));
    }
}
