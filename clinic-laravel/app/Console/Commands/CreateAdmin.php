<?php

namespace App\Console\Commands;

use App\Models\User;
use Illuminate\Console\Command;
use Illuminate\Support\Str;

class CreateAdmin extends Command
{
    protected $signature = 'clinic:admin {email : اسم الدخول} {name=المدير : الاسم} {--password= : كلمة المرور (وإلا تُولَّد عشوائياً)}';

    protected $description = 'ينشئ مدير نظام (أو يعيد تعيين كلمة مرور مدير موجود) ويعرض كلمة المرور المؤقتة مرة واحدة';

    public function handle(): int
    {
        $password = $this->option('password') ?: Str::password(16, symbols: false);
        if (strlen($password) < 10) {
            $this->error('كلمة المرور يجب ألا تقل عن 10 أحرف.');

            return self::FAILURE;
        }

        $user = User::updateOrCreate(
            ['email' => $this->argument('email')],
            ['name' => $this->argument('name'), 'password' => $password, 'role' => 'admin', 'is_active' => true, 'must_change_password' => true],
        );

        $this->info("المدير: {$user->email}");
        $this->line("كلمة المرور المؤقتة: {$password}");
        $this->line('سيُطلب تغييرها عند أول دخول.');

        return self::SUCCESS;
    }
}
