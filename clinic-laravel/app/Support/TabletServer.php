<?php

namespace App\Support;

use App\Models\Clinic;
use Closure;
use Illuminate\Support\Facades\Http;
use Psr\Http\Message\ResponseInterface;

/**
 * Talks to a clinic's own server (the clinic-host tablet, published through the tunnel) to see whether it answers.
 *
 * The address is typed by the super admin, so the request is treated as untrusted: https only, public addresses only
 * (the check runs inside our network and must not be aimed at the database or the cloud metadata service), the
 * resolved address is pinned for the connection, no redirects, short timeouts, one fixed path, tiny response.
 */
class TabletServer
{
    public const PING_PATH = '/api/v1/ping';

    /** @var Closure(string): array<int,string>|null  Test hook: host => list of IPs. */
    public static ?Closure $resolver = null;

    /** Returns scheme://host[:port] or throws InvalidArgumentException with a message for the form. */
    public static function normalize(string $url): string
    {
        $url = trim($url);
        $parts = parse_url($url);
        if ($parts === false || empty($parts['host']) || strtolower($parts['scheme'] ?? '') !== 'https') {
            throw new \InvalidArgumentException('اكتب عنوان السيرفر بصيغة https://الدومين:المنفذ');
        }
        if (isset($parts['user']) || isset($parts['pass']) || isset($parts['query']) || isset($parts['fragment']) || trim($parts['path'] ?? '', '/') !== '') {
            throw new \InvalidArgumentException('العنوان يجب أن يكون الدومين والمنفذ فقط، بلا مسار أو بيانات دخول.');
        }
        $port = $parts['port'] ?? null;
        if ($port !== null && ($port < 1 || $port > 65535)) {
            throw new \InvalidArgumentException('رقم المنفذ غير صحيح.');
        }

        return 'https://'.strtolower($parts['host']).($port && $port !== 443 ? ':'.$port : '');
    }

    /** Runs a check and stores the outcome on the clinic. */
    public static function check(Clinic $clinic): Clinic
    {
        if (! $clinic->server_url) {
            return $clinic;
        }

        $started = microtime(true);
        [$status, $message] = self::probe($clinic->server_url);
        $ms = (int) round((microtime(true) - $started) * 1000);

        $clinic->forceFill([
            'server_status' => $status,
            'server_message' => $message,
            'server_latency_ms' => $status === 'online' ? $ms : null,
            'server_checked_at' => now(),
            'server_online_at' => $status === 'online' ? now() : $clinic->server_online_at,
        ])->save();

        return $clinic;
    }

    /** @return array{0:string,1:string} status and a human message */
    private static function probe(string $url): array
    {
        try {
            $base = self::normalize($url);
            $parts = parse_url($base);
            $host = $parts['host'];
            $port = $parts['port'] ?? 443;

            $ip = self::publicAddress($host);
            if ($ip === null) {
                return ['error', 'العنوان لا يشير إلى عنوان إنترنت عام، لذلك لن يُفحص.'];
            }

            $response = Http::withOptions([
                'curl' => [CURLOPT_RESOLVE => ["$host:$port:$ip"]],
                'on_headers' => function (ResponseInterface $r) {
                    if ((int) $r->getHeaderLine('Content-Length') > 4096) {
                        throw new \RuntimeException('response too large');
                    }
                },
            ])->withoutRedirecting()->acceptJson()->connectTimeout(4)->timeout(7)->get($base.self::PING_PATH);
        } catch (\InvalidArgumentException $e) {
            return ['error', $e->getMessage()];
        } catch (\Throwable $e) {
            return ['offline', 'تعذّر الاتصال بالسيرفر. تأكد أن التابلت يعمل ومتصل بالإنترنت وأن النفق مفعّل.'];
        }

        if ($response->successful() && $response->json('success') === true) {
            return ['online', 'السيرفر يستجيب.'];
        }
        if (in_array($response->status(), [502, 503, 504], true)) {
            return ['offline', 'بوابة الخادم تعمل لكن التابلت غير متصل بالنفق حالياً.'];
        }

        return ['error', 'رد غير متوقع من العنوان (HTTP '.$response->status().'). تأكد أنه عنوان سيرفر العيادة.'];
    }

    /** First public IP of the host, or null when it has none (or any non-public one, which we refuse outright). */
    private static function publicAddress(string $host): ?string
    {
        $ips = filter_var($host, FILTER_VALIDATE_IP) ? [$host] : (self::$resolver ? (self::$resolver)($host) : (gethostbynamel($host) ?: []));
        if ($ips === []) {
            return null;
        }
        foreach ($ips as $ip) {
            if (! filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE)) {
                return null;
            }
        }

        return $ips[0];
    }
}
