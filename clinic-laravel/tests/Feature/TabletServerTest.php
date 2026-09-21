<?php

namespace Tests\Feature;

use App\Models\Clinic;
use App\Support\TabletServer;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

/** The site records each clinic's tablet server and checks whether it answers. */
class TabletServerTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        TabletServer::$resolver = fn (string $host) => match ($host) {
            'tablet.example.org', 'other.example.org', 'new.example.org' => ['93.184.216.34'],
            'internal.example.org' => ['10.0.0.5'],
            'mixed.example.org' => ['93.184.216.34', '169.254.169.254'],
            default => [],
        };
    }

    protected function tearDown(): void
    {
        TabletServer::$resolver = null;
        parent::tearDown();
    }

    private function withServer(string $url = 'https://tablet.example.org:8443'): Clinic
    {
        $clinic = $this->clinic();
        $clinic->update(['server_url' => $url]);

        return $clinic;
    }

    public function test_an_answering_server_is_marked_online(): void
    {
        Http::fake(['tablet.example.org:8443/*' => Http::response(['success' => true, 'message' => 'pong'])]);
        $clinic = $this->withServer();

        TabletServer::check($clinic);

        $clinic->refresh();
        $this->assertSame('online', $clinic->server_status);
        $this->assertNotNull($clinic->server_online_at);
        $this->assertNotNull($clinic->server_checked_at);
        Http::assertSent(fn (Request $r) => $r->url() === 'https://tablet.example.org:8443/api/v1/ping' && $r->method() === 'GET');
    }

    public function test_a_gateway_error_means_the_tablet_is_not_connected(): void
    {
        Http::fake(['*' => Http::response('bad gateway', 502)]);
        $clinic = $this->withServer();

        TabletServer::check($clinic);

        $this->assertSame('offline', $clinic->fresh()->server_status);
        $this->assertNull($clinic->fresh()->server_latency_ms);
    }

    public function test_a_connection_failure_is_offline_and_keeps_the_last_time_it_was_seen(): void
    {
        $seen = now()->subDay()->startOfMinute();
        $clinic = $this->withServer();
        $clinic->forceFill(['server_online_at' => $seen])->save();
        Http::fake(fn () => throw new ConnectionException('timeout'));

        TabletServer::check($clinic);

        $clinic->refresh();
        $this->assertSame('offline', $clinic->server_status);
        $this->assertTrue($clinic->server_online_at->equalTo($seen));
    }

    public function test_an_address_that_is_not_a_clinic_server_is_an_error(): void
    {
        Http::fake(['*' => Http::response('<html>hello</html>', 200)]);
        $clinic = $this->withServer();

        TabletServer::check($clinic);

        $this->assertSame('error', $clinic->fresh()->server_status);
    }

    public function test_a_redirect_is_not_followed_and_is_an_error(): void
    {
        Http::fake(['*' => Http::response('', 302, ['Location' => 'http://169.254.169.254/'])]);
        $clinic = $this->withServer();

        TabletServer::check($clinic);

        Http::assertSentCount(1);
        $this->assertSame('error', $clinic->fresh()->server_status);
    }

    public function test_private_reserved_and_unresolvable_addresses_are_never_contacted(): void
    {
        Http::fake();
        $urls = ['https://internal.example.org', 'https://mixed.example.org', 'https://unknown.example.org', 'https://127.0.0.1', 'https://169.254.169.254', 'https://10.1.2.3:8443', 'https://192.168.1.246'];
        foreach ($urls as $url) {
            $clinic = $this->withServer($url);
            TabletServer::check($clinic);
            $this->assertSame('error', $clinic->fresh()->server_status, $url);
        }
        Http::assertNothingSent();
    }

    public function test_only_https_origins_are_accepted(): void
    {
        $this->assertSame('https://tablet.example.org:8443', TabletServer::normalize(' HTTPS://Tablet.Example.org:8443/ '));
        $this->assertSame('https://tablet.example.org', TabletServer::normalize('https://tablet.example.org:443'));
        $bad = ['http://tablet.example.org', 'ftp://x.org', 'tablet.example.org', 'https://user:pw@x.org', 'https://x.org/path', 'https://x.org?q=1', 'https://x.org:99999', ''];
        foreach ($bad as $url) {
            try {
                TabletServer::normalize($url);
                $this->fail("accepted: $url");
            } catch (\InvalidArgumentException) {
                $this->addToAssertionCount(1);
            }
        }
    }

    public function test_the_super_admin_registers_the_server_on_create_and_edit(): void
    {
        $this->actingAsRole('super_admin');
        $clinic = $this->clinic();

        $this->put(route('clinics.update', $clinic), ['name' => 'عيادة', 'server_url' => 'HTTPS://Tablet.example.org:8443/'])->assertRedirect();
        $this->assertSame('https://tablet.example.org:8443', $clinic->fresh()->server_url);

        $this->put(route('clinics.update', $clinic), ['name' => 'عيادة', 'server_url' => 'http://tablet.example.org'])->assertSessionHasErrors('server_url');
        $this->assertSame('https://tablet.example.org:8443', $clinic->fresh()->server_url, 'a rejected address changes nothing');

        $this->post('/clinics', [
            'name' => 'عيادة جديدة', 'server_url' => 'https://new.example.org:8443',
            'admin_name' => 'م', 'admin_email' => 'new-admin@clinic.test', 'admin_password' => 'Temp-Password-1', 'admin_password_confirmation' => 'Temp-Password-1',
        ])->assertRedirect();
        $this->assertSame('https://new.example.org:8443', Clinic::firstWhere('name', 'عيادة جديدة')->server_url);
    }

    public function test_changing_the_address_forgets_the_old_status_but_saving_the_same_one_keeps_it(): void
    {
        $clinic = $this->withServer();
        $clinic->forceFill(['server_status' => 'online', 'server_checked_at' => now(), 'server_online_at' => now(), 'server_latency_ms' => 50])->save();
        $this->actingAsRole('super_admin');

        $this->put(route('clinics.update', $clinic), ['name' => 'اسم آخر', 'server_url' => 'https://tablet.example.org:8443'])->assertRedirect();
        $this->assertSame('online', $clinic->fresh()->server_status);

        $this->put(route('clinics.update', $clinic), ['name' => 'اسم آخر', 'server_url' => 'https://other.example.org'])->assertRedirect();
        $this->assertNull($clinic->fresh()->server_status);
        $this->assertNull($clinic->fresh()->server_online_at);
    }

    public function test_the_check_buttons_work_and_show_the_result(): void
    {
        Http::fake(['tablet.example.org:8443/*' => Http::response(['success' => true, 'message' => 'pong'])]);
        $clinic = $this->withServer();
        $other = $this->otherClinic('بلا سيرفر');
        $this->actingAsRole('super_admin');

        $this->get(route('clinics.show', $clinic))->assertSee('لم يُفحص بعد')->assertSee('tablet.example.org:8443');
        $this->post(route('clinics.server.check', $clinic))->assertRedirect()->assertSessionHas('success');
        $this->get(route('clinics.show', $clinic))->assertSee('متصل');
        $this->get(route('clinics.index'))->assertSee('فحص كل السيرفرات')->assertSee('متصل');

        $this->post(route('clinics.server.check', $other))->assertSessionHas('error');
        $this->post(route('clinics.servers.check-all'))->assertSessionHas('success');
        Http::assertSentCount(2);
    }

    public function test_clinic_staff_cannot_check_or_change_servers(): void
    {
        $clinic = $this->withServer();
        $this->actingAsRole('admin');

        $this->post(route('clinics.server.check', $clinic))->assertForbidden();
        $this->post(route('clinics.servers.check-all'))->assertForbidden();
        $this->put(route('clinics.update', $clinic), ['name' => 'x', 'server_url' => 'https://evil.example.org'])->assertForbidden();
        $this->assertSame('https://tablet.example.org:8443', $clinic->fresh()->server_url);
    }
}
