<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Each clinic runs its own server on its tablet; the site records where it is and whether it answers. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('clinics', function (Blueprint $table) {
            $table->string('server_url', 255)->nullable()->after('address');
            $table->string('server_status', 20)->nullable()->after('server_url');   // online | offline | error
            $table->string('server_message', 255)->nullable()->after('server_status');
            $table->unsignedInteger('server_latency_ms')->nullable()->after('server_message');
            $table->timestamp('server_checked_at')->nullable()->after('server_latency_ms');
            $table->timestamp('server_online_at')->nullable()->after('server_checked_at'); // last time it answered
        });
    }

    public function down(): void
    {
        Schema::table('clinics', function (Blueprint $table) {
            $table->dropColumn(['server_url', 'server_status', 'server_message', 'server_latency_ms', 'server_checked_at', 'server_online_at']);
        });
    }
};
