<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('zd_headscale_accounts', function (Blueprint $t) {
            $t->unsignedBigInteger('user_id')->primary();
            $t->unsignedBigInteger('hs_id')->unique();
            $t->string('name', 63)->unique();
            $t->unsignedBigInteger('key_id')->nullable();
            $t->text('secret')->nullable();
            $t->boolean('enabled')->default(true);
            $t->unsignedBigInteger('rotated_at')->nullable();
        });
        Schema::create('zd_headscale_usage', function (Blueprint $t) {
            $t->string('batch', 48)->primary();
            $t->unsignedInteger('region');
            $t->unsignedBigInteger('upload');
            $t->unsignedBigInteger('download');
            $t->unsignedBigInteger('created_at')->index();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('zd_headscale_usage');
        Schema::dropIfExists('zd_headscale_accounts');
    }
};
